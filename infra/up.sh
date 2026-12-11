#!/usr/bin/env bash
# The cluster from nothing, or a check that it is all there (docs/plan.md D16). Safe to rerun:
#
#   1. checks: the private files, the tools, Proxmox
#   2. OpenTofu: the six VMs (k3s starts from cloud-init); nothing changes if they are there
#   3. SSH on each VM (a new VM's host key is taken on first contact, then pinned)
#   4. the kubeconfig: ~/.kube/wasify-os.yaml (0600), context wasify-os
#   5. all six nodes Ready, then infra/roll.sh (the newest image) and infra/cluster.sh
#   6. Wasify AI Synced and Healthy, then a look at every address
#
# A fresh cluster has an empty Wasify AI: `just restore --apply SNAPSHOT` puts data back.
# No Tailscale here, and nothing on this Mac changes; remote access is `just edge`, apart.
#
# Usage: infra/up.sh   (or: just up)
set -euo pipefail
# shellcheck source=infra/lib.sh
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"

step "Checks"
check_basics
echo "OK: private files, tools, Proxmox; nodes: ${names[*]}"

step "OpenTofu: the VMs"
tf_run apply

step "SSH"
for ip in "${ips[@]}"; do
  wait_for 900 "SSH on $ip" ssh_node -o StrictHostKeyChecking=accept-new "$SSH_USER@$ip" true
  echo "$ip: up"
done

step "Kubeconfig"
wait_for 900 "k3s on $first_server" ssh_node "$SSH_USER@$first_server" sudo test -s /etc/rancher/k3s/k3s.yaml
mkdir -p "$(dirname "$KUBECONFIG")"
(
  umask 077
  ssh_node "$SSH_USER@$first_server" sudo cat /etc/rancher/k3s/k3s.yaml | sed "s/127\.0\.0\.1/$first_server/" >"$KUBECONFIG.new"
)
KUBECONFIG="$KUBECONFIG.new" kubectl config rename-context default wasify-os >/dev/null
mv "$KUBECONFIG.new" "$KUBECONFIG"
echo "$KUBECONFIG (0600, context wasify-os)"

step "Nodes"
all_ready() { [ "$(kubectl get nodes --no-headers 2>/dev/null | awk '$2 == "Ready"' | wc -l | tr -d ' ')" -eq ${#names[@]} ]; }
wait_for 1800 "all ${#names[@]} nodes Ready" all_ready
kubectl get nodes

step "The newest image (just roll)"
"$here/roll.sh"

step "Everything on the cluster (just cluster)"
"$here/cluster.sh"
wait_for 2400 "every Argo CD app Synced and Healthy" all_apps_up

step "Look"
look
echo
echo "Up. Headlamp's sign-in token is HEADLAMP_TOKEN in $CONFIG/cluster.env."
