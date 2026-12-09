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

echo "Quadlet generation and systemd unit validation passed"
