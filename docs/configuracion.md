> **Language / Idioma:** **English** | [Español](es/configuracion.md)

# Complete Configuration and Administration Reference

Comprehensive reference for all configurable keys, environment variables, network ports, FHS file paths, `systemd` units, log retention, and lifecycle commands in **Maus Home Server**.

---

## 1. Configuration Model (No `eval`, No `.env` Sourcing)

For security ([ADR-0007](adr/0007-fhs-separation-and-manifest-lifecycle.md)), Maus Home Server **never runs `source` or `eval`** on editable configuration files and does not use a root `.env` file. Instead:

1. Copy the provided example template:
   ```bash
   cp config/maus-homeserver.conf.example /tmp/my-maus.conf
   ```
2. Edit only the keys you want to override and pass it to the installer:
   ```bash
   ./install.sh --apply --config /tmp/my-maus.conf
   ```
3. During `--apply`, [scripts/lib/config.sh](../scripts/lib/config.sh) validates every key via an allowlisted `case` parser and writes the effective non-secret config to `/etc/maus-homeserver/maus-homeserver.conf` (`0644`), copying it inside the VM as well.

> [!IMPORTANT]
> Inside the guest VM, `guest-bootstrap.sh` generates `/var/lib/maus-data/.env` (`0600`, owned by `omb`) for the pinned `OMB_IMAGE` and `/var/lib/maus-data/server.env` for OpenMausBot runtime options. Both are managed automatically and must never be copied into Git.

---

## 2. `maus-homeserver.conf` Reference (46 Parameters)

Every key is **optional** (falls back to safe defaults) except `TAILSCALE_FQDN`, which is **required** when `ACCESS_MODE=tailscale`.

### 2.1 Virtual Machine Resources

| Parameter | Type | Default | Allowed Values | Example | Operational Impact |
|---|---|---|---|---|---|
| `VM_NAME` | Identifier (`[a-zA-Z0-9._-]`, max 63) | `maus` | Valid identifier | `maus` | **Current limitation**: guest scripts verify `$(hostname -s) == maus`; keep `maus` unless refactored (`MHS-001`). |
| `VM_MEMORY_MIB` | Integer (MiB) | `3584` | `2048`–`65536` | `4096` | RAM allocated to QEMU. On 8 GiB hosts, exceeding `4096` risks host swap pressure or OOM. |
| `VM_VCPUS` | Integer | `2` | `1`–`32` | `2` | Virtual CPUs assigned to the VM. Leave at least 2 threads for the host on 4-thread CPUs. |
| `VM_SYSTEM_DISK_GB` | Integer (GiB) | `30` | `15`–`500` | `30` | Thin `system.qcow2` disk for Debian OS, Caddy, and Podman images. |
| `VM_DATA_DISK_GB` | Integer (GiB) | `50` | `10`–`2000` | `80` | Thin `data.qcow2` disk (LUKS2) for chats, SQLite, and workspaces. |
| `VM_SWAP_MIB` | Integer (MiB) | `2048` | `0`–`16384` | `2048` | Ephemeral encrypted `/swap-maus` (`/dev/urandom`). `0` disables guest swap. |
| `MIN_HOST_AVAIL_MEM_MIB` | Integer (MiB) | `4096` | Positive integer | `4096` | Minimum `MemAvailable` required by `preflight.sh` before starting a new VM. |
| `MIN_HOST_FREE_DISK_GB` | Integer (GiB) | `90` | Positive integer | `90` | Documented host disk margin; `preflight.sh` also checks `(VM_SYSTEM_DISK_GB + VM_DATA_DISK_GB + 10) * 1024` MiB free. |

### 2.2 Dedicated Isolated Network

| Parameter | Type | Default | Allowed Values | Example | Operational Impact |
|---|---|---|---|---|---|
| `VM_NET_NAME` | Libvirt identifier | `maus-isolated` | Valid identifier | `maus-isolated` | NAT virtual network name in `virsh`. |
| `VM_BRIDGE` | Linux bridge name (max 15 chars) | `virbr-maus` | `[a-zA-Z0-9_-]{1,15}` | `virbr-maus` | Host bridge interface bound by `libvirt` and referenced in `inet maus_guard`. |
| `VM_SUBNET` | IPv4 CIDR `/24` | `192.168.247.0/24` | Non-overlapping `/24` | `192.168.248.0/24` | Change if `192.168.247.0/24` collides with LAN or VPN routes. |
| `VM_GATEWAY` | IPv4 address | `192.168.247.1` | Inside `VM_SUBNET`, outside DHCP | `192.168.248.1` | Host bridge IP serving DHCP and DNS to the VM. |
| `VM_IP` | IPv4 address | `192.168.247.10` | Inside `VM_SUBNET`, outside DHCP | `192.168.248.10` | Static VM IP bound to `VM_MAC` and allowlisted in `inet maus_guard`. |
| `VM_MAC` | MAC address | `52:54:00:ab:47:10` | `XX:XX:XX:XX:XX:XX` hex | `52:54:00:ab:47:10` | Matched by `cloud-init` (`network-config`) and libvirt static DHCP host entry. |
| `VM_DHCP_START` | IPv4 address | `192.168.247.100` | Inside `VM_SUBNET`, `<= VM_DHCP_END` | `192.168.248.100` | DHCP pool start; cannot overlap `VM_GATEWAY` or `VM_IP`. |
| `VM_DHCP_END` | IPv4 address | `192.168.247.199` | Inside `VM_SUBNET`, `>= VM_DHCP_START` | `192.168.248.199` | DHCP pool end; cannot overlap `VM_GATEWAY` or `VM_IP`. |

### 2.3 Pinned Debian 13 (`trixie`) Cloud Image

| Parameter | Type | Default | Allowed Values | Example | Operational Impact |
|---|---|---|---|---|---|
| `DEBIAN_IMAGE_VERSION` | Build ID / `latest` | `20261209-2687` | `YYYYMMDD-N` or `latest` | `20261209-2687` | Pins exact Debian cloud image build for reproducible downloads. |
| `DEBIAN_IMAGE_NAME` | Filename `.qcow2` | `debian-13-genericcloud-amd64-20261209-2687.qcow2` | `[a-zA-Z0-9._-]+\.qcow2` | `debian-13-genericcloud-amd64-20261209-2687.qcow2` | If omitted on pinned builds, `install.sh` appends `-${DEBIAN_IMAGE_VERSION}.qcow2`. |
| `DEBIAN_IMAGE_BASE_URL` | HTTPS URL | `https://cloud.debian.org/images/cloud/trixie` | `https://...` | `https://cloud.debian.org/images/cloud/trixie` | Source base URL for both `.qcow2` and `SHA512SUMS`. |
| `DEBIAN_IMAGE_SHA512` | Hex (128 chars) or empty | `5edd7292...` | 128 hex or `""` | `""` | When non-empty, enforced alongside upstream `SHA512SUMS`. |

### 2.4 Private Access and HTTPS

| Parameter | Type | Default | Allowed Values | Example | Operational Impact |
|---|---|---|---|---|---|
| `ACCESS_MODE` | Enum | `ssh` | `ssh` \| `tailscale` | `tailscale` | `ssh` uses SSH tunnel + Caddy `:8443`; `tailscale` enables `:8080` + Tailscale Serve. |
| `TAILSCALE_FQDN` | FQDN hostname | `""` | Required when `ACCESS_MODE=tailscale` | `maus.example.ts.net` | Checked against local Tailscale node DNSName and Caddy `@allowed_host`. |
| `HOST_TUNNEL_PORT` | TCP port | `18799` | `1024`–`65535` | `18799` | Localhost-only host tunnel port (`127.0.0.1`). Never exposed on LAN. |
| `CLIENT_HTTPS_PORT` | TCP port | `8443` | `1024`–`65535` | `8443` | Internal loopback Caddy TLS port inside the VM. |
| `ENABLE_WEBHOOKS` | Boolean (`0`/`1`) | `0` | `0` \| `1` | `0` | `0` returns `404` for `/hooks/*`; `1` proxies `/hooks/*` to `127.0.0.1:8800`. |

### 2.5 Data Disk Encryption at Rest

| Parameter | Type | Default | Allowed Values | Example | Operational Impact |
|---|---|---|---|---|---|
| `ENCRYPTION_PROFILE` | Enum | `standard` | `standard` \| `strict` | `strict` | `standard` uses `/etc/maus-keys/data.key` (`0400`) in VM; `strict` requires `mausctl unlock` passphrase after each reboot. |

### 2.6 OpenMausBot and Private Desktops

| Parameter | Type | Default | Allowed Values | Example | Operational Impact |
|---|---|---|---|---|---|
| `OMB_IMAGE_REPO` | OCI repository | `ghcr.io/milind-soni/openmausbot` | `[a-z0-9._/-]+` | `ghcr.io/milind-soni/openmausbot` | OCI registry/repository pulled for initial install and weekly updates. |
| `OMB_INITIAL_TAG` | Semver `vX.Y.Z` | `v0.1.201` | `^v[0-9]+\.[0-9]+\.[0-9]+$` | `v0.1.201` | Initial tag resolved to an immutable `@sha256:...` digest. |
| `OMB_OFF_THE_GRID` | Boolean (`0`/`1`) | `1` | `0` \| `1` | `1` | Disables telemetry/PostHog, remote update checks, and external favicon fetches. |
| `OMB_CONTAINER_MEMORY_MAX` | cgroup limit | `3072M` | `<N>M` or `<N>G` | `3072M` | `MemoryMax=` enforced on Quadlet `openmausbot.container`. |
| `OMB_CONTAINER_TASKS_MAX` | Integer | `1024` | Positive integer | `1024` | `TasksMax=` cgroup pids cap protecting against fork exhaustion. |
| `DESKTOP_PROFILE` | Enum | `recommended` | `basic` \| `office` \| `dev` \| `multimedia` \| `recommended` | `recommended` | Default tool profile documented/used for `cua` desktop containers. |
| `DESKTOP_MEMORY_GB` | Integer (GiB) | `2` | `2`–`16` | `2` | Written to `config.json` (`localVm.memoryGb`). Above `2` risks OOM inside a 3584 MiB VM. |
| `DESKTOP_CPUS` | Integer | `2` | `1`–`8` | `2` | `localVm.cpus` allocated per private XFCE desktop container. |
| `DESKTOP_MAX_INSTANCES` | Integer | `1` | `1`–`2` | `1` | Maximum concurrent desktops (`localVm.maxInstances`). |
| `DESKTOP_IDLE_TIMEOUT_MIN` | Integer (min) | `60` | `5`–`1440` | `60` | Minutes of inactivity before OpenMausBot stops idle desktop containers. |

### 2.7 Automatic Updates

| Parameter | Type | Default | Allowed Values | Example | Operational Impact |
|---|---|---|---|---|---|
| `AUTO_UPDATE_ENABLED` | Boolean (`0`/`1`) | `1` | `0` \| `1` | `1` | Enables `maus-update.timer` inside the VM (`0` leaves only manual `mausctl update now`). |
| `UPDATE_COOLDOWN_HOURS` | Integer (hours) | `48` | Non-negative integer | `48` | Minimum age since GitHub Release `published_at` before eligibility. |
| `UPDATE_CALENDAR` | systemd `OnCalendar` | `Sun *-*-* 04:00:00` | systemd calendar spec | `Sun *-*-* 04:00:00` | Schedule for `maus-update.timer`. |

### 2.8 Encrypted Off-VM Backups (`Restic`)

| Parameter | Type | Default | Allowed Values | Example | Operational Impact |
|---|---|---|---|---|---|
| `BACKUP_ENABLED` | Boolean (`0`/`1`) | `1` | `0` \| `1` | `1` | Enables `maus-backup.timer` on host (`--apply` still initializes repo). |
| `BACKUP_REPO` | Absolute path | `/var/lib/maus-homeserver/backups/restic` | Safe abs path (no `..`) | `/mnt/backup/maus-restic` | Restic repository path on host. Storing on an external drive/NAS mitigates single-NVMe loss. |
| `BACKUP_CALENDAR` | systemd `OnCalendar` | `*-*-* 03:30:00` | systemd calendar spec | `*-*-* 03:30:00` | Daily schedule for `maus-backup.service`. |
| `BACKUP_CONSISTENCY` | Enum | `quiesce` | `quiesce` \| `online` | `quiesce` | `quiesce` briefly stops `openmausbot.service` during `tar`; `online` copies live. |
| `BACKUP_KEEP_DAILY` | Integer | `7` | Non-negative integer | `7` | Daily snapshots retained by `restic forget --prune`. |
| `BACKUP_KEEP_WEEKLY` | Integer | `4` | Non-negative integer | `4` | Weekly snapshots retained. |
| `BACKUP_KEEP_MONTHLY` | Integer | `3` | Non-negative integer | `3` | Monthly snapshots retained. |

---

## 3. Environment Variables Supported by Scripts and Tests

| Variable | Reader | Default | Purpose |
|---|---|---|---|
| `MAUS_ROOT_PREFIX` | `common.sh`, `vm-start`, `vm-stop`, `guard-watchdog.sh` | `""` (`/`) | Redirects all FHS paths into a temporary prefix for unprivileged E2E tests. |
| `MAUS_CODE_DIR` | `common.sh` | Auto-detected | Overrides template/script base path resolution. |
| `MAUS_CONFIG_OVERRIDE` | `ssh-common.sh`, `tailscale-setup.sh`, `resume.sh` | `""` | Explicit `.conf` file path overriding `/etc/maus-homeserver/maus-homeserver.conf`. |
| `MAUS_PASSPHRASE_STDIN` | `guest-bootstrap.sh`, `unlock-data.sh` | `0` | When `1`, reads `strict` LUKS2 passphrase from `stdin`. |
| `MAUS_OS_RELEASE_FILE` | `preflight.sh` | `/etc/os-release` | Test override for OS release detection. |
| `MAUS_PROC_MEMINFO` | `preflight.sh` | `/proc/meminfo` | Test override for `MemAvailable` checks. |
| `MAUS_KVM_DEVICE` | `install.sh`, `preflight.sh`, `doctor.sh` | `/dev/kvm` | Device path override in mocked test sandboxes. |
| `MAUS_DISK_CHECK_DIR` | `preflight.sh` | `${MAUS_ROOT_PREFIX}/var/lib` | Directory passed to `df -Pm` during preflight. |
| `MAUS_NPROC` / `MAUS_ARCH` / `MAUS_MOCK_DISK_MB` / `MAUS_TEST_MOCK_SSH` | `preflight.sh`, `resume.sh` | Host system values | Test overrides used by `tests/test_installer_e2e.py`. |
| `MAUS_DATA_ROOT` / `MAUS_CONF_FILE` / `MAUS_UPDATE_STATE` / `MAUS_QUADLET_UNIT` / `MAUS_RELEASE_SELECT` | `guest-update.sh` | Standard guest paths | Sandbox overrides for `tests/test_updater_backup.py`. |
| `OMB_RELEASES_URL` | `guest-update.sh` | Upstream GitHub API | Releases URL override for isolated update tests. |
| `MAUS_HEALTH_RETRIES` / `MAUS_HEALTH_INTERVAL` / `MAUS_HEALTH_SETTLE` | `guest-update.sh` | `24` / `5` / `3` | Retry/sleep timing overrides for automated rollback tests. |

---

## 4. Ports, Network Interfaces, FHS Paths, Units, and Logs

### 4.1 Ports and Interfaces

| Side | Address / Interface | Port | Protocol | Exposure & Notes |
|---|---|---|---|---|
| Host | `virbr-maus` (`192.168.247.1`) | `67/68`, `53` | UDP / TCP | DHCP and DNS for `192.168.247.10` only (`host_input`). |
| Host | `127.0.0.1` (loopback) | `18799` | TCP | Loopback SSH tunnel to guest Caddy (`tunnel.sh` or `maus-tunnel.service`). Never on LAN. |
| Host (Tailscale) | Tailnet HTTPS | `443` (Tailscale Serve) | HTTPS/TLS | Terminates Tailscale TLS and proxies to `http://127.0.0.1:18799`. |
| Guest (`maus`) | `127.0.0.1` (loopback) | `8799` | HTTP/WS | OpenMausBot main server (`openmausbot.service`). |
| Guest (`maus`) | `127.0.0.1` (loopback) | `8800` | HTTP | OpenMausBot webhook receiver (`404` unless `ENABLE_WEBHOOKS=1`). |
| Guest (`maus`) | `127.0.0.1` (loopback) | `8443` | HTTPS (internal TLS) | Caddy listener for SSH tunnel access. |
| Guest (`maus`) | `127.0.0.1` (loopback) | `8080` | HTTP (`Host` validated) | Caddy listener for Tailscale Serve (`@allowed_host` -> `421` otherwise). |
| Guest (`maus`) | VirtIO (`192.168.247.10`) | `22` | SSH | Admin key-only (`guest_ed25519`) reachable solely from host bridge. |

### 4.2 System FHS Paths and Permissions

#### Host
- `/usr/local/bin/mausctl` (`0755`): unified CLI.
- `/usr/local/sbin/maus-vm-start`, `maus-vm-stop`, `maus-guard-watchdog` (`0755`): helpers invoked by `systemd`.
- `/usr/local/libexec/maus-homeserver/` (`0755`): installed copy of `scripts/`, `lib/`, `templates/`, and `uninstall.sh`.
- `/etc/maus-homeserver/`: `maus-homeserver.conf` (`0644`), `manifest.json` (`0644`), `maus-guard.nft` (`0644`), `network.xml` (`0644`).
- `/var/lib/maus-homeserver/` (`0700`): `state.json` (`0600`), `maus-homeserver.lock`, `restic-password` (`0600`), `last-backup.json` (`0644`), `ssh/guest_ed25519` (`0600`), `ssh/guest_ed25519.pub` (`0644`), `ssh/known_hosts`, `backups/restic/` (`0700`).
- `/var/cache/maus-homeserver/`, `/var/log/maus-homeserver/`, `/var/lib/libvirt/images/maus/`.

#### Guest (`maus`)
- `/var/lib/maus-data/`: LUKS2 + `ext4` mount containing `.maus-data-mounted`, `.env` (`0600`, `omb`), `openmausbot/` (`0700`, `omb`), and `.maus-maintenance/`.
- `/etc/maus-keys/data.key` (`0400`): LUKS2 keyfile (only under `standard` profile).
- `/home/omb/.config/containers/systemd/openmausbot.container` (`0644`) and `/etc/caddy/Caddyfile` (`0644`).

### 4.3 `systemd` Units and Log Management

- **Host**: `maus-vm.service`, `maus-guard-watchdog.service` + `.timer` (every 2 min), `maus-backup.service` + `.timer`, `maus-tunnel.service` (enabled in `tailscale` mode).
- **Guest**: `caddy.service`, `qemu-guest-agent.service`, `apt-daily*.timer`, `maus-update.service` + `.timer` (runs `guest-update.sh` as `omb`), `user@1001.service` + generated `openmausbot.service`.
- **Bounded `journald`**: `/etc/systemd/journald.conf.d/50-maus.conf` inside the VM limits `SystemMaxUse=200M`, `RuntimeMaxUse=50M`, `MaxRetentionSec=30day`, `Compress=yes`.
- **Redacted diagnostics**: `mausctl diag-export` archives `doctor` output, redacted config, `manifest.json`, last 200 lines of `vm-console.log` / `maus-homeserver.log`, and `caddy`/`maus-update` logs while redacting secrets, emails, IPv4s, and `*.ts.net` hostnames.

---

## 5. Lifecycle Commands Summary

```bash
./install.sh --check | --plan | --apply [--config my.conf] [--profile standard|strict] [--access ssh|tailscale --tailscale-fqdn FQDN]
mausctl start | stop | stop --force | restart | status | doctor | console | guest [cmd]
mausctl backup [--init|--now|--verify|--list]
mausctl restore [--snapshot ID] [--check] [--yes]
mausctl update [now|check|rollback|logs|pause|enable]
./uninstall.sh --plan | --keep-data [--remove-packages] | --purge-data --confirm-purge
```

See [docs/instalacion.md](instalacion.md), [docs/administracion.md](administracion.md), [docs/copias-seguridad.md](copias-seguridad.md), [docs/restauracion.md](restauracion.md), and [docs/resolucion-problemas.md](resolucion-problemas.md) for step-by-step procedures.
