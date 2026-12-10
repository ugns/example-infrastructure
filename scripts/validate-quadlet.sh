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

for unit in example-app.service app-data-volume.service; do
    test -s "$work/$unit"
done

# Check dependency and installation wiring, not just parser exit status.
grep -Eq '^Requires=.*app-data-volume\.service' "$work/example-app.service"
grep -Eq '^After=.*app-data-volume\.service' "$work/example-app.service"
test -L "$work/multi-user.target.wants/example-app.service"

SYSTEMD_UNIT_PATH="$work:" systemd-analyze verify \
    "$work/app-data-volume.service" "$work/example-app.service"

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
print("Generated health command JSON validated")
PY

echo "Quadlet generation and systemd unit validation passed"
