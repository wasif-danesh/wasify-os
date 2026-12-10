#!/usr/bin/env bash
# Put the cluster's Secrets onto k3s from one private file on this Mac, so a rebuilt cluster gets
# every key back without typing any:
#   wasifyai/wasifyai-secrets   Wasify AI web (the wasify-ai chart reads it by name)
#   monitoring/grafana-admin    Grafana's admin login (user admin)
#   monitoring/pve-exporter     the read-only Proxmox API token for prometheus-pve-exporter
#   monitoring/pve-ca           ConfigMap: the Proxmox cluster CA, so the exporter checks TLS
#   backup/restic               the nightly backup: restic's password, the database and storage logins
#   backup/restic-ssh           its SFTP key and pve03's host key (made by infra/backup-target.sh)
# and the other way round: Headlamp's read-only sign-in token, which Kubernetes makes, is copied
# into the file as HEADLAMP_TOKEN (kept up to date on every run once Headlamp is there).
#
# The file: ~/.config/wasify-os/cluster.env (or WASIFY_CLUSTER_ENV), KEY=value lines, mode 0600,
# owned by you; never in a repo. Keys only this lab uses (passwords, salts, signing keys) are made
# with openssl the first time and written back to the file; a key already there is never changed
# (a new LITELLM_SALT_KEY or POSTGRES_PASSWORD would lock the app out of its own data). Keys from
# outside must be in the file already: the script stops and names any that are missing. The
# Proxmox token is optional: without it the exporter's Secret is skipped and the exporter waits.
#
# Values never reach a command line, a log or a file in the repo: kubectl reads them through a
# pipe. When a Secret changed, what reads it is restarted (Postgres reads its password only when
# its data is first made, so it is left running).
#
# Usage: infra/secrets.sh   (or: just secrets)
set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/wasify-os.yaml}"
ENV_FILE="${WASIFY_CLUSTER_ENV:-$HOME/.config/wasify-os/cluster.env}"
PVE_CA="${PVE_CA:-$HOME/.config/wasify-os/pve-root-ca.pem}"

# Made here when missing (make_value says how).
generated_keys=(API_AUTH_SECRET AUTH_SECRET LITELLM_API_KEY LITELLM_SALT_KEY MEDIA_SECRETS_KEY
  POSTGRES_PASSWORD STORAGE_SECRET_KEY GRAFANA_ADMIN_PASSWORD RESTIC_PASSWORD)
# Must come from you (a provider's console, the GitHub OAuth app).
outside_keys=(ANTHROPIC_API_KEY AUTH_GITHUB_ID AUTH_GITHUB_SECRET ADMIN_EMAILS)
# The keys of wasifyai-secrets (ADMIN_EMAILS goes on the Argo CD Application instead).
wasifyai_keys=(ANTHROPIC_API_KEY API_AUTH_SECRET AUTH_GITHUB_ID AUTH_GITHUB_SECRET AUTH_SECRET
  LITELLM_API_KEY LITELLM_SALT_KEY MEDIA_SECRETS_KEY POSTGRES_PASSWORD STORAGE_SECRET_KEY)

make_value() {
  case "$1" in
    LITELLM_API_KEY) echo "sk-$(openssl rand -hex 24)" ;;         # LiteLLM wants sk-
    MEDIA_SECRETS_KEY) openssl rand -base64 32 | tr '+/' '-_' ;;   # a Fernet key
    POSTGRES_PASSWORD | STORAGE_SECRET_KEY | GRAFANA_ADMIN_PASSWORD) openssl rand -hex 24 ;;
    RESTIC_PASSWORD) openssl rand -hex 32 ;; # losing it loses every backup: keep a copy off this Mac
    *) openssl rand -hex 32 ;;
  esac
}

has_key() { grep -q "^$1=." "$ENV_FILE"; }
value_line() { grep -m1 "^$1=" "$ENV_FILE" | sed "s/^$1=/$2=/"; } # FILE_KEY=v as SECRET_KEY=v

umask 077
if [ ! -e "$ENV_FILE" ]; then
  mkdir -p "$(dirname "$ENV_FILE")"
  echo "# Wasify OS home lab: the Secrets on the k3s cluster, applied by just secrets / just cluster. Keep 0600; never commit." >"$ENV_FILE"
  echo "Made $ENV_FILE"
fi

# Refuse a file others can read or that is not yours.
if [ "$(uname)" = Darwin ]; then
  mode=$(stat -f %Lp "$ENV_FILE") owner=$(stat -f %u "$ENV_FILE")
else
  mode=$(stat -c %a "$ENV_FILE") owner=$(stat -c %u "$ENV_FILE")
fi
if [ "$owner" != "$(id -u)" ] || [ $((8#$mode & 077)) -ne 0 ]; then
  echo "$ENV_FILE must be yours and readable only by you (mode $mode). Fix: chmod 600 $ENV_FILE" >&2
  exit 1
fi

missing=()
for key in "${outside_keys[@]}"; do has_key "$key" || missing+=("$key"); done
if [ ${#missing[@]} -gt 0 ]; then
  echo "Missing in $ENV_FILE: ${missing[*]}" >&2
  echo "Add each as KEY=value (an editor, not the shell history), then run this again." >&2
  exit 1
fi

for key in "${generated_keys[@]}"; do
  if ! has_key "$key"; then
    echo "$key=$(make_value "$key")" >>"$ENV_FILE"
    echo "Made $key (saved in $ENV_FILE)"
  fi
done

ensure_namespace() { kubectl get namespace "$1" >/dev/null 2>&1 || kubectl create namespace "$1" >/dev/null; }
fingerprint() { kubectl -n "$1" get "$2" -o jsonpath='{.data}' 2>/dev/null | shasum | cut -d' ' -f1 || true; }

# apply NAMESPACE KIND/NAME RESTART: reads `kubectl create ... --dry-run` YAML on stdin, applies it,
# and restarts RESTART (deployments: "all" or a name) if the data changed and it exists.
apply() {
  local ns=$1 object=$2 restart=$3 before after
  before=$(fingerprint "$ns" "$object")
  kubectl apply --server-side --force-conflicts --field-manager=wasify-os-secrets -f - >/dev/null
  after=$(fingerprint "$ns" "$object")
  if [ "$before" = "$after" ]; then
    echo "$ns/$object: unchanged"
  elif [ "$restart" = all ] && [ -n "$(kubectl -n "$ns" get deployments -o name)" ]; then
    echo "$ns/$object: updated; restarting the deployments in $ns"
    kubectl -n "$ns" rollout restart deployment
  elif [ "$restart" != all ] && kubectl -n "$ns" get deployment "$restart" >/dev/null 2>&1; then
    echo "$ns/$object: updated; restarting $restart"
    kubectl -n "$ns" rollout restart deployment "$restart"
  else
    echo "$ns/$object: stored"
  fi
}

ensure_namespace wasifyai
for key in "${wasifyai_keys[@]}"; do value_line "$key" "$key"; done |
  kubectl -n wasifyai create secret generic wasifyai-secrets --from-env-file=/dev/stdin --dry-run=client -o yaml |
  apply wasifyai secret/wasifyai-secrets all

ensure_namespace monitoring
{ echo "admin-user=admin"; value_line GRAFANA_ADMIN_PASSWORD admin-password; } |
  kubectl -n monitoring create secret generic grafana-admin --from-env-file=/dev/stdin --dry-run=client -o yaml |
  apply monitoring secret/grafana-admin monitoring-grafana

if has_key PVE_TOKEN_ID && has_key PVE_TOKEN_SECRET; then
  # PVE_TOKEN_ID is user@realm!name; the exporter wants the user and the token name apart.
  token_id=$(grep -m1 '^PVE_TOKEN_ID=' "$ENV_FILE" | cut -d= -f2-)
  { echo "PVE_USER=${token_id%%!*}"; echo "PVE_TOKEN_NAME=${token_id#*!}"; value_line PVE_TOKEN_SECRET PVE_TOKEN_VALUE; } |
    kubectl -n monitoring create secret generic pve-exporter --from-env-file=/dev/stdin --dry-run=client -o yaml |
    apply monitoring secret/pve-exporter pve-exporter
else
  echo "monitoring/secret/pve-exporter: skipped (no PVE_TOKEN_ID and PVE_TOKEN_SECRET in $ENV_FILE)"
fi
if [ -r "$PVE_CA" ]; then
  kubectl -n monitoring create configmap pve-ca --from-file=ca.pem="$PVE_CA" --dry-run=client -o yaml |
    apply monitoring configmap/pve-ca pve-exporter
fi

# The nightly backup (infra/cluster/apps/backup.yaml). The storage access key is the chart's
# storage.accessKey (an id, not a secret). Skipped until infra/backup-target.sh has made the key.
BACKUP_KEY="${BACKUP_KEY:-$(dirname "$ENV_FILE")/backup_ed25519}"
BACKUP_KNOWN="${BACKUP_KNOWN:-$(dirname "$ENV_FILE")/backup_known_hosts}"
if [ -r "$BACKUP_KEY" ] && [ -r "$BACKUP_KNOWN" ]; then
  ensure_namespace backup
  { value_line RESTIC_PASSWORD RESTIC_PASSWORD; value_line POSTGRES_PASSWORD PGPASSWORD
    echo "STORAGE_ACCESS_KEY=wasifyai"; value_line STORAGE_SECRET_KEY STORAGE_SECRET_KEY; } |
    kubectl -n backup create secret generic restic --from-env-file=/dev/stdin --dry-run=client -o yaml |
    apply backup secret/restic none
  kubectl -n backup create secret generic restic-ssh --from-file=id_ed25519="$BACKUP_KEY" \
    --from-file=known_hosts="$BACKUP_KNOWN" --dry-run=client -o yaml |
    apply backup secret/restic-ssh none
else
  echo "backup/secret/restic: skipped (run infra/backup-target.sh first)"
fi

# Headlamp's sign-in token (infra/cluster/apps/headlamp.yaml): Kubernetes makes it; keep a copy in
# the file so it can be found without kubectl. The value goes through a pipe only.
if kubectl -n headlamp get secret headlamp-viewer-token -o jsonpath='{.data.token}' 2>/dev/null | grep -q .; then
  kubectl -n headlamp get secret headlamp-viewer-token -o jsonpath='{.data.token}' | base64 -d |
    ENV_FILE="$ENV_FILE" python3 -c '
import os, sys
path = os.environ["ENV_FILE"]
token = sys.stdin.read().strip()
lines = [l for l in open(path).read().splitlines() if not l.startswith("HEADLAMP_TOKEN=")]
new = "\n".join(lines + ["HEADLAMP_TOKEN=" + token]) + "\n"
if new != open(path).read():
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(new)
    os.replace(tmp, path)
    print("HEADLAMP_TOKEN: saved in " + path)
'
fi
