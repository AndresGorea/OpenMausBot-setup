# Guía de Configuración y Administración Completa

Referencia exhaustiva de todos los parámetros configurables, variables de entorno, puertos, rutas FHS, unidades `systemd`, registros y comandos de ciclo de vida de **Maus Home Server**.

---

## 1. Modelo de configuración sin `.env` con `eval`

Por seguridad (ver [ADR-0007](adr/0007-fhs-separation-and-manifest-lifecycle.md)), Maus Home Server **no usa `source` ni `eval`** sobre archivos editables de configuración ni requiere un archivo `.env` en el repositorio. En su lugar:

1. Copia el archivo de ejemplo incluido:
   ```bash
   cp config/maus-homeserver.conf.example /tmp/mi-maus.conf
   ```
2. Edita únicamente las claves necesarias y pásalo al instalador:
   ```bash
   ./install.sh --apply --config /tmp/mi-maus.conf
   ```
3. Durante `--apply`, [config.sh](../../scripts/lib/config.sh) valida cada clave mediante lista blanca (`case`) y persiste la configuración efectiva sin secretos en `/etc/maus-homeserver/maus-homeserver.conf` (`0644`), replicándola también dentro de la VM.

> [!IMPORTANT]
> Dentro de la VM, el aprovisionador genera `/var/lib/maus-data/.env` (`0600`, propietario `omb`) con `OMB_OFF_THE_GRID` y `DOCKER_HOST` para Podman rootless. Ese archivo se administra automáticamente y **nunca** debe copiarse al repositorio.

---

## 2. Parámetros de `maus-homeserver.conf` (46 claves)

Todos los parámetros son **opcionales** si se desea la configuración por defecto (excepto `TAILSCALE_FQDN`, que es **obligatorio** cuando `ACCESS_MODE=tailscale`).

### 2.1 Recursos de la máquina virtual

| Parámetro | Tipo | Predeterminado | Valores permitidos | Ejemplo | Implicaciones |
|---|---|---|---|---|---|
| `VM_NAME` | Identificador (`[a-zA-Z0-9._-]`, máx. 63) | `maus` | Identificador válido | `maus` | **Limitación actual**: `guest-bootstrap.sh`, `guest-maintenance.sh` y `unlock-data.sh` comprueban `$(hostname -s) == maus`; mantén `maus` salvo refactor previo. |
| `VM_MEMORY_MIB` | Entero (MiB) | `3584` | `2048`–`65536` | `4096` | RAM asignada a QEMU. En servidores de 8 GiB, superar `4096` puede provocar swap intenso o OOM en el anfitrión. |
| `VM_VCPUS` | Entero | `2` | `1`–`32` | `2` | Núcleos virtuales. En CPU de 4 hilos conviene reservar 2 para la VM y 2 para el anfitrión. |
| `VM_SYSTEM_DISK_GB` | Entero (GiB) | `30` | `15`–`500` | `30` | Disco dinámico `system.qcow2` para SO Debian, Caddy e imágenes Podman. |
| `VM_DATA_DISK_GB` | Entero (GiB) | `50` | `10`–`2000` | `80` | Disco dinámico `data.qcow2` cifrado con LUKS2 para conversaciones, SQLite y workspaces. |
| `VM_SWAP_MIB` | Entero (MiB) | `2048` | `0`–`16384` | `2048` | Archivo `/swap-maus` cifrado efímeramente en cada arranque (`/dev/urandom`). `0` desactiva la swap del invitado. |
| `MIN_HOST_AVAIL_MEM_MIB` | Entero (MiB) | `4096` | Entero positivo | `4096` | Umbral mínimo de `MemAvailable` exigido en `preflight.sh` antes de arrancar una VM nueva. |
| `MIN_HOST_FREE_DISK_GB` | Entero (GiB) | `90` | Entero positivo | `90` | Referencia documental del instalador; además `preflight.sh` exige `(VM_SYSTEM_DISK_GB + VM_DATA_DISK_GB + 10) * 1024` MiB libres reales. |

### 2.2 Red aislada dedicada

| Parámetro | Tipo | Predeterminado | Valores permitidos | Ejemplo | Implicaciones |
|---|---|---|---|---|---|
| `VM_NET_NAME` | Identificador libvirt | `maus-isolated` | Identificador válido | `maus-isolated` | Nombre de la red NAT virtual en `virsh`. |
| `VM_BRIDGE` | Interfaz Linux (máx. 15 chars) | `virbr-maus` | `[a-zA-Z0-9_-]{1,15}` | `virbr-maus` | Puente virtual creado en el anfitrión y referenciado en `inet maus_guard`. |
| `VM_SUBNET` | CIDR IPv4 `/24` | `192.168.247.0/24` | Subred IPv4 `/24` sin solape | `192.168.248.0/24` | Cámbiala si `192.168.247.0/24` colisiona con tu LAN o VPN. |
| `VM_GATEWAY` | IPv4 | `192.168.247.1` | IPv4 dentro de `VM_SUBNET` | `192.168.248.1` | IP del puente en el anfitrión (gateway y DNS de la VM); fuera del rango DHCP. |
| `VM_IP` | IPv4 | `192.168.247.10` | IPv4 dentro de `VM_SUBNET` | `192.168.248.10` | IP estática asignada a `VM_MAC`; permitida explícitamente en `inet maus_guard`. |
| `VM_MAC` | Dirección MAC | `52:54:00:ab:47:10` | `XX:XX:XX:XX:XX:XX` hex | `52:54:00:ab:47:10` | Emparejada por `cloud-init` (`network-config`) y reserva DHCP de `libvirt`. |
| `VM_DHCP_START` | IPv4 | `192.168.247.100` | En `VM_SUBNET`, `<= VM_DHCP_END` | `192.168.248.100` | Inicio del pool DHCP NAT; no puede incluir ni `VM_GATEWAY` ni `VM_IP`. |
| `VM_DHCP_END` | IPv4 | `192.168.247.199` | En `VM_SUBNET`, `>= VM_DHCP_START` | `192.168.248.199` | Fin del pool DHCP NAT; no puede incluir ni `VM_GATEWAY` ni `VM_IP`. |

### 2.3 Imagen oficial Debian 13 (`trixie`)

| Parámetro | Tipo | Predeterminado | Valores permitidos | Ejemplo | Implicaciones |
|---|---|---|---|---|---|
| `DEBIAN_IMAGE_VERSION` | Build ID / `latest` | `20261209-2687` | `YYYYMMDD-N` o `latest` | `20261209-2687` | Fija la versión exacta de Debian genericcloud para descargas reproducibles. |
| `DEBIAN_IMAGE_NAME` | Nombre archivo `.qcow2` | `debian-13-genericcloud-amd64-20261209-2687.qcow2` | `[a-zA-Z0-9._-]+\.qcow2` | `debian-13-genericcloud-amd64-20261209-2687.qcow2` | Si se especifica sin sufijo de versión en un build fijado, `install.sh` añade `-${DEBIAN_IMAGE_VERSION}.qcow2`. |
| `DEBIAN_IMAGE_BASE_URL` | URL HTTPS | `https://cloud.debian.org/images/cloud/trixie` | `https://...` | `https://cloud.debian.org/images/cloud/trixie` | Origen oficial donde se descargan tanto la imagen como `SHA512SUMS`. |
| `DEBIAN_IMAGE_SHA512` | Hex (128 chars) o vacío | `5edd7292...` (verificado) | 128 hex o `""` | `""` | Si no está vacío, además de validar `SHA512SUMS` exige coincidencia exacta con este hash fijado. |

### 2.4 Acceso privado y HTTPS

| Parámetro | Tipo | Predeterminado | Valores permitidos | Ejemplo | Implicaciones |
|---|---|---|---|---|---|
| `ACCESS_MODE` | Enum | `ssh` | `ssh` \| `tailscale` | `tailscale` | En `ssh` usa túnel SSH + Caddy `:8443`; en `tailscale` añade bloque `:8080` + Tailscale Serve. |
| `TAILSCALE_FQDN` | Hostname FQDN | `""` | Obligatorio si `ACCESS_MODE=tailscale` | `maus.example.ts.net` | Valida identidad del nodo Tailscale y alimenta `@allowed_host` en Caddy (`421` al resto). |
| `HOST_TUNNEL_PORT` | Puerto TCP | `18799` | `1024`–`65535` | `18799` | Puerto local en `127.0.0.1` del anfitrión donde escucha el túnel SSH (`maus-tunnel.service` / `tunnel.sh`). |
| `CLIENT_HTTPS_PORT` | Puerto TCP | `8443` | `1024`–`65535` | `8443` | Puerto HTTPS interno de Caddy dentro de la VM (`127.0.0.1`). |
| `ENABLE_WEBHOOKS` | Booleano (`0`/`1`) | `0` | `0` \| `1` | `0` | `0` responde `404` a `/hooks/*`; `1` proxifica `/hooks/*` hacia `127.0.0.1:8800`. |

### 2.5 Cifrado en reposo del disco de datos

| Parámetro | Tipo | Predeterminado | Valores permitidos | Ejemplo | Implicaciones |
|---|---|---|---|---|---|
| `ENCRYPTION_PROFILE` | Enum | `standard` | `standard` \| `strict` | `strict` | `standard` usa `/etc/maus-keys/data.key` (`0400`) en VM; `strict` exige frase de paso con `mausctl unlock` tras cada arranque. |

### 2.6 OpenMausBot y escritorios privados

| Parámetro | Tipo | Predeterminado | Valores permitidos | Ejemplo | Implicaciones |
|---|---|---|---|---|---|
| `OMB_IMAGE_REPO` | Repositorio OCI | `ghcr.io/milind-soni/openmausbot` | `[a-z0-9._/-]+` | `ghcr.io/milind-soni/openmausbot` | Registro OCI desde el que se descarga la imagen oficial y sus actualizaciones. |
| `OMB_INITIAL_TAG` | Semver `vX.Y.Z` | `v0.1.201` | `^v[0-9]+\.[0-9]+\.[0-9]+$` | `v0.1.201` | Tag resuelto a digest `@sha256:...` en el aprovisionamiento inicial. |
| `OMB_OFF_THE_GRID` | Booleano (`0`/`1`) | `1` | `0` \| `1` | `1` | Desactiva telemetría/PostHog, comprobaciones de versión automáticas externas y favicons remotos. |
| `OMB_CONTAINER_MEMORY_MAX` | Límite cgroup | `3072M` | `<N>M` o `<N>G` | `3072M` | `MemoryMax=` aplicado en la unidad Quadlet `openmausbot.container`. |
| `OMB_CONTAINER_TASKS_MAX` | Entero | `1024` | Entero positivo | `1024` | `TasksMax=` para contener forks excesivos o fugas de procesos del servidor/Chromium. |
| `DESKTOP_PROFILE` | Enum | `recommended` | `basic` \| `office` \| `dev` \| `multimedia` \| `recommended` | `recommended` | Perfil inicial registrado como sugerencia de utilidades para contenedores `cua`. |
| `DESKTOP_MEMORY_GB` | Entero (GiB) | `2` | `2`–`16` | `2` | `localVm.memoryGb` en `config.json`. Subir por encima de `2` puede agotar la VM de `3584 MiB`. |
| `DESKTOP_CPUS` | Entero | `2` | `1`–`8` | `2` | `localVm.cpus` asignados a cada escritorio privado `trycua/xfce-cua`. |
| `DESKTOP_MAX_INSTANCES` | Entero | `1` | `1`–`2` | `1` | `localVm.maxInstances` simultáneos permitidos para evitar contención en 8 GiB. |
| `DESKTOP_IDLE_TIMEOUT_MIN` | Entero (min) | `60` | `5`–`1440` | `60` | `localVm.idleTimeoutMinutes` antes de detener automáticamente un escritorio inactivo. |

### 2.7 Actualizaciones automáticas

| Parámetro | Tipo | Predeterminado | Valores permitidos | Ejemplo | Implicaciones |
|---|---|---|---|---|---|
| `AUTO_UPDATE_ENABLED` | Booleano (`0`/`1`) | `1` | `0` \| `1` | `1` | Habilita `maus-update.timer` dentro de la VM. Desactivarlo deja actualizaciones solo manuales (`mausctl update now`). |
| `UPDATE_COOLDOWN_HOURS` | Entero (horas) | `48` | Entero `>= 0` | `48` | Tiempo mínimo tras `published_at` en GitHub Releases antes de aceptar una nueva versión estable. |
| `UPDATE_CALENDAR` | `OnCalendar` systemd | `Sun *-*-* 04:00:00` | Expresión calendario systemd | `Sun *-*-* 04:00:00` | Programación del temporizador `maus-update.timer` dentro de la VM. |

### 2.8 Copias de seguridad cifradas (`Restic`)

| Parámetro | Tipo | Predeterminado | Valores permitidos | Ejemplo | Implicaciones |
|---|---|---|---|---|---|
| `BACKUP_ENABLED` | Booleano (`0`/`1`) | `1` | `0` \| `1` | `1` | Habilita `maus-backup.timer` en el anfitrión (`--apply` siempre inicializa el repo). |
| `BACKUP_REPO` | Ruta absoluta | `/var/lib/maus-homeserver/backups/restic` | Ruta absoluta segura sin `..` | `/mnt/nas/maus-restic` | Ubicación del repositorio Restic en el anfitrión. Usar otro disco/NAS protege frente a fallo de un único NVMe. |
| `BACKUP_CALENDAR` | `OnCalendar` systemd | `*-*-* 03:30:00` | Expresión calendario systemd | `*-*-* 03:30:00` | Frecuencia automática del servicio `maus-backup.service`. |
| `BACKUP_CONSISTENCY` | Enum | `quiesce` | `quiesce` \| `online` | `quiesce` | `quiesce` detiene brevemente `openmausbot.service` durante el `tar`; `online` copia en caliente. |
| `BACKUP_KEEP_DAILY` | Entero | `7` | Entero `>= 0` | `7` | Días retenidos en `restic forget --prune`. |
| `BACKUP_KEEP_WEEKLY` | Entero | `4` | Entero `>= 0` | `4` | Semanas retenidas en `restic forget --prune`. |
| `BACKUP_KEEP_MONTHLY` | Entero | `3` | Entero `>= 0` | `3` | Meses retenidos en `restic forget --prune`. |

---

## 3. Variables de entorno soportadas por scripts y pruebas

| Variable | Quién la lee | Predeterminado | Uso principal |
|---|---|---|---|
| `MAUS_ROOT_PREFIX` | `common.sh`, `vm-start`, `vm-stop`, `guard-watchdog.sh` | `""` (raíz `/`) | Redirige todas las rutas FHS a un prefijo temporal para pruebas aisladas E2E sin root. |
| `MAUS_CODE_DIR` | `common.sh` | Autodetectado | Sobrescribe la ruta donde se localizan `templates/` y `scripts/`. |
| `MAUS_CONFIG_OVERRIDE` | `ssh-common.sh`, `tailscale-setup.sh`, `resume.sh` | `""` | Ruta explícita de archivo `.conf` alternativo al de `/etc/maus-homeserver/`. |
| `MAUS_PASSPHRASE_STDIN` | `guest-bootstrap.sh`, `unlock-data.sh` | `0` | Si vale `1`, lee la frase de paso LUKS2 de `strict` por `stdin`. |
| `MAUS_OS_RELEASE_FILE` | `preflight.sh` | `/etc/os-release` | Sustitución en pruebas unitarias de detección Debian 13. |
| `MAUS_PROC_MEMINFO` | `preflight.sh` | `/proc/meminfo` | Sustitución en pruebas para simular `MemAvailable`. |
| `MAUS_KVM_DEVICE` | `install.sh`, `preflight.sh`, `doctor.sh` | `/dev/kvm` | Sustitución en pruebas cuando no se usa dispositivo real. |
| `MAUS_DISK_CHECK_DIR` | `preflight.sh` | `${MAUS_ROOT_PREFIX}/var/lib` | Directorio inspeccionado con `df -Pm` durante preflight. |
| `MAUS_NPROC` / `MAUS_ARCH` / `MAUS_MOCK_DISK_MB` / `MAUS_TEST_MOCK_SSH` | `preflight.sh`, `resume.sh` | Valores reales del sistema | Overrides usados exclusivamente por el harness `tests/test_installer_e2e.py`. |
| `MAUS_DATA_ROOT` / `MAUS_CONF_FILE` / `MAUS_UPDATE_STATE` / `MAUS_QUADLET_UNIT` / `MAUS_RELEASE_SELECT` | `guest-update.sh` | Rutas estándar en invitado | Permiten ejecutar `guest-update.sh` en sandboxes aislados (`tests/test_updater_backup.py`). |
| `OMB_RELEASES_URL` | `guest-update.sh` | API GitHub Releases OpenMausBot | URL mock (`file://` o HTTP local) en pruebas del actualizador. |
| `MAUS_HEALTH_RETRIES` / `MAUS_HEALTH_INTERVAL` / `MAUS_HEALTH_SETTLE` | `guest-update.sh` | `24` / `5` / `3` | Acortan reintentos y espera en pruebas automatizadas de rollback. |

---

## 4. Puertos, interfaces de red y servicios

### 4.1 Tabla de puertos e interfaces

| Lado | Dirección / Interfaz | Puerto | Protocolo | Exposición / Notas |
|---|---|---|---|---|
| Anfitrión | `virbr-maus` (`192.168.247.1`) | `67/68`, `53` | UDP / TCP | DHCP y DNS hacia `192.168.247.10`, únicos permitidos en `host_input`. |
| Anfitrión | `127.0.0.1` (loopback) | `18799` | TCP | Túnel SSH hacia Caddy en VM (`tunnel.sh` o `maus-tunnel.service`). Nunca en LAN. |
| Anfitrión (Tailscale) | Tailnet HTTPS | `443` (Tailscale Serve) | HTTPS/TLS | Termina TLS de Tailscale y proxifica a `http://127.0.0.1:18799`. |
| Invitado (`maus`) | `127.0.0.1` (loopback) | `8799` | HTTP/WS | Servidor principal OpenMausBot (`openmausbot.service`). |
| Invitado (`maus`) | `127.0.0.1` (loopback) | `8800` | HTTP | Receptor webhooks OpenMausBot (bloqueado con `404` salvo `ENABLE_WEBHOOKS=1`). |
| Invitado (`maus`) | `127.0.0.1` (loopback) | `8443` | HTTPS (TLS internal) | Listener Caddy para acceso por túnel SSH. |
| Invitado (`maus`) | `127.0.0.1` (loopback) | `8080` | HTTP (`Host` validado) | Listener Caddy exclusivo para Tailscale Serve (`@allowed_host` -> `421` al resto). |
| Invitado (`maus`) | VirtIO (`192.168.247.10`) | `22` | SSH | Solo desde el puente de administración del anfitrión con clave `guest_ed25519`. |

### 4.2 Rutas FHS de archivos y permisos

#### En el anfitrión
- `/usr/local/bin/mausctl` (`0755`): CLI unificado.
- `/usr/local/sbin/maus-vm-start`, `maus-vm-stop`, `maus-guard-watchdog` (`0755`): ejecutables invocados por `systemd`.
- `/usr/local/libexec/maus-homeserver/` (`0755`): copia instalada de `scripts/`, `lib/`, `templates/` y `uninstall.sh`.
- `/etc/maus-homeserver/`: `maus-homeserver.conf` (`0644`), `manifest.json` (`0644`), `maus-guard.nft` (`0644`), `network.xml` (`0644`).
- `/var/lib/maus-homeserver/` (`0700`): `state.json` (`0600`), `maus-homeserver.lock`, `restic-password` (`0600`), `last-backup.json` (`0644`), `ssh/guest_ed25519` (`0600`), `ssh/guest_ed25519.pub` (`0644`), `ssh/known_hosts`, `backups/restic/` (`0700`).
- `/var/cache/maus-homeserver/`: imagen Debian 13 descargada y `SHA512SUMS`.
- `/var/log/maus-homeserver/`: `maus-homeserver.log` y `vm-console.log`.
- `/var/lib/libvirt/images/maus/`: `system.qcow2` (`0600`), `data.qcow2` (`0600`), `seed.iso` (`0644`).

#### En el invitado (`maus`)
- `/var/lib/maus-data/`: montaje LUKS2 + `ext4`, contiene `.maus-data-mounted`, `.env` (`0600`, `omb`), `openmausbot/` (`0700`, `omb`) y `.maus-maintenance/`.
- `/etc/maus-keys/data.key` (`0400`): archivo clave LUKS2 (únicamente en perfil `standard`).
- `/home/omb/.config/containers/systemd/openmausbot.container` (`0644`): unidad Quadlet rootless.
- `/etc/caddy/Caddyfile` (`0644`): configuración de proxy inverso.

### 4.3 Unidades `systemd` y gestión de logs

- **Anfitrión**: `maus-vm.service`, `maus-guard-watchdog.service` + `.timer` (cada 2 min), `maus-backup.service` + `.timer`, `maus-tunnel.service` (habilitado solo en modo `tailscale`).
- **Invitado**: `caddy.service`, `qemu-guest-agent.service`, `apt-daily*.timer`, `maus-update.service` + `.timer` (como unidad de sistema que invoca `guest-update.sh` bajo usuario `omb`), `user@1001.service` + unidad generada `openmausbot.service`.
- **Logs acotados (`journald`)**: `/etc/systemd/journald.conf.d/50-maus.conf` limita dentro de la VM `SystemMaxUse=200M`, `RuntimeMaxUse=50M`, `MaxRetentionSec=30day`, `Compress=yes`.
- **Diagnóstico sin fugas**: `mausctl diag-export [archivo.tar.gz]` empaqueta informes de `doctor`, configuración redactada, `manifest.json`, últimas 200 líneas de `vm-console.log` / `maus-homeserver.log` y logs recientes de `caddy`/`maus-update`, redactando secretos, correos, IPs y nombres `*.ts.net`.

---

## 5. Referencia rápida de comandos de ciclo de vida

```bash
# Instalación y actualización del instalador
./install.sh --check
./install.sh --plan [--config mi.conf]
./install.sh --apply [--config mi.conf] [--profile standard|strict] [--access ssh|tailscale --tailscale-fqdn FQDN]
/usr/local/libexec/maus-homeserver/resume.sh [--config /etc/maus-homeserver/maus-homeserver.conf]

# Control diario de servicios (anfitrión)
mausctl start | stop | stop --force | restart
mausctl status | doctor | console | guest [cmd]
sudo systemctl status maus-vm.service maus-guard-watchdog.timer maus-backup.timer maus-tunnel.service

# Copias, restauración y actualizaciones
mausctl backup [--init|--now|--verify|--list]
mausctl restore [--snapshot ID] [--check] [--yes]
mausctl update [now|check|rollback|logs|pause|enable]

# Desinstalación
./uninstall.sh --plan
./uninstall.sh --keep-data [--remove-packages]
./uninstall.sh --purge-data --confirm-purge
```

Para guías paso a paso por tarea, consulta [docs/instalacion.md](instalacion.md), [docs/administracion.md](administracion.md), [docs/copias-seguridad.md](copias-seguridad.md), [docs/restauracion.md](restauracion.md) y [docs/resolucion-problemas.md](resolucion-problemas.md).
