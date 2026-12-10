#!/usr/bin/env bash
# Dedicated demonstration host only. Writes twice and replaces only example-app.
# Both pinned images must already exist locally. No concurrent counter writers.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "$(id -u)" != 0 || $# -ne 1 ]]; then
    echo "Usage: sudo bash scripts/verify-upgrade.sh /path/to/original-root.crt" >&2
    exit 2
fi
ca="$1"
test -s "$ca"
old_image="ghcr.io/ugns/example-app@sha256:73d177696c72b64097456054a801d2f49532202943b19579ea53e073f30d59be"
new_image="ghcr.io/ugns/example-app@sha256:c343ff76c0ef62451648f1895693eadd1ebdefb0545fc205c17c54eda966cfc3"
old_revision=99d5232b149108fa6e3b48d45666af367e16250f
new_revision=35c89f2a5ac73eab80eaa6220640fce30ef45f2b
unit=/etc/containers/systemd/example-app.container
new_unit="$root/quadlet/example-app.container"
url=https://example-app.home.arpa
service=example-app.service
work="$(mktemp -d)"
stage=preflight
cleanup() {
    rc=$?
    rm -rf -- "$work"
    if (( rc != 0 )); then
        echo "Upgrade verification failed during $stage; inspect current service and counter before retrying." >&2
        echo "No automatic rollback or data deletion was attempted. See articles/part-02.md." >&2
        journalctl -u "$service" -n 30 --no-pager >&2 || true
    fi
}
trap cleanup EXIT
http() {
    curl --fail --silent --show-error --max-time 10 --noproxy '*' \
        --cacert "$ca" --resolve "example-app.home.arpa:443:${PROXY_IP:-127.0.0.1}" "$@"
}
counter() { http "$url/counter" | jq -er '.counter | select(type == "number" and . >= 0 and floor == .)'; }
container_id() { podman inspect --format '{{.Id}}' "$1"; }
image_id() { podman image inspect --format '{{.Id}}' "$1" | sed 's/^sha256://'; }
check_image() {
    local image="$1" version="$2" revision="$3"
    podman image inspect "$image" | jq -e --arg digest "${image##*@}" \
        --arg version "$version" --arg revision "$revision" '
        .[0] | .Digest == $digest and .Os == "linux" and
        .Config.User == "10001:10001" and
        .Config.Labels["org.opencontainers.image.version"] == $version and
        .Config.Labels["org.opencontainers.image.revision"] == $revision' >/dev/null
}
check_release() {
    local version="$1" image="$2" python_version="$3"
    http "$url/" | jq -e --arg version "$version" '. == {"application":"example-app","version":$version}' >/dev/null
    http "$url/health" | jq -e '. == {"status":"healthy","database":"available"}' >/dev/null
    test "$(podman inspect --format '{{.Image}}' example-app | sed 's/^sha256://')" = "$(image_id "$image")"
    test "$(podman exec example-app python --version)" = "Python $python_version"
    test "$(podman exec example-app id -u)" = 10001
    test "$(podman exec example-app id -g)" = 10001
    podman inspect example-app | jq -e '.[0] |
        ([.Mounts[] | select(.Name == "app-data" and .Destination == "/var/lib/example-app")] | length) == 1 and
        (.NetworkSettings.Networks | keys) == ["example-proxy"]' >/dev/null
    test -z "$(podman port example-app)"
    podman healthcheck run example-app
    podman healthcheck run caddy
    systemctl is-active --quiet "$service"
    systemctl is-active --quiet caddy.service
    test "$(container_id caddy)" = "$caddy_id"
    podman exec caddy cat /data/caddy/pki/authorities/local/root.crt | cmp - "$ca"
}
wait_version() {
    local version="$1"
    for attempt in {1..40}; do
        if http "$url/" 2>/dev/null | jq -e --arg version "$version" '.version == $version' >/dev/null &&
            http "$url/health" 2>/dev/null | jq -e '. == {"status":"healthy","database":"available"}' >/dev/null; then
            return 0
        fi
        sleep 1
    done
    echo "Release $version did not become ready" >&2
    return 1
}
transition() {
    local file="$1" version="$2" image="$3" python_version="$4" expected="$5" prior
    prior="$(container_id example-app)"
    install -m 0644 "$file" "$unit"
    systemctl daemon-reload
    systemctl restart "$service"
    wait_version "$version"
    test "$(container_id example-app)" != "$prior"
    check_release "$version" "$image" "$python_version"
    test "$(counter)" = "$expected"
    printf 'Validated %s; counter=%s; Caddy unchanged\n' "$version" "$expected"
}
increment() {
    local before="$1" after
    after="$(http -X POST "$url/counter" | jq -er '.counter')"
    test "$after" -eq "$((before + 1))"
    test "$(counter)" = "$after"
    printf '%s\n' "$after"
}

# Only transition from the exact reverse-proxy configuration, with no app drop-ins.
test "$(grep -c '^Image=' "$new_unit")" = 1
grep -Fxq "Image=$new_image" "$new_unit"
sed -e 's/example-app v1\.1\.0/example-app v1.0.0/' \
    -e "s|^Image=.*$|Image=$old_image|" "$new_unit" > "$work/rollback.container"
cmp "$work/rollback.container" "$unit"
test -z "$(systemctl show "$service" -p DropInPaths --value)"
check_image "$old_image" 1.0.0 "$old_revision"
check_image "$new_image" 1.1.0 "$new_revision"
caddy_id="$(container_id caddy)"
check_release 1.0.0 "$old_image" 3.14.11
initial="$(counter)"
printf 'Starting counter=%s\n' "$initial"

stage=upgrade
transition "$new_unit" 1.1.0 "$new_image" 3.15.3 "$initial"
stage=upgrade-write
upgraded="$(increment "$initial")"
printf 'Write on 1.1.0: %s -> %s\n' "$initial" "$upgraded"
stage=rollback
transition "$work/rollback.container" 1.0.0 "$old_image" 3.14.11 "$upgraded"
stage=rollback-write
rolled_back="$(increment "$upgraded")"
printf 'Write on 1.0.0: %s -> %s\n' "$upgraded" "$rolled_back"
stage=restore-upgrade
transition "$new_unit" 1.1.0 "$new_image" 3.15.3 "$rolled_back"
echo "Upgrade and rollback verified: 1.0.0 -> 1.1.0 -> 1.0.0 -> 1.1.0; counter $initial -> $rolled_back; original CA and Caddy retained"
