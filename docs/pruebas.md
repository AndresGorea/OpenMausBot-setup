# Pruebas automatizadas y plan de validación en servidor real

## Matriz de pruebas del repositorio

| Suite | Qué verifica | Entorno requerido |
|---|---|---|
| `tests/test_static_security.py` | `bash -n`, `xmllint`, `nft -c -f` en `userns`, validación de unidades systemd, plantillas cloud-init y escáner de secretos/PII/binarios | Estándar (sin privilegios ni KVM) |
| `tests/test_release.py` | Selección de releases estables, espera de 48h, fast-track, exclusión prerelease/draft, sin downgrade | Python 3 |
| `tests/test_state_manifest.py` | Máquina de estados persistente atómica, fases de reanudación y manifiesto | Python 3 |
| `tests/test_render_config.py` | Validación estricta de `maus-homeserver.conf`, renderizado `nft`, `network.xml`, `Caddyfile` (`ssh` y `tailscale`) y `cloud-init` | Python 3 / Bash |
| `tests/test_installer_e2e.py` | `install.sh --check/--plan/--apply`, colisiones, bloqueo de concurrencia, reanudación tras interrupción, preservación de `data.qcow2`, `uninstall.sh --plan/--keep-data/--purge-data/--remove-packages` y reinstalación sobre mocks aislados | Bash + Python 3 (en `/tmp`) |
| `tests/test_updater_backup.py` | Escenarios de actualización (escritorio activo, falta espacio, digest inválido, cambio a `root` rechazado, fallo de salud + rollback de imagen/env/datos) y ciclo Restic cifrado simulado | Bash + Python 3 |
| `tests/test_kvm_boot.sh` | **Prueba real en KVM**: reproduce fallo SeaBIOS `-vga none`, valida arranque UEFI (OVMF) + Q35 + consola serie + `cloud-init` + SSH + detección de `virtio-MAUS_DATA` + persistencia tras sustituir `system.qcow2` + bloqueo fail-closed al retirar `data.qcow2` | `/dev/kvm` + QEMU + OVMF |

## Resultados obtenidos en entorno de desarrollo

Ejecutado mediante `bash tests/run_all.sh` sobre kernel Linux x86_64 con `/dev/kvm`, QEMU, firmware OVMF y `debian-13-genericcloud-amd64.qcow2` (`20261209-2687`):

- **Suite Python (`python3 -m unittest discover -s tests -v`)**: **20 pruebas ejecutadas**, **19 superadas (`ok`)**, **1 omitida (`skipped`)** (`test_shellcheck_if_installed` por no estar instalado `shellcheck` localmente; se ejecuta en GitHub Actions `.github/workflows/ci.yml`).
  - `tests/test_static_security.py`: sintaxis Bash, `xmllint` XML, `unshare -Urn nft -c -f config/maus-guard.nft`, unidades systemd, ejemplo de configuración y escáner anti-PII/secretos/binarios **superados**.
  - `tests/test_release.py`, `tests/test_state_manifest.py`, `tests/test_render_config.py`: **superados**.
  - `tests/test_installer_e2e.py`: `--plan`, `--apply`, idempotencia, reanudación parcial, colisión y reutilización de subred propia, preservación de `data.qcow2`, `--keep-data`, `--purge-data` y `--remove-packages` sobre mocks aislados **superados**.
  - `tests/test_updater_backup.py`: aplazamiento con escritorios activos, rechazo de imagen con usuario `root`, rollback automático y ciclo de backup/restauración con guardias **superados**.
- **Prueba real KVM/QEMU (`bash tests/test_kvm_boot.sh`)**: **4/4 comprobaciones superadas**:
  1. Reproducción del fallo v1 (SeaBIOS + `-vga none` → bucle GRUB sin arrancar kernel).
  2. Arranque v2 con UEFI (OVMF) + Q35 + `-vga none` + `seed.iso` (`network-config`) + SSH + `cloud-init` + detección de `/dev/disk/by-id/virtio-MAUS_DATA`.
  3. Sustitución completa de `system.qcow2` preservando intactos los datos escritos en `data.qcow2`.
  4. Retirada de `data.qcow2` y detección inequívoca de ausencia de `virtio-MAUS_DATA` para bloqueo fail-closed.

## Validaciones obligatorias en el servidor físico definitivo (Debian 13)

Las siguientes comprobaciones requieren hardware físico real, red `virbr-maus` en vivo, descarga del contenedor OpenMausBot y/o tu cuenta Tailscale; **no se han ejecutado todavía** en tu servidor de producción:

1. **Preflight e instalación real**: ejecutar `./install.sh --check`, `./install.sh --plan`, `./install.sh --apply` y confirmar salida limpia sin errores.
2. **Aislamiento de red real**:
   - Desde la VM (`mausctl guest`), verificar acceso a Internet (`curl -fsS --max-time 10 https://www.debian.org/`).
   - Pruebas negativas desde la VM: `curl --connect-timeout 3 http://192.168.247.1:22/` y `curl --connect-timeout 3 http://TU_IP_LAN/` y `curl --connect-timeout 3 http://TU_IP_TAILSCALE/` deben **fallar por timeout/drop** e incrementar los contadores `drop` en `sudo nft list table inet maus_guard`.
   - Desde otro equipo de la LAN, comprobar que los puertos `8443`, `8799`, `8800`, `18799` no están accesibles.
3. **OpenMausBot, HTTPS y emparejamiento**:
   - Verificar `mausctl doctor` todo en `[OK]`.
   - Exportar CA (`mausctl cert-export maus-ca.crt`), verificar huella SHA-256, abrir túnel `./scripts/connect.sh` (o `https://TU_NODO.ts.net` en modo Tailscale) y confirmar que sin emparejamiento no se accede a chats ni API.
4. **Escritorio privado y consumo en 8 GiB**:
   - Crear 1 escritorio (`Per bot`, `2 GiB`, `2 CPU`), probar navegador y `mausctl desktop-tools`, y vigilar consumo en reposo y bajo uso con `mausctl status` y `free -h` en el anfitrión.
5. **Reinicio, watchdog y backup/restauración reales**:
   - Probar `mausctl backup`, verificar snapshot (`mausctl backup --list`), probar restauración en entorno de prueba y comprobar recuperación tras reinicio ordenado del servidor (`sudo systemctl status maus-vm.service`).
