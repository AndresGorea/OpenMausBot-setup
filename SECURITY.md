# Security Policy — Maus Home Server

## Scope

This repository contains strictly the installer, templates, operations scripts, documentation, and tests to deploy **OpenMausBot** inside an isolated Debian 13 virtual machine using KVM/QEMU, `libvirt`, `nftables`, rootless Podman, LUKS2, Restic, and Caddy.

This repository is **not** OpenMausBot itself and does not replace upstream security advisories or audits of `milind-soni/OpenMausBot`.

## Non-Negotiable Security Principles

1. **No OpenMausBot on the host**: OpenMausBot and its containers run exclusively inside the isolated VM.
2. **No host Docker/Podman sockets or shared folders**: never mount administrative host sockets or host directories into the VM.
3. **Fail-closed network isolation**: dedicated `nftables` table `inet maus_guard` must be loaded before starting the virtual network and VM; the watchdog verifies its presence and suspends/stops the VM if restoration fails. Never run `nft flush ruleset`.
4. **Strict code/data separation**: no SSH keys, CA private keys, LUKS keys, Restic passwords, local runtime configs, or VM disk images may reside inside the Git checkout. All runtime state lives under FHS paths (`/etc/maus-homeserver`, `/var/lib/maus-homeserver`, `/var/cache/maus-homeserver`, `/var/log/maus-homeserver`, `/var/lib/libvirt/images/maus`).
5. **Proxy-enforced authentication**: Caddy injects `X-Forwarded-Proto: https` and preserves `X-Forwarded-For` so OpenMausBot never treats remote requests as trusted loopback sessions.

## Reporting Vulnerabilities

- Do not post credentials, unredacted logs (`use mausctl diag-export`), or private network details in public issues or pull requests.
- Before pushing a fork or switching visibility, run `git status --ignored` and `python3 tests/test_static_security.py`.
- Note on legacy history: pre-v2.0.0 prototype commits contained environment-specific documentation examples. See [docs/seguridad.md](docs/seguridad.md) and [docs/desarrollo.md](docs/desarrollo.md) for instructions on squashing history prior to public release.
