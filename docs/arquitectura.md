> **Language / Idioma:** **English** | [Español](es/arquitectura.md)

# System Architecture Overview

## High-Level View

Maus Home Server enforces strict separation between the **shared physical host** (running only virtualization, network isolation, VM lifecycle, and pull-only encrypted backups) and the **isolated assistant environment** inside the Debian 13 virtual machine.

```mermaid
flowchart LR
    subgraph Host["Physical Debian 13 Host"]
        Sysd["systemd: maus-vm + watchdog + backup + tunnel"]
        NFT["nftables: table inet maus_guard"]
        Libvirt["libvirt / QEMU-KVM (UEFI OVMF + Q35)"]
        Restic["Restic (encrypted pull over SSH)"]
        TS["Optional Tailscale Serve (127.0.0.1:18799)"]
    end

    subgraph Guest["Debian 13 VM (maus · 192.168.247.10)"]
        SysDisk["system.qcow2 (30 GiB · OS & services)"]
        DataDisk["data.qcow2 (50 GiB · LUKS2 + ext4 /var/lib/maus-data)"]
        Caddy["Single Caddy TLS (127.0.0.1:8443 / :8080)"]
        Podman["Rootless Podman Quadlet (user omb, no sudo)"]
        OMB["OpenMausBot (127.0.0.1:8799)"]
        Desk["Private XFCE Desktop (2 GiB / 2 vCPU)"]
    end

    Sysd --> NFT
    Sysd --> Libvirt
    Libvirt --> Guest
    Restic -->|"SSH mausadmin (pull)"| DataDisk
    TS -->|"Loopback SSH tunnel"| Caddy
    Caddy -->|"X-Forwarded-For + Proto"| OMB
    OMB -->|"podman.socket"| Desk
    OMB --> DataDisk
```

## Host vs. Guest Execution Layers

| Layer | Components | Privileges & Location |
|---|---|---|
| **Host** | `qemu-system-x86_64`, `libvirtd`, `nftables` (`inet maus_guard`), `maus-vm.service`, `maus-guard-watchdog.timer`, `maus-backup.timer`, `mausctl`, `restic` | `/etc/maus-homeserver/`, `/var/lib/maus-homeserver/`, `/usr/local/libexec/maus-homeserver/`, `/var/lib/libvirt/images/maus/` |
| **Guest (VM)** | Debian 13 cloud kernel, `cryptsetup` LUKS2, `caddy`, `unattended-upgrades`, `maus-update.timer` | Root inside VM (`mausadmin`, separated from `omb`) |
| **Containers** | `openmausbot` (digest-pinned `ghcr.io/milind-soni/openmausbot@sha256:...`), `trycua/xfce-cua` desktops | Unprivileged user `omb` (rootless Podman, no `sudo`) |

## Extended Technical Reference

For all 7 Mermaid diagrams (components, 15-phase installation state machine, HTTPS/backup sequences, data flow, physical deployment, and persistence ER model), internal CLI/HTTP contracts, and pinned dependencies, see [ARCHITECTURE.md](../ARCHITECTURE.md) and [Architecture Decision Records (ADR)](adr/README.md).
