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

systemctl is-active --quiet "$service"
wait_ready
http "$url/" | jq -e '. == {"application":"example-app","version":"v1.0.0"}'
podman healthcheck run "$container"
test "$(podman exec "$container" id -u)" = 10001
test "$(podman exec "$container" id -g)" = 10001
podman exec "$container" python -c '
from pathlib import Path
for name in ("/var/lib/example-app/.baseline-probe", "/run/example-app/.baseline-probe"):
    p = Path(name)
    with p.open("x") as probe:
        probe.write("ok")
    p.unlink()
try:
    Path("/opt/example-app/.baseline-probe").touch(exist_ok=False)
except OSError as exc:
    import errno
    assert exc.errno == errno.EROFS, exc
else:
    raise AssertionError("Application root filesystem is writable")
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
test "$(http "$url/counter" | jq -er '.counter')" = "$after"
podman healthcheck run "$container"
systemctl is-active --quiet "$service"

echo "Baseline verified: version, health, UID/GID, mounts, loopback binding and counter persistence ($before -> $after)"
