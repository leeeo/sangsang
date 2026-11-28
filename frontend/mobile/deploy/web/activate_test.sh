#!/usr/bin/env bash
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/activate.sh"
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
export HOME="$root/home"
export PATH="$root/bin:$PATH"
export REAL_TIMEOUT
REAL_TIMEOUT=$(command -v timeout)
app="$HOME/apps/sangsang-web"
mkdir -p "$app/html" "$root/bin" "$root/candidate"
printf 'old' > "$app/html/main.dart.js"
printf 'new' > "$root/candidate/main.dart.js"
touch "$root/candidate/index.html"
tar -cf "$app/release.tar" -C "$root/candidate" .
digest=$(sha256sum "$root/candidate/main.dart.js" | cut -d ' ' -f 1)

printf '#!/bin/sh\nexit 0\n' > "$root/bin/flock"
printf '#!/bin/sh\nexit 0\n' > "$root/bin/docker"
cat > "$root/bin/curl" <<'SH'
#!/bin/sh
if [ ! -f "$HOME/attempted" ]; then
  touch "$HOME/attempted"
  exit 56
fi
printf '%s' "$REPLY_STATUS"
SH
cat > "$root/bin/timeout" <<'SH'
#!/bin/sh
shift
exec "$REAL_TIMEOUT" 5 "$@"
SH
chmod +x "$root/bin/"*

# A reset followed by HTTP 200 keeps the new release.
REPLY_STATUS=200 bash "$script" release.tar "$digest"
test "$(cat "$app/html/main.dart.js")" = new
rm "$HOME/attempted"
printf 'old' > "$app/html/main.dart.js"

# A listening service that never answers 200 restores the old release.
status=0
REPLY_STATUS=503 bash "$script" release.tar "$digest" || status=$?
test "$status" -eq 34
test "$(cat "$app/html/main.dart.js")" = old
printf 'PASS: readiness retry and rollback\n'
