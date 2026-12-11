#!/usr/bin/env bash
# Remote access, an extra on top of the cluster (docs/plan.md D16): wasify-edge is the only machine
# on the tailnet, and it carries the home LAN to it. The cluster's commands never touch it.
#
#   infra/edge.sh         make the VM if needed (infra/edge), then put it on the tailnet; safe to rerun
#   infra/edge.sh status  is it up, on the tailnet, and is a newer image out
#   infra/edge.sh update  the newest image: bootc upgrade, reboot, back on the tailnet (remote access
#                         drops for a minute; `just roll` is for the cluster and never touches the edge)
#   infra/edge.sh down    log it out of the tailnet and destroy the VM (asks; --yes skips that)
#
# The key, needed only the first time the VM joins: TAILSCALE_AUTH_KEY in
# ~/.config/wasify-os/tofu.env, tagged tag:wasify-os (so the login never expires and the policy's
# autoApprovers approve the route). It reaches the VM through SSH's stdin into a root-only file in
# /run, used with --auth-key=file:, then deleted: never on a command line, in a log or in the state.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
CONFIG="${WASIFY_CONFIG_DIR:-$HOME/.config/wasify-os}"
TOFU_ENV="$CONFIG/tofu.env"
SSH_USER="${WASIFY_SSH_USER:-wasify}"
dir="$here/edge"
lan_cidr=192.168.1.0/24

die() { echo "edge: $*" >&2; exit 1; }
[ -r "$TOFU_ENV" ] || die "missing $TOFU_ENV"
# shellcheck disable=SC1090
set -a; . "$TOFU_ENV"; set +a

# Read from infra/edge/main.tf, which works before the first apply too.
ip=$(sed -n 's/^ *ip *= *"\([0-9.]*\)".*/\1/p' "$dir/main.tf")
name=$(sed -n 's/^ *name *= *"\([a-z0-9-]*\)".*/\1/p' "$dir/main.tf")
[ -n "$ip" ] && [ -n "$name" ] || die "no ip or name in $dir/main.tf"
# Keepalives: joining moves this Mac's route to the LAN, which can leave a session silently dead.
on_vm() { ssh -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=3 "$SSH_USER@$ip" "$@"; }
ts_state() { on_vm "tailscale status --json 2>/dev/null | sed -n 's/.*\"BackendState\": *\"\([A-Za-z]*\)\".*/\1/p' | head -1" 2>/dev/null || true; }

cmd="${1:-up}"
case "$cmd" in
  up)
    (cd "$dir" && tofu init -input=false -no-color >/dev/null && tofu apply -auto-approve -input=false -no-color -compact-warnings | grep -E '^Apply|created|destroyed|Error' || true)
    echo "Waiting for SSH on $ip ..."
    start=$SECONDS
    until ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "$SSH_USER@$ip" true 2>/dev/null; do
      [ $((SECONDS - start)) -lt 600 ] || die "no SSH on $ip after 10 minutes"
      sleep 5
    done
    on_vm 'test "$(sysctl -n net.ipv4.ip_forward)" = 1' || die "IP forwarding is off on $name (cloud-init did not run?)"

    if [ "$(ts_state)" = Running ]; then
      on_vm "sudo tailscale set --advertise-routes=$lan_cidr"
      echo "$name: on the tailnet, carries $lan_cidr"
      exit 0
    fi
    key="${TAILSCALE_AUTH_KEY:-}"
    [ -n "$key" ] || die "$name is not on the tailnet and there is no TAILSCALE_AUTH_KEY in $TOFU_ENV"
    printf '%s\n' "$key" | on_vm "
      set -e
      sudo install -m 600 -o root -g root /dev/stdin /run/wasify-tailscale-key
      trap 'sudo rm -f /run/wasify-tailscale-key' EXIT
      sudo tailscale up --auth-key=file:/run/wasify-tailscale-key --hostname=$name --advertise-routes=$lan_cidr
    " || true # the session may drop as the route moves; the state below is what counts
    sleep 5
    [ "$(ts_state)" = Running ] || die "$name did not join the tailnet"
    echo "$name: joined the tailnet, carries $lan_cidr"
    ;;
  status)
    if on_vm true 2>/dev/null; then
      echo "$name ($ip): up, tailnet: $(ts_state)"
      if on_vm sudo bootc upgrade --check 2>&1 | grep -q 'Digest:'; then
        echo "a newer image is out: just edge update"
      else
        echo "on the newest image"
      fi
    else
      echo "$name ($ip): not answering"
    fi
    ;;
  update)
    on_vm true 2>/dev/null || die "$name ($ip) does not answer"
    check=$(on_vm sudo bootc upgrade --check 2>&1) || die "bootc upgrade --check failed: $check"
    if ! grep -q 'Digest:' <<<"$check"; then
      echo "$name: already on the newest image"
      exit 0
    fi
    before=$(on_vm sudo bootc status --format json | python3 -c 'import json,sys; print(json.load(sys.stdin)["status"]["booted"]["image"]["imageDigest"])')
    echo "-- bootc upgrade (download and stage)"
    on_vm sudo bootc upgrade --quiet || die "bootc upgrade failed; still on the old image"
    echo "-- reboot (remote access drops until it is back)"
    on_vm "sudo systemd-run --on-active=2 systemctl reboot" >/dev/null 2>&1 || true
    sleep 30
    start=$SECONDS
    until on_vm true 2>/dev/null; do
      [ $((SECONDS - start)) -lt 600 ] || die "not back after 10 minutes; check its console in Proxmox (VM 119)"
      sleep 5
    done
    after=$(on_vm sudo bootc status --format json | python3 -c 'import json,sys; print(json.load(sys.stdin)["status"]["booted"]["image"]["imageDigest"])')
    [ "$after" != "$before" ] || die "still booted on $before. To go back: ssh $SSH_USER@$ip 'sudo bootc rollback && sudo systemctl reboot'"
    start=$SECONDS
    until [ "$(ts_state)" = Running ]; do
      [ $((SECONDS - start)) -lt 120 ] || die "back on the new image, but not on the tailnet"
      sleep 5
    done
    on_vm 'test "$(sysctl -n net.ipv4.ip_forward)" = 1' || die "IP forwarding is off after the update"
    echo "$name: now on $after, on the tailnet, carries $lan_cidr"
    ;;
  down)
    if [ "${2:-}" != --yes ]; then
      printf 'This destroys %s (VM 119 on pve02); remote access ends. Type edge to go on: ' "$name"
      read -r answer
      [ "$answer" = edge ] || { echo "Stopped; nothing changed."; exit 1; }
    fi
    # The logout drops the route this Mac may be using, so it runs a moment after SSH returns.
    on_vm "sudo systemd-run --on-active=2 tailscale logout" >/dev/null 2>&1 || true
    sleep 5
    (cd "$dir" && tofu destroy -auto-approve -input=false -no-color -compact-warnings | grep -E '^Destroy|destroyed|Error' || true)
    ssh-keygen -R "$ip" >/dev/null 2>&1 || true
    echo "$name destroyed. Tailscale keeps listing it (offline): remove it in the admin console before"
    echo "making it again, or the new one is named $name-1."
    ;;
  *) die "usage: infra/edge.sh [up | status | update | down [--yes]]" ;;
esac
