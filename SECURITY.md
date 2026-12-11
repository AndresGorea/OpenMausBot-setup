# Política de Seguridad — Maus Home Server

## Alcance

Este repositorio contiene exclusivamente el instalador, plantillas, scripts de operación, documentación y pruebas para desplegar **OpenMausBot** dentro de una máquina virtual Debian 13 aislada mediante KVM/QEMU, libvirt, `nftables`, Podman rootless, LUKS2, Restic y Caddy.

Este repositorio **no** es OpenMausBot ni sustituye las auditorías de seguridad del proyecto upstream (`milind-soni/OpenMausBot`).

## Principios no negociables

1. **Sin OpenMausBot en el anfitrión**: el servidor y sus contenedores corren exclusivamente dentro de la VM aislada.
2. **Sin socket Docker del anfitrión ni carpetas compartidas**: nunca montar sockets administrativos o directorios del anfitrión dentro de la VM.
3. **Aislamiento fail-closed**: la tabla dedicada `inet maus_guard` debe cargarse antes de arrancar la red virtual y la VM; el watchdog verifica su presencia y apaga/pausa la VM si no puede restaurarla. Nunca ejecutar `nft flush ruleset`.
4. **Separación absoluta código/datos**: ningún secreto, clave SSH, clave CA, clave LUKS, contraseña Restic, configuración local ni imagen de disco debe residir dentro del checkout Git. Todo estado vive bajo rutas FHS (`/etc/maus-homeserver`, `/var/lib/maus-homeserver`, `/var/cache/maus-homeserver`, `/var/log/maus-homeserver`, `/var/lib/libvirt/images/maus`).
5. **Autenticación obligatoria por proxy**: Caddy reenvía `X-Forwarded-For` y `X-Forwarded-Proto` a OpenMausBot para que ninguna conexión remota sea tratada como dueño en loopback.

## Notificación de vulnerabilidades

- No publiques credenciales, logs sin sanitizar ni detalles privados de red en issues o pull requests públicos.
- Antes de publicar un fork o clon, verifica `git status --ignored` y ejecuta `python3 tests/test_static_security.py`.
- Nota sobre historial heredado: los commits iniciales anteriores a v2.0.0 contenían ejemplos con direcciones/usuarios específicos en documentación. Consulta `docs/seguridad.md` y `docs/desarrollo.md` sobre cómo limpiar el historial antes de hacerlo público si deseas eliminarlo por completo.
