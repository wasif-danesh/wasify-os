#!/usr/bin/env bash
# Remove the cluster: the six VMs, their cloud-init files and the k3s token (docs/plan.md D16).
# The downloaded server image stays (the next `just up` reuses it), and so do the storages
# (prevent_destroy), the backups on pve03 and the edge VM (infra/edge, apart).
#
#   1. checks: the private files, the tools, Proxmox
#   2. a backup first, if the cluster answers; its id goes to ~/.config/wasify-os/last-down-snapshot
#   3. what OpenTofu would destroy, then asks: type "down" (--yes skips that)
#   4. destroy; forget the VMs' SSH host keys (new VMs get new ones)
#
# --dry-run: the checks and the plan only; nothing is backed up or destroyed.
# --no-backup: no backup first (when the cluster is broken, or the data does not matter).
#
# Usage: infra/down.sh [--dry-run] [--yes] [--no-backup]   (or: just down ...)
set -euo pipefail
# shellcheck source=infra/lib.sh
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"

dry= yes= backup=1 snapshot=
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1 ;;
    --yes) yes=1 ;;
    --no-backup) backup= ;;
    *) fail "unknown argument: $1" ;;
  esac
  shift
done

step "Checks"
check_basics
echo "OK: private files, tools, Proxmox"
targets=(-target=random_password.k3s_token -target=proxmox_virtual_environment_file.cloud_init -target=proxmox_virtual_environment_vm.node)

if [ -z "$(tf state list 2>/dev/null | grep -E '^(proxmox_virtual_environment_vm\.node|random_password\.k3s_token)')" ]; then
  echo "Nothing to remove: no cluster in the OpenTofu state."
  exit 0
fi

step "A backup first"
if [ -z "$backup" ]; then
  echo "(skipped: --no-backup)"
elif [ -n "$dry" ]; then
  echo "(dry run: no backup taken)"
elif cluster_answers; then
  backup_now down
else
  fail "the cluster does not answer, so no backup can be taken; rerun with --no-backup to remove it anyway"
fi

step "What OpenTofu would destroy"
tf plan -destroy -input=false -lock=false -no-color "${targets[@]}" 2>&1 | grep -E 'will be destroyed|^Plan:'
if [ -n "$dry" ]; then
  echo
  echo "Dry run: nothing was changed."
  exit 0
fi

if [ -z "$yes" ]; then
  echo
  printf 'This destroys the six k3s VMs and their disks. Type down to go on: '
  read -r answer
  [ "$answer" = down ] || { echo "Stopped; nothing destroyed."; exit 1; }
fi

step "Destroy"
tf_run destroy "${targets[@]}"
for i in "${!ips[@]}"; do
  ssh-keygen -R "${ips[$i]}" >/dev/null 2>&1 || true
  ssh-keygen -R "${names[$i]}" >/dev/null 2>&1 || true
done
[ -z "$(tf state list 2>/dev/null | grep '^proxmox_virtual_environment_vm\.node')" ] || fail "some VMs are still in the state; run it again"
echo
echo "Down.${snapshot:+ The data is in snapshot $snapshot.} Make it again: just up${snapshot:+, then just restore --apply $snapshot}"
