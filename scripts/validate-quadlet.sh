#!/usr/bin/env bash
# Validate the checked-in Quadlets without installing units or pulling images.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
generator=/usr/lib/systemd/system-generators/podman-system-generator

if [[ ! -x "$generator" ]]; then
    echo "Podman Quadlet system generator is required" >&2
    exit 1
fi

work="$(mktemp -d)"
trap 'sudo rm -rf -- "$work"' EXIT

# The generator's normal invocation writes services to the first output dir.
# Running as root selects system (rather than user) Quadlets.
sudo env QUADLET_UNIT_DIRS="$root/quadlet" "$generator" --dryrun
sudo env QUADLET_UNIT_DIRS="$root/quadlet" "$generator" "$work" "$work" "$work"

for unit in example-app.service app-data-volume.service proxy-network.service caddy.service caddy-data-volume.service caddy-config-volume.service; do
    test -s "$work/$unit"
done

# Check dependency and installation wiring, not just parser exit status.
grep -Eq '^Requires=.*app-data-volume\.service' "$work/example-app.service"
grep -Eq '^After=.*app-data-volume\.service' "$work/example-app.service"
test -L "$work/multi-user.target.wants/example-app.service"
test -L "$work/multi-user.target.wants/caddy.service"
for unit in example-app.service caddy.service; do
    grep -Eq '^Requires=.*proxy-network\.service' "$work/$unit"
    grep -Eq '^After=.*proxy-network\.service' "$work/$unit"
done
for volume in caddy-data-volume caddy-config-volume; do
    grep -Eq "^Requires=.*$volume\.service" "$work/caddy.service"
    grep -Eq "^After=.*$volume\.service" "$work/caddy.service"
done
grep -Eq '^After=.*time-sync\.target' "$work/caddy.service"
grep -Fxq 'Requires=chrony-wait.service' "$root/host/ubuntu/caddy.service.d/10-clock-sync.conf"
grep -Fxq 'After=chrony-wait.service' "$root/host/ubuntu/caddy.service.d/10-clock-sync.conf"

SYSTEMD_UNIT_PATH="$work:" systemd-analyze verify \
    "$work/"*.service

# Verify the JSON health argument survived generation. Quadlet serializes
# spaces as hex escapes and quotes as escaped quotes in ExecStart.
python3 - "$work/example-app.service" <<'PY'
import json
import re
import shlex
import sys
from pathlib import Path

lines = Path(sys.argv[1]).read_text().splitlines()
commands = [line.removeprefix("ExecStart=") for line in lines if line.startswith("ExecStart=")]
assert len(commands) == 1, commands
args = shlex.split(commands[0])
value = args[args.index("--health-cmd") + 1]
value = re.sub(r"\\x([0-9a-fA-F]{2})", lambda match: chr(int(match[1], 16)), value)
expected = ["python","-c","import sys, urllib.request; urllib.request.urlopen(sys.argv[1], timeout=8).close()","http://127.0.0.1:8080/health"]
assert json.loads(value) == expected, value
compile(expected[2], "<health-command>", "exec")
assert "--publish" not in args
assert args[-1] == "ghcr.io/ugns/example-app@sha256:c343ff76c0ef62451648f1895693eadd1ebdefb0545fc205c17c54eda966cfc3", args
assert args[args.index("--pull") + 1] == "never"
assert "app-data:/var/lib/example-app:U" in args
assert args[args.index("--network") + 1] == "example-proxy"
caddy_lines = (Path(sys.argv[1]).parent / "caddy.service").read_text().splitlines()
caddy = shlex.split(next(line.removeprefix("ExecStart=") for line in caddy_lines if line.startswith("ExecStart=")))
value = caddy[caddy.index("--health-cmd") + 1]
value = re.sub(r"\\x([0-9a-fA-F]{2})", lambda match: chr(int(match[1], 16)), value)
assert json.loads(value) == ["curl","-fsS","--max-time","5","--noproxy","*","--cacert","/data/caddy/pki/authorities/local/root.crt","--resolve","example-app.home.arpa:8443:127.0.0.1","https://example-app.home.arpa:8443/health"], value
assert caddy[caddy.index("--publish") + 1] == "127.0.0.1:443:8443"
assert caddy.count("--publish") == 1
assert caddy[caddy.index("--pull") + 1] == "never"
print("Generated health commands and ingress isolation validated")
PY

echo "Quadlet generation and systemd unit validation passed"
