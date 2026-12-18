# Resolución de problemas

## 1. Diagnóstico rápido

Ejecuta siempre primero:

```bash
mausctl doctor
```

Para compartir ayuda sin exponer datos personales ni claves:

```bash
mausctl diag-export /tmp/maus-diag.tar.gz
```

## 2. Fallos frecuentes y solución

| Síntoma | Causa habitual | Solución |
|---|---|---|
| La VM se queda en `Booting 'Debian GNU/Linux'` (versión anterior) | Arranque Legacy SeaBIOS con `-vga none` en `debian-13-genericcloud` | En v2 se usa `--boot uefi` (OVMF) + `--machine q35`. Comprueba `sudo virsh dumpxml maus` que incluye `<loader ... OVMF>` |
| `mausctl doctor` indica `Disco de datos NO montado` | Perfil `strict` tras reinicio de VM o falta `virtio-MAUS_DATA` | Si usas perfil `strict`, ejecuta `mausctl unlock` e introduce tu frase de paso LUKS2 |
| `preflight.sh` falla por ruta en conflicto | Otra red LAN/VPN/Docker usa `192.168.247.0/24` | Cambia `VM_SUBNET`, `VM_GATEWAY`, `VM_IP`, `VM_DHCP_*` en un archivo `--config` propio |
| `OpenMausBot` no responde en `/api/health` | Imagen descargándose por primera vez o error de arranque | Revisa dentro de la VM: `mausctl guest sudo runuser -u omb -- journalctl --user -u openmausbot -n 80` |
| Error de certificado en navegador por túnel SSH | CA pública de Caddy no importada o regenerada | Exporta `maus-ca.crt` con `mausctl cert-export`, verifica huella SHA-256 en consola e impórtala |
| Tabla `inet maus_guard` desapareció tras recarga externa | Otro servicio ejecutó `nft flush ruleset` | `maus-guard-watchdog.timer` la restaura automáticamente (o detén/suspende VM). Ejecuta `sudo systemctl restart maus-vm.service` |
| Fallo en actualización semanal (`in-progress`) | Corte eléctrico o fallo durante actualización | Consulta `mausctl update logs` y ejecuta `mausctl update rollback` |
| `mausctl pair` muestra `Reach ✗ ... doesn't reach this server` | Comportamiento normal: la VM está aislada del tailnet y LAN por `inet maus_guard` | Verifica que el acceso está activo en el anfitrión (`mausctl tailscale status` o `connect.sh`) y abre el enlace desde tu otro equipo |
| `tailscale apply` dice `Certificados HTTPS deshabilitados en esta tailnet` | Falta habilitar MagicDNS o HTTPS Certificates en Tailscale | Activa ambos en `https://login.tailscale.com/admin/dns` y repite `mausctl tailscale apply` |
| `systemctl reload caddy` falla con `connection refused` en `:2019` | `Caddyfile` desactiva `admin off` por seguridad | Valida con `sudo caddy validate --config /etc/caddy/Caddyfile` y usa `sudo systemctl restart caddy` |
| `mausctl doctor` muestra `[FAIL]` de VM/firewall sin pedir contraseña | Caché de `sudo` caducada en ejecución sin TTY | Valida `sudo -v` y vuelve a ejecutar `mausctl doctor` en sesión interactiva |
| Reinstalación con `--keep-data` sin clave LUKS de `data.qcow2` previo | Se borró `system.qcow2` (`/etc/maus-keys/data.key`) en perfil `standard` sin respaldo de clave | Restaura el respaldo de `/etc/maus-keys/data.key` o usa `./uninstall.sh --purge-data` si el disco estaba vacío y luego reinstala |
| Tras reiniciar el anfitrión, `/` del invitado queda en solo lectura, `data.qcow2` no se monta y `maus-tunnel.service` queda en `failed` | Faltaba el paquete `systemd-cryptsetup` en el invitado Debian 13 (separado de `systemd`), por lo que `/etc/crypttab` se ignoraba y expiraba; `maus-tunnel.service` agotaba `StartLimitBurst` antes de que arrancara SSH en la VM | Instala `systemd-cryptsetup` en el invitado (`sudo mount -o remount,rw / && sudo apt-get install -y systemd-cryptsetup`), actualiza `maus-tunnel.service` (`StartLimitIntervalSec=0`, `Restart=always`) y reinicia |

## 3. Consola serie de diagnóstico

```bash
tail -n 60 /var/log/maus-homeserver/vm-console.log
mausctl console   # Salir con Ctrl+]
```
