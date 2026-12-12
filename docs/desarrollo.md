# Guía de desarrollo, calidad y empaquetado

Consulta también [CONTRIBUTING.md](../CONTRIBUTING.md) para el flujo de ramas y Conventional Commits, y [ARCHITECTURE.md](../ARCHITECTURE.md) para el diseño interno.

## Estructura del repositorio

- `install.sh`, `uninstall.sh`: puntos de entrada idempotentes en el anfitrión.
- `config/`: configuración de ejemplo y unidades systemd/nftables/XML de referencia.
- `templates/`: plantillas con marcadores `{{VAR}}` renderizadas por `scripts/lib/render.py`.
- `scripts/lib/`: librerías comunes (`common.sh`, `config.sh`, `state.py`, `render.py`).
- `scripts/`: scripts de ciclo de vida del anfitrión, invitado, backup, actualización, `mausctl` y empaquetado.
- `tests/`: pruebas estáticas, seguridad, unitarias, E2E simuladas y prueba KVM real (detalle en [docs/pruebas.md](pruebas.md)).
- `.github/workflows/ci.yml`: validación automatizada en GitHub Actions.

## Herramientas de calidad y reglas de seguridad

1. Todo cambio debe superar `bash -n`, `shellcheck -x -S warning`, `python3 -m py_compile`, `xmllint`, `nft -c -f`, `tests/test_static_security.py` y `python3 -m unittest discover -s tests -v`.
2. No añadas rutas absolutas de desarrollo, IPs LAN particulares, dominios tailnet personales, usuarios reales ni contraseñas en código, pruebas o documentación.
3. Usa `MAUS_ROOT_PREFIX` únicamente en pruebas automatizadas aisladas bajo `/tmp`.

## Generar paquete ZIP limpio y reproducible

```bash
./scripts/package-release.sh v2.0.0
```

Esto ejecuta automáticamente la auditoría de secretos/PII, exporta exclusivamente los archivos rastreados por Git (`git archive`) con timestamps normalizados y genera `dist/maus-homeserver-v2.0.0.zip` junto con su `.sha256`.

## Limpieza de historial Git previo antes de publicar

Si vas a publicar el repositorio en GitHub y deseas eliminar los commits históricos anteriores a v2.0.0 que contenían ejemplos locales de entorno, crea una rama raíz limpia sobre una copia verificada antes de `git push`:

```bash
git checkout --orphan clean-main
git commit -m "Release v2.0.0: Maus Home Server"
git branch -M clean-main main
```
