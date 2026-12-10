#!/usr/bin/env bash
# Put the k3s nodes on the tailnet (docs/plan.md D14, Q4), for nodes already running: cloud-init
# does the same at first boot when OpenTofu has the key (infra/proxmox/cloud-init.yaml.tftpl).
#
# Every node joins as itself (wasify-cp-1 ...); the nodes marked `subnet_router = true` in
# infra/proxmox/main.tf also carry the home LAN (lan_cidr there), so the app, Grafana and Headlamp
# answer on their nip.io names from outside the home. Two routers: one may be down.
#
# The key: TF_VAR_tailscale_auth_key in ~/.config/wasify-os/tofu.env (or TAILSCALE_ENV): a reusable
# key tagged tag:wasify-os, so the nodes' logins never expire and the policy's autoApprovers
# approves the route. It reaches each node through SSH's stdin into a root-only file in /run,
# used with --auth-key=file:, then deleted: never on a command line or in a log.
# A node already logged in is not joined again; its routes are set to match main.tf.
#
# Usage: infra/tailscale.sh [node ...]   (or: just tailscale)
set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/wasify-os.yaml}"
ENV_FILE="${TAILSCALE_ENV:-$HOME/.config/wasify-os/tofu.env}"
SSH_USER="${WASIFY_SSH_USER:-wasify}"
here="$(cd "$(dirname "$0")" && pwd)"
main_tf="$here/proxmox/main.tf"

lan_cidr=$(sed -n 's/^ *lan_cidr *= *"\([^"]*\)".*/\1/p' "$main_tf")
routers=$(sed -n 's/^ *\(wasify-[a-z0-9-]*\) *= *{.*subnet_router *= *true.*/\1/p' "$main_tf")
[ -n "$lan_cidr" ] && [ -n "$routers" ] || { echo "no lan_cidr or subnet routers in $main_tf" >&2; exit 1; }

key_line() { grep -m1 -E '^(export +)?TF_VAR_tailscale_auth_key=.' "$ENV_FILE" 2>/dev/null | sed -E 's/^(export +)?TF_VAR_tailscale_auth_key=//; s/^["'\'']//; s/["'\'']$//'; }

nodes=("$@")
if [ ${#nodes[@]} -eq 0 ]; then
  while read -r n; do nodes+=("$n"); done < <(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
fi

for node in "${nodes[@]}"; do
  ip=$(kubectl get node "$node" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
  routes=""
  case " $(echo $routers) " in *" $node "*) routes="$lan_cidr" ;; esac

  state=$(ssh -o ConnectTimeout=10 "$SSH_USER@$ip" \
    "sudo tailscale status --json 2>/dev/null | sed -n 's/.*\"BackendState\": *\"\([A-Za-z]*\)\".*/\1/p' | head -1")
  if [ "$state" = Running ]; then
    ssh "$SSH_USER@$ip" "sudo tailscale set --advertise-routes='$routes'"
    echo "$node: on the tailnet${routes:+, carries $routes}"
    continue
  fi

  if [ -z "$(key_line)" ]; then
    echo "$node: not on the tailnet, and no TF_VAR_tailscale_auth_key in $ENV_FILE" >&2
    exit 1
  fi
  key_line | ssh "$SSH_USER@$ip" "
    set -e
    sudo install -m 600 -o root -g root /dev/stdin /run/wasify-tailscale-key
    trap 'sudo rm -f /run/wasify-tailscale-key' EXIT
    sudo tailscale up --auth-key=file:/run/wasify-tailscale-key --hostname='$node' --advertise-routes='$routes'
  "
  echo "$node: joined the tailnet${routes:+, carries $routes}"
done
