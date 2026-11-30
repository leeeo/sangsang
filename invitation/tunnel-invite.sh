#!/usr/bin/env bash
set -euo pipefail
umask 077
cf="$HOME/apps/cloudflared"; cfg="$cf/config.yml"
work="$HOME/apps/sangsang/tunnel-invite"
mkdir -p "$work"
cd "$work"
image=cloudflare/cloudflared:2026.10.0
stage="$cf/.config.invite.stage.yml"
restart() {
  docker compose -f "$HOME/apps/tunnel/compose.yaml" restart -t 8 cloudflared </dev/null
}
stage_config() {
  sudo -n install -m 444 -o 65532 -g 65532 -T "$1" "$stage"
  docker run --rm --pull never -v "$cf:/etc/cloudflared:ro" "$image" \
    tunnel --config "/etc/cloudflared/${stage##*/}" ingress validate </dev/null
}
snapshot() {
  python3 - "$1" <<'PY'
from concurrent.futures import ThreadPoolExecutor
import pathlib
import subprocess
import sys

names = pathlib.Path("hosts").read_text().splitlines()
assert names and len(names) == len(set(names))
def status(host):
    # Never follow redirects; record only the first response code.
    result = subprocess.run(
        ["curl", "-sS", "--max-time", "12", "-o", "/dev/null",
         "-w", "%{http_code}", f"https://{host}/"],
        capture_output=True, text=True, timeout=15,
    )
    value = result.stdout if result.returncode == 0 else "000"
    return f"{host}\t{value}"
with ThreadPoolExecutor(max_workers=8) as pool:
    pathlib.Path(sys.argv[1]).write_text("\n".join(pool.map(status, names)) + "\n")
PY
}
rollback() {
  cmp -s after.yml "$cfg"
  stage_config before.yml
  sudo -n mv -T "$stage" "$cfg"
  restart
  cmp -s before.yml "$cfg"
  echo INVITE_TUNNEL_ROLLED_BACK
}

exec 9>"$cf/.edit.lock"
flock -w 600 9
kst=$(TZ=Asia/Seoul date +%H%M)
[[ "$kst" < 0240 || "$kst" > 0330 ]]
case "${1:-}" in
  apply)
    test ! -e before.yml
    cp "$cfg" before.yml
    test "$(awk '/^  - service: http_status:404$/{n++} END{print n+0}' before.yml)" = 1
    ! awk '/^  - hostname: invite[.]leeeo[.]app$/{yes=1} END{exit !yes}' before.yml
    awk '/^  - hostname: /{print $3}' before.yml > hosts
    snapshot baseline.tsv
    if awk '$2 == "000" {yes=1} END{exit !yes}' baseline.tsv; then
      echo "INVITE_TUNNEL_BASELINE_INCOMPLETE" >&2
      exit 40
    fi
    printf 'INVITE_TUNNEL_BASELINE_HOSTS=%s\n' "$(wc -l <hosts)"
    awk '/^  - service: http_status:404$/ {
      print "  - hostname: invite.leeeo.app"
      print "    service: http://127.0.0.1:18796"
    } {print}' before.yml > after.yml
    diff before.yml after.yml > candidate.diff || test "$?" = 1
    test "$(awk '/^> /{n++} END{print n+0}' candidate.diff)" = 2
    stage_config after.yml
    cmp -s before.yml "$cfg"
    sudo -n install -m 444 -o 65532 -g 65532 -T before.yml "$cf/config.before-invite-20261130.yml"
    sudo -n mv -T "$stage" "$cfg"
    trap 'code=$?; trap - ERR; if cmp -s after.yml "$cfg"; then rollback || printf "TUNNEL_ROLLBACK_FAILED\n" >&2; fi; exit "$code"' ERR
    restart
    sleep 60
    snapshot after-60.tsv
    if ! cmp -s baseline.tsv after-60.tsv; then
      diff -u baseline.tsv after-60.tsv || true
      sleep 60
      snapshot after-120.tsv
      if ! cmp -s baseline.tsv after-120.tsv; then
        diff -u baseline.tsv after-120.tsv || true
        rollback
        exit 41
      fi
    fi
    trap - ERR
    echo INVITE_TUNNEL_APPLIED ;;
  rollback) rollback ;;
  *) exit 2 ;;
esac
