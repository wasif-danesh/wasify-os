#!/usr/bin/env bash
# The cluster from nothing with its data kept (docs/plan.md D16): `just down` (a backup first, then
# the six VMs go), `just up` (new VMs, the newest image, everything on the cluster), then the backup
# down took goes back (`just restore --apply`). No Tailscale, nothing to do by hand.
#
# --dry-run: down's checks and plan only; nothing changes.
# --yes: no typed "down" (when the owner has said yes another way).
# --snapshot ID: the old cluster is already gone or broken: no backup, restore ID instead.
#
# Usage: infra/rebuild.sh [--dry-run] [--yes] [--snapshot ID]   (or: just rebuild ...)
set -euo pipefail
# shellcheck source=infra/lib.sh
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"

dry= yes= snapshot=
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1 ;;
    --yes) yes=1 ;;
    --snapshot) snapshot="${2:?--snapshot needs an id}"; shift ;;
    *) fail "unknown argument: $1" ;;
  esac
  shift
done
case "$snapshot" in *[!a-zA-Z0-9]*) fail "not a snapshot id: $snapshot" ;; esac
[ -r "$CONFIG/backup_ed25519" ] && [ -r "$CONFIG/backup_known_hosts" ] || fail "no backup key in $CONFIG (just backup-target)"

down_args=()
[ -n "$dry" ] && down_args+=(--dry-run)
[ -n "$yes" ] && down_args+=(--yes)
[ -n "$snapshot" ] && down_args+=(--no-backup)
rm -f "$LAST_SNAPSHOT"
"$here/down.sh" ${down_args[@]+"${down_args[@]}"}
[ -z "$dry" ] || exit 0

if [ -z "$snapshot" ]; then
  [ -s "$LAST_SNAPSHOT" ] || fail "down took no backup; restore one by hand: just restore --list, then just restore --apply ID"
  snapshot=$(cat "$LAST_SNAPSHOT")
fi

"$here/up.sh"

step "Restore snapshot $snapshot"
"$here/restore.sh" --apply --yes "$snapshot"
sleep 10
wait_for 1200 "Wasify AI Healthy on the restored data" app_up

step "Look"
look
cat <<EOF

Rebuilt and restored snapshot $snapshot.
- Headlamp has a new sign-in token: HEADLAMP_TOKEN in $CONFIG/cluster.env.
- kubectl and Freelens use $KUBECONFIG as before (context wasify-os).
- Sign in to the app once to check your chats and creations are there.
EOF
