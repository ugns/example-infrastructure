#!/usr/bin/env bash
# Disposable CI runner only; mock upstream avoids private registry credentials.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
image="$(sed -n 's/^Image=//p' quadlet/caddy.container)"
work="$(mktemp -d)"
trap 'sudo systemctl stop caddy.service || true; sudo podman rm -f ci-mock-upstream || true; rm -rf "$work"' EXIT
sudo podman manifest inspect "$image" | jq -e '[.manifests[].platform | select(.os == "linux") | .architecture] | index("amd64") != null and index("arm64") != null' >/dev/null
sudo podman pull "$image"
sudo podman run --rm --pull never "$image" caddy version
sudo install -d -m 0755 /etc/containers/systemd /etc/example-infrastructure
sudo install -m 0644 caddy/Caddyfile /etc/example-infrastructure/Caddyfile
sudo install -m 0644 quadlet/{caddy.container,caddy-data.volume,caddy-config.volume,proxy.network} /etc/containers/systemd/
sudo systemctl daemon-reload
sudo systemctl start proxy-network.service
cat > "$work/mock.Caddyfile" <<'EOF'
{
    admin off
}
http://:8080 {
    respond /health "mock-ok"
}
EOF
sudo podman run -d --name ci-mock-upstream --pull never --network example-proxy --network-alias example-app -v "$work/mock.Caddyfile:/etc/caddy/Caddyfile:ro" "$image"
sudo systemctl start caddy.service
ready() {
    for attempt in {1..30}; do
        if sudo podman exec caddy cat /data/caddy/pki/authorities/local/root.crt > "$work/ca.crt" 2>/dev/null &&
            [[ "$(curl -fsS --max-time 3 --noproxy '*' --cacert "$work/ca.crt" --resolve example-app.home.arpa:443:127.0.0.1 https://example-app.home.arpa/health 2>/dev/null)" == mock-ok ]]; then
            return 0
        fi
        sleep 1
    done
    sudo journalctl -u caddy.service -n 100 --no-pager >&2
    return 1
}
ready
sudo podman healthcheck run caddy
test "$(sudo podman exec caddy id -u)" = 10002
test "$(sudo podman exec caddy id -g)" = 10002
test "$(sudo podman port caddy 8443/tcp)" = "127.0.0.1:443"
cp "$work/ca.crt" "$work/ca-before.crt"
sudo systemctl restart caddy.service
ready
cmp "$work/ca-before.crt" "$work/ca.crt"
sudo podman healthcheck run caddy
echo "Caddy TLS, routing, health and CA persistence passed"
