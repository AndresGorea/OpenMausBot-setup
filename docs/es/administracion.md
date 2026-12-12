# Administración diaria (`mausctl`)

Una vez instalado, `/usr/local/bin/mausctl` concentra todas las operaciones habituales sin necesidad de recordar comandos internos de `virsh`, `nft`, `podman` o `systemd` (consulta también las unidades `systemd`, puertos y rutas completas en [docs/configuracion.md](configuracion.md)):

```bash
mausctl status                 # Resumen de anfitrión, VM, firewall, contenedores, RAM y cert
mausctl doctor                 # Comprobaciones activas + acciones recomendadas
mausctl start                  # Carga firewall y arranca la VM
mausctl stop                   # Apagado ordenado (espera shut off)
mausctl restart                # Reinicio ordenado
mausctl console                # Consola serie de la VM (salir con Ctrl+])
mausctl guest                  # Shell administrativa SSH (mausadmin) en la VM
mausctl pair                   # Generar código de emparejamiento (o --phone)
mausctl unlock                 # Desbloquear disco LUKS2 (perfil strict)
mausctl update check           # Comprobar si existe versión estable elegible
mausctl update now             # Ejecutar actualización controlada ahora
mausctl update logs            # Ver resultado del último ciclo de actualización
mausctl backup                 # Ejecutar backup Restic ahora
mausctl restore --snapshot ID  # Restaurar snapshot Restic
mausctl diag-export            # Generar .tar.gz diagnóstico sanitizado
```

## Ubicación de credenciales y secretos (fuera de Git)

| Secreto / Credencial | Ruta | Permisos |
|---|---|---|
| Clave SSH admin hacia la VM | `/var/lib/maus-homeserver/ssh/guest_ed25519` | `0600` (anfitrión) |
| Contraseña del repositorio Restic | `/var/lib/maus-homeserver/restic-password` | `0600` (anfitrión) |
| Clave LUKS2 (solo perfil `standard`) | `/etc/maus-keys/data.key` | `0400` (dentro de VM) |
| Clave privada CA Caddy | `/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.key` | Usuario `caddy` (dentro de VM) |
| Sesiones, bots y tokens IA | `/var/lib/maus-data/openmausbot/.openmausbot/` | `0700` usuario `omb` (dentro de VM) |
