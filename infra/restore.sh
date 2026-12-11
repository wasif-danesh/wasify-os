#!/usr/bin/env bash
# Bring Wasify AI's data back from the nightly backup (infra/cluster/apps/backup.yaml), or prove it
# could be brought back without touching the app.
#
#   infra/restore.sh [SNAPSHOT]          check (the default): restores the snapshot into a scratch
#                                        database restore_check, compares every table's row count with
#                                        the live database, drops it, and compares the media files with
#                                        the live bucket. Changes nothing the app uses.
#   infra/restore.sh --apply [SNAPSHOT]  the real thing, after a rebuild (just cluster first): replaces
#                                        the live database with the snapshot's and copies the media
#                                        back. Asks first (--yes skips that, for infra/rebuild.sh).
#                                        While it runs, Argo CD's auto-sync of wasifyai-staging is
#                                        paused and the app's Deployments are at 0, so nothing holds
#                                        the database; both come back at the end, even on failure.
# SNAPSHOT is a restic snapshot id; the latest by default. List them with --list.
# (or: just restore [--apply|--list] [SNAPSHOT])
set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/wasify-os.yaml}"
mode=check yes=
case "${1:-}" in
  --apply) mode=apply; shift ;;
  --list) mode=list; shift ;;
  --check) shift ;;
esac
if [ "${1:-}" = --yes ]; then yes=1; shift; fi
snapshot="${1:-latest}"
case "$snapshot" in *[!a-zA-Z0-9]*) echo "not a snapshot id: $snapshot" >&2; exit 1 ;; esac

if [ "$mode" = apply ] && [ -z "$yes" ]; then
  echo "This replaces Wasify AI's live database and copies the media back from snapshot $snapshot."
  printf 'Type restore to go on: '
  read -r answer
  [ "$answer" = restore ] || { echo "Stopped; nothing changed."; exit 1; }
fi

job="restore-$mode-$(date +%s)"

app=wasifyai-staging
resume_app() {
  # Auto-sync back on: Argo CD puts the Deployments' replicas back from the chart.
  kubectl -n argocd patch application "$app" --type merge \
    -p '{"spec":{"syncPolicy":{"automated":{"prune":true,"selfHeal":true}}}}' >/dev/null
  kubectl -n argocd annotate application "$app" argocd.argoproj.io/refresh=hard --overwrite >/dev/null
  echo "Argo CD auto-sync of $app is on again; it brings Wasify AI back up."
}
if [ "$mode" = apply ]; then
  kubectl -n argocd patch application "$app" --type json -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]' >/dev/null
  trap resume_app EXIT
  kubectl -n wasifyai scale deployment --all --replicas=0 >/dev/null
  kubectl -n wasifyai wait --for=delete pod -l 'app.kubernetes.io/component in (api,web,litellm,media-worker,notebooks-worker)' --timeout=180s >/dev/null 2>&1 || true
  echo "Wasify AI stopped (Postgres and storage are StatefulSets and stay up); Argo CD auto-sync paused."
fi
restic_ssh='ssh -i /ssh/id_ed25519 -o IdentitiesOnly=yes -o UserKnownHostsFile=/ssh/known_hosts -o StrictHostKeyChecking=yes -o BatchMode=yes wasify-backup@192.168.1.12 -s sftp'

case "$mode" in
  list)
    restic_cmd="restic -o sftp.command=\"$restic_ssh\" snapshots"
    pg_cmd="true"
    media_cmd="true"
    ;;
  check)
    restic_cmd="restic -o sftp.command=\"$restic_ssh\" restore $snapshot --target /restore --exclude-xattr 'security.*' && ls -lR /restore/work | head -20"
    # Row counts of every table, as "schema.table count" lines.
    counts="select table_schema||'.'||table_name||' '||(xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', table_schema, table_name), false, true, '')))[1]::text from information_schema.tables where table_type='BASE TABLE' and table_schema not in ('pg_catalog','information_schema') order by 1"
    pg_cmd="set -eu
dropdb --if-exists restore_check
createdb restore_check
pg_restore --no-owner --exit-on-error -d restore_check /restore/work/postgres/wasifyai.dump
psql -d restore_check -Atc \"$counts\" > /tmp/restored
psql -d wasifyai -Atc \"$counts\" > /tmp/live
dropdb restore_check
echo \"database: \$(wc -l < /tmp/restored) tables restored, \$(wc -l < /tmp/live) live\"
if diff /tmp/live /tmp/restored > /tmp/diff; then echo 'database: every table has the same row count as the live one'
else echo 'database: tables whose row count differs from live (written since the backup, or lost):'; cat /tmp/diff; fi"
    media_cmd="set -eu
n=\$(find /restore/work/media -type f | wc -l)
echo \"media: \$n files in the snapshot\"
rclone check /restore/work/media \"store:\$BUCKET\" --one-way --size-only >/tmp/check.log 2>&1 || { cat /tmp/check.log; exit 1; }
tail -2 /tmp/check.log"
    ;;
  apply)
    restic_cmd="restic -o sftp.command=\"$restic_ssh\" restore $snapshot --target /restore --exclude-xattr 'security.*'"
    pg_cmd="set -eu
# Into a new database first; the live one is swapped out only once that worked. (--clean would
# leave tables the dump does not know, e.g. ones a newer app version made, and fail on them.)
dropdb --if-exists restore_new
createdb restore_new
pg_restore --no-owner --single-transaction --exit-on-error -d restore_new /restore/work/postgres/wasifyai.dump
# Renames only touch the catalogue; the drop comes last, so a failed drop leaves the data in place.
psql -d postgres -v ON_ERROR_STOP=1 -c 'drop database if exists wasifyai_old' \\
  -c 'alter database wasifyai rename to wasifyai_old' -c 'alter database restore_new rename to wasifyai'
psql -d postgres -c 'drop database wasifyai_old' || echo 'database: the old copy wasifyai_old is still there; drop it later'
echo 'database: restored'"
    media_cmd="set -eu
rclone copy /restore/work/media \"store:\$BUCKET\" --stats-one-line --stats=0 -v >/tmp/copy.log 2>&1 || { cat /tmp/copy.log; exit 1; }
tail -2 /tmp/copy.log
echo \"media: \$(find /restore/work/media -type f | wc -l) files copied back\""
    ;;
esac

# The YAML goes to kubectl through stdin; the commands are in a ConfigMap of their own.
kubectl -n backup create configmap "$job" --from-literal=restic.sh="set -eu; $restic_cmd" \
  --from-literal=postgres.sh="$pg_cmd" --from-literal=media.sh="$media_cmd" >/dev/null
kubectl apply -f - >/dev/null <<EOF
apiVersion: batch/v1
kind: Job
metadata: { name: $job, namespace: backup }
spec:
  backoffLimit: 0
  ttlSecondsAfterFinished: 86400
  template:
    spec:
      restartPolicy: Never
      automountServiceAccountToken: false
      securityContext: { seccompProfile: { type: RuntimeDefault } }
      initContainers:
        - name: restic
          image: docker.io/restic/restic:0.20.0
          command: [sh, /run/cmd/restic.sh]
          env:
            - { name: RESTIC_REPOSITORY, value: "sftp:wasify-backup@192.168.1.12:/restic" }
            - { name: RESTIC_PASSWORD, valueFrom: { secretKeyRef: { name: restic, key: RESTIC_PASSWORD } } }
            - { name: RESTIC_CACHE_DIR, value: /tmp/cache }
            - { name: HOME, value: /tmp }
          volumeMounts:
            - { name: restore, mountPath: /restore }
            - { name: cmd, mountPath: /run/cmd }
            - { name: ssh, mountPath: /ssh, readOnly: true }
            - { name: tmp, mountPath: /tmp }
          # CHOWN and FOWNER only: files go back to the users that wrote them (postgres 999, rclone 65534), with their times
          securityContext: { allowPrivilegeEscalation: false, capabilities: { drop: [ALL], add: [CHOWN, FOWNER] }, runAsUser: 0 }
        - name: postgres
          image: docker.io/pgvector/pgvector:pg16
          command: [sh, /run/cmd/postgres.sh]
          env:
            - { name: PGHOST, value: wasifyai-postgres.wasifyai }
            - { name: PGUSER, value: wasifyai }
            - { name: PGPASSWORD, valueFrom: { secretKeyRef: { name: restic, key: PGPASSWORD } } }
          volumeMounts:
            - { name: restore, mountPath: /restore, readOnly: true }
            - { name: cmd, mountPath: /run/cmd }
            - { name: tmp, mountPath: /tmp }
          securityContext: { allowPrivilegeEscalation: false, capabilities: { drop: [ALL] }, runAsUser: 999, runAsGroup: 999 }
      containers:
        - name: media
          image: docker.io/rclone/rclone:1.76.1
          command: [sh, /run/cmd/media.sh]
          env:
            - { name: BUCKET, value: wasifyai }
            - { name: RCLONE_CONFIG_STORE_TYPE, value: s3 }
            - { name: RCLONE_CONFIG_STORE_PROVIDER, value: SeaweedFS }
            - { name: RCLONE_CONFIG_STORE_ENDPOINT, value: "http://wasifyai-storage.wasifyai:8333" }
            - { name: RCLONE_CONFIG_STORE_ACCESS_KEY_ID, valueFrom: { secretKeyRef: { name: restic, key: STORAGE_ACCESS_KEY } } }
            - { name: RCLONE_CONFIG_STORE_SECRET_ACCESS_KEY, valueFrom: { secretKeyRef: { name: restic, key: STORAGE_SECRET_KEY } } }
            - { name: RCLONE_CONFIG_DIR, value: /tmp }
            - { name: HOME, value: /tmp }
          volumeMounts:
            - { name: restore, mountPath: /restore, readOnly: true }
            - { name: cmd, mountPath: /run/cmd }
          securityContext: { allowPrivilegeEscalation: false, capabilities: { drop: [ALL] }, runAsUser: 65534 }
      volumes:
        - { name: restore, emptyDir: {} }
        - { name: tmp, emptyDir: {} }
        - { name: cmd, configMap: { name: $job } }
        - { name: ssh, secret: { secretName: restic-ssh, defaultMode: 0400 } }
EOF

echo "Running $job ..."
status=1
for _ in $(seq 1 600); do
  done_=$(kubectl -n backup get job "$job" -o jsonpath='{.status.succeeded}/{.status.failed}')
  case "$done_" in 1/*) status=0; break ;; */1) break ;; esac
  sleep 3
done
for c in restic postgres media; do
  out=$(kubectl -n backup logs "job/$job" -c "$c" 2>/dev/null | grep -v '^$' || true)
  if [ -n "$out" ]; then echo "== $c"; echo "$out"; fi
done
kubectl -n backup delete configmap "$job" >/dev/null
if [ "$status" -ne 0 ]; then echo "$job failed" >&2; exit 1; fi

