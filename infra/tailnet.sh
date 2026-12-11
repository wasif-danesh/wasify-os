#!/usr/bin/env bash
# The tailnet through Tailscale's API, with an OAuth client (trust credential) the owner made once in
# the admin console (Settings > Trust credentials): scopes Devices: Core (write) and Auth Keys (write),
# tag tag:wasify-os. Its id and secret are TS_OAUTH_CLIENT_ID and TS_OAUTH_CLIENT_SECRET in
# ~/.config/wasify-os/tofu.env (or TAILSCALE_ENV), never in the repo.
#
#   infra/tailnet.sh check                  the client works: lists the tag:wasify-os machines
#   infra/tailnet.sh key                    prints a new auth key to stdout: reusable, preauthorized,
#                                           tag:wasify-os, gone after 2 hours (for one rebuild or join)
#   infra/tailnet.sh remove NAME...         deletes the tag:wasify-os machines with these host names
#   infra/tailnet.sh remove --offline NAME...   the same, only those not connected (old duplicates)
#   infra/tailnet.sh configured             exit 0 if the client's id and secret are there
#
# Only machines tagged tag:wasify-os are ever deleted, and only those named. The secret and the token
# reach curl through stdin, never a command line.
set -euo pipefail

ENV_FILE="${TAILSCALE_ENV:-$HOME/.config/wasify-os/tofu.env}"
API=https://api.tailscale.com/api/v2
TAG=tag:wasify-os

env_value() {
  grep -m1 -E "^(export +)?$1=." "$ENV_FILE" 2>/dev/null | sed -E "s/^(export +)?$1=//; s/^[\"']//; s/[\"']$//" || true
}
client_id="${TS_OAUTH_CLIENT_ID:-$(env_value TS_OAUTH_CLIENT_ID)}"
client_secret="${TS_OAUTH_CLIENT_SECRET:-$(env_value TS_OAUTH_CLIENT_SECRET)}"

die() { echo "tailnet: $*" >&2; exit 1; }
configured() { [ -n "$client_id" ] && [ -n "$client_secret" ]; }

token=
get_token() {
  configured || die "no TS_OAUTH_CLIENT_ID and TS_OAUTH_CLIENT_SECRET in $ENV_FILE"
  local out
  out=$(printf 'client_id=%s&client_secret=%s' "$client_id" "$client_secret" |
    curl -sS --fail-with-body -X POST --data @- "$API/oauth/token") || die "the OAuth client was refused: $out"
  token=$(printf '%s' "$out" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["access_token"])') ||
    die "no access token in the answer"
}
# api METHOD PATH [JSON]: the token goes in a curl config read from stdin; a JSON body from a file in /dev/fd
api() {
  local method=$1 path=$2 body=${3:-}
  if [ -n "$body" ]; then
    printf 'header = "Authorization: Bearer %s"\n' "$token" |
      curl -sS --fail-with-body -K - -X "$method" -H 'Content-Type: application/json' --data-binary @<(printf '%s' "$body") "$API$path"
  else
    printf 'header = "Authorization: Bearer %s"\n' "$token" | curl -sS --fail-with-body -K - -X "$method" "$API$path"
  fi
}

# Lines "id hostname connected" for the tag:wasify-os machines.
tagged_devices() {
  api GET "/tailnet/-/devices" | python3 -I -c '
import json, sys
for d in json.load(sys.stdin).get("devices", []):
    if "'"$TAG"'" in (d.get("tags") or []):
        print(d.get("nodeId") or d["id"], d.get("hostname", ""), str(d.get("connectedToControl")).lower())'
}

cmd="${1:-}"
[ $# -gt 0 ] && shift
case "$cmd" in
  configured) configured ;;
  check)
    get_token
    tagged_devices | awk '{printf "%s (%s)\n", $2, ($3 == "true" ? "connected" : "offline")}'
    ;;
  key)
    get_token
    api POST "/tailnet/-/keys" '{"capabilities":{"devices":{"create":{"reusable":true,"ephemeral":false,"preauthorized":true,"tags":["'"$TAG"'"]}}},"expirySeconds":7200,"description":"wasify-os nodes"}' |
      python3 -I -c 'import json,sys; print(json.load(sys.stdin)["key"])'
    ;;
  remove)
    offline=
    [ "${1:-}" = --offline ] && { offline=1; shift; }
    [ $# -gt 0 ] || die "remove: name the machines (host names)"
    get_token
    tagged_devices | while read -r id host connected; do
      for name in "$@"; do
        [ "$host" = "$name" ] || continue
        if [ -n "$offline" ] && [ "$connected" != false ]; then continue; fi
        api DELETE "/device/$id" >/dev/null && echo "removed $host from the tailnet${offline:+ (offline)}"
      done
    done
    ;;
  *) die "usage: infra/tailnet.sh check | key | remove [--offline] NAME... | configured" ;;
esac
