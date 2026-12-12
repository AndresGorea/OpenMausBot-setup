# Arquitectura Técnica — Maus Home Server

Documento técnico de referencia para comprender el diseño interno, las fronteras de confianza, los flujos de datos, los contratos y el ciclo de vida de **Maus Home Server** sin necesidad de leer todo el código fuente desde cero.

> [!NOTE]
> Las decisiones arquitectónicas concretas y sus alternativas evaluadas se registran formalmente en los registros de decisión de arquitectura ([docs/adr/README.md](docs/adr/README.md)).

---

## 1. Visión general y fronteras de confianza

**Maus Home Server** aplica separación estricta entre **cuatro niveles de privilegio** para ejecutar [OpenMausBot](https://github.com/milind-soni/OpenMausBot) sobre un servidor físico Debian 13 compartido:

1. **Anfitrión físico (Debian 13 x86_64)**: aloja únicamente el hipervisor KVM/QEMU (`libvirtd`), el firewall `nftables` (`inet maus_guard`), las unidades `systemd` de ciclo de vida/respaldo y la terminación de acceso privado (túnel SSH o Tailscale Serve). **Nunca** instala OpenMausBot ni comparte sockets/carpetas locales hacia la VM.
2. **Invitado virtualizado (`maus`, `192.168.247.10`)**: máquina virtual Debian 13 (`cloud-init`, firmware UEFI OVMF + máquina `q35`) con disco de sistema separado (`system.qcow2`, 30 GiB) y disco persistente cifrado LUKS2 (`data.qcow2`, 50 GiB). El usuario administrativo `mausadmin` posee `sudo` sin contraseña solo desde la clave SSH generada en `/var/lib/maus-homeserver/ssh/guest_ed25519`.
3. **Motor de contenedores rootless (usuario `omb`)**: usuario sin privilegios y **sin `sudo`** que ejecuta Podman 5.4 rootless (`UserNS=keep-id`) y la unidad Quadlet `openmausbot.service` con digest fijado (`@sha256:...`).
4. **Contenedores efímeros de escritorio (`trycua/xfce-cua`)**: iniciados bajo demanda por `openmausbot` a través de `/run/user/1001/podman/podman.sock` (nunca expuestos hacia el interior de los propios escritorios ni con `--privileged`), acotados a `2 GiB` / `2 vCPU` y un máximo de `1` instancia simultánea por defecto.

### 1.1 Diagrama de arquitectura general

```mermaid
flowchart TB
    subgraph ClientZone["Zona Cliente Autorizado"]
        Client["Navegador o App OpenMausBot"]
    end

    subgraph HostZone["Anfitrión Debian 13 x86_64"]
        Edge["Acceso Privado (SSH -L o Tailscale Serve 127.0.0.1:18799)"]
        SysdHost["systemd Host (maus-vm, watchdog, backup, tunnel)"]
        NFT["nftables tabla inet maus_guard (prioridad -10)"]
        Libvirt["libvirt + QEMU/KVM (Q35 + UEFI OVMF)"]
        Restic["Restic pull-only (/var/lib/maus-homeserver/backups/restic)"]
        FHS["Estado FHS (/etc, /var/lib, /var/cache, /var/log)"]
    end

    subgraph VMZone["Máquina Virtual Aislada (maus · 192.168.247.10)"]
        Caddy["Caddy TLS único (127.0.0.1:8443 y :8080)"]
        LUKS["LUKS2 + ext4 (/var/lib/maus-data · virtio-MAUS_DATA)"]
        Swap["Swap cifrada efímera (/dev/urandom)"]
        subgraph OmbNS["Espacio Podman rootless (usuario omb sin sudo)"]
            OMB["openmausbot.service Quadlet (127.0.0.1:8799)"]
            Desk["Escritorio XFCE (trycua/xfce-cua · 2 GiB / 2 vCPU)"]
        end
    end

    Internet["Internet Público (Proveedores IA y sitios web)"]

    Client -->|"HTTPS privado"| Edge
    Edge -->|"Túnel SSH loopback"| Caddy
    Caddy -->|"X-Forwarded-Proto + For"| OMB
    OMB -->|"podman.socket"| Desk
    OMB --> LUKS
    OMB -.->|"Permitido por inet maus_guard"| Internet
    Restic -->|"SSH mausadmin pull tar"| LUKS
    SysdHost --> NFT
    SysdHost --> Libvirt
    SysdHost --> Restic
    SysdHost --> FHS
    Libvirt --> VMZone
    NFT -.->|"Bloquea LAN, VPN, host y metadatos"| VMZone
```

---

## 2. Componentes y módulos principales

### 2.1 Diagrama de componentes

```mermaid
flowchart LR
    CLI["install.sh / uninstall.sh / mausctl"] --> LibCommon["scripts/lib/common.sh"]
    CLI --> LibCfg["scripts/lib/config.sh"]
    CLI --> LibState["scripts/lib/state.py"]
    CLI --> LibRender["scripts/lib/render.py"]

    CLI --> HostOps["Ciclo VM y Host (preflight, resume, vm-start, vm-stop, guard-watchdog)"]
    CLI --> NetOps["Red y Acceso (tunnel, tunnel-loopback, connect, cert, tailscale-setup)"]
    CLI --> DataOps["Respaldo y Diagnóstico (backup, restore, status, doctor, diag-export)"]

    HostOps --> Templates["Plantillas (templates/*.tmpl) y Configs (config/*)"]
    LibRender --> Templates

    Resume["scripts/resume.sh"] -->|"SSH + scp"| GuestBoot["scripts/guest-bootstrap.sh"]
    Resume -->|"SSH + scp"| GuestMaint["scripts/guest-maintenance.sh"]
    GuestMaint --> GuestUpd["scripts/guest-update.sh + scripts/release-select.py"]
    CLI --> GuestExtras["unlock-data.sh / install-desktop-tools.sh / desktop-tools.sh"]
```

### 2.2 Inventario de responsabilidades por archivo

| Componente | Responsabilidad principal | Dónde se ejecuta |
|---|---|---|
| `install.sh` | Instalador maestro idempotente (`--check`, `--plan`, `--apply`); instala runtime en FHS, paquetes, clave SSH, imagen Debian verificada por SHA-512, discos, `seed.iso`, firewall, red y VM UEFI. | Anfitrión |
| `uninstall.sh` | Desinstalador guiado por `/etc/maus-homeserver/manifest.json` con modos `--plan`, `--keep-data`, `--purge-data` y `--remove-packages`. | Anfitrión |
| `scripts/lib/common.sh` | Define rutas FHS (`MAUS_*`), `MAUS_ROOT_PREFIX` para sandbox de pruebas, `maus_as_root`, `maus_redact`, `maus_acquire_lock`, `maus_atomic_write`, validadores de entradas y creación segura de directorios. | Anfitrión |
| `scripts/lib/config.sh` | Cargador `CLAVE=VALOR` sin `eval` ni `source` directo; aplica valores por defecto, rechaza claves desconocidas y valida coherencia IPv4 (`/24`), puertos, rutas y límites. | Anfitrión |
| `scripts/lib/state.py` | Máquina de estados atómica (`state.json`, 15 fases) e inventario persistente (`manifest.json`) mediante `mkstemp` + `os.replace`. | Anfitrión |
| `scripts/lib/render.py` | Sustitución estricta de plantillas `{{VAR}}`, generación de `Caddyfile` (`ssh` / `tailscale`) y artefactos NoCloud `cloud-init` (`user-data`, `meta-data`, `network-config`). | Anfitrión |
| `scripts/preflight.sh` | Validación de solo lectura de Debian 13, `x86_64`, `/dev/kvm`, CPU/RAM/disco y colisiones de rutas IPv4 (reutilizando la red propia si ya existe en el manifiesto). | Anfitrión |
| `scripts/resume.sh` | Orquesta las fases desde `vm_boot` hasta `complete`: espera SSH y `cloud-init`, transfiere scripts al invitado y ejecuta bootstrap, mantenimiento, init de backup y acceso. | Anfitrión |
| `scripts/vm-start` / `scripts/vm-stop` | Arranque fail-closed (valida/carga `inet maus_guard` antes de `virsh start`) y apagado ACPI ordenado con espera y `--force` explícito. | Anfitrión (`maus-vm.service`) |
| `scripts/guard-watchdog.sh` | Timer cada 2 min (`maus-guard-watchdog.timer`) que restaura `inet maus_guard` si desaparece o suspende/destruye la VM de inmediato (fail-closed). | Anfitrión |
| `scripts/guest-bootstrap.sh` | Aprovisiona paquetes en la VM, swap cifrada efímera, disco LUKS2 `data.qcow2`, usuario `omb` sin `sudo`, `podman-remote` (SHA-256), `config.json`, `server.env`, imagen `@sha256` y Quadlet. | Invitado (`root`) |
| `scripts/guest-maintenance.sh` | Valida e instala `/etc/caddy/Caddyfile`, verifica CA TLS interna y `/api/health`, acota `journald`, habilita `unattended-upgrades` y crea `maus-update.service`/`.timer`. | Invitado (`root`) |
| `scripts/guest-update.sh` y `scripts/release-select.py` | Selecciona release estable (`cooldown` 48 h, sin downgrades), pausa si hay escritorios activos, verifica digest y usuario no-root en nueva imagen, hace respaldo local, aplica y revierte ante fallo de salud. | Invitado (`omb`) |
| `scripts/unlock-data.sh` | Desbloquea `virtio-MAUS_DATA` en perfil `strict` y reinicia `openmausbot.service` + `caddy`. | Invitado (`root`) |
| `scripts/backup.sh` y `scripts/restore.sh` | Respaldo pull-only Restic cifrado vía `tar` sobre SSH (opcionalmente con `quiesce`), retención diaria/semanal/mensual y restauración con copia de seguridad previa. | Anfitrión |
| `scripts/tailscale-setup.sh`, `tunnel.sh`, `tunnel-loopback.sh`, `connect.sh`, `cert.sh` | Gestión de acceso privado HTTPS: Tailscale Serve hacia `:18799`, túnel SSH en loopback y exportación de la CA pública de Caddy. | Anfitrión / Cliente |
| `scripts/mausctl`, `status.sh`, `doctor.sh`, `diag-export.sh`, `guest.sh`, `update.sh`, `desktop-tools.sh`, `install-desktop-tools.sh` | CLI unificado en `/usr/local/bin/mausctl` para diagnóstico, consola serie, emparejamiento, perfiles de escritorio y exportación sanitizada. | Anfitrión |
| `scripts/package-release.sh` | Ejecuta `tests/test_static_security.py --audit-only` y empaqueta `git archive HEAD` con timestamps reproducibles en `.zip` + `.sha256`. | Desarrollo |

---

## 3. Ciclo de vida, máquina de estados y secuencias

### 3.1 Fases de instalación y reanudación (`scripts/lib/state.py`)

El instalador registra cada avance de forma atómica en `/var/lib/maus-homeserver/state.json`. Si se interrumpe (`Ctrl+C`, pérdida de SSH o error transitorio), `./install.sh --apply` o `scripts/resume.sh` omiten las fases ya marcadas como completadas y preservan claves SSH y `data.qcow2`.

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

    vm_boot --> error_estado : Error o interrupción
    guest_bootstrap --> error_estado : Error o interrupción
    error_estado --> vm_boot : Reanudar con install.sh --apply
```

### 3.2 Secuencia de acceso HTTPS y backup pull-only

```mermaid
sequenceDiagram
    autonumber
    actor Admin as Usuario Autorizado
    participant TS as Tailscale Serve / Cliente SSH
    participant Tunnel as Túnel SSH Host (127.0.0.1:18799)
    participant Caddy as Caddy VM (127.0.0.1:8443 o :8080)
    participant OMB as OpenMausBot (127.0.0.1:8799)
    participant Restic as Restic Host (pull-only)

    Note over Admin,OMB: Flujo 1: Petición Web / App OpenMausBot
    Admin->>TS: Solicitud HTTPS (pair o sesión)
    TS->>Tunnel: Reenvío en loopback anfitrión
    Tunnel->>Caddy: Tráfico reenviado a VM 127.0.0.1
    Caddy->>Caddy: Verifica Host permitido y bloquea /hooks/* si ENABLE_WEBHOOKS=0
    Caddy->>OMB: Proxy HTTP + X-Forwarded-Proto https + X-Forwarded-For
    OMB-->>Admin: Respuesta HTML/API/WebSocket sin buffering

    Note over Restic,OMB: Flujo 2: Backup diario cifrado (maus-backup.timer)
    Restic->>OMB: SSH mausadmin systemctl --user stop openmausbot (modo quiesce)
    Restic->>OMB: SSH mausadmin sudo tar -cf - /var/lib/maus-data/openmausbot
    OMB-->>Restic: Flujo tar cifrado por SSH stdin
    Restic->>Restic: Cifrado en repositorio local + forget/prune + check 5%
    Restic->>OMB: SSH mausadmin systemctl --user start openmausbot
```

---

## 4. Flujo de datos y aislamiento de red

```mermaid
flowchart LR
    Conf["maus-homeserver.conf (sin secretos)"] -->|"Copia en provisioning"| GuestConf["/etc/maus-homeserver/maus-homeserver.conf en VM"]
    KeyHost["/var/lib/maus-homeserver/ssh/guest_ed25519"] -->|"Solo auth SSH"| GuestAdmin["mausadmin en VM"]
    KeyLuks["/etc/maus-keys/data.key (0400 en VM)"] -->|"Desbloqueo LUKS2"| DataVol["/var/lib/maus-data/openmausbot"]
    KeyRestic["/var/lib/maus-homeserver/restic-password (solo anfitrión)"] -->|"Cifrado repo"| ResticRepo["Repositorio Restic local"]

    VMNet["VM 192.168.247.10 (virbr-maus)"] -->|"UDP 67/68 y DNS 53"| GW["Gateway 192.168.247.1"]
    VMNet -->|"Salida HTTP/HTTPS permitida"| Wan["Internet Público"]
    VMNet -.->|"DROP inet maus_guard"| Blocked["LAN, RFC1918, CGNAT, 169.254.0.0/16, host local, VPN, IPv6"]
```

---

## 5. Despliegue físico y mapeo de almacenamiento

```mermaid
flowchart TB
    subgraph HostFS["Anfitrión Debian 13 (Rutas FHS)"]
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
        SeedBlk["vdc -> NoCloud seed.iso (solo lectura)"]
        SwapFile["/swap-maus -> aes-xts-plain64 /dev/urandom (2048 MiB)"]
    end

    subgraph GuestUser["Usuario omb (UID 1001 · sin sudo · lingering)"]
        Quad["~/.config/containers/systemd/openmausbot.container"]
        Sock["/run/user/1001/podman/podman.sock"]
        OMBVol["/var/lib/maus-data/openmausbot -> /home/maus/.openmausbot"]
        EnvVol["/var/lib/maus-data/.env (OMB_OFF_THE_GRID=1)"]
        CuaVol["Escritorio cua -> /home/cua/workspace"]
    end

    Imgs --> QEMU
    DataBlk --> OMBVol
    Quad --> Sock
```

---

## 6. Modelo de datos y persistencia

```mermaid
erDiagram
    MAUS_CONF ||--o{ MANIFEST_JSON : "parametriza"
    MAUS_CONF ||--o{ STATE_JSON : "guía fases"
    MANIFEST_JSON ||--|| SYSTEM_QCOW2 : "registra system_disk"
    MANIFEST_JSON ||--|| DATA_QCOW2_LUKS2 : "registra data_disk"
    MANIFEST_JSON ||--|| RESTIC_REPO : "registra backup_repo"

    DATA_QCOW2_LUKS2 ||--|| OPENMAUSBOT_DATA : "contiene /openmausbot"
    DATA_QCOW2_LUKS2 ||--o{ UPDATE_STATE : "contiene /.maus-maintenance"
    OPENMAUSBOT_DATA ||--o{ DESKTOP_WORKSPACE : "workspace por bot"
    OPENMAUSBOT_DATA }o--|| RESTIC_REPO : "snapshot tar cifrado"
    RESTIC_REPO ||--|| LAST_BACKUP_JSON : "reporta estado"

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

## 7. Contratos internos, endpoints y esquemas

### 7.1 Endpoints HTTP dentro de la VM (`127.0.0.1`)

| Servicio | Dirección | Contrato / Comportamiento |
|---|---|---|
| OpenMausBot Server | `http://127.0.0.1:8799` | Panel web, API y WebSockets. `GET /api/health` devuelve JSON con `"app":"openmausbot"` cuando está sano. |
| OpenMausBot Webhooks | `http://127.0.0.1:8800` | Receptor `/hooks/*`. Bloqueado con `HTTP 404` por Caddy salvo `ENABLE_WEBHOOKS=1`. |
| Caddy TLS (modo SSH) | `https://127.0.0.1:8443` | Certificado interno Caddy (`tls internal`, TLS 1.2/1.3). Fuerza `X-Forwarded-Proto https` para exigir pairing. |
| Caddy Tailscale (modo `tailscale`) | `127.0.0.1:8080` (`:8080` + `bind 127.0.0.1`) | Solo atiende `Host: <TAILSCALE_FQDN>`; cualquier otro `Host` recibe `421 Misdirected Request`. |
| Túnel en anfitrión | `127.0.0.1:${HOST_TUNNEL_PORT}` (def. `18799`) | Reenvío SSH `-L` mantenido por `tunnel.sh` (hacia `:8443`) o `maus-tunnel.service` (`tunnel-loopback.sh` hacia `:8080`). |

### 7.2 Contratos CLI de librerías Python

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
  - Lee JSON de GitHub Releases por `stdin` y recibe `<current_tag> [--cooldown-hours 48] [--fast-track TAG]`; imprime en `stdout` el mayor tag semver `vX.Y.Z` elegible o cadena vacía.

### 7.3 Autenticación y autorización

- **SSH anfitrión → invitado**: solo clave pública Ed25519 dedicada (`0600`) para usuario `mausadmin`; contraseña y acceso `root` por SSH deshabilitados en `cloud-init` (`disable_root: true`, `ssh_pwauth: false`).
- **Usuario de aplicación (`omb`)**: creado con shell `/bin/bash`, UID no privilegiado (`1001`), **sin pertenencia a `sudo`**, verificación explícita durante `guest-bootstrap.sh` (`id -nG omb | grep -qw sudo` aborta).
- **Emparejamiento web OpenMausBot**: el proxy Caddy inyecta `X-Forwarded-Proto: https` (y conserva `X-Forwarded-For` en cada salto) para que OpenMausBot nunca trate conexiones remotas como locales sin pairing; el administrador genera códigos de un solo uso mediante `mausctl pair`.
- **Respaldo Restic**: la contraseña de cifrado (`/var/lib/maus-homeserver/restic-password`, modo `0600`) existe **exclusivamente en el anfitrión**.

---

## 8. Dependencias internas y externas

| Capa | Dependencia | Versión / Anclaje | Mecanismo de verificación |
|---|---|---|---|
| Anfitrión | `qemu-system-x86`, `ovmf`, `libvirt-daemon-system`, `virtinst`, `cloud-image-utils`, `nftables`, `restic`, `jq`, `python3`, `curl` | Repositorios Debian 13 (`trixie`) | Firma APT Debian |
| Imagen base VM | `debian-13-genericcloud-amd64-20261209-2687.qcow2` | Build `20261209-2687` | `SHA512SUMS` + `DEBIAN_IMAGE_SHA512` fijado |
| Invitado OS | `podman` (5.4.x), `caddy` (2.6.x), `cryptsetup`, `uidmap`, `slirp4netns`, `passt`, `fuse-overlayfs`, `qemu-guest-agent`, `sqlite3`, `unattended-upgrades` | Repositorios Debian 13 (`trixie`) | Firma APT Debian |
| CLI contenedores remoto | `podman-remote-static-linux_amd64.tar.gz` | `v5.8.3` | SHA-256 fijado en `guest-bootstrap.sh` |
| Aplicación principal | `ghcr.io/milind-soni/openmausbot` | Tag inicial `v0.1.201` fijado a `@sha256:...` | Digest OCI inmutable + guardia no-root en actualización |
| Escritorio privado | `trycua/xfce-cua` | Gestionado por OpenMausBot | Ejecución rootless bajo `omb` sin `--privileged` |

---

## 9. Referencias cruzadas

- Registro de decisiones arquitectónicas: [docs/adr/README.md](docs/adr/README.md)
- Referencia completa de parámetros y administración: [docs/configuracion.md](docs/configuracion.md)
- Modelo de amenazas y controles: [docs/modelo-amenazas.md](docs/modelo-amenazas.md) · [docs/seguridad.md](docs/seguridad.md)
- Red y firewall: [docs/redes.md](docs/redes.md) · [docs/https.md](docs/https.md) · [docs/tailscale.md](docs/tailscale.md)
- Almacenamiento, cifrado, copias y actualizaciones: [docs/almacenamiento.md](docs/almacenamiento.md) · [docs/cifrado.md](docs/cifrado.md) · [docs/copias-seguridad.md](docs/copias-seguridad.md) · [docs/actualizaciones.md](docs/actualizaciones.md)
