> **Idioma / Language:** [English](README.md) | **Español**

# Maus Home Server

Instalador y sistema de operación seguro, idempotente y reanudable para desplegar **[OpenMausBot](https://github.com/milind-soni/OpenMausBot)** en un servidor doméstico **Debian 13 (Trixie, x86_64)** dentro de una máquina virtual **KVM/QEMU** aislada, con **Podman rootless**, disco de datos independiente cifrado con **LUKS2**, acceso privado **HTTPS** y copias de seguridad cifradas con **Restic**.

> [!IMPORTANT]
> Este repositorio contiene exclusivamente infraestructura, scripts, plantillas, pruebas y documentación (sin secretos, claves ni datos personales). Se ha validado la suite automatizada (pruebas estáticas, unitarias, E2E simuladas y arranque real KVM/UEFI) **y** un despliegue operativo en servidor físico Debian 13 (`8 GiB` RAM, Tailscale Serve HTTPS, `openmausbot` activo en `/api/health`, `mausctl doctor` con `0` problemas críticos y respaldo Restic verificado). La matriz completa de lo ya verificado frente a las validaciones físicas extendidas pendientes se detalla en [docs/pruebas.md](docs/es/pruebas.md) y [BACKLOG.md](docs/es/BACKLOG.md).

---

## Propósito y funcionalidades principales

**[OpenMausBot](https://github.com/milind-soni/OpenMausBot)** (Apache-2.0) permite operar asistentes de IA con terminal, navegador Chromium integrado y escritorios Linux privados (`trycua/xfce-cua`). En un servidor doméstico compartido de **8 GiB de RAM**, ejecutarlo directamente en el anfitrión supone un riesgo innecesario. **Maus Home Server** resuelve este problema ofreciendo:

- **Aislamiento de cómputo**: VM dedicada Debian 13 (UEFI OVMF + Q35); OpenMausBot jamás se instala en el anfitrión ni accede a sus sockets o carpetas.
- **Aislamiento de red fail-closed**: tabla `nftables` dedicada `inet maus_guard` sin usar nunca `nft flush ruleset` y watchdog automático (`maus-guard-watchdog.timer`).
- **Separación estricta código/datos y cifrado**: `system.qcow2` (30 GiB) separado de `data.qcow2` (50 GiB LUKS2, perfiles `standard` y `strict`) y swap cifrada efímera por arranque.
- **Podman rootless Quadlet**: usuario sin privilegios `omb` (sin `sudo`) e imagen oficial fijada por digest `@sha256:...`, evitando compilaciones locales costosas en RAM.
- **Acceso privado HTTPS**: único Caddy en loopback (`tls internal` vía túnel SSH o integración privada con **Tailscale Serve** sin Funnel ni puertos LAN).
- **Respaldo pull-only y actualizaciones seguras**: backups diarios Restic desde el anfitrión y actualizador semanal con ventana de enfriamiento, pausa si hay escritorios activos, guardia contra imágenes `root` y rollback automático.
- **Instalación y desinstalación por manifiesto**: progreso reanudable (`state.json`) y retirada limpia (`--keep-data` por defecto, `--purge-data` con confirmación explícita).

---

## Stack tecnológico

| Capa | Tecnología | Versión / Referencia |
|---|---|---|
| Hipervisor anfitrión | QEMU/KVM + `libvirt` + OVMF (UEFI Q35) | Debian 13 (`trixie`) |
| Aislamiento de red | `nftables` (`table inet maus_guard`) + `systemd` timers | Debian 13 |
| Sistema invitado | Debian 13 `genericcloud` (`cloud-init` NoCloud) + `cryptsetup` LUKS2 | Build fijado + SHA-512 |
| Contenedores | Podman rootless + Quadlet + `podman-remote` | Podman `5.4.x` / `podman-remote` `5.8.3` |
| Proxy HTTPS | Caddy (`tls internal` / Tailscale Serve) | Caddy `2.6.x` |
| Backups y CLI | Restic (pull-only SSH) + Bash / Python 3 (`mausctl`) | Debian 13 + Python `3.13` |

---

## Requisitos previos

- **Servidor físico**: Debian GNU/Linux 13 (`trixie`), arquitectura `x86_64`, usuario no root con `sudo`.
- **Hardware**: CPU con virtualización habilitada (`/dev/kvm`), mínimo 2 núcleos lógicos (4 recomendados).
- **Memoria disponible**: mínimo `4096 MiB` libres (`MemAvailable`) para alojar la VM de `3584 MiB` sin afectar al anfitrión.
- **Disco**: mínimo `90 GiB` libres en `/var/lib` (discos QCOW2 dinámicos de 30 GiB + 50 GiB + caché/backups).
- **Red**: subred virtual libre (por defecto `192.168.247.0/24`) sin conflicto con LAN o VPN.

---

## Inicio rápido (Quick Start)

```bash
git clone https://github.com/AndresGorea/OpenMausBot-setup.git
cd OpenMausBot-setup
chmod 700 .
./install.sh --check
./install.sh --plan
./install.sh --apply
```

Tras completar la instalación:

```bash
mausctl doctor   # Verifica 0 problemas críticos
mausctl pair     # Genera código/QR de emparejamiento web
```

---

## Instalación paso a paso, actualización y desinstalación

### 1. Instalación personalizada

```bash
# Opción A: Modo predeterminado (túnel SSH + Caddy TLS interno)
./install.sh --apply

# Opción B: Archivo de configuración propio (ver docs/configuracion.md)
cp config/maus-homeserver.conf.example /tmp/mi-maus.conf
./install.sh --apply --config /tmp/mi-maus.conf

# Opción C: Cifrado strict (frase de paso manual tras cada reinicio con mausctl unlock)
./install.sh --apply --profile strict

# Opción D: Tailscale Serve en el anfitrión (con MagicDNS + HTTPS Certificates activos)
./install.sh --apply --access tailscale --tailscale-fqdn servidor.tailnet.ts.net
```

Si la instalación se interrumpe (`Ctrl+C`, corte SSH), vuelve a ejecutar `./install.sh --apply` o `/usr/local/libexec/maus-homeserver/resume.sh` para reanudar exactamente desde la fase pendiente sin regenerar claves ni formatear `data.qcow2`.

### 2. Acceso privado HTTPS

- **Túnel SSH (predeterminado)**: exporta la CA pública (`mausctl cert-export maus-ca.crt`), verifica su huella SHA-256 en consola e inicia el túnel desde tu ordenador cliente con `./scripts/connect.sh usuario@servidor.example`; abre `https://localhost:8443` ([docs/https.md](docs/es/https.md)).
- **Tailscale Serve**: habilita HTTPS Certificates en tu tailnet, ejecuta `mausctl tailscale apply` si no lo hiciste durante la instalación, y abre `https://servidor.tailnet.ts.net` ([docs/tailscale.md](docs/es/tailscale.md)).

### 3. Actualización y desinstalación

```bash
# Actualizar scripts del instalador conservando VM, datos y backups
git pull --ff-only
./install.sh --apply

# Actualizar OpenMausBot manualmente o consultar estado/rollback
mausctl update check
mausctl update now
mausctl update rollback

# Simular y desinstalar conservando data.qcow2 y backups (predeterminado)
./uninstall.sh --plan
./uninstall.sh --keep-data

# Borrado total irreversible (requiere confirmación explícita)
./uninstall.sh --purge-data
```

---

## Ejecución en desarrollo y producción

| Entorno | Cómo se ejecuta | Alcance |
|---|---|---|
| **Producción** | `./install.sh --apply` instala archivos en rutas FHS (`/usr/local/bin/mausctl`, `/usr/local/libexec/maus-homeserver`, `/etc/maus-homeserver`, `/var/lib/...`). Una vez instalado funciona sin depender del checkout Git. | VM real KVM/QEMU + systemd |
| **Desarrollo / Pruebas** | `bash tests/run_all.sh` o `python3 -m unittest discover -s tests -v`. Utiliza `MAUS_ROOT_PREFIX` en `/tmp` para probar instalador, desinstalador, renderizador y backups sin privilegios, más `tests/test_kvm_boot.sh` si existe `/dev/kvm`. | Sandbox aislado + KVM opcional |

---

## Comandos disponibles (`mausctl`)

| Comando | Descripción |
|---|---|
| `mausctl status` | Estado de VM, firewall, discos, RAM, Podman, salud y certificado |
| `mausctl doctor` | Diagnóstico completo con acciones concretas de reparación |
| `mausctl start` \| `stop [--force]` \| `restart` | Ciclo de vida fail-closed de la VM (`inet maus_guard` antes de arrancar) |
| `mausctl console` \| `guest [comando...]` | Consola serie de la VM (`Ctrl+]`) o shell administrativa SSH (`mausadmin`) |
| `mausctl pair [--phone\|--label NOMBRE]` | Genera código/QR de emparejamiento de OpenMausBot |
| `mausctl unlock` | Desbloquea `data.qcow2` en perfil `strict` y levanta servicios |
| `mausctl cert-export [archivo.crt]` | Exporta únicamente el certificado público de la CA interna de Caddy |
| `mausctl connect usuario@servidor` | Abre túnel SSH desde el ordenador cliente |
| `mausctl tailscale [apply\|status\|off]` | Gestiona Tailscale Serve en el anfitrión |
| `mausctl update [now\|check\|rollback\|logs\|pause\|enable]` | Control del actualizador seguro de OpenMausBot |
| `mausctl backup [--init\|--now\|--verify\|--list]` | Copias de seguridad cifradas Restic pull-only |
| `mausctl restore [--snapshot ID] [--check] [--yes]` | Verificación y restauración controlada desde Restic |
| `mausctl desktop-tools CONTENEDOR [PERFIL]` | Instala perfil de apps (`basic`, `office`, `dev`, `multimedia`, `recommended`) |
| `mausctl diag-export [salida.tar.gz]` | Exporta diagnóstico sanitizado sin secretos ni chats |
| `mausctl uninstall [opciones]` | Ejecuta el desinstalador seguro guiado por manifiesto |

---

## Configuración y ejemplos prácticos

La configuración se gestiona mediante archivos `CLAVE=VALOR` derivados de [config/maus-homeserver.conf.example](config/maus-homeserver.conf.example) (sin archivos `.env` con `eval`). La descripción de las **46 claves**, variables de entorno, puertos y rutas está en [docs/configuracion.md](docs/es/configuracion.md).

```bash
# Ejemplo 1: Verificar salud completa y generar primer backup cifrado
mausctl doctor
mausctl backup
mausctl backup --list

# Ejemplo 2: Instalar utilidades multimedia y de oficina en un escritorio activo
mausctl status
mausctl desktop-tools cua-mi-bot recommended

# Ejemplo 3: Exportar paquete de diagnóstico para pedir soporte sin filtrar datos
mausctl diag-export /tmp/maus-diag.tar.gz
```

---

## Estructura del repositorio

```text
maus-homeserver/
├── install.sh / uninstall.sh      # Instalador y desinstalador idempotentes en anfitrión
├── config/                        # Configuración ejemplo, unidades systemd, network.xml y maus-guard.nft
├── templates/                     # Plantillas {{VAR}} (Caddyfile, nftables, libvirt, backup timer)
├── scripts/                       # Scripts de ciclo VM, invitado, backup/restore, Tailscale y mausctl
│   └── lib/                       # Librerías comunes (common.sh, config.sh, state.py, render.py)
├── tests/                         # Suite estática, seguridad, unitarias, E2E en /tmp y KVM real
├── docs/                          # Guías detalladas y Registros de Decisiones (docs/es/adr/)
├── ARCHITECTURE.md                # Arquitectura técnica completa con 7 diagramas Mermaid
├── BACKLOG.md / ROADMAP.md        # Inventario, deuda técnica, backlog priorizado y hoja de ruta
└── CONTRIBUTING.md / SECURITY.md  # Reglas de contribución, reporte de vulnerabilidades y CHANGELOG.md
```

---

## Resolución de problemas frecuentes

| Síntoma | Causa más probable | Solución rápida |
|---|---|---|
| `OpenMausBot` OK pero `mausctl pair` muestra `Reach ✗ ...` | Normal en la VM porque `inet maus_guard` la aísla del tailnet | Asegúrate de que `mausctl tailscale apply` o el túnel SSH estén activos y abre el enlace desde tu cliente |
| Error `Certificados HTTPS deshabilitados en esta tailnet` | HTTPS Certificates apagado en el panel DNS de Tailscale | Activa MagicDNS y HTTPS Certificates en `login.tailscale.com/admin/dns` y repite `mausctl tailscale apply` |
| `mausctl doctor` muestra `[FAIL] Disco de datos NO montado` | Perfil `strict` tras reinicio de la VM | Ejecuta `mausctl unlock` e introduce tu frase de paso LUKS2 |
| `mausctl doctor` pide contraseña o marca `[FAIL]` sin TTY | Caché de `sudo` expirada en terminal no interactiva | Ejecuta `mausctl doctor` en sesión interactiva tras validar `sudo -v` |
| `preflight.sh` falla por conflicto de rutas IPv4 | Subred `192.168.247.0/24` ocupada por LAN o VPN | Define otra subred `/24` (`VM_SUBNET`, `VM_GATEWAY`, `VM_IP`, `VM_DHCP_*`) en tu `--config` |

Más escenarios y diagnóstico por consola serie en [docs/resolucion-problemas.md](docs/es/resolucion-problemas.md).

---

## Limitaciones conocidas

- `inet maus_guard` bloquea LAN, host, VPN y rangos reservados, pero permite salida a Internet público y no protege frente a un compromiso de `root` o del kernel del anfitrión.
- `VM_NAME` debe mantenerse como `maus` mientras los scripts invitados validen el hostname corto (`MHS-001` en [BACKLOG.md](docs/es/BACKLOG.md)).
- Los backups locales en `BACKUP_REPO` requieren copia externa hacia otro disco o NAS para sobrevivir a un fallo físico del SSD del anfitrión.

---

## Documentación completa

- **Arquitectura y decisiones**: [ARCHITECTURE.md](docs/es/ARCHITECTURE.md) · [docs/adr/README.md](docs/es/adr/README.md) · [docs/arquitectura.md](docs/es/arquitectura.md) · [docs/decisiones-tecnicas.md](docs/es/decisiones-tecnicas.md)
- **Instalación y configuración**: [docs/instalacion.md](docs/es/instalacion.md) · [docs/configuracion.md](docs/es/configuracion.md) · [docs/administracion.md](docs/es/administracion.md) · [docs/migracion.md](docs/es/migracion.md) · [docs/desinstalacion.md](docs/es/desinstalacion.md)
- **Seguridad y red**: [docs/seguridad.md](docs/es/seguridad.md) · [docs/modelo-amenazas.md](docs/es/modelo-amenazas.md) · [docs/redes.md](docs/es/redes.md) · [docs/https.md](docs/es/https.md) · [docs/tailscale.md](docs/es/tailscale.md)
- **Datos, mantenimiento y soporte**: [docs/almacenamiento.md](docs/es/almacenamiento.md) · [docs/cifrado.md](docs/es/cifrado.md) · [docs/copias-seguridad.md](docs/es/copias-seguridad.md) · [docs/restauracion.md](docs/es/restauracion.md) · [docs/actualizaciones.md](docs/es/actualizaciones.md) · [docs/escritorios.md](docs/es/escritorios.md) · [docs/resolucion-problemas.md](docs/es/resolucion-problemas.md)
- **Calidad, desarrollo y planificación**: [docs/pruebas.md](docs/es/pruebas.md) · [docs/desarrollo.md](docs/es/desarrollo.md) · [CONTRIBUTING.md](docs/es/CONTRIBUTING.md) · [BACKLOG.md](docs/es/BACKLOG.md) · [ROADMAP.md](docs/es/ROADMAP.md) · [CHANGELOG.md](CHANGELOG.md) · [SECURITY.md](SECURITY.md)
