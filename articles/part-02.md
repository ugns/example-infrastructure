# Part 2 — Running Production Containers Without Kubernetes

Companion documentation. The article URL and validated checkpoint references
will be added before publication. The validated [baseline checkpoint](https://github.com/ugns/example-infrastructure/tree/article/part-02/baseline) is commit `63ed0dca3276f8951826bb056d5942b35b0ad061`. Use a separate checkout at that tag for the baseline instructions below.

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

Explicitly pull the pinned release before starting the service. While the
package is private, use an authorized rootful Podman registry login (or
`podman pull --authfile /path/to/authorized-auth.json`). Never commit registry
credentials. Once public, no registry credentials are needed.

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

CI invokes the real Podman Quadlet generator and systemd verifier without
pulling the private release or installing services. The deployment-host
verification above is required before tagging the baseline checkpoint.
Caddy, a dedicated proxy network, upgrade and rollback are described below.


## Reverse proxy checkpoint

Use the [validated reverse-proxy snapshot](https://github.com/ugns/example-infrastructure/tree/article/part-02/reverse-proxy), commit `99be730e2fae27de634c093a00c9397bba84289f`, to reproduce this stage at v1.0.0. The current checkout advances the application to v1.1.0 in the following section.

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
For a fresh install also explicitly pull the pinned app image. Preserve the
existing app-data volume.

```bash
bash scripts/validate-quadlet.sh
sudo systemctl enable --now chrony-wait.service
image="$(sed -n 's/^Image=//p' quadlet/caddy.container)"
sudo podman pull "$image"
sudo systemctl stop example-app.service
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
Keep caddy-data intact across upgrades. Wait for the certificate to exist.

```bash
sudo podman exec caddy cat /data/caddy/pki/authorities/local/root.crt > example-app-root.crt
curl --noproxy '*' --cacert example-app-root.crt --resolve example-app.home.arpa:443:127.0.0.1 https://example-app.home.arpa/
sudo bash scripts/verify-reverse-proxy.sh
```

The verifier increments the counter once and restarts both containers.
Run only on the dedicated test deployment without concurrent writers.
For LAN access, on a trusted private network, use a stable host address.
Replace the example IP with the actual address in a local Quadlet drop-in.
Add the LAN binding without resetting the loopback binding. Reserve the host address in DHCP or configure a stable address.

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
or install this demonstration CA globally. The loopback binding remains available for host verification. Reboot and verify both units, the counter,
the original CA certificate and successful clock wait before Caddy startup
using monotonic journal output.

CI exercises real Caddy TLS with a disposable mock upstream; it does not
pull the private app image. ARM64 acceptance remains a host test.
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
missing). While private, use the authorized temporary registry auth file
as documented above and remove it after acquisition.

```bash
bash scripts/validate-quadlet.sh
sudo podman pull "ghcr.io/ugns/example-app@sha256:c343ff76c0ef62451648f1895693eadd1ebdefb0545fc205c17c54eda966cfc3"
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
runtime using the public mock upstream; the real two-version sequence is
a deployment-host acceptance test.

If a verification fails, it stops without deleting data or silently
rolling back. Inspect the current version, counter and journal before
retrying; the full sequence is not intended to be rerun from v1.1.0.
For deliberate recovery to the known reverse-proxy version, from the
repository checkout:

```bash
git show 99be730e2fae27de634c093a00c9397bba84289f:quadlet/example-app.container > /tmp/example-app-rollback.container
sudo install -m 0644 /tmp/example-app-rollback.container /etc/containers/systemd/example-app.container
rm /tmp/example-app-rollback.container
sudo systemctl daemon-reload
sudo systemctl restart example-app.service
```

This leaves the latest counter intact; do not reset it to the original
value. To return to v1.1.0, install the current checked-in Quadlet and
reload/restart only example-app. Verify the version, counter, health
and original CA through HTTPS. For a fresh final deployment, use the
reverse-proxy installation procedure with the current v1.1.0 image
and run `sudo bash scripts/verify-reverse-proxy.sh 1.1.0`.
After the upgrade sequence, reboot and confirm automatic startup and
original CA trust, counter persistence and v1.1.0 without running the
mutating verifiers again. Tag only after actual acceptance.
