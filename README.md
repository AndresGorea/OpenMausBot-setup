# Maus Home Server

Instalador y sistema de operación seguro, idempotente y reanudable para desplegar **OpenMausBot** en un servidor doméstico **Debian 13 (Trixie, x86_64)** dentro de una máquina virtual **KVM/QEMU** aislada, con **Podman rootless**, disco de datos independiente cifrado con **LUKS2**, acceso privado **HTTPS** y copias de seguridad cifradas con **Restic**.

> [!IMPORTANT]
> Este repositorio contiene exclusivamente infraestructura, scripts, plantillas, pruebas y documentación. No incluye claves, contraseñas, tokens, conversaciones ni datos personales. Las pruebas estáticas, unitarias, simuladas y de arranque real KVM/UEFI se han verificado en entorno de desarrollo; la validación de extremo a extremo sobre el servidor físico definitivo (incluyendo Tailscale real y descarga/ejecución completa del contenedor OpenMausBot en tu red) está pendiente de ejecutarse siguiendo [docs/pruebas.md](docs/pruebas.md).

## ¿Qué es OpenMausBot y qué resuelve Maus Home Server?

- **[OpenMausBot](https://github.com/milind-soni/OpenMausBot)** (licencia Apache-2.0) es un servidor y panel web de asistentes de IA capaz de ejecutar comandos, usar un navegador integrado, gestionar escritorios Linux privados en contenedores (`trycua/xfce-cua`) y coordinar tareas y rutinas.
- **Maus Home Server** aísla OpenMausBot dentro de una VM Debian 13 dedicada en un servidor doméstico compartido (dimensionado para equipos desde **8 GiB de RAM**), protegiendo al anfitrión y a la red local mediante firewall `nftables` fail-closed, separación estricta entre código y datos, cifrado en reposo y automatización con mantenimiento mínimo.

## Arquitectura general

```mermaid
flowchart TD
    Client["Cliente autorizado (Navegador / App)"] -->|"SSH -L o Tailscale HTTPS"| HostEdge["Anfitrión Debian 13 (Sin puertos web en LAN)"]
    HostEdge -->|"Túnel loopback SSH"| Caddy["Caddy TLS único en VM (127.0.0.1:8443 / 8080)"]
    Caddy -->|"X-Forwarded-For + Proto (exige pairing)"| OMB["OpenMausBot Podman rootless Quadlet (127.0.0.1:8799)"]
    OMB -->|"podman.socket (usuario omb sin sudo)"| Desktop["Escritorio privado XFCE (2 GiB / 2 vCPU)"]
    OMB --> DataDisk["/var/lib/maus-data (virtio-MAUS_DATA · LUKS2 + ext4)"]
    HostBackup["Restic pull-only en anfitrión"] -->|"SSH mausadmin (solo lectura/pull)"| DataDisk
    NFT["Tabla nftables inet maus_guard + Watchdog"] -.->|"Bloquea LAN, VPN, host y metadatos"| OMB
```

Consulta la arquitectura completa en [docs/arquitectura.md](docs/arquitectura.md).

## Requisitos del servidor físico

- **Sistema operativo**: Debian GNU/Linux 13 (`trixie`), arquitectura `x86_64`.
- **Virtualización**: procesador con KVM habilitado (`/dev/kvm` accesible), mínimo 2 núcleos lógicos (4 recomendados).
- **Memoria**: mínimo **4096 MiB** disponibles (`MemAvailable`) para arrancar la VM de 3584 MiB sin ahogar el anfitrión.
- **Almacenamiento**: mínimo **90 GiB** libres en `/var/lib` (30 GiB disco sistema dinámico + 50 GiB disco datos dinámico + margen para caché y backups).
- **Red**: subred aislada configurable (por defecto `192.168.247.0/24`) sin conflicto con rutas LAN o VPN existentes.

## Instalación rápida

```bash
git clone https://github.com/TU_USUARIO/maus-homeserver.git
cd maus-homeserver
chmod 700 .
./install.sh --check
./install.sh --plan
./install.sh --apply
```

Opciones útiles:

```bash
# Copiar configuración personalizable antes de instalar (opcional)
cp config/maus-homeserver.conf.example /tmp/mi-maus.conf
./install.sh --apply --config /tmp/mi-maus.conf

# Elegir perfil de cifrado strict (frase de paso manual en cada reinicio)
./install.sh --apply --profile strict

# Usar Tailscale Serve del anfitrión (HTTPS privado en tu tailnet)
./install.sh --apply --access tailscale --tailscale-fqdn servidor.tailnet.ts.net
```

Si la conexión SSH se corta o pulsas `Ctrl+C`, vuelve a ejecutar `./install.sh --apply` o `bash scripts/resume.sh` para reanudar exactamente desde la fase pendiente sin recrear `data.qcow2` ni claves existentes.

## Acceso privado HTTPS

### Opción A: Túnel SSH + Caddy HTTPS interno (predeterminado)

1. Exporta el certificado público de la CA privada desde tu equipo cliente (nunca la clave privada) y compáralo con la huella en la consola del invitado:

```bash
ssh usuario@servidor.example '/usr/local/libexec/maus-homeserver/cert.sh' > maus-ca.crt
openssl x509 -in maus-ca.crt -noout -subject -fingerprint -sha256
```

2. Abre el túnel desde tu ordenador cliente y accede a `https://localhost:8443`:

```bash
./scripts/connect.sh usuario@servidor.example
```

### Opción B: Tailscale Serve del anfitrión

Con Tailscale conectado y certificados HTTPS activados en tu tailnet (sin activar Funnel ni exponer puertos LAN):

```bash
mausctl tailscale apply
```

Detalles y consideraciones de Certificate Transparency en [docs/tailscale.md](docs/tailscale.md) y [docs/https.md](docs/https.md).

## Configuración inicial de OpenMausBot

1. Genera un código de emparejamiento desde el anfitrión:

```bash
mausctl pair
```

2. Abre la URL HTTPS en el navegador o en la app de escritorio e introduce el código.
3. Configura tu proveedor de IA dentro del panel web o dentro del contenedor `omb` (por defecto no se instala ningún motor ni clave API).
4. En **Settings → Desktops & browser** (o **Local VM**), prepara la imagen de escritorio gestionada (`Per bot`, máximo `1`, `2 GiB` / `2 CPU` ya preconfigurados en `config.json`).
5. Revisa el nivel de aprobación de tus bots (**Ask for approval** o **Approve for me** recomendado frente al valor inicial *Full access*).

## Comandos habituales (`mausctl`)

Una vez instalado, los comandos funcionan independientemente del checkout Git mediante `/usr/local/bin/mausctl`:

| Comando | Descripción |
|---|---|
| `mausctl status` | Estado de VM, firewall, discos, RAM, Podman, salud y certificado |
| `mausctl doctor` | Diagnóstico completo con pasos concretos de reparación |
| `mausctl start` / `stop` / `restart` | Ciclo de vida ordenado de la VM y su firewall fail-closed |
| `mausctl pair` | Generar código de emparejamiento |
| `mausctl unlock` | Desbloquear disco de datos LUKS2 (en perfil `strict`) |
| `mausctl update [check\|now\|rollback\|logs\|pause\|enable]` | Gestión del actualizador de OpenMausBot |
| `mausctl backup [--now\|--list\|--verify]` | Copias de seguridad cifradas Restic |
| `mausctl restore [--snapshot ID] [--yes]` | Restauración verificada desde Restic |
| `mausctl desktop-tools CONTENEDOR [PERFIL]` | Instalar perfil de apps (`basic`, `office`, `dev`, `multimedia`, `recommended`) |
| `mausctl diag-export` | Exportar diagnóstico sanitizado sin secretos ni chats |
| `mausctl uninstall [--plan\|--keep-data\|--purge-data]` | Desinstalación segura |

## Actualizaciones, copias y desinstalación

- **Actualizaciones**: Debian invitado aplica parches de seguridad mediante `unattended-upgrades` sin reinicios automáticos. OpenMausBot se comprueba semanalmente por `maus-update.timer` usando imágenes oficiales fijadas por `@sha256:...` con espera de 48 horas, bloqueo si hay escritorios activos, guardia contra cambios de privilegios a `root`, backup previo y rollback automático si falla `/api/health`.
- **Backups**: `maus-backup.timer` ejecuta diariamente Restic cifrado desde el anfitrión (`pull-only`) conservando 7 copias diarias, 4 semanales y 3 mensuales. Si el destino está en el mismo disco físico, recuerda copiar también el repositorio a un almacenamiento externo o NAS ([docs/copias-seguridad.md](docs/copias-seguridad.md)).
- **Desinstalación**: `./uninstall.sh --keep-data` retira VM, red, firewall, servicios y cachés conservando `data.qcow2` y backups. `--purge-data` exige confirmación explícita.

## Limitaciones conocidas

- El aislamiento `nftables` bloquea LAN, VPN del anfitrión, direcciones locales y rangos privados/reservados, pero no impide exfiltración hacia Internet público ni protege frente a un compromiso del kernel/hipervisor o del usuario `root` del anfitrión.
- HTTPS cifra el tránsito cliente↔VM, pero no oculta horarios, volumen ni consultas enviadas a sitios web o proveedores de IA externos.
- El perfil `standard` de cifrado LUKS2 protege frente a acceso offline al archivo `.qcow2` cuando se copia o extrae la VM, pero no frente a quien tenga acceso `root` sobre el anfitrión o la VM desbloqueada (para ello usa el perfil `strict` y desbloqueo manual).

## Documentación detallada

- [Arquitectura](docs/arquitectura.md) · [Instalación](docs/instalacion.md) · [Administración](docs/administracion.md)
- [Seguridad](docs/seguridad.md) · [Modelo de amenazas](docs/modelo-amenazas.md) · [Redes y firewall](docs/redes.md)
- [HTTPS](docs/https.md) · [Tailscale](docs/tailscale.md) · [Almacenamiento](docs/almacenamiento.md) · [Cifrado](docs/cifrado.md)
- [Copias de seguridad](docs/copias-seguridad.md) · [Restauración](docs/restauracion.md) · [Actualizaciones](docs/actualizaciones.md)
- [Escritorios y apps](docs/escritorios.md) · [Resolución de problemas](docs/resolucion-problemas.md) · [Desinstalación](docs/desinstalacion.md)
- [Migración](docs/migracion.md) · [Decisiones técnicas](docs/decisiones-tecnicas.md) · [Desarrollo](docs/desarrollo.md) · [Pruebas](docs/pruebas.md)
