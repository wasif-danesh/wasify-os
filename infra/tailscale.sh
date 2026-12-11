#!/usr/bin/env bash
# Put the k3s nodes on the tailnet (docs/plan.md D14, Q4), for nodes already running: cloud-init
# does the same at first boot when OpenTofu has the key (infra/proxmox/cloud-init.yaml.tftpl).
#
# Every node joins as itself (wasify-cp-1 ...); the nodes marked `subnet_router = true` in
# infra/proxmox/main.tf also carry the home LAN (lan_cidr there), so the app, Grafana and Headlamp
# answer on their nip.io names from outside the home. Two routers: one may be down.
#
# The key: with the Tailscale OAuth client in tofu.env (infra/tailnet.sh), a fresh 2-hour key made
# for this run; otherwise TF_VAR_tailscale_auth_key in ~/.config/wasify-os/tofu.env (or TAILSCALE_ENV): a reusable
# key tagged tag:wasify-os, so the nodes' logins never expire and the policy's autoApprovers
# approves the route. It reaches each node through SSH's stdin into a root-only file in /run,
# used with --auth-key=file:, then deleted: never on a command line or in a log.
# A node already logged in is not joined again; its routes are set to match main.tf. If its tailnet
# name is not its own (wasify-cp-1-1 after a rebuild, until the old machine is removed in the admin
# console), its hostname is changed and changed back, which makes Tailscale give the name again.
# With the OAuth client, offline machines holding a node's name are removed first (only tag:wasify-os).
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

key_file() { grep -m1 -E '^(export +)?TF_VAR_tailscale_auth_key=.' "$ENV_FILE" 2>/dev/null | sed -E 's/^(export +)?TF_VAR_tailscale_auth_key=//; s/^["'\'']//; s/["'\'']$//'; }

api=
"$here/tailnet.sh" configured && api=1
minted=
key_line() {
  if [ -n "$api" ]; then
    [ -n "$minted" ] || minted=$("$here/tailnet.sh" key)
    printf '%s\n' "$minted"
  else
    key_file
  fi
}

nodes=("$@")
if [ ${#nodes[@]} -eq 0 ]; then
  while read -r n; do nodes+=("$n"); done < <(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
fi

# Old machines with these names (from VMs that are gone) would push the new ones to wasify-cp-1-1.
[ -n "$api" ] && "$here/tailnet.sh" remove --offline "${nodes[@]}"

for node in "${nodes[@]}"; do
  ip=$(kubectl get node "$node" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
  routes=""
  case " $(echo $routers) " in *" $node "*) routes="$lan_cidr" ;; esac

  state=$(ssh -o ConnectTimeout=10 "$SSH_USER@$ip" \
    "sudo tailscale status --json 2>/dev/null | sed -n 's/.*\"BackendState\": *\"\([A-Za-z]*\)\".*/\1/p' | head -1")
  if [ "$state" = Running ]; then
    ssh "$SSH_USER@$ip" "sudo tailscale set --advertise-routes='$routes'"
    dns=$(ssh "$SSH_USER@$ip" "tailscale status --json | sed -n 's/.*\"DNSName\": *\"\([^.\"]*\)\..*/\1/p' | head -1")
    if [ "$dns" != "$node" ]; then
      ssh "$SSH_USER@$ip" "sudo tailscale set --hostname='$node-tmp' && sleep 3 && sudo tailscale set --hostname='$node' && sleep 5"
      dns=$(ssh "$SSH_USER@$ip" "tailscale status --json | sed -n 's/.*\"DNSName\": *\"\([^.\"]*\)\..*/\1/p' | head -1")
      [ "$dns" = "$node" ] && echo "$node: renamed on the tailnet" \
        || echo "$node: still $dns on the tailnet; remove the old $node in the admin console, then run this again"
    fi
    echo "$node: on the tailnet${routes:+, carries $routes}"
    continue
  fi

  if [ -z "$api" ] && [ -z "$(key_file)" ]; then
    echo "$node: not on the tailnet, and no OAuth client nor TF_VAR_tailscale_auth_key in $ENV_FILE" >&2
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
