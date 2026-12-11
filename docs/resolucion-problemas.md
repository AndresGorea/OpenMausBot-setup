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

## 3. Consola serie de diagnóstico

```bash
tail -n 60 /var/log/maus-homeserver/vm-console.log
mausctl console   # Salir con Ctrl+]
```
