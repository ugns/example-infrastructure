# Part 2 — Running Production Containers Without Kubernetes

Companion documentation for Part 2 of *Infrastructure as Code Without the
Overengineering*. The article URL will be recorded after publication.
The examples use immutable infrastructure snapshots and prebuilt application
images. All three operational checkpoints were validated on physical ARM64
hardware.

| Checkpoint | Validated commit |
| --- | --- |
| [Baseline](https://github.com/ugns/example-infrastructure/tree/article/part-02/baseline) | `63ed0dca3276f8951826bb056d5942b35b0ad061` |
| [Reverse proxy](https://github.com/ugns/example-infrastructure/tree/article/part-02/reverse-proxy) | `99be730e2fae27de634c093a00c9397bba84289f` |
| [Upgrade and rollback](https://github.com/ugns/example-infrastructure/tree/article/part-02/upgrade) | `398d22d5ce3aab9b64e0cd19a14f260288f980c9` |

## Follow along

The public walkthrough requires no GitHub account, PAT, SSH deploy key or
registry login. Repository and package visibility must both be public;
the maintainer verifies anonymous access before announcing publication.
For private deployments only, use authorized registry credentials and
never commit them. See the [maintainer publication checklist](publication.md).

On a dedicated Linux test host, install Git, Bash, curl, jq, Python 3
(for the validation script), OpenSSL, Podman and runc. The tested host
uses Ubuntu 26.04.1 LTS with Chrony installed. Rootful Podman and sudo
access are required. Check that systemd uses cgroup v2. Clone using HTTPS:

```bash
git clone https://github.com/ugns/example-infrastructure.git
cd example-infrastructure
git switch --detach article/part-02/baseline
```

Read this companion from the repository's documentation separately while
switching the working tree between snapshots. The historical documents
are preserved as originally tested; use the instructions in this guide
for the complete sequence. Keep the same working directory and all
named volumes throughout. Do not delete ignored local certificate files.
Run each stage's commands only after its preceding stage passes. Stop on
any unexpected command failure; do not continue a partially applied deployment.

## Baseline deployment

A single Linux host runs the reference application with rootful Podman and
systemd Quadlet. Application processes remain non-root. SQLite data lives in
a named volume independent of the container lifecycle. The listener is
loopback-only; this educational counter has no authentication and must not be
exposed to unrestricted public traffic.

Use a dedicated test host with systemd, cgroup v2, Podman 5.6 or newer, runc,
curl, jq and Bash. The initial CI runner is Ubuntu 26.04. Do not install these
units over an existing application, shared volume or service using port 8080.

### Reference application

- Application version: v1.0.0
- OCI index: `ghcr.io/ugns/example-app@sha256:73d177696c72b64097456054a801d2f49532202943b19579ea53e073f30d59be`
- Platforms: linux/amd64 and linux/arm64

From the infrastructure repository root, validate the configuration:

```sh
bash scripts/validate-quadlet.sh
```

Explicitly pull the pinned release before starting the service. The public
GHCR package supports anonymous pulls; no login is necessary.

```sh
image="$(sed -n 's/^Image=//p' quadlet/example-app.container)"
sudo podman pull "$image"
sudo install -d -m 0755 /etc/containers/systemd
sudo install -m 0644 quadlet/app-data.volume quadlet/example-app.container /etc/containers/systemd/
sudo systemctl daemon-reload
sudo systemctl start example-app.service
sudo systemctl status example-app.service --no-pager
```

`Pull=never` makes image acquisition an explicit operator action. The service
does not need a registry credential or registry availability at boot. If the
local image is removed, pull the pinned digest again before starting.

Quadlet generates the service and its boot dependency from `[Install]`.
Do not run `systemctl enable` against generated units.

### Verify and operate

```sh
curl -fsS http://127.0.0.1:8080/
curl -fsS http://127.0.0.1:8080/health
curl -fsS http://127.0.0.1:8080/counter
sudo bash scripts/verify-baseline.sh
sudo journalctl -u example-app.service -n 50 --no-pager
```

The verification script increments the counter once and restarts the service
to demonstrate persistence across container replacement. Run it only on the
dedicated test deployment, with no concurrent writers. The normal health
probe exercises a database journal write and rolls it back. Its Quadlet health
command uses an exec-form JSON array rather than a shell command, avoiding
quote loss during configuration parsing.

The volume is dedicated to this application: `:U` adjusts its ownership
recursively to the container UID/GID 10001. Do not reuse a shared or unrelated
volume. The only intended application-writable storage is that volume and the
ephemeral worker tmpfs. The image is read-only, capabilities are dropped and
privilege escalation is disabled. runc matches the application runtime tested
in the application repository. Systemd handles failures and limits repeated
restart attempts; Podman kills an unhealthy container after configured retries
so systemd can restart it. A restart cannot repair a damaged database.

### Stop or remove the service

```sh
sudo systemctl stop example-app.service
```

To remove the deployment and its boot activation, stop the service, remove
only the two installed Quadlet files and reload systemd. Retain the named
volume unless intentional data destruction is desired. This demonstration
does not establish backup, restore, high availability or public ingress.

### Validation scope

At the baseline checkpoint, CI invoked the real Podman Quadlet generator
and systemd verifier without pulling the application release or installing
services. The deployment-host verification above was performed before tagging
the baseline checkpoint.
Caddy, a dedicated proxy network, upgrade and rollback are described below.


## Reverse proxy checkpoint

After validating the baseline, switch the same checkout to the reverse-proxy
snapshot. This changes the working tree, not the installed units or data.

```bash
git switch --detach article/part-02/reverse-proxy
```

The app remains at v1.0.0 with its existing app-data volume. Caddy v2.11.9-alpine uses
the Docker Official Image index `docker.io/library/caddy@sha256:003a97808e781aa9f7e75cc2f43d34d461099031faf5e20faefb9f61126836f0`.
Caddy runs as UID/GID 10002 with a read-only root, dropped capabilities,
and persistent data/config volumes. It terminates internal-CA HTTPS at
example-app.home.arpa and proxies through the dedicated example-proxy
network. The application no longer publishes a host port. Caddy uses
unprivileged container port 8443 mapped to host port 443. HTTP redirects,
HTTP/3 and the admin API are disabled. Restart Caddy to apply configuration.
Its HTTPS health check includes upstream health but does not kill Caddy
on upstream failure.

The default binding is loopback only. This unauthenticated sample must
never be exposed to unrestricted public traffic. TLS is not authorization.
For LAN use, restrict access with your network/firewall policy.

### Migrate the baseline on Ubuntu with Chrony

From this checkout, verify port 443 is free and record the existing counter.
Install Chrony on Ubuntu if it is not already present. Preserve the existing
app-data volume. For a fresh installation, pull the application image before
installing units; stopping the baseline service is only necessary when it exists.

```bash
bash scripts/validate-quadlet.sh
sudo systemctl enable --now chrony-wait.service
image="$(sed -n 's/^Image=//p' quadlet/caddy.container)"
sudo podman pull "$image"
if systemctl is-active --quiet example-app.service; then
    sudo systemctl stop example-app.service
fi
sudo install -d -m 0755 /etc/containers/systemd /etc/example-infrastructure /etc/systemd/system/caddy.service.d
sudo install -m 0644 caddy/Caddyfile /etc/example-infrastructure/Caddyfile
sudo install -m 0644 host/ubuntu/caddy.service.d/10-clock-sync.conf /etc/systemd/system/caddy.service.d/
sudo install -m 0644 quadlet/{app-data.volume,example-app.container,proxy.network,caddy.container,caddy-data.volume,caddy-config.volume} /etc/containers/systemd/
sudo systemctl daemon-reload
sudo systemctl start example-app.service caddy.service
```

The portable Quadlet orders after time-sync.target. The Ubuntu-specific
drop-in also requires successful chrony-wait.service completion.
Other operating systems need an equivalent clock synchronization gate.

### Verify and enable trusted LAN access

Export only the public root certificate, never its private key.
Keep caddy-data intact across upgrades. Wait for Caddy to issue its certificate
before exporting the public root. Confirm the health endpoint is ready before
running the verifier. If a command fails, inspect the service journal.

```bash
sudo podman exec caddy cat /data/caddy/pki/authorities/local/root.crt > example-app-root.crt
curl --noproxy '*' --cacert example-app-root.crt --resolve example-app.home.arpa:443:127.0.0.1 https://example-app.home.arpa/
sudo bash scripts/verify-reverse-proxy.sh
```

The verifier increments the counter once and restarts both containers.
Run only on the dedicated test deployment without concurrent writers.
For LAN access, on a trusted private network, use a stable host address.
Replace the example IP with the actual address in a local Quadlet drop-in.
Add the LAN binding without resetting the loopback binding. Reserve the host
address in DHCP or configure a stable address.

```bash
sudo install -d -m 0755 /etc/containers/systemd/caddy.container.d
printf '[Container]\nPublishPort=192.168.1.50:443:8443\n' |
    sudo tee /etc/containers/systemd/caddy.container.d/20-lan.conf >/dev/null
sudo systemctl daemon-reload
sudo systemctl restart caddy.service
sudo podman port caddy
```

Copy the public root certificate securely to the workstation and use curl
with --cacert and --resolve using the LAN address. Do not use --insecure
or install this demonstration CA globally. The loopback binding remains
available for host verification. On the workstation, substitute the actual
LAN address in this command after securely copying the public certificate:

```bash
for endpoint in / /health /counter; do
    curl -fsS --noproxy '*' --cacert example-app-root.crt \
        --resolve example-app.home.arpa:443:192.168.1.50 \
        "https://example-app.home.arpa${endpoint}" | jq
done
```

Reboot and use the passive checks in the final acceptance section below,
expecting v1.0.0 at this stage. Do not rerun the mutating verifier.

CI exercises real Caddy TLS with a disposable mock upstream; it does not
pull the application image. Physical ARM64 acceptance passed.
To roll back, stop both services, remove the installed Caddy Quadlets,
proxy network definition and Caddy drop-ins, restore the baseline Quadlets
from the baseline tag, reload systemd and start the application. Retain
all named volumes. A service rollback is not a data backup.


### Measured reference host

On a Raspberry Pi 4B (8 GB), Ubuntu 26.04.1 LTS, ARM64, kernel
7.0.0-1024-raspi, Podman 5.7.0, runc 1.4.0 and systemd 259.5,
the reverse-proxy snapshot used 48.76 MB for example-app and 11.68 MB
for Caddy (60.44 MB combined, approximately 0.74% of the reported host
memory limit). The two images occupied 252 MB according to Podman.
Host memory available was 7.0 GiB, root filesystem utilization 13%.
These are point-in-time observations on the demonstration host, not
throughput measurements or production sizing guarantees.

The host has no hardware RTC; on reboot the clock initially reported a
date several months in the past. The monotonic journal showed Chrony
correcting the clock at 27.834491 s, chrony-wait completing at 28.257342 s,
and Caddy starting at 28.272868 s. The application can start before
synchronization and retain an incorrect creation timestamp; Caddy waits
for accurate time. Both services recovered automatically without
unexpected restarts; original CA, LAN binding and counter survived.

## Upgrade and rollback checkpoint

With the reverse-proxy deployment still running, switch the working tree:

```bash
git switch --detach article/part-02/upgrade
```

The checked-in application Quadlet now pins v1.1.0. Only its image
reference and version comment change; Caddy, the network, health policy,
application permissions and all volumes remain unchanged.

| Release | Python | uv (build tool) | OCI index |
| --- | --- | --- | --- |
| v1.0.0 | 3.14.11 | 0.13.12 | `ghcr.io/ugns/example-app@sha256:73d177696c72b64097456054a801d2f49532202943b19579ea53e073f30d59be` |
| v1.1.0 | 3.15.3 | 0.13.13 | `ghcr.io/ugns/example-app@sha256:c343ff76c0ef62451648f1895693eadd1ebdefb0545fc205c17c54eda966cfc3` |

Both releases support linux/amd64 and linux/arm64. The application code
and SQLite schema are identical at the release commits
`99d5232b149108fa6e3b48d45666af367e16250f` and
`35c89f2a5ac73eab80eaa6220640fce30ef45f2b`.
Rollback here is an image rollback, not a database restore. Arbitrary
schema migrations require a separately tested compatibility and backup
strategy. This demonstration is not a backup or high-availability design.

### Prepare both images

Begin with the validated reverse-proxy deployment still running v1.0.0.
Update the working tree to this checkpoint but do not install the new
Quadlet until the verification procedure. Keep the original public CA
certificate exported during reverse-proxy deployment. Stop other counter
writers, plan downtime and ensure both pinned images are available in
rootful Podman. Explicitly pull the new digest (and the old digest if
missing). No login is needed for the public package. Retain both local
images; pruning unused images would remove the rollback artifact.

```bash
bash scripts/validate-quadlet.sh
image="$(sed -n 's/^Image=//p' quadlet/example-app.container)"
sudo podman pull "$image"
sudo podman image exists "ghcr.io/ugns/example-app@sha256:73d177696c72b64097456054a801d2f49532202943b19579ea53e073f30d59be"
sudo podman image exists "ghcr.io/ugns/example-app@sha256:c343ff76c0ef62451648f1895693eadd1ebdefb0545fc205c17c54eda966cfc3"
sudo bash scripts/verify-upgrade.sh example-app-root.crt
```

The verifier checks the installed starting Quadlet against the expected
v1.0.0 configuration, checks both images' metadata, verifies trusted TLS
and the actual running version, then installs the new Quadlet, restores
the previous digest, and restores the new digest again. At each transition
it requires a different application container ID, matching local image ID,
Python runtime, healthy endpoints, unchanged counter and Caddy container
ID, original CA, correct network and persistent app volume. It writes once
on each version (two increments total). It leaves v1.1.0 installed.
Caddy is never restarted. Expect a brief upstream interruption on each
application replacement. No registry authentication is required during
the transitions. CI validates the generated v1.1.0 configuration and Caddy
runtime using the public mock upstream; the real two-version sequence
was separately validated on the physical ARM64 deployment host.

If a verification fails, it stops without deleting data or silently
rolling back. Inspect the current version, counter and journal before
retrying; the full sequence is not intended to be rerun from v1.1.0.
For deliberate recovery to the known reverse-proxy version, from the
repository checkout:

```bash
(
    set -euo pipefail
    rollback="$(mktemp)"
    trap 'rm -f "$rollback"' EXIT
    git show 99be730e2fae27de634c093a00c9397bba84289f:quadlet/example-app.container > "$rollback"
    sudo install -m 0644 "$rollback" /etc/containers/systemd/example-app.container
    sudo systemctl daemon-reload
    sudo systemctl restart example-app.service
)
```

This leaves the latest counter intact; do not reset it to the original
value. To return to v1.1.0, install the current checked-in Quadlet and
reload/restart only example-app. Verify the version, counter, health
and original CA through HTTPS. For a fresh final deployment rather than the staged demonstration, stay
at the upgrade snapshot, pull its application image, follow the reverse-proxy
installation procedure without switching tags or stopping a nonexistent
baseline service, and run `sudo bash scripts/verify-reverse-proxy.sh 1.1.0`.
After the upgrade sequence, reboot and confirm automatic startup and
original CA trust, counter persistence and v1.1.0 without running the
mutating verifiers again. Tag only after actual acceptance.


### Observed upgrade results

On the reference host the counter was 2 before the upgrade. The three
container replacements and two intentional writes produced:

| Step | Version | Counter |
| --- | --- | ---: |
| Starting deployment | 1.0.0 | 2 |
| Upgrade | 1.1.0 | 2 |
| Write | 1.1.0 | 3 |
| Rollback | 1.0.0 | 3 |
| Write | 1.0.0 | 4 |
| Restore upgraded release | 1.1.0 | 4 |

The verifier confirmed the actual image and Python runtime at each
transition, retained the same Caddy container and CA, and passed all
application/network checks. Both systemd services reported zero unexpected
restarts. Workstation HTTPS passed after the upgrade sequence. The final
reboot recovered v1.1.0 with Python 3.15.3, counter 4, both host port
bindings and the original byte-identical public CA. Loopback HTTPS passed
after that reboot. Chrony corrected the clock at 23.894158 s, completed
the synchronization wait at 24.299870 s and Caddy began starting at
24.320845 s (monotonic seconds since boot).

| Podman measurement | Reverse proxy | After upgrade |
| --- | ---: | ---: |
| Application memory | 48.76 MB | 51.29 MB |
| Caddy memory | 11.68 MB | 65.78 MB |
| Combined memory | 60.44 MB | 117.07 MB |
| Local images | 2 | 3 |
| Image storage | 252 MB | 340.5 MB |
| Running containers | 2 | 2 |
| Named volumes | 3 | 3 |

Caddy had been running for about seven hours at the second measurement;
the application had just been replaced. These are separate point-in-time
samples, not a controlled comparison, steady-state memory guarantee or
benchmark. The third image is deliberately retained for rollback.

### Passive reboot acceptance

Before reboot, record the counter and keep the original public root
certificate exported earlier. Run the following after reboot, without
manually starting services or incrementing the counter:

```bash
systemctl is-active chrony-wait.service time-sync.target \
    app-data-volume.service caddy-data-volume.service caddy-config-volume.service \
    proxy-network.service example-app.service caddy.service
systemctl show chrony-wait.service -p Result -p ExecMainStatus
sudo podman healthcheck run example-app
sudo podman healthcheck run caddy
sudo podman port example-app
sudo podman port caddy
sudo podman exec example-app python --version
sudo podman exec caddy cat /data/caddy/pki/authorities/local/root.crt |
    cmp - example-app-root.crt
for endpoint in / /health /counter; do
    curl -fsS --noproxy '*' --cacert example-app-root.crt \
        --resolve example-app.home.arpa:443:127.0.0.1 \
        "https://example-app.home.arpa${endpoint}" | jq
done
systemctl show example-app.service caddy.service -p Id -p ActiveState -p SubState -p NRestarts
sudo journalctl -b -u chrony-wait.service -u caddy.service -o short-monotonic --no-pager
```

Check each command's success. The version and counter should match the
pre-reboot state, the certificate comparison must succeed, the app must
have no host port, and Caddy must start after successful clock wait.
If LAN access is configured, repeat the trusted workstation HTTPS test.
Do not rerun the upgrade or reverse-proxy verifier for a passive check.

The runtime configuration at the upgrade snapshot is the final deployment
configuration for Part 2. Subsequent documentation/governance changes do
not require redeploying the services.
