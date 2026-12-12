# Backlog Técnico y de Producto — Maus Home Server

Inventario vivo de capacidades verificadas, funcionalidades parciales, deuda técnica y tareas planificadas de evolución. Se distingue expresamente lo **implementado y verificado** de las **propuestas futuras**.

---

## 1. Inventario de capacidades actuales

### 1.1 Implementadas y verificadas (servidor físico Debian 13 + suite KVM/E2E)

- Instalador idempotente y reanudable en 15 fases (`install.sh` + `resume.sh` + `state.py` + `manifest.json`).
- Preflight de solo lectura con detección de colisiones IPv4 y reutilización de red/VM propia (`preflight.sh`).
- Arranque headless Debian 13 con UEFI (OVMF) + Q35 + `cloud-init` NoCloud (`network-config` v2 por MAC) + consola serie registrada.
- Separación física de discos (`system.qcow2` 30 GiB + `data.qcow2` 50 GiB `virtio-MAUS_DATA`), LUKS2 (`standard` con keyfile y `strict` con `mausctl unlock`) y swap cifrada efímera.
- Aislamiento por tabla `nftables` dedicada `inet maus_guard` sin `flush ruleset` + `maus-guard-watchdog.timer` fail-closed.
- Ejecución de OpenMausBot en Podman rootless Quadlet bajo usuario `omb` sin `sudo`, fijada por `@sha256:...`, con `OMB_OFF_THE_GRID=1` y límites cgroup (`MemoryMax=3072M`, `TasksMax=1024`, `ShmSize=512m`).
- Proxy Caddy único en loopback dentro de la VM (`https://localhost:8443` y `:8080` validando `Host` Tailscale).
- Modo de acceso Tailscale Serve (`mausctl tailscale apply|status|off` + `maus-tunnel.service`), validado en vivo con `HTTP/2 200` en `/api/health` y emparejamiento `mausctl pair`.
- Backups Restic cifrados pull-only (`mausctl backup`, retención diaria/semanal/mensual y verificación `check --read-data-subset=5%`), verificado en servidor real con snapshot cifrado.
- CLI unificado `mausctl`, exportación diagnóstica sanitizada (`diag-export.sh`) y desinstalador por manifiesto (`--plan`, `--keep-data`, `--purge-data`, `--remove-packages`).
- Suite automatizada (22 pruebas Python + 4 pruebas KVM reales en `tests/test_kvm_boot.sh`) + CI GitHub Actions + empaquetado reproducible (`package-release.sh`).

### 1.2 Implementadas y verificadas en pruebas simuladas (pendientes de prueba en hardware real)

- Ciclo completo de actualización semanal `maus-update.timer` (`guest-update.sh` + `release-select.py`) frente a una nueva versión real en GHCR y rollback en caliente.
- Restauración completa `mausctl restore` contra el servidor real en producción tras pérdida simulada de datos.
- Aprovisionamiento y medición sostenida bajo carga de escritorio privado `trycua/xfce-cua` + `mausctl desktop-tools`.
- Modo de acceso por defecto **túnel SSH + CA Caddy (`scripts/connect.sh` + `mausctl cert-export`)** desde un cliente externo real.
- Pruebas negativas de firewall `nftables` en vivo desde dentro de la VM hacia LAN física real e IP Tailscale del anfitrión.
- Perfil de cifrado `strict` tras reinicio completo del servidor físico y desbloqueo interactivo con `mausctl unlock`.

### 1.3 Parciales o experimentales

- **Modo sandbox interno `OMB_BOT_BOX=1`**: soportado condicionalmente por OpenMausBot upstream bajo Podman, pero desactivado por defecto (`bot box: off (podman)`), requiriendo pruebas de compatibilidad si se habilita manualmente.
- **Receptor de webhooks (`ENABLE_WEBHOOKS=1`)**: la ruta `/hooks/*` en Caddy está implementada, pero desactivada (`404`) por defecto hasta requerir integraciones externas explícitas.

---

## 2. Limitaciones, bugs conocidos y deuda técnica

| Tipo | Descripción observada en el código real | Impacto | Referencia |
|---|---|---|---|
| **Limitación técnica** | `guest-bootstrap.sh`, `guest-maintenance.sh` y `unlock-data.sh` validan literalmente `$(hostname -s) == maus`, impidiendo cambiar `VM_NAME` de forma transparente sin editar los scripts invitados. | Medio (impide múltiples perfiles con distinto `VM_NAME`). | `MHS-001` |
| **Limitación de aislamiento** | `inet maus_guard` bloquea LAN/host/VPN/privadas e IPv6, pero permite salida a Internet público (necesaria para IA/web); no previene exfiltración por HTTPS público ni protege frente a compromiso de `root` en anfitrión. | Documentado por diseño. | [modelo-amenazas](docs/modelo-amenazas.md) |
| **Riesgo operativo** | Con `BACKUP_REPO` por defecto en el mismo NVMe del anfitrión, un fallo físico del disco o ransomware sobre el anfitrión afectaría tanto a la VM como a los backups si no se replica externamente. | Alto si no se configura destino externo. | `MHS-002` |
| **Fricción UX** | `mausctl doctor` y `mausctl status` invocan `virsh` / `nft` vía `sudo`: si caducó la caché de `sudo` en ejecución no interactiva, reportan falsos `[FAIL]` de VM/firewall aunque sigan activos. | Bajo-Medio (diagnóstico confuso sin TTY). | `MHS-003` |
| **Deuda técnica Caddy** | `Caddyfile` desactiva `admin off` (port 2019), por lo que `systemctl reload caddy` falla; todos los scripts internos ya usan `restart caddy`, pero falta drop-in o nota en unidad para evitar fallos si se llama manualmente a `reload`. | Bajo. | `MHS-004` |
| **Historial Git heredado** | Los primeros 3 commits del prototipo previo (`f792582`..`fd59100`) permanecen intactos en el historial por regla de no reescritura; requieren `--orphan` o `git filter-repo` si el repo pasa a ser público. | Alto antes de abrir repo público. | [seguridad](docs/seguridad.md) |
| **Cobertura ShellCheck local** | En entornos sin `shellcheck` instalado localmente el test se omite (`skipped`) y solo corre obligatorio en GitHub Actions CI. | Bajo. | [pruebas](docs/pruebas.md) |

---

## 3. Backlog priorizado

### Prioridad: Crítica / Alta

| ID | Categoría | Tarea | Descripción | Estado | Prioridad | Complejidad | Dependencias | Criterios de aceptación |
|---|---|---|---|---|---|---|---|---|
| `MHS-001` | Fiabilidad | Parametrizar comprobación de hostname en scripts del invitado | Sustituir la comprobación fija `$(hostname -s) == maus` en `guest-bootstrap.sh`, `guest-maintenance.sh` y `unlock-data.sh` por `VM_NAME` leído desde `/etc/maus-homeserver/maus-homeserver.conf`. | Pendiente | Alta | Baja | Ninguna | Instalar con `VM_NAME=maus-test` completa `--apply` sin error de hostname; cubierto por test unitario. |
| `MHS-002` | Seguridad / DR | Soporte nativo de destino Restic remoto (SFTP / rclone / NAS) | Documentar y añadir validación en `config.sh` + `backup.sh` para `BACKUP_REPO` con esquemas `sftp:` / `rest:` y credenciales en `/var/lib/maus-homeserver/` fuera de Git. | Pendiente | Alta | Media | Ninguna | `backup.sh` y `restore.sh` soportan destino externo cifrado sin romper validaciones de ruta ni permisos. |
| `MHS-005` | Pruebas | Ejecutar checklist completo pendiente en servidor físico real | Validar firewall negativo en vivo, desktop `trycua/xfce-cua` + carga RAM en 8 GiB, `mausctl restore` real y modo túnel SSH externo. | En progreso | Alta | Baja | Acceso al servidor | Todas las pruebas de [docs/pruebas.md](docs/pruebas.md) marcadas con resultado real observado. |

### Prioridad: Media

| ID | Categoría | Tarea | Descripción | Estado | Prioridad | Complejidad | Dependencias | Criterios de aceptación |
|---|---|---|---|---|---|---|---|---|
| `MHS-003` | UX / Observabilidad | Mensajes claros de permisos en `doctor` y `status` | Detectar cuando `maus_as_root` falla por ausencia de TTY/sudo sin terminal y mostrar advertencia explícita (`Ejecuta con sudo o sesión interactiva`) en lugar de `[FAIL]` engañoso. | Pendiente | Media | Baja | Ninguna | `mausctl doctor` sin caché `sudo` ni TTY reporta `[WARN] permisos sudo requeridos` sin falsos `[FAIL]`. |
| `MHS-004` | Fiabilidad | Drop-in systemd para `caddy.service` en invitado | Crear drop-in en `guest-maintenance.sh` que ajuste `ExecReload` o documente la incompatibilidad con `admin off` para que recargas no fallen en systemd. | Pendiente | Media | Baja | Ninguna | `systemctl reload caddy` o bien funciona sin error o redirige limpiamente tras `caddy validate`. |
| `MHS-006` | Seguridad | Modo de actualización con comprobación de firma Cosign (si upstream la publica) | Si `milind-soni/OpenMausBot` incorpora firmas Cosign en GHCR, verificarlas en `guest-bootstrap.sh` y `guest-update.sh` antes de cambiar digest. | Propuesto | Media | Media | Upstream GHCR | Verificación de firma ejecutada antes de `podman pull` cuando esté disponible. |
| `MHS-007` | Operación | Comando `mausctl backup prune` y rotación de clave `guest_ed25519` | Añadir subcomando para rotar la clave SSH de administración entre anfitrión e invitado sin reinstalar la VM. | Propuesto | Media | Media | Ninguna | `mausctl rotate-ssh` renueva clave, actualiza `authorized_keys` en VM y verifica acceso antes de borrar la antigua. |

### Prioridad: Baja

| ID | Categoría | Tarea | Descripción | Estado | Prioridad | Complejidad | Dependencias | Criterios de aceptación |
|---|---|---|---|---|---|---|---|---|
| `MHS-008` | UX | Métricas JSON en `mausctl status --json` | Añadir salida estructurada JSON para facilitar monitorización externa desde scripts del administrador. | Propuesto | Baja | Baja | Ninguna | `mausctl status --json` emite JSON válido y pasa test unitario en `tests/`. |
| `MHS-009` | Mantenimiento | Integración `shellcheck` obligatoria en `tests/run_all.sh` | Emitir aviso destacado o instalar comprobación en contenedor auxiliar cuando falte `shellcheck` en local. | Propuesto | Baja | Baja | Ninguna | Reporte claro en `run_all.sh` sin romper entornos minimalistas. |
| `MHS-010` | Limpieza pública | Script auxiliar pre-publicación pública (`--orphan`) | Documentar/automatizar lista de comprobación previa a abrir el repositorio de privado a público (reescritura opcional de commits v0.1). | Propuesto | Baja | Baja | Decisión propietario | Guía verificada y sin impacto en el historial mientras sea privado. |
