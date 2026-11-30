#!/usr/bin/env bash
set -Eeuo pipefail
cd "$HOME/apps/sangsang-web"
umask 077
archive=${1:?archive required}
bundle_sha=${2:?bundle SHA-256 required}
expected_nginx=${3:?pre-change nginx SHA-256 required}
[[ "$archive" =~ ^invite-[a-f0-9]{12}\.tar$ ]]
[[ "$bundle_sha" =~ ^[a-f0-9]{64}$ && "$expected_nginx" =~ ^[a-f0-9]{64}$ ]]
backup="${archive%.tar}.nginx.before.conf"
candidate="${archive%.tar}.nginx.next.conf"
exec 9<>"$HOME/apps/.vm-build.lock"
flock -w 90 9
[[ ! -e "$backup" && "$(sha256sum nginx.conf | cut -d ' ' -f1)" == "$expected_nginx" ]]
cp nginx.conf "$backup"
python3 - "$backup" "$candidate" <<'PY'
from pathlib import Path
import sys
old = b"https://status.leeeo.app; frame-src"
new = b"https://status.leeeo.app https://invite.leeeo.app; frame-src"
data = Path(sys.argv[1]).read_bytes()
assert data.count(old) == 4 and b"invite.leeeo.app" not in data
Path(sys.argv[2]).write_bytes(data.replace(old, new))
PY
image=$(docker compose config --images)
docker run --rm --pull never --network none --entrypoint nginx \
  -v "$PWD/$candidate:/etc/nginx/conf.d/default.conf:ro" "$image" -t
installed_nginx=0
previous=
rollback() {
  local result=$?
  trap - ERR
  if [[ -n "$previous" && -d "$previous" ]]; then
    mv html "${previous/html.old./html.failed.}"
    mv "$previous" html
  fi
  if [[ "$installed_nginx" == 1 ]]; then
    # Keep the inode used by nginx's file bind mount.
    cp "$backup" nginx.conf
    docker compose restart web
    echo EDITOR_ROLLED_BACK
  fi
  exit "$result"
}
trap rollback ERR
cp "$candidate" nginx.conf
installed_nginx=1
# activate.sh acquires the shared lock itself; no other writer is expected.
flock -u 9
activation=$(umask 022; bash activate.sh "$archive" "$bundle_sha")
printf '%s\n' "$activation"
flock -w 90 9
previous=$(printf '%s\n' "$activation" | awk '/^DEPLOY_OK rollback=html[.]old[.]/{print substr($2,10)}')
[[ -n "$previous" && -d "$previous" ]]
curl -fsS --max-time 8 -D - -o /dev/null http://127.0.0.1:8790/ \
  | awk 'tolower($0) ~ /^content-security-policy:/ && $0 ~ /connect-src[^;]* https:\/\/invite[.]leeeo[.]app;/ {found=1} END {exit !found}'
printf 'EDITOR_DEPLOY_OK backup=%s previous=%s\n' "$backup" "$previous"
