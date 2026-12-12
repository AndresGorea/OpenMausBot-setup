# Guía de Contribución — Maus Home Server

¡Gracias por contribuir a **Maus Home Server**! Antes de enviar cambios, revisa estas normas diseñadas para proteger la seguridad, reproducibilidad y claridad del proyecto.

---

## 1. Reglas de seguridad no negociables

1. **Nunca instalar OpenMausBot en el anfitrión** ni montar el socket de Podman/Docker del anfitrión ni carpetas del anfitrión en la VM.
2. **Nunca ejecutar `nft flush ruleset`**: toda regla debe operar exclusivamente dentro de `table inet maus_guard`.
3. **Cero secretos o datos personales**: no incluyas contraseñas, claves privadas, tokens, IPs LAN reales, dominios tailnet privados (`*.ts.net`) ni nombres de usuario reales en código, pruebas, ejemplos, documentación o mensajes de commit.
4. **Cero estado en el repositorio**: todo estado, caché, logs, claves y discos deben ir en rutas FHS (`/etc/maus-homeserver`, `/var/lib/...`, `/var/cache/...`, `/var/log/...`), soportando `MAUS_ROOT_PREFIX` en pruebas.
5. **Preservación de datos**: nunca formatear `data.qcow2` si ya contiene firma LUKS2 o etiqueta `MAUS_DATA`.
6. **Sin `eval` ni `source` inseguro**: toda lectura de configuración debe pasar por el parser seguro de [scripts/lib/config.sh](../../scripts/lib/config.sh).

---

## 2. Flujo de trabajo y Conventional Commits

1. Crea una rama descriptiva desde `main` (`fix/...`, `feat/...`, `docs/...`, `chore/...`).
2. Usa mensajes descriptivos siguiendo **Conventional Commits** en inglés o español claro (imperativo), por ejemplo:
   - `feat(backup): add remote sftp target validation`
   - `fix(guest): read VM_NAME dynamically instead of hardcoded maus`
   - `docs(adr): document firewall watchdog decision`
   - `chore(ci): enforce shellcheck and py_compile checks`
3. Actualiza [CHANGELOG.md](../../CHANGELOG.md) bajo `## [Unreleased]` cuando el cambio afecte al comportamiento, CLI o configuración.
4. Documenta decisiones arquitectónicas relevantes añadiendo un nuevo ADR en [docs/adr/](adr/README.md).

---

## 3. Estándares de código y pruebas obligatorias

- **Bash**: `#!/usr/bin/env bash` + `set -euo pipefail`, comillas adecuadas, validación previa de argumentos/rutas/puertos y escritura atómica (`mktemp` + `chmod` + `mv`). Debe superar `bash -n` y `shellcheck -x -S warning`.
- **Python**: Python 3 con type hints cuando corresponda, docstrings en español siguiendo estilo estándar y validación con `python3 -m py_compile`.
- **Documentación**: en español, usando referencias cruzadas en lugar de duplicar contenido y manteniendo válidos todos los enlaces relativos Markdown.

Antes de abrir un Pull Request, ejecuta:

```bash
python3 -m py_compile scripts/lib/*.py scripts/release-select.py tests/*.py
bash tests/run_all.sh
./scripts/package-release.sh v0.0.0-test
```

Declara siempre en tu PR qué pruebas corrieron en entorno simulado, cuáles en KVM real y cuáles requieren servidor físico definitivo.
