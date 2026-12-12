# ADR-0007: Separación FHS entre repositorio y estado con instalador por manifiesto

- **Estado**: Aceptado
- **Fecha**: 2026-12-11

## Contexto

La versión preliminar guardaba claves SSH, estado y discos dentro de `.state/` en el directorio de trabajo Git y dependía de rutas relativas al checkout. Esto mezclaba código publicable con secretos locales, dificultaba ejecutar comandos tras mover o actualizar el repo y carecía de un inventario confiable para desinstalar sin dañar recursos ajenos al proyecto en un servidor compartido.

## Decisión

1. Mantener el checkout Git 100 % libre de estado, secretos, certificados o binarios de VM, reforzado mediante `.gitignore` y el escáner estático en `tests/test_static_security.py`.
2. Instalar todo el runtime y estado operativo bajo rutas FHS del sistema (parametrizables vía `MAUS_ROOT_PREFIX` en pruebas):
   - Código instalado: `/usr/local/libexec/maus-homeserver/`, `/usr/local/sbin/maus-*`, `/usr/local/bin/mausctl`.
   - Configuración y manifiesto: `/etc/maus-homeserver/`.
   - Estado reanudable, claves SSH y backups: `/var/lib/maus-homeserver/`.
   - Caché y logs: `/var/cache/maus-homeserver/`, `/var/log/maus-homeserver/`.
   - Imágenes QCOW2 e ISO: `/var/lib/libvirt/images/maus/`.
3. Registrar paquetes preexistentes vs. paquetes instalados, unidades `systemd`, rutas y recursos libvirt en `/etc/maus-homeserver/manifest.json` para que `uninstall.sh` retire exclusivamente lo creado por Maus Home Server.
4. Leer la configuración mediante parser `case` sin `eval` (`scripts/lib/config.sh`) y escribir estado/manifiestos de forma atómica (`mkstemp` + `os.replace`).

## Alternativas evaluadas

- **`source` directo de archivos `.conf`/`.env`**: vulnerable a inyección arbitraria de comandos si se edita manualmente un archivo de configuración.
- **Desinstalación por listado fijo con `apt-get autoremove`**: riesgosa en un servidor compartido porque podría eliminar paquetes usados por Docker, Tailscale u otros servicios.

## Consecuencias

- El sistema instalado funciona de manera autónoma respecto al repositorio clonado.
- Cualquier cambio en scripts del repositorio requiere reinstalar (`./install.sh --apply` o copiar a `/usr/local/libexec/maus-homeserver/`) para aplicarse en producción.

## Referencias

- [scripts/lib/common.sh](../../../scripts/lib/common.sh) · [scripts/lib/config.sh](../../../scripts/lib/config.sh) · [scripts/lib/state.py](../../../scripts/lib/state.py)
- [install.sh](../../../install.sh) · [uninstall.sh](../../../uninstall.sh)
