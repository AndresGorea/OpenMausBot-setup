> **Language / Idioma:** **English** | [Español](docs/es/ARCHITECTURE.md)

# Technical Architecture — Maus Home Server

Technical reference for understanding the internal design, trust boundaries, data flows, service contracts, and lifecycle of **Maus Home Server** without reading the entire codebase from scratch.

> [!NOTE]
> Individual architectural decisions and evaluated alternatives are recorded in [docs/adr/README.md](docs/adr/README.md).

---

## 1. System Overview and Trust Boundaries

**Maus Home Server** enforces strict separation across **four privilege tiers** to run [OpenMausBot](https://github.com/milind-soni/OpenMausBot) safely on a shared Debian 13 home server:

1. **Physical Host (Debian 13 x86_64)**: Runs only the QEMU/KVM hypervisor (`libvirtd`), `nftables` isolation (`inet maus_guard`), lifecycle/backup `systemd` units, and private edge termination (SSH tunnel or Tailscale Serve). It **never** runs OpenMausBot directly or shares host sockets/directories into the VM.
2. **Isolated Guest VM (`maus`, `192.168.247.10`)**: Minimal Debian 13 VM (`cloud-init`, UEFI OVMF + `q35`) with separated `system.qcow2` (30 GiB) and LUKS2-encrypted `data.qcow2` (50 GiB). Administrative user `mausadmin` has passwordless `sudo` strictly via the installer-generated SSH key in `/var/lib/maus-homeserver/ssh/guest_ed25519`.
3. **Rootless Container Runtime (`omb`)**: Unprivileged user with **no `sudo`** running rootless Podman 5.4 (`UserNS=keep-id`) and Quadlet service `openmausbot.service` pinned to an immutable `@sha256:...` OCI digest.
4. **Ephemeral Desktop Containers (`trycua/xfce-cua`)**: Launched on demand by `openmausbot` via `/run/user/1001/podman/podman.sock` (never mounted inside the desktops themselves and never `--privileged`), capped at `2 GiB` RAM, `2 vCPU`, and `1` active instance by default.

### 1.1 High-Level Architecture Diagram

```mermaid
flowchart TB
    subgraph ClientZone["Authorized Client Zone"]
        Client["Browser or OpenMausBot App"]
    end

    subgraph HostZone["Physical Host Debian 13 x86_64"]
        Edge["Private Edge (SSH -L or Tailscale Serve 127.0.0.1:18799)"]
        SysdHost["Host systemd (maus-vm, watchdog, backup, tunnel)"]
        NFT["nftables table inet maus_guard (priority -10)"]
        Libvirt["libvirt + QEMU/KVM (Q35 + UEFI OVMF)"]
        Restic["Restic pull-only (/var/lib/maus-homeserver/backups/restic)"]
        FHS["Host FHS State (/etc, /var/lib, /var/cache, /var/log)"]
    end

    subgraph VMZone["Isolated VM (maus · 192.168.247.10)"]
        Caddy["Single Caddy TLS (127.0.0.1:8443 and :8080)"]
        LUKS["LUKS2 + ext4 (/var/lib/maus-data · virtio-MAUS_DATA)"]
        Swap["Ephemeral encrypted swap (/dev/urandom)"]
        subgraph OmbNS["Rootless Podman Namespace (user omb, no sudo)"]
            OMB["openmausbot.service Quadlet (127.0.0.1:8799)"]
            Desk["Private XFCE Desktop (trycua/xfce-cua · 2 GiB / 2 vCPU)"]
        end
    end

    Internet["Public Internet (AI Providers and Websites)"]

    Client -->|"Private HTTPS"| Edge
    Edge -->|"Loopback SSH tunnel"| Caddy
    Caddy -->|"X-Forwarded-Proto + For"| OMB
    OMB -->|"podman.socket"| Desk
    OMB --> LUKS
    OMB -.->|"Allowed by inet maus_guard"| Internet
    Restic -->|"SSH mausadmin pull tar"| LUKS
    SysdHost --> NFT
    SysdHost --> Libvirt
    SysdHost --> Restic
    SysdHost --> FHS
    Libvirt --> VMZone
    NFT -.->|"Drops LAN, VPN, host, and metadata"| VMZone
```

---

## 2. Components and Module Responsibilities

### 2.1 Component Diagram

```mermaid
flowchart LR
    CLI["install.sh / uninstall.sh / mausctl"] --> LibCommon["scripts/lib/common.sh"]
    CLI --> LibCfg["scripts/lib/config.sh"]
    CLI --> LibState["scripts/lib/state.py"]
    CLI --> LibRender["scripts/lib/render.py"]

    CLI --> HostOps["Host & VM Lifecycle (preflight, resume, vm-start, vm-stop, guard-watchdog)"]
    CLI --> NetOps["Access & Tunnels (tunnel, tunnel-loopback, connect, cert, tailscale-setup)"]
    CLI --> DataOps["Backups & Diagnostics (backup, restore, status, doctor, diag-export)"]

    HostOps --> Templates["Templates (templates/*.tmpl) & Refs (config/*)"]
    LibRender --> Templates

    Resume["scripts/resume.sh"] -->|"SSH + stdin install"| GuestBoot["scripts/guest-bootstrap.sh"]
    Resume -->|"SSH + stdin install"| GuestMaint["scripts/guest-maintenance.sh"]
    GuestMaint --> GuestUpd["scripts/guest-update.sh + scripts/release-select.py"]
    CLI --> GuestExtras["unlock-data.sh / install-desktop-tools.sh / desktop-tools.sh"]
```

### 2.2 Responsibility Inventory

| Component | Primary Responsibility | Execution Context |
|---|---|---|
| `install.sh` | Idempotent master installer (`--check`, `--plan`, `--apply`); deploys runtime to FHS, installs host deps, generates SSH key, downloads & SHA-512 verifies Debian 13, creates separated QCOW2 disks, builds `seed.iso`, loads `inet maus_guard`, defines UEFI VM, and runs `resume.sh`. | Host |
| `uninstall.sh` | Manifest-driven uninstaller (`/etc/maus-homeserver/manifest.json`) supporting `--plan`, `--keep-data`, `--purge-data`, and `--remove-packages`. | Host |
| `scripts/lib/common.sh` | Exports FHS paths (`MAUS_*`), `MAUS_ROOT_PREFIX` test sandboxing, `maus_as_root`, `maus_redact`, `maus_acquire_lock`, `maus_atomic_write`, input validators, and directory setup. | Host |
| `scripts/lib/config.sh` | Allowlisted `KEY=VALUE` parser without `eval`/`source`; sets defaults, rejects unknown keys, and validates `/24` IPv4 math, ports, paths, and limits. | Host |
| `scripts/lib/state.py` | Atomic state machine (`state.json`, 15 phases) and persistent manifest (`manifest.json`) via `mkstemp` + `os.replace`. | Host |
| `scripts/lib/render.py` | Strict `{{VAR}}` template renderer, `Caddyfile` builder (`ssh` / `tailscale`), and NoCloud `cloud-init` generator (`user-data`, `meta-data`, `network-config`). | Host |
| `scripts/preflight.sh` | Read-only host check for Debian 13, `x86_64`, `/dev/kvm`, CPU/RAM/disk, and IPv4 route conflicts (safely reusing own manifest-declared bridge/VM). | Host |
| `scripts/resume.sh` | Resumes `vm_boot` through `complete`: waits for SSH + `cloud-init`, uploads guest scripts, invokes bootstrap/maintenance, initializes Restic, and applies HTTPS access mode. | Host |
| `scripts/vm-start` / `scripts/vm-stop` | Fail-closed VM start (validates/loads `inet maus_guard` before `virsh start`) and graceful ACPI shutdown with timeout and explicit `--force`. | Host (`maus-vm.service`) |
| `scripts/guard-watchdog.sh` | 2-minute timer (`maus-guard-watchdog.timer`) that restores `inet maus_guard` if missing or suspends/destroys the VM immediately. | Host |
| `scripts/guest-bootstrap.sh` | Installs guest packages, ephemeral encrypted swap, LUKS2 `data.qcow2`, unprivileged `omb` (no `sudo`), `podman-remote` (SHA-256), `config.json`, `server.env`, `@sha256` image, and Quadlet unit. | Guest (`root`) |
| `scripts/guest-maintenance.sh` | Validates and starts `/etc/caddy/Caddyfile`, verifies internal CA & `/api/health`, bounds `journald`, configures `unattended-upgrades`, and installs `maus-update.service`/`.timer`. | Guest (`root`) |
| `scripts/guest-update.sh` & `scripts/release-select.py` | Selects eligible stable release (`48h` cooldown, no downgrades), defers if desktops are active, blocks `root` images, creates local SQLite+tar backup, swaps digest, and rolls back automatically if `/api/health` fails. | Guest (`omb`) |
| `scripts/unlock-data.sh` | Unlocks `virtio-MAUS_DATA` under `strict` profile and restarts `openmausbot.service` + `caddy`. | Guest (`root`) |
| `scripts/backup.sh` & `scripts/restore.sh` | Pull-only encrypted Restic backup over SSH (`quiesce` or `online`), retention pruning, 5% integrity verification, and staged restore with pre-restore preservation. | Host |
| `scripts/tailscale-setup.sh`, `tunnel.sh`, `tunnel-loopback.sh`, `connect.sh`, `cert.sh` | Private HTTPS access management: Tailscale Serve to `:18799`, loopback SSH forwarding, and public Caddy CA export. | Host / Client |
| `scripts/mausctl`, `status.sh`, `doctor.sh`, `diag-export.sh`, `guest.sh`, `update.sh`, `desktop-tools.sh`, `install-desktop-tools.sh` | Unified CLI `/usr/local/bin/mausctl` for diagnostics, serial console, pairing, desktop app profiles, and redacted diagnostic export. | Host |
| `scripts/package-release.sh` | Runs `tests/test_static_security.py --audit-only` and creates reproducible `git archive HEAD` `.zip` + `.sha256` packages. | Development |

---

## 3. Lifecycle, State Machine, and Sequences

### 3.1 Resumable Installation State Machine (`scripts/lib/state.py`)

Each phase is recorded atomically in `/var/lib/maus-homeserver/state.json`. After `Ctrl+C` or SSH loss, running `./install.sh --apply` or `scripts/resume.sh` skips finished phases while preserving SSH keys and `data.qcow2`.

```mermaid
stateDiagram-v2
    [*] --> preflight
    preflight --> packages
    packages --> ssh_key
    ssh_key --> image
    image --> disks
    disks --> seed
    seed --> firewall
    firewall --> network
    network --> vm_define
    vm_define --> vm_boot
    vm_boot --> guest_bootstrap
    guest_bootstrap --> guest_maintenance
    guest_maintenance --> backup_init
    backup_init --> access_setup
    access_setup --> complete
    complete --> [*]

    vm_boot --> failed_state : Error or interruption
    guest_bootstrap --> failed_state : Error or interruption
    failed_state --> vm_boot : Resume via install.sh --apply
```

### 3.2 HTTPS Request Flow and Pull-Only Backup Sequence

```mermaid
sequenceDiagram
    autonumber
    actor Admin as Authorized User
    participant Edge as Tailscale Serve / Client SSH
    participant Tunnel as Host SSH Tunnel (127.0.0.1:18799)
    participant Caddy as Guest Caddy (127.0.0.1:8443 or :8080)
    participant OMB as OpenMausBot (127.0.0.1:8799)
    participant Restic as Host Restic (pull-only)

    Note over Admin,OMB: Flow 1: Web UI / App Request
    Admin->>Edge: HTTPS request (pair or authenticated session)
    Edge->>Tunnel: Forward on host loopback
    Tunnel->>Caddy: Forward into VM loopback
    Caddy->>Caddy: Enforce allowed Host and block /hooks/* if ENABLE_WEBHOOKS=0
    Caddy->>OMB: Proxy HTTP + X-Forwarded-Proto https + X-Forwarded-For
    OMB-->>Admin: Unbuffered HTML / API / WebSocket response

    Note over Restic,OMB: Flow 2: Daily Encrypted Backup (maus-backup.timer)
    Restic->>OMB: SSH mausadmin systemctl --user stop openmausbot (quiesce)
    Restic->>OMB: SSH mausadmin sudo tar -cf - /var/lib/maus-data/openmausbot
    OMB-->>Restic: Encrypted tar stream over SSH stdout
    Restic->>Restic: Encrypt into local repo + forget/prune + check 5%
    Restic->>OMB: SSH mausadmin systemctl --user start openmausbot
```

---

## 4. Data Flow and Network Isolation

```mermaid
flowchart LR
    Conf["maus-homeserver.conf (no secrets)"] -->|"Copied at provisioning"| GuestConf["/etc/maus-homeserver/maus-homeserver.conf inside VM"]
    KeyHost["/var/lib/maus-homeserver/ssh/guest_ed25519"] -->|"SSH auth only"| GuestAdmin["mausadmin in VM"]
    KeyLuks["/etc/maus-keys/data.key (0400 in VM)"] -->|"LUKS2 unlock"| DataVol["/var/lib/maus-data/openmausbot"]
    KeyRestic["/var/lib/maus-homeserver/restic-password (host only)"] -->|"Repo encryption"| ResticRepo["Local Restic repository"]

    VMNet["VM 192.168.247.10 (virbr-maus)"] -->|"UDP 67/68 and DNS 53"| GW["Virtual Gateway 192.168.247.1"]
    VMNet -->|"Allowed HTTP/HTTPS egress"| Wan["Public Internet"]
    VMNet -.->|"DROP inet maus_guard"| Blocked["LAN, RFC1918, CGNAT, 169.254.0.0/16, host local, VPN, IPv6"]
```

---

## 5. Physical Deployment and Storage Mapping

```mermaid
flowchart TB
    subgraph HostFS["Debian 13 Host (FHS Paths)"]
        Bin["/usr/local/bin/mausctl + /usr/local/sbin/maus-*"]
        Libexec["/usr/local/libexec/maus-homeserver/"]
        Etc["/etc/maus-homeserver/ (conf, manifest, nft, network.xml)"]
        VarLib["/var/lib/maus-homeserver/ (state.json, ssh/, restic/)"]
        Imgs["/var/lib/libvirt/images/maus/ (system.qcow2, data.qcow2, seed.iso)"]
        Logs["/var/log/maus-homeserver/ (maus-homeserver.log, vm-console.log)"]
    end

    subgraph QEMU["QEMU/KVM (Q35 · UEFI OVMF · 2 vCPU · 3584 MiB)"]
        SysBlk["vda -> / (system.qcow2 · 30 GiB)"]
        DataBlk["virtio-MAUS_DATA -> LUKS2 -> /var/lib/maus-data (data.qcow2 · 50 GiB)"]
        SeedBlk["vdc -> NoCloud seed.iso (read-only)"]
        SwapFile["/swap-maus -> aes-xts-plain64 /dev/urandom (2048 MiB)"]
    end

    subgraph GuestUser["User omb (UID 1001 · no sudo · lingering)"]
        Quad["~/.config/containers/systemd/openmausbot.container"]
        Sock["/run/user/1001/podman/podman.sock"]
        OMBVol["/var/lib/maus-data/openmausbot -> /home/maus/.openmausbot"]
        EnvVol["/var/lib/maus-data/.env (OMB_OFF_THE_GRID=1)"]
        CuaVol["XFCE Desktop cua -> /home/cua/workspace"]
    end

    Imgs --> QEMU
    DataBlk --> OMBVol
    Quad --> Sock
```

---

## 6. Data Model and Persistence

```mermaid
erDiagram
    MAUS_CONF ||--o{ MANIFEST_JSON : "configures"
    MAUS_CONF ||--o{ STATE_JSON : "guides phases"
    MANIFEST_JSON ||--|| SYSTEM_QCOW2 : "tracks system_disk"
    MANIFEST_JSON ||--|| DATA_QCOW2_LUKS2 : "tracks data_disk"
    MANIFEST_JSON ||--|| RESTIC_REPO : "tracks backup_repo"

    DATA_QCOW2_LUKS2 ||--|| OPENMAUSBOT_DATA : "stores /openmausbot"
    DATA_QCOW2_LUKS2 ||--o{ UPDATE_STATE : "stores /.maus-maintenance"
    OPENMAUSBOT_DATA ||--o{ DESKTOP_WORKSPACE : "per-bot workspace"
    OPENMAUSBOT_DATA }o--|| RESTIC_REPO : "encrypted tar snapshot"
    RESTIC_REPO ||--|| LAST_BACKUP_JSON : "records status"

    MAUS_CONF {
        string VM_NAME
        int VM_MEMORY_MIB
        string VM_SUBNET
        string ACCESS_MODE
        string ENCRYPTION_PROFILE
    }
    STATE_JSON {
        int schema_version
        array completed_phases
        string current_phase
        string last_error
        string updated_at
    }
    MANIFEST_JSON {
        int schema_version
        string version
        string vm_name
        array installed_packages
        array units
        array paths
    }
    DATA_QCOW2_LUKS2 {
        string serial_id
        string cipher
        string pbkdf
        string mount_point
    }
    LAST_BACKUP_JSON {
        string timestamp
        string status
        string snapshot
        string repo
    }
```

---

## 7. Internal Contracts, Endpoints, and Schemas

### 7.1 HTTP Endpoints Inside the VM (`127.0.0.1`)

| Service | Address | Contract / Behavior |
|---|---|---|
| OpenMausBot Server | `http://127.0.0.1:8799` | Web panel, API, and WebSockets. `GET /api/health` returns JSON containing `"app":"openmausbot"`. |
| OpenMausBot Webhooks | `http://127.0.0.1:8800` | `/hooks/*` endpoint. Returns `HTTP 404` from Caddy unless `ENABLE_WEBHOOKS=1`. |
| Caddy TLS (SSH mode) | `https://127.0.0.1:8443` | Internal Caddy CA (`tls internal`, TLS 1.2/1.3). Forces `X-Forwarded-Proto https` so pairing is enforced. |
| Caddy Tailscale (`tailscale` mode) | `127.0.0.1:8080` (`:8080` + `bind 127.0.0.1`) | Serves only `Host: <TAILSCALE_FQDN>`; any other `Host` returns `421 Misdirected Request`. |
| Host Tunnel | `127.0.0.1:${HOST_TUNNEL_PORT}` (def. `18799`) | Loopback SSH `-L` forward maintained by `tunnel.sh` (to `:8443`) or `maus-tunnel.service` (to `:8080`). |

### 7.2 Python Library CLI Contracts

- **`scripts/lib/state.py`**:
  - `phase-start|phase-done|phase-check --file <state.json> --phase <PHASE>`
  - `phase-fail --file <state.json> --phase <PHASE> --error <MSG>`
  - `manifest-update --file <manifest.json> [--set K=V]... [--add-unique K=V]...`
  - `manifest-get --file <manifest.json> --key <KEY>`
- **`scripts/lib/render.py`**:
  - `template --template <FILE> --out <FILE> [--var K=V]...`
  - `caddyfile --template <FILE> --out <FILE> --port <N> --webhooks 0|1 --access-mode ssh|tailscale [--tailscale-fqdn HOST]`
  - `cloud-init --out-dir <DIR> --hostname <NAME> --ssh-pub-key-file <PUB> --mac <MAC> [--instance-id ID]`
- **`scripts/release-select.py`**:
  - Reads GitHub Releases JSON from `stdin` and accepts `<current_tag> [--cooldown-hours 48] [--fast-track TAG]`, printing the highest eligible semver `vX.Y.Z` tag or an empty string.

---

## 8. Pinned Internal and External Dependencies

| Layer | Dependency | Version / Pinning | Verification Mechanism |
|---|---|---|---|
| Host OS packages | `qemu-system-x86`, `ovmf`, `libvirt-daemon-system`, `virtinst`, `cloud-image-utils`, `nftables`, `restic`, `jq`, `python3`, `curl` | Debian 13 (`trixie`) | Debian APT archive signatures |
| Base VM image | `debian-13-genericcloud-amd64-20261209-2687.qcow2` | Build `20261209-2687` | `SHA512SUMS` + pinned `DEBIAN_IMAGE_SHA512` |
| Guest OS packages | `podman` (5.4.x), `caddy` (2.6.x), `cryptsetup`, `uidmap`, `slirp4netns`, `passt`, `fuse-overlayfs`, `qemu-guest-agent`, `sqlite3`, `unattended-upgrades` | Debian 13 (`trixie`) | Debian APT archive signatures |
| Remote container CLI | `podman-remote-static-linux_amd64.tar.gz` | `v5.8.3` | Pinned SHA-256 checksum in `guest-bootstrap.sh` |
| Primary application | `ghcr.io/milind-soni/openmausbot` | Initial tag `v0.1.201` pinned to `@sha256:...` | Immutable OCI digest + non-root guard |
| Private desktop | `trycua/xfce-cua` | Managed by OpenMausBot | Rootless under `omb`, never `--privileged` |

---

## 9. Cross-References

- Architecture Decision Records: [docs/adr/README.md](docs/adr/README.md)
- Full configuration reference: [docs/configuracion.md](docs/configuracion.md)
- Threat model & security audit: [docs/modelo-amenazas.md](docs/modelo-amenazas.md) · [docs/seguridad.md](docs/seguridad.md)
- Spanish architecture version: [docs/es/ARCHITECTURE.md](docs/es/ARCHITECTURE.md)
