# Cifrado de datos en reposo

## Tecnología utilizada

- **Disco de datos (`data.qcow2`)**: cifrado **LUKS2** (`aes-xts-plain64`, 512 bits, KDF `argon2id`) sobre `/dev/disk/by-id/virtio-MAUS_DATA`.
- **Swap dentro de la VM**: `/swap-maus` cifrada en modo `plain` con clave aleatoria efímera `/dev/urandom` en cada arranque (`/etc/crypttab`), asegurando que páginas intercambiadas en RAM no sean legibles offline tras apagar.
- **Copias de seguridad**: repositorio **Restic** cifrado con AES-256-CTR + Poly1305-AES y clave aleatoria generada en `/var/lib/maus-homeserver/restic-password` (`0600`).

## Perfiles disponibles

| Perfil | Funcionamiento | Ventajas | Limitaciones honestas |
|---|---|---|---|
| **`standard`** (predeterminado) | Genera `/etc/maus-keys/data.key` (`0400`) en `system.qcow2` dentro de la VM; desbloquea automáticamente al arrancar | Arranque totalmente desatendido tras cortes eléctricos o reinicios del servidor | Si un atacante roba **ambos** archivos (`system.qcow2` + `data.qcow2`) o tiene acceso `root` al anfitrión, puede descifrar el volumen. Solo protege si se extrae `data.qcow2` de forma aislada o frente a borrado/reventa del disco sin `system.qcow2` |
| **`strict`** | Sin archivo clave en disco; LUKS2 protegido únicamente por frase de paso humana (`noauto` en `/etc/crypttab`) | Aunque alguien copie `system.qcow2` y `data.qcow2` apagados, no puede descifrar los datos sin la frase de paso | Requiere intervención tras cada reinicio de la VM mediante `mausctl unlock` antes de que OpenMausBot arranque |

## Qué NO protege el cifrado en disco

- No protege frente a un administrador `root` malicioso o comprometido en el servidor físico mientras la VM esté arrancada y desbloqueada (la RAM de QEMU y las páginas descifradas residen en el anfitrión).
- No cifra por sí solo el disco `system.qcow2` completo del sistema operativo base Debian.

## Recuperación de claves y cambio de frase de paso

- En perfil `standard`, guarda una copia cifrada offline de `/etc/maus-keys/data.key` (extraída desde la VM en entorno seguro) junto a tus backups externos. También puedes añadir una frase de paso de respaldo en el slot 1 de LUKS:
  ```bash
  mausctl guest sudo cryptsetup luksAddKey --key-file /etc/maus-keys/data.key /dev/disk/by-id/virtio-MAUS_DATA
  ```
- En perfil `strict`, si pierdes la frase de paso sin tener otro slot o backup Restic descifrable, **los datos son irrecuperables**. Guarda `restic-password` y la frase LUKS en tu gestor de contraseñas offline.
