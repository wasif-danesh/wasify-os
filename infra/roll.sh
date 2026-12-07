#!/usr/bin/env bash
# Update the k3s nodes to the newest Wasify OS image, one node at a time:
# cordon, drain, `bootc upgrade`, reboot, wait until k3s is back and the node is Ready, uncordon.
#
# Control-plane nodes go first (Kubernetes wants the API server never older than the kubelets),
# then the agents. Nodes already on the newest image are skipped. On any failure it stops and
# leaves that node cordoned, so nothing else is touched; see the message for how to roll back.
#
# Usage: infra/roll.sh [--check] [node ...]
#   --check   only show which nodes have an update
#   node ...  only these nodes (still control-plane first)
# Runs from the Mac: kubectl with KUBECONFIG (default ~/.kube/wasify-os.yaml), SSH as wasify.
set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/wasify-os.yaml}"
SSH_USER="${WASIFY_SSH_USER:-wasify}"
DRAIN_TIMEOUT="${DRAIN_TIMEOUT:-10m}"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-600}" # seconds to wait for SSH after the reboot

check_only=false
if [[ "${1:-}" == "--check" ]]; then
  check_only=true
  shift
fi

say() { printf '\n== %s\n' "$*"; }
die() {
  printf '\n!! %s\n' "$*" >&2
  exit 1
}

names() { kubectl get nodes -l "$1" -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' | sort; }
ip_of() { kubectl get node "$1" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}'; }
on() {
  local ip=$1
  shift
  ssh -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER@$ip" "$@"
}
booted_digest() {
  on "$1" sudo bootc status --format json |
    python3 -c 'import json,sys; print(json.load(sys.stdin)["status"]["booted"]["image"]["imageDigest"])'
}

servers=$(names 'node-role.kubernetes.io/control-plane=true')
agents=$(names '!node-role.kubernetes.io/control-plane')
order=()
for n in $servers $agents; do
  if [[ $# -eq 0 ]]; then
    order+=("$n")
  else
    for want in "$@"; do [[ "$want" == "$n" ]] && order+=("$n"); done
  fi
done
for want in "$@"; do
  [[ " ${order[*]} " == *" $want "* ]] || die "no node called $want"
done

rolled=0
for node in "${order[@]}"; do
  ip=$(ip_of "$node")
  if grep -qx "$node" <<<"$servers"; then unit=k3s; else unit=k3s-agent; fi
  say "$node ($ip, $unit)"

  check=$(on "$ip" sudo bootc upgrade --check 2>&1) || die "$node: bootc upgrade --check failed: $check"
  if ! grep -q 'Digest:' <<<"$check"; then
    echo "already on the newest image"
    continue
  fi
  echo "$check" | sed -n '/Version:/p;/Digest:/p'
  $check_only && continue

  before=$(booted_digest "$ip")
  kubectl cordon "$node"
  kubectl drain "$node" --ignore-daemonsets --delete-emptydir-data --timeout="$DRAIN_TIMEOUT" ||
    die "$node: drain failed; it is still cordoned. Fix, then: kubectl uncordon $node"

  echo "-- bootc upgrade (download and stage)"
  on "$ip" sudo bootc upgrade --quiet || die "$node: bootc upgrade failed; it is cordoned, still on the old image"

  echo "-- reboot"
  on "$ip" sudo systemctl reboot || true
  sleep 20
  waited=20
  until on "$ip" true 2>/dev/null; do
    ((waited >= BOOT_TIMEOUT)) && die "$node: not back after ${BOOT_TIMEOUT}s. Check its console in Proxmox"
    sleep 5
    waited=$((waited + 5))
  done
  echo "back after ${waited}s"

  after=$(booted_digest "$ip")
  [[ "$after" != "$before" ]] ||
    die "$node: still booted on $before. To go back: ssh $SSH_USER@$ip sudo bootc rollback && reboot"

  until on "$ip" systemctl is-active --quiet "$unit"; do sleep 5; done
  kubectl wait --for=condition=Ready "node/$node" --timeout=10m ||
    die "$node: not Ready. To go back: ssh $SSH_USER@$ip 'sudo bootc rollback && sudo systemctl reboot'"
  kubectl uncordon "$node"
  echo "now on $after"
  rolled=$((rolled + 1))
done

if $check_only; then say "check only: nothing changed"; else say "done: $rolled node(s) updated"; fi
kubectl get nodes -o wide
