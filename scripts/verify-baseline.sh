#!/usr/bin/env bash
# Run on the dedicated deployment host after installing the baseline.
# Changes the counter once and restarts the service; not a passive health check.
set -euo pipefail

if [[ "$(id -u)" != 0 ]]; then
    echo "Run with sudo bash scripts/verify-baseline.sh" >&2
    exit 1
fi

url=http://127.0.0.1:8080
service=example-app.service
container=example-app
http() { curl --fail --silent --show-error --max-time 15 "$@"; }
wait_ready() {
    for attempt in {1..30}; do
        if http "$url/health" 2>/dev/null |
            jq -e '. == {"status":"healthy","database":"available"}' >/dev/null; then
            return 0
        fi
        sleep 1
    done
    echo "Application did not become healthy" >&2
    journalctl -u "$service" -n 50 --no-pager >&2
    return 1
}

verify_health_command() {
    podman inspect "$container" | jq -e '
        .[0].Config.Healthcheck.Test == [
            "CMD", "python", "-c",
            "import sys, urllib.request; urllib.request.urlopen(sys.argv[1], timeout=8).close()",
            "http://127.0.0.1:8080/health"
        ]' >/dev/null
}

systemctl is-active --quiet "$service"
wait_ready
verify_health_command
http "$url/" | jq -e '. == {"application":"example-app","version":"1.0.0"}'
podman healthcheck run "$container"
test "$(podman exec "$container" id -u)" = 10001
test "$(podman exec "$container" id -g)" = 10001
podman exec "$container" python -c '
import os
import stat
from pathlib import Path
status = Path("/proc/1/status").read_text().splitlines()
assert "NoNewPrivs:\t1" in status
assert next(s for s in status if s.startswith("CapEff:")).split()[1] == "0000000000000000"
assert os.statvfs("/").f_flag & os.ST_RDONLY
assert not os.access("/opt/example-app/app.py", os.W_OK)
worker_dir = os.stat("/run/example-app")
assert (worker_dir.st_uid, worker_dir.st_gid) == (10001, 10001)
assert stat.S_IMODE(worker_dir.st_mode) == 0o700
for directory in ("/var/lib/example-app", "/run/example-app"):
    p = Path(directory) / ".baseline-probe"
    with p.open("x") as probe:
        probe.write("ok")
    p.unlink()
'
test "$(podman port "$container" 8080/tcp)" = "127.0.0.1:8080"
before="$(http "$url/counter" | jq -er '.counter | select(type == "number")')"
after="$(http -X POST "$url/counter" | jq -er '.counter')"
test "$after" -eq "$((before + 1))"
old_id="$(podman inspect --format '{{.Id}}' "$container")"

systemctl restart "$service"
wait_ready
new_id="$(podman inspect --format '{{.Id}}' "$container")"
test "$old_id" != "$new_id"
verify_health_command
test "$(http "$url/counter" | jq -er '.counter')" = "$after"
podman healthcheck run "$container"
systemctl is-active --quiet "$service"

echo "Baseline verified: version, health, UID/GID, mounts, loopback binding and counter persistence ($before -> $after)"
