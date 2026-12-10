#!/usr/bin/env bash
# Everything the k3s cluster runs, in order, with nothing typed by hand:
#   1. infra/cluster: Argo CD (pinned) and the local-path-hdd StorageClass
#   2. the Secrets, from ~/.config/wasify-os/cluster.env (infra/secrets.sh)
#   3. infra/cluster/apps: monitoring (Prometheus, Grafana, Loki, Tempo), pve-exporter, Headlamp, the nightly backup;
#      then Headlamp's sign-in token is copied into the file (secrets.sh again)
#   4. the Argo CD Application for Wasify AI web (infra/cluster/wasifyai-app.yaml), which then
#      deploys the app from the wasify-ai repo
# The Secrets go before the Applications, so the first pods find their keys. Safe to run
# again at any time: each step only changes what differs.
#
# Usage: infra/cluster.sh   (or: just cluster)
set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/wasify-os.yaml}"
ENV_FILE="${WASIFY_CLUSTER_ENV:-$HOME/.config/wasify-os/cluster.env}"
here="$(cd "$(dirname "$0")" && pwd)"

kubectl apply --server-side --force-conflicts -k "$here/cluster"
kubectl wait --for=condition=Established --timeout=120s crd/applications.argoproj.io

"$here/secrets.sh"

kubectl apply --server-side --force-conflicts --field-manager=wasify-os-cluster -k "$here/cluster/apps"
until kubectl -n headlamp get secret headlamp-viewer-token -o jsonpath='{.data.token}' | grep -q .; do sleep 2; done
"$here/secrets.sh" >/dev/null

admin_emails=$(grep '^ADMIN_EMAILS=' "$ENV_FILE" | cut -d= -f2-)
# The address goes through a pipe, never into a file or onto a command line.
ADMIN_EMAILS="$admin_emails" python3 -c '
import os, sys
sys.stdout.write(sys.stdin.read().replace("${ADMIN_EMAILS}", os.environ["ADMIN_EMAILS"]))' \
  <"$here/cluster/wasifyai-app.yaml" |
  kubectl apply --server-side --force-conflicts --field-manager=wasify-os-cluster -f -

echo "Argo CD now deploys Wasify AI and monitoring; watch it with:"
echo "  KUBECONFIG=$KUBECONFIG kubectl -n argocd get applications"
