#!/usr/bin/env bash
set -euo pipefail

exec 9<>"$HOME/apps/.vm-build.lock"
flock -n -E 75 9

cd "$HOME/apps/sangsang-web"
archive=${1:?release archive required}
bundle_sha=${2:?bundle SHA-256 required}
[[ $bundle_sha =~ ^[a-f0-9]{64}$ ]]
disk=$(df -P . | awk 'NR == 2 {sub(/%/, "", $5); print $5}')
[[ $disk =~ ^[0-9]+$ && $disk -lt 90 ]]

stage=$(mktemp -d html.new.XXXXXXXX)
trap 'rm -rf -- "$stage"' EXIT
tar -xf "$archive" -C "$stage"
test -f "$stage/index.html"
printf '%s  %s/main.dart.js\n' "$bundle_sha" "$stage" | sha256sum -c -

# The nginx worker cannot traverse mktemp's private directory. Explicitly
# publish only these verified static assets, regardless of the caller's umask.
find "$stage" -type d -exec chmod 0755 {} +
find "$stage" -type f -exec chmod 0644 {} +

previous="${stage/html.new./html.old.}"
mv html "$previous"
if mv "$stage" html &&
   docker compose restart web &&
   timeout 60 bash -c '
     while :; do
       if code=$(curl -s --max-time 2 -o /dev/null -w "%{http_code}" http://127.0.0.1:8790/) &&
          [[ "$code" == 200 ]]; then
         exit 0
       fi
       sleep 2
     done
   '; then
  printf 'DEPLOY_OK rollback=%s\n' "$previous"
  exit 0
fi

# Only publish nginx startup messages; request logs can contain private URLs.
docker compose logs --no-color --tail=30 web 2>/dev/null |
  awk '/Configuration complete; ready for start up/ {print "nginx entrypoint ready"}
       /start worker processes/ {print "nginx worker startup"}
       /\\[emerg\\]/ {print "nginx emergency error (details withheld)"}' >&2 || true
if [[ -d html ]]; then
  mv html "${stage/html.new./html.failed.}"
fi
mv "$previous" html
docker compose restart web
printf 'ROLLED_BACK\n' >&2
exit 34
