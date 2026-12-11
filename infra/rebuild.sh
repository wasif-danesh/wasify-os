#!/usr/bin/env bash
# Rebuild the six k3s VMs from nothing and put everything back, keeping the app's data:
#
#   1. checks: the private files, the home LAN (not Tailscale), Proxmox and the backup place answer
#   2. a backup now, and its snapshot id (so the data restored is the data just saved)
#   3. asks: type "rebuild"
#   4. with the Tailscale OAuth client in tofu.env (infra/tailnet.sh): a fresh 2-hour auth key for the
#      new VMs, and the old machines removed from the tailnet once their VMs are gone, so the new ones
#      get the same names. Without it: tofu.env's key, and the old machines are removed by hand.
#   5. OpenTofu destroys the six VMs only (the storages are prevent_destroy), then applies again
#   6. the old SSH host keys are forgotten; the new ones are taken on first contact
#   7. the kubeconfig: ~/.kube/wasify-os.yaml (0600), context wasify-os
#   8. all six nodes Ready, then infra/roll.sh (the newest image) and infra/cluster.sh
#   9. once Wasify AI is up: infra/restore.sh --apply --yes SNAPSHOT, then a look at every address
#
# --dry-run stops after step 2's checks and shows what OpenTofu would destroy; nothing changes.
# --yes skips the typed "rebuild" (when the owner has said yes another way, e.g. to Claude in chat).
# --snapshot ID restores that snapshot and skips the backup (when the old cluster is already gone).
# Run it on the home LAN from this Mac: Tailscale's routes go with the old nodes.
#
# Usage: infra/rebuild.sh [--dry-run] [--yes] [--snapshot ID]   (or: just rebuild ...)
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/wasify-os.yaml}"
CONFIG="${WASIFY_CONFIG_DIR:-$HOME/.config/wasify-os}"
TOFU_ENV="$CONFIG/tofu.env"
SSH_USER="${WASIFY_SSH_USER:-wasify}"
tofu_dir="$here/proxmox"

dry= yes= snapshot=
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1 ;;
    --yes) yes=1 ;;
    --snapshot) snapshot="${2:?--snapshot needs an id}"; shift ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
  shift
done
case "$snapshot" in *[!a-zA-Z0-9]*) echo "not a snapshot id: $snapshot" >&2; exit 1 ;; esac

step() { printf '\n== %s\n' "$*"; }
fail() { echo "rebuild: $*" >&2; exit 1; }
ssh_node() { ssh -o BatchMode=yes -o ConnectTimeout=5 "$@"; }
# wait_for SECONDS DESCRIPTION COMMAND...: retries every 5 s
wait_for() {
  local limit=$1 what=$2 start=$SECONDS
  shift 2
  until "$@" >/dev/null 2>&1; do
    [ $((SECONDS - start)) -lt "$limit" ] || fail "gave up waiting for $what after ${limit}s"
    sleep 5
  done
}

step "Checks"
for f in "$TOFU_ENV" "$CONFIG/cluster.env" "$CONFIG/backup_ed25519" "$CONFIG/backup_known_hosts"; do
  [ -r "$f" ] || fail "missing $f"
done
tailnet_api=
if "$here/tailnet.sh" configured; then
  tailnet_api=1
  "$here/tailnet.sh" check >/dev/null || fail "the Tailscale OAuth client in $TOFU_ENV does not work"
  echo "Tailscale OAuth client: works"
else
  grep -qE '^(export +)?TF_VAR_tailscale_auth_key=.' "$TOFU_ENV" ||
    fail "no Tailscale OAuth client nor TF_VAR_tailscale_auth_key in $TOFU_ENV: the new nodes could not join the tailnet"
fi
for tool in tofu kubectl ssh python3; do command -v "$tool" >/dev/null || fail "$tool is not installed"; done
# shellcheck disable=SC1090
set -a; . "$TOFU_ENV"; set +a

# The old nodes carry the LAN on the tailnet and go in step 5: the lab must be reachable
# without Tailscale (this Mac on the home network), even if Tailscale is what routes it now.
if [ "$(uname)" = Darwin ]; then
  lan_if=$(route -n get default 2>/dev/null | awk '/interface:/ {print $2}')
  case "$lan_if" in utun* | "") fail "no home network interface (default route: ${lan_if:-none})" ;; esac
  ping -c 1 -t 3 -b "$lan_if" 192.168.1.10 >/dev/null 2>&1 ||
    fail "pve01 does not answer over $lan_if without Tailscale; run the rebuild on the home network"
  echo "Home network: pve01 answers over $lan_if without Tailscale"
fi
ssh_node root@192.168.1.10 true || fail "no root SSH to pve01"
echo "ls" | sftp -q -b - -i "$CONFIG/backup_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes \
  -o UserKnownHostsFile="$CONFIG/backup_known_hosts" -o StrictHostKeyChecking=yes wasify-backup@192.168.1.12 >/dev/null 2>&1 ||
  fail "the backup place on pve03 does not answer (just backup-target)"

nodes_json=$(cd "$tofu_dir" && tofu output -json nodes)
names=() ips=()
while read -r name ip; do names+=("$name"); ips+=("$ip"); done < <(
  echo "$nodes_json" | python3 -c 'import json,sys; [print(k, v["ip"]) for k, v in sorted(json.load(sys.stdin).items())]')
first_server=$(cd "$tofu_dir" && tofu output -raw kubeconfig_command | sed -n 's/.*@\([0-9.]*\) .*/\1/p')
[ ${#names[@]} -gt 0 ] && [ -n "$first_server" ] || fail "no nodes in the OpenTofu outputs"
targets=()
while read -r r; do targets+=("-target=$r"); done < <(cd "$tofu_dir" && tofu state list | grep '^proxmox_virtual_environment_vm\.node\[')
[ ${#targets[@]} -gt 0 ] || targets=(-target=proxmox_virtual_environment_vm.node) # none in the state yet
echo "VMs: ${names[*]}"
echo "OK: private files, home LAN, Proxmox, backup place on pve03"

if [ -z "$snapshot" ]; then
  step "A backup now"
  if [ -n "$dry" ]; then
    echo "(dry run: no backup taken; the latest would be restored)"
  else
    kubectl get --request-timeout=10s namespace backup >/dev/null 2>&1 ||
      fail "the old cluster does not answer; pass --snapshot ID (just restore --list on a working cluster, or restic on pve03)"
    job="backup-pre-rebuild-$(date +%s)"
    kubectl -n backup create job --from=cronjob/backup "$job" >/dev/null
    kubectl -n backup wait --for=condition=complete "job/$job" --timeout=1200s >/dev/null || fail "the backup $job did not finish; nothing was destroyed"
    snapshot=$(kubectl -n backup logs "job/$job" -c restic | sed -n 's/^snapshot \([0-9a-f]*\) saved$/\1/p' | tail -1)
    [ -n "$snapshot" ] || fail "no snapshot id in the backup's log; nothing was destroyed"
    echo "Saved snapshot $snapshot"
  fi
fi

step "What OpenTofu would destroy"
(cd "$tofu_dir" && tofu plan -destroy -lock=false -no-color "${targets[@]}" 2>&1 | grep -E 'will be destroyed|^Plan:')
if [ -n "$dry" ]; then
  echo
  echo "Dry run: nothing was changed. Without --dry-run this destroys the VMs above and restores snapshot ${snapshot:-latest}."
  exit 0
fi

echo
echo "This destroys the six k3s VMs and their disks, builds new ones, and restores snapshot $snapshot."
if [ -z "$yes" ]; then
  printf 'Type rebuild to go on: '
  read -r answer
  [ "$answer" = rebuild ] || { echo "Stopped; nothing changed."; exit 1; }
fi

if [ -n "$tailnet_api" ]; then
  step "A new Tailscale auth key"
  TF_VAR_tailscale_auth_key=$("$here/tailnet.sh" key) || fail "no new auth key; nothing was destroyed"
  export TF_VAR_tailscale_auth_key
  echo "made (reusable, tag:wasify-os, 2 hours)"
fi

step "OpenTofu: destroy the VMs, then make them again"
(cd "$tofu_dir" && tofu destroy -auto-approve -no-color -compact-warnings "${targets[@]}")
if [ -n "$tailnet_api" ]; then
  # The old VMs are gone: their machines go too, so the new ones join under the same names.
  "$here/tailnet.sh" remove "${names[@]}" || echo "Could not remove the old machines; remove them in the admin console, then run: just tailscale"
fi
(cd "$tofu_dir" && tofu apply -auto-approve -no-color -compact-warnings)

step "SSH host keys"
for i in "${!ips[@]}"; do
  ssh-keygen -R "${ips[$i]}" >/dev/null 2>&1 || true
  ssh-keygen -R "${names[$i]}" >/dev/null 2>&1 || true
done
for ip in "${ips[@]}"; do
  # A new VM on the home LAN: its key is taken on first contact (accept-new), then pinned.
  wait_for 900 "SSH on $ip" ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "$SSH_USER@$ip" true
  echo "$ip: up"
done

step "Kubeconfig"
wait_for 900 "k3s on $first_server" ssh_node "$SSH_USER@$first_server" sudo test -s /etc/rancher/k3s/k3s.yaml
umask 077
mkdir -p "$(dirname "$KUBECONFIG")"
ssh_node "$SSH_USER@$first_server" sudo cat /etc/rancher/k3s/k3s.yaml |
  sed "s/127\.0\.0\.1/$first_server/" >"$KUBECONFIG.new"
KUBECONFIG="$KUBECONFIG.new" kubectl config rename-context default wasify-os >/dev/null
mv "$KUBECONFIG.new" "$KUBECONFIG"
echo "$KUBECONFIG (0600, context wasify-os)"

step "Nodes"
all_ready() {
  [ "$(kubectl get nodes --no-headers 2>/dev/null | awk '$2 == "Ready"' | wc -l | tr -d ' ')" -eq ${#names[@]} ]
}
wait_for 1800 "all ${#names[@]} nodes Ready" all_ready
kubectl get nodes

step "The newest image (just roll)"
"$here/roll.sh"

step "Everything on the cluster (just cluster)"
"$here/cluster.sh"

app_up() {
  [ "$(kubectl -n argocd get application wasifyai-staging -o jsonpath='{.status.sync.status}/{.status.health.status}')" = Synced/Healthy ]
}
wait_for 2400 "Wasify AI Synced and Healthy" app_up
echo "Wasify AI is up (empty)"

step "Restore snapshot $snapshot"
"$here/restore.sh" --apply --yes "$snapshot"
sleep 10
wait_for 1200 "Wasify AI Healthy on the restored data" app_up

step "Look"
for url in http://wasifyai.192.168.1.20.nip.io/api/auth/providers http://grafana.192.168.1.20.nip.io/api/health \
  http://headlamp.192.168.1.20.nip.io/ http://storage.192.168.1.20.nip.io/; do
  printf '%s %s\n' "$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$url")" "$url"
done
ts=/Applications/Tailscale.app/Contents/MacOS/Tailscale
if [ -x "$ts" ]; then
  echo "On the tailnet: $("$ts" status 2>/dev/null | awk '$2 ~ /^wasify-/ && $0 !~ /offline/ {print $2}' | tr '\n' ' ')"
fi
kubectl -n argocd get applications

cat <<EOF

Rebuilt and restored snapshot $snapshot.
$(if [ -z "$tailnet_api" ]; then printf '%s\n' "- Tailscale: the old nodes are still listed (offline) and the new ones joined with -1 names. In the" \
  "  admin console, remove the six offline wasify-* machines, then run: just tailscale (it renames them)."; fi)
- Headlamp has a new sign-in token: HEADLAMP_TOKEN in $CONFIG/cluster.env.
- Freelens and kubectl use $KUBECONFIG as before (context wasify-os).
- Sign in to the app once to check your chats and creations are there.
EOF
