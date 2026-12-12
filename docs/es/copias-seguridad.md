# Copias de seguridad automáticas (Restic)

## Arquitectura pull-only

El bot y el usuario sin privilegios `omb` dentro de la VM **no tienen acceso** al repositorio de copias ni a la clave de Restic. Es el anfitrión quien inicia periódicamente la conexión SSH (`mausadmin`), detiene brevemente el servicio `openmausbot` para obtener una copia consistente de SQLite/archivos (`BACKUP_CONSISTENCY=quiesce`), transmite los datos por flujo cifrado hacia `restic backup --stdin` y verifica integridad parcial.

## Política y retención predeterminada

- **Programación**: diaria (`*-*-* 03:30:00` + retraso aleatorio de 10 min) mediante `maus-backup.timer`.
- **Retención**: 7 copias diarias, 4 semanales y 3 mensuales (`--prune`).
- **Exclusiones**: omite cachés reconstruibles (`node_modules`, `.cache`, `Cache`, `Code Cache`, `GPUCache`, `.npm`, `tmp`).
- **Verificación**: ejecuta `restic check --read-data-subset=5%` tras cada copia.

## Comandos habituales

```bash
mausctl backup              # Ejecutar backup inmediato y verificarlo
mausctl backup --list       # Listar snapshots disponibles
mausctl backup --verify     # Verificar integridad del repositorio
```

## Copia externa obligatoria para recuperación ante desastres

Por defecto `BACKUP_REPO` apunta a `/var/lib/maus-homeserver/backups/restic` en el disco del anfitrión. **Si ese destino reside en el mismo disco NVMe que `data.qcow2`, protege frente a corrupción lógica o errores de actualización, NO frente al fallo físico del NVMe.**

Configura un destino en disco externo, NAS o copia periódicamente la carpeta del repositorio Restic junto a `/var/lib/maus-homeserver/restic-password` (en ubicaciones separadas o cifrado en tu gestor de claves).
