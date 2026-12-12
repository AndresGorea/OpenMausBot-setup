# ADR-0002: Rootless Podman Quadlet with Official Image Pinned by `@sha256` Digest

- **Status**: Accepted
- **Date**: 2026-12-11

## Context

OpenMausBot runs on a shared **8 GiB RAM** physical server, leaving a **3584 MiB** budget for the VM. Building OpenMausBot from source (`podman-compose --build` with Node and Chromium dependencies) risked OOM kills and greatly slowed deployment.

Upstream OpenMausBot officially supports Podman >= 4.9 via `deploy/podman/install.sh --local-vm` and publishes prebuilt GHCR images, while Debian 13 ships Podman `5.4.2` with native systemd Quadlet support.

## Decision

1. Run OpenMausBot inside the VM exclusively under unprivileged user `omb` (no `sudo`) via rootless Podman and Quadlet unit `~/.config/containers/systemd/openmausbot.container`.
2. Pull the configured initial tag (`OMB_INITIAL_TAG`), inspect its immutable `@sha256:...` digest, and pin the Quadlet unit to `ghcr.io/milind-soni/openmausbot@sha256:...`.
3. Download static `podman-remote` `v5.8.3` verified by SHA-256 so OpenMausBot can spawn `localVm` desktops via `omb`'s user Podman socket.
4. Start/restart `openmausbot.service` using `systemctl --user restart` after `daemon-reload`, because Quadlet-generated units are already enabled by the generator and fail under `systemctl enable`.

## Alternatives Considered

- **Rootful Docker Engine inside the VM**: unnecessary given official Podman rootless support on Debian 13.
- **In-VM source compilation**: incompatible with the 3584 MiB memory budget.

## Consequences

- Verified idle VM memory usage is ~673 MiB total including OpenMausBot and Caddy.
- Automated updates switch between immutable `@sha256` digests with exact rollback.

## References

- [scripts/guest-bootstrap.sh](../../scripts/guest-bootstrap.sh) · [scripts/guest-update.sh](../../scripts/guest-update.sh)
