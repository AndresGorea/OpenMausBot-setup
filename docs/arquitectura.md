# Arquitectura del sistema

## Visión general

Maus Home Server separa de manera estricta el **anfitrión físico compartido** (que ejecuta exclusivamente virtualización, aislamiento de red, ciclo de vida de la VM y copias cifradas pull-only) del **entorno aislado del asistente** dentro de la VM Debian 13.

```mermaid
flowchart LR
    subgraph Host["Servidor físico Debian 13 (anfitrión)"]
        Sysd["systemd: maus-vm + watchdog + backup + tunnel"]
        NFT["nftables: tabla inet maus_guard"]
        Libvirt["libvirt / QEMU-KVM (UEFI OVMF + Q35)"]
        Restic["Restic (pull cifrado sobre SSH)"]
        TS["Tailscale Serve opcional (127.0.0.1:18799)"]
    end

    subgraph Guest["Máquina virtual Debian 13 (maus · 192.168.247.10)"]
        SysDisk["system.qcow2 (30 GiB · SO y servicios)"]
        DataDisk["data.qcow2 (50 GiB · LUKS2 + ext4 /var/lib/maus-data)"]
        Caddy["Caddy TLS único (127.0.0.1:8443 / 8080)"]
        Podman["Podman rootless Quadlet (usuario omb sin sudo)"]
        OMB["OpenMausBot (127.0.0.1:8799)"]
        Desk["Escritorio privado XFCE (2 GiB / 2 vCPU)"]
    end

    Sysd --> NFT
    Sysd --> Libvirt
    Libvirt --> Guest
    Restic -->|"SSH mausadmin (pull)"| DataDisk
    TS -->|"Túnel loopback SSH"| Caddy
    Caddy -->|"X-Forwarded-For + Proto"| OMB
    OMB -->|"podman.socket"| Desk
    OMB --> DataDisk
```

## Qué se ejecuta en el anfitrión vs. dentro de la VM

| Capa | Componentes | Privilegios y ubicación |
|---|---|---|
| **Anfitrión** | `qemu-system-x86_64`, `libvirtd`, `nftables` (`inet maus_guard`), `maus-vm.service`, `maus-guard-watchdog.timer`, `maus-backup.timer`, `mausctl`, `restic` | `/etc/maus-homeserver/`, `/var/lib/maus-homeserver/`, `/usr/local/libexec/maus-homeserver/`, `/var/lib/libvirt/images/maus/` |
| **Invitado (VM)** | Kernel Debian 13 cloud, `cryptsetup` LUKS2, `caddy`, `unattended-upgrades`, `maus-update.timer` | Root dentro de la VM (`mausadmin`, separado de `omb`) |
| **Contenedores** | `openmausbot` (digest fijado `ghcr.io/milind-soni/openmausbot@sha256:...`), escritorios `trycua/xfce-cua` | Usuario sin privilegios `omb` (`Podman` rootless, sin `sudo`) |

## Diferencia entre repositorio e infraestructura instalada

El checkout Git es solo la fuente de instalación y actualización del propio instalador. Al ejecutar `./install.sh --apply`, todos los scripts, plantillas, unidades systemd y configuraciones se instalan en rutas FHS del sistema (`/usr/local/libexec/maus-homeserver`, `/etc/maus-homeserver`, `/usr/local/bin/mausctl`). El sistema instalado sigue arrancando, actualizándose y haciendo backups aunque se mueva o borre el checkout Git.
