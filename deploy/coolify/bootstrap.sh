#!/bin/sh
# One-shot, idempotent bootstrap for the runner cache: creates the remote
# (pull-through) repositories from repos.json and sets a size cap on each.
# Safe to re-run on every deploy: config import never deletes anything.
set -eu

AK="${AK_URL:-http://backend:8080}"
CAP_BYTES="${PROXY_CACHE_CAP_BYTES:-107374182400}"   # 100 GiB per remote by default
DIR="$(dirname "$0")"

echo "waiting for $AK/readyz ..."
until curl -fsS "$AK/readyz" >/dev/null 2>&1; do sleep 3; done

login_body=$(printf '{"username":"admin","password":"%s"}' "$ADMIN_PASSWORD")
TOKEN=$(curl -fsS -X POST "$AK/api/v1/auth/login" \
  -H 'Content-Type: application/json' -d "$login_body" |
  sed -n 's/.*"access_token":"\([^"]*\)".*/\1/p')
[ -n "$TOKEN" ] || { echo "login failed" >&2; exit 1; }

echo "applying repositories ..."
curl -fsS -X POST "$AK/api/v1/admin/config/import?mode=apply" \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  --data @"$DIR/repos.json"
echo

for key in $(sed -n 's/.*"key": *"\([^"]*\)".*/\1/p' "$DIR/repos.json"); do
  printf 'cap %s -> %s bytes: ' "$key" "$CAP_BYTES"
  curl -fsS -X PUT "$AK/api/v1/repositories/$key/proxy-cache-cap" \
    -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
    -d "{\"cap_bytes\":$CAP_BYTES}" >/dev/null && echo ok
done
echo "bootstrap done"
