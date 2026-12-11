# Desinstalación completa y segura

## Modos disponibles (`uninstall.sh` o `mausctl uninstall`)

| Modo | Qué elimina | Qué conserva |
|---|---|---|
| `--plan` | Nada (simulación) | Todo el sistema |
| `--keep-data` *(predeterminado)* | Servicios/timers systemd propios, VM `maus` (`--nvram`), red `maus-isolated`, tabla `inet maus_guard`, scripts en `/usr/local/`, cachés, `system.qcow2` | `data.qcow2`, repositorio Restic en `BACKUP_REPO`, Tailscale, SSH, firewall general y paquetes preexistentes |
| `--purge-data` | Todo lo anterior **más** `data.qcow2`, `BACKUP_REPO`, claves SSH de administración, logs y `/etc/maus-homeserver` | Tailscale, SSH, firewall general del anfitrión y recursos libvirt ajenos |

## Ejecución recomendada

```bash
# 1. Simular primero
./uninstall.sh --plan

# 2. Desinstalar conservando tus datos y backups (por defecto)
./uninstall.sh --keep-data

# 3. Solo si deseas borrado definitivo (pide confirmación interactiva o --confirm-purge)
./uninstall.sh --purge-data
```

## Retirada opcional de paquetes APT (`--remove-packages`)

Si añades `--remove-packages`, el desinstalador lee `installed_packages` en `/etc/maus-homeserver/manifest.json`, excluye paquetes base críticos (`openssh-client`, `openssh-server`, `tailscale`, `nftables`, `curl`, `python3`, `ca-certificates`), verifica que no tengan dependientes inversos (`apt-cache rdepends --installed`) y ejecuta `apt-get --simulate remove` antes de desinstalarlos. Nunca ejecuta `apt-get autoremove` a ciegas.

Funciona incluso tras una instalación interrumpida y puede ejecutarse varias veces de forma idempotente sin dañar el checkout Git.
