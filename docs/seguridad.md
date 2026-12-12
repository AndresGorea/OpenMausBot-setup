> **Language / Idioma:** **English** | [Español](es/seguridad.md)

# Security & Technical Audit Summary

## Implemented Controls

- **Compute isolation**: OpenMausBot, its CLI engines, and its desktops run inside a dedicated KVM VM; the host never installs OpenMausBot or exposes its container socket or host directories into the VM.
- **VM account separation**:
  - `mausadmin`: SSH admin account (no password, key-only via dedicated Ed25519 installer key).
  - `omb`: unprivileged user (`sudo` forbidden and asserted) running rootless Podman and containers.
- **Podman socket inside the VM**: `omb`'s rootless socket is mounted solely inside the `openmausbot` container, never inside `cua` desktop containers.
- **Hardened containers**: no `--privileged`, `MemoryMax=3072M`, `TasksMax=1024`, `ShmSize=512m`, non-root user (`maus` UID 1001 via `UserNS=keep-id`).
- **Fail-closed network isolation**: dedicated `nftables` table `inet maus_guard` at priority `-10` with a 2-minute watchdog timer (`maus-guard-watchdog.timer`).
- **Supply chain**: Debian image pinned by build + SHA-512; `podman-remote` verified by SHA-256; OpenMausBot image pinned by `@sha256:...` digest; updater blocks any image switching `User` to `root`.
- **Privacy defaults**: `OMB_OFF_THE_GRID=1` and `privacy.offTheGrid: true` disable PostHog telemetry, update check-ins, and external favicons.
- **Repository & secret audit**: `tests/test_static_security.py` blocks secrets, private keys, real LAN/tailnet PII, `eval`, `nft flush ruleset`, broken Markdown links, and unexpected binaries.

## Legacy Git History Note

Initial prototype commits prior to v2.0.0 (`f792582` and `fd59100`) included sample environment usernames/LAN IPs in docs and were kept untouched out of respect for existing Git history. **Before switching a private repository to public**, if you want to purge those early commits, create a clean orphan root branch on a verified checkout:

```bash
git checkout --orphan clean-main
git commit -m "Initial clean release v2.0.1 of Maus Home Server"
git branch -M clean-main main
```

## OpenMausBot Approval Levels

Per upstream OpenMausBot documentation (`docs/approval-levels.md`), newly created bots may start in **Full access** mode. Review each bot's settings and set **Ask for approval** or **Approve for me** for tasks browsing untrusted websites or handling sensitive files (prompt-injection risk).
