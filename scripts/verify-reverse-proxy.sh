#!/usr/bin/env bash
# Run on the dedicated deployment host after installing the reverse proxy.
# Changes the counter once and restarts the service; not a passive health check.
set -euo pipefail

if [[ "$(id -u)" != 0 ]]; then
    echo "Run with sudo bash scripts/verify-reverse-proxy.sh [1.0.0|1.1.0]" >&2
    exit 1
fi

version="${1:-1.1.0}"
case "$version" in
    1.0.0|1.1.0) ;;
    *) echo "Expected version 1.0.0 or 1.1.0" >&2; exit 2 ;;
esac

url=https://example-app.home.arpa
service=example-app.service
container=example-app
ca="$(mktemp)"
trap 'rm -f -- "$ca"' EXIT
http() { curl --fail --silent --show-error --max-time 15 --noproxy '*' --cacert "$ca" --resolve "example-app.home.arpa:443:${PROXY_IP:-127.0.0.1}" "$@"; }
systemctl is-active --quiet caddy.service
podman exec caddy cat /data/caddy/pki/authorities/local/root.crt > "$ca"
test -s "$ca"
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
http "$url/" | jq -e --arg version "$version" '. == {"application":"example-app","version":$version}'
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
test -z "$(podman port "$container")"
for name in "$container" caddy; do
    podman inspect "$name" | jq -e '.[0].NetworkSettings.Networks | keys == ["example-proxy"]' >/dev/null
done
test "$(podman exec caddy id -u)" = 10002
test "$(podman exec caddy id -g)" = 10002
podman healthcheck run caddy
old_caddy="$(podman inspect --format '{{.Id}}' caddy)"
before="$(http "$url/counter" | jq -er '.counter | select(type == "number")')"
after="$(http -X POST "$url/counter" | jq -er '.counter')"
test "$after" -eq "$((before + 1))"
old_id="$(podman inspect --format '{{.Id}}' "$container")"

systemctl restart "$service"
wait_ready
http "$url/" | jq -e --arg version "$version" '. == {"application":"example-app","version":$version}' >/dev/null
new_id="$(podman inspect --format '{{.Id}}' "$container")"
test "$old_id" != "$new_id"
verify_health_command
test "$(http "$url/counter" | jq -er '.counter')" = "$after"
podman healthcheck run "$container"
systemctl is-active --quiet "$service"

systemctl restart caddy.service
wait_ready
test "$(podman inspect --format '{{.Id}}' caddy)" != "$old_caddy"
podman exec caddy cat /data/caddy/pki/authorities/local/root.crt | cmp - "$ca"
test "$(http "$url/counter" | jq -er '.counter')" = "$after"
podman healthcheck run caddy
systemctl is-active --quiet caddy.service
echo "Reverse proxy verified: trusted HTTPS, app isolation, security, CA and counter persistence ($before -> $after)"
