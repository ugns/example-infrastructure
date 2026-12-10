# Part 2 — Running Production Containers Without Kubernetes

Companion documentation. The article URL and validated checkpoint references
will be added before publication. No checkpoint tag has been created yet.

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
Caddy, a dedicated proxy network, upgrade and rollback procedures follow
in later checkpoints.
