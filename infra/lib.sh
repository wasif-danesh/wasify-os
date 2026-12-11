# Shared by infra/up.sh, down.sh and rebuild.sh; sourced, not run. Nothing here touches Tailscale
# or this Mac's settings (docs/plan.md D16).

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/wasify-os.yaml}"
CONFIG="${WASIFY_CONFIG_DIR:-$HOME/.config/wasify-os}"
TOFU_ENV="$CONFIG/tofu.env"
SSH_USER="${WASIFY_SSH_USER:-wasify}"
tofu_dir="$here/proxmox"
# The id of the backup the last `just down` took, for `just rebuild` (and for you).
LAST_SNAPSHOT="$CONFIG/last-down-snapshot"

step() { printf '\n== %s\n' "$*"; }
fail() { echo "${0##*/}: $*" >&2; exit 1; }
ssh_node() { ssh -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=3 "$@"; }
# wait_for SECONDS DESCRIPTION COMMAND...: retries every 5 s
wait_for() {
  local limit=$1 what=$2 start=$SECONDS
  shift 2
  until "$@" >/dev/null 2>&1; do
    [ $((SECONDS - start)) -lt "$limit" ] || fail "gave up waiting for $what after ${limit}s"
    sleep 5
  done
}
tf() { (cd "$tofu_dir" && tofu "$@"); }
# tf_run apply|destroy [args]: the full output to a log in /tmp, a summary here; stops on failure.
tf_run() {
  local log
  log=$(mktemp "${TMPDIR:-/tmp}/wasify-tofu.XXXXXX")
  if ! tf "$@" -auto-approve -input=false -no-color -compact-warnings >"$log" 2>&1; then
    tail -25 "$log" >&2
    fail "tofu $1 failed; the whole output is in $log"
  fi
  grep -E '^(Apply|Destroy) complete' "$log" || true
  rm -f "$log"
}

# The private files, the tools, Proxmox; then names, ips and first_server from main.tf.
check_basics() {
  local f tool
  for f in "$TOFU_ENV" "$CONFIG/cluster.env"; do [ -r "$f" ] || fail "missing $f (see infra/proxmox/README.md)"; done
  for tool in tofu kubectl ssh python3 curl; do command -v "$tool" >/dev/null || fail "$tool is not installed"; done
  # shellcheck disable=SC1090
  set -a; . "$TOFU_ENV"; set +a
  [ -n "${PROXMOX_VE_API_TOKEN:-}" ] || fail "no PROXMOX_VE_API_TOKEN in $TOFU_ENV"
  ssh_node root@192.168.1.10 true || fail "no root SSH to pve01 (192.168.1.10)"
  tf init -input=false -no-color >/dev/null || fail "tofu init failed in $tofu_dir"

  # From main.tf, so it works with or without state (a fresh start).
  names=() ips=()
  while read -r name ip; do names+=("$name"); ips+=("$ip"); done < <(
    sed -n 's/^ *\(wasify-[a-z0-9-]*\) *= *{.* ip *= *"\([0-9.]*\)".*/\1 \2/p' "$tofu_dir/main.tf" | sort)
  first_server=$(sed -n 's/^ *first_server *= *"\([0-9.]*\)".*/\1/p' "$tofu_dir/main.tf")
  [ ${#names[@]} -gt 0 ] && [ -n "$first_server" ] || fail "no nodes in $tofu_dir/main.tf"
}

# Every Argo CD app (Wasify AI, monitoring, Headlamp ...) Synced and Healthy.
all_apps_up() {
  local out
  out=$(kubectl -n argocd get applications -o jsonpath='{range .items[*]}{.status.sync.status}/{.status.health.status}{"\n"}{end}' 2>/dev/null)
  [ -n "$out" ] && [ -z "$(printf '%s\n' "$out" | grep -v '^Synced/Healthy$')" ]
}

cluster_answers() { kubectl get --request-timeout=10s nodes >/dev/null 2>&1; }

app_up() {
  [ "$(kubectl -n argocd get application wasifyai-staging -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null)" = Synced/Healthy ]
}

# A backup now; sets snapshot to its id and writes it to LAST_SNAPSHOT.
backup_now() {
  local job
  job="backup-$1-$(date +%s)"
  kubectl -n backup create job --from=cronjob/backup "$job" >/dev/null
  kubectl -n backup wait --for=condition=complete "job/$job" --timeout=1200s >/dev/null || fail "the backup $job did not finish"
  snapshot=$(kubectl -n backup logs "job/$job" -c restic | sed -n 's/^snapshot \([0-9a-f]*\) saved$/\1/p' | tail -1)
  [ -n "$snapshot" ] || fail "no snapshot id in the backup's log"
  (umask 077; echo "$snapshot" >"$LAST_SNAPSHOT")
  echo "Saved snapshot $snapshot"
}

look() {
  local url
  for url in http://wasifyai.192.168.1.20.nip.io/api/auth/providers http://grafana.192.168.1.20.nip.io/api/health \
    http://headlamp.192.168.1.20.nip.io/ http://storage.192.168.1.20.nip.io/; do
    printf '%s %s\n' "$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$url")" "$url"
  done
  kubectl -n argocd get applications
}
