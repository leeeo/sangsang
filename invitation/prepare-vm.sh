#!/usr/bin/env bash
set -euo pipefail
cd "$HOME/apps/sangsang-invite"
umask 077
exec 9<>"$HOME/apps/.vm-build.lock"
flock -w 900 9
kst=$(TZ=Asia/Seoul date +%H%M)
[[ "$kst" < 0240 || "$kst" > 0330 ]]
[[ -z $(ss -H -ltn 'sport = :18796') ]]
test "$(df -P . | awk 'NR==2 {sub(/%/,"",$5); print $5}')" -lt 90
test "$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)" -gt 524288
docker builder prune -af --reserved-space 5GB >/dev/null
docker compose build --pull invitation
image=$(docker compose config --images)
test -n "$image"
scan=$(mktemp)
trap 'rm -f -- "$scan"' EXIT
"$HOME/.local/bin/trivy" image -q --cache-dir "$HOME/.cache/trivy-shared" \
  --scanners vuln --severity HIGH,CRITICAL --format json --exit-code 1 \
  --timeout 5m --output "$scan" "$image" || result=$?
python3 - "$scan" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as stream:
    data = json.load(stream)
results = data.get("Results", [])
if not results:
    raise SystemExit("Trivy did not report a scannable target")
findings = [v for target in results for v in target.get("Vulnerabilities", [])]
for severity in ("CRITICAL", "HIGH"):
    print(f"TRIVY_{severity}={sum(v['Severity'] == severity for v in findings)}")
for target in results:
    vulnerabilities = target.get("Vulnerabilities", [])
    print("TRIVY_TARGET", target.get("Class"), target.get("Type"), len(vulnerabilities))
    for v in vulnerabilities:
        print(v["VulnerabilityID"], v["PkgName"], v["InstalledVersion"], v.get("FixedVersion", ""))
if findings:
    raise SystemExit(1)
PY
test "${result:-0}" -eq 0
docker image inspect "$image" --format 'AUDITED_IMAGE={{.Id}}'
echo INVITATION_IMAGE_READY
