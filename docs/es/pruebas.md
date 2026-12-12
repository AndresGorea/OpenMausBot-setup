# Pruebas automatizadas y validación en servidor real

## 1. Cómo ejecutar las pruebas

```bash
# Suite completa (estáticas, unitarias, E2E simuladas y KVM real si /dev/kvm está disponible)
bash tests/run_all.sh

# Solo pruebas Python (sin KVM)
python3 -m unittest discover -s tests -v

# Compilación sintáctica de módulos y pruebas Python
python3 -m py_compile scripts/lib/*.py scripts/release-select.py tests/*.py

# Auditoría estática de secretos/PII y enlaces Markdown
python3 tests/test_static_security.py

# Prueba real de arranque UEFI, cloud-init y persistencia/bloqueo de data.qcow2 en KVM/QEMU
bash tests/test_kvm_boot.sh
```

---

## 2. Matriz de pruebas disponibles

| Suite | Qué verifica | Entorno requerido |
|---|---|---|
| `tests/test_static_security.py` | `bash -n`, `shellcheck` (si está instalado), `xmllint`, `nft -c -f` en `userns`, unidades systemd, ejemplo de config, enlaces Markdown relativos válidos y escáner anti-PII/secretos/binarios | Estándar (sin privilegios ni KVM) |
| `tests/test_release.py` | Selección de releases estables, espera de 48h, `fast-track`, exclusión prerelease/draft, sin downgrade | Python 3 |
| `tests/test_state_manifest.py` | Máquina de estados persistente atómica (`state.json`), fases de reanudación y `manifest.json` | Python 3 |
| `tests/test_render_config.py` | Validación estricta de `maus-homeserver.conf`, sincronización plantilla↔config por defecto (`nft`, XML, timer), `Caddyfile` (`ssh` y `tailscale`) y `cloud-init` | Python 3 / Bash |
| `tests/test_installer_e2e.py` | `install.sh --check/--plan/--apply`, colisiones, bloqueo `flock`, reanudación tras interrupción, preservación de `data.qcow2`, `uninstall.sh --plan/--keep-data/--purge-data/--remove-packages` y reinstalación | Bash + Python 3 (en `/tmp`) |
| `tests/test_updater_backup.py` | Escenarios de actualización (escritorio activo, falta espacio, digest inválido, cambio a `root` rechazado, fallo de salud + rollback) y ciclo Restic cifrado simulado | Bash + Python 3 |
| `tests/test_kvm_boot.sh` | **Prueba real en KVM**: reproduce fallo SeaBIOS `-vga none`, valida arranque UEFI (OVMF) + Q35 + consola serie + `cloud-init` + SSH + detección de `virtio-MAUS_DATA` + persistencia tras sustituir `system.qcow2` + bloqueo fail-closed al retirar `data.qcow2` | `/dev/kvm` + QEMU + OVMF |

---

## 3. Cómo añadir nuevas pruebas

- **Pruebas unitarias o de regresión Python**: añade un archivo `tests/test_<modulo>.py` usando `unittest.TestCase` (se autodescubre por `python3 -m unittest discover -s tests -v`).
- **Aislamiento sin root**: utiliza `tempfile.TemporaryDirectory()` junto con `MAUS_ROOT_PREFIX` y overrides de entorno (`MAUS_OS_RELEASE_FILE`, `MAUS_PROC_MEMINFO`, `MAUS_DATA_ROOT`, `OMB_RELEASES_URL`) documentados en [docs/configuracion.md](configuracion.md).
- **Regla anti-PII**: evita cualquier nombre real, IP privada real o dominio tailnet real incluso dentro de los tests (los patrones prohibidos residen únicamente en `tests/test_static_security.py`).

---

## 4. Validaciones verificadas (entorno automatizado + servidor físico Debian 13)

### 4.1 Suite automatizada + KVM real
- **`python3 -m unittest discover -s tests -v`**: `22` pruebas ejecutadas (`21` superadas, `1` omitida en entornos sin `shellcheck` local; `shellcheck` se ejecuta obligatorio en `.github/workflows/ci.yml`).
- **`bash tests/test_kvm_boot.sh`**: **4/4** comprobaciones KVM/UEFI superadas con `debian-13-genericcloud-amd64-20261209-2687.qcow2`.
- **GitHub Actions (`.github/workflows/ci.yml`)**: `bash -n`, `shellcheck -x -S warning`, `xmllint`, `sudo nft -c -f`, `py_compile`, suite Python y empaquetado `.zip` reproducible superados.

### 4.2 Validaciones verificadas en servidor físico real Debian 13 (`8 GiB` RAM)
- Instalación completa idempotente mediante `./install.sh --apply --access tailscale --tailscale-fqdn <nodo>.ts.net` (descarga SHA-512 verificada, arranque UEFI/OVMF, `cloud-init`, LUKS2 en `data.qcow2`, swap cifrada, Podman 5.4.2 rootless, `podman-remote` 5.8.3 SHA-256, `ghcr.io/milind-soni/openmausbot@sha256:524ea3...`).
- **Consumo medido en reposo**:
  - Anfitrión (`7,5 GiB` físicos): `2,6 GiB` disponibles (`MemAvailable`) con la VM en ejecución.
  - Invitado (`3,3 GiB` asignados): `673 MiB` RAM usados totales (`2,7 GiB` disponibles), `system.qcow2` `5,7 GiB / 30 GiB` (21 %), `data.qcow2` `56 MiB / 49 GiB` (1 %).
- **`mausctl doctor`**: `0` problema(s) crítico(s).
- **Tailscale Serve + Caddy `:8080`**: `curl https://<nodo>.ts.net/api/health` → `HTTP/2 200` (`{"app":"openmausbot"}`) + acceso desde interfaz web con `mausctl pair`.
- **Respaldo Restic pull-only (`mausctl backup`)**: completado y verificado (`snapshot` cifrado creado + retención + `check --read-data-subset=5%`).

---

## 5. Validaciones pendientes en servidor físico definitivo

Las siguientes pruebas ya están implementadas y validadas en mocks/E2E, pero **siguen pendientes de comprobación directa en el servidor físico**:

1. **Pruebas negativas de red en vivo (`inet maus_guard`)**: desde `mausctl guest`, confirmar timeout/drop y aumento de contadores en `sudo nft list table inet maus_guard` al intentar acceder al gateway (`192.168.247.1:22`), IP LAN del anfitrión e IP Tailscale del anfitrión; y desde la LAN verificar que ningún puerto web (`8443`, `8799`, `8800`, `18799`) responde.
2. **Escritorio privado y consumo bajo carga en 8 GiB**: lanzar 1 escritorio `trycua/xfce-cua` (`2 GiB` / `2 CPU`), probar navegador integrado + `mausctl desktop-tools`, y registrar consumo de RAM/swap en el anfitrión.
3. **Acceso por túnel SSH desde cliente externo (`./scripts/connect.sh` + `mausctl cert-export`)** en modo `ACCESS_MODE=ssh`.
4. **Restauración real (`mausctl restore`)** y ciclo real de actualización semanal frente a nueva release en GHCR (`mausctl update now`).
5. **Reinicio físico completo con perfil `strict`** verificando `mausctl unlock` interactivo.
