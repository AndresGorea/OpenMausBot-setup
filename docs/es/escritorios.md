# Escritorios privados y aplicaciones

## Escritorios gestionados por OpenMausBot

OpenMausBot crea escritorios XFCE aislados mediante Podman rootless usando la imagen oficial fijada por digest `docker.io/trycua/xfce-cua` a través de `podman-remote` y `OMB_LOCAL_VM_PATH_MAP`.

- Configuración inicial en `/var/lib/maus-data/openmausbot/.openmausbot/config.json`:
  - `mode: "per-bot"`, `maxInstances: 1`, `memoryGb: 2`, `cpus: 2`, `idleTimeoutMinutes: 60`.
- El navegador principal es el incluido por la imagen oficial; no se instala un segundo escritorio completo en la VM ni se duplica navegador innecesariamente.
- El espacio de trabajo `/home/cua/workspace` y el perfil del navegador persisten en `/var/lib/maus-data/openmausbot` entre recreaciones del escritorio.

## Perfiles de herramientas (`desktop-tools.sh`)

Puedes instalar utilidades en un escritorio activo desde el anfitrión sin abrir terminal gráfica:

```bash
mausctl status                                   # Identifica el nombre del contenedor escritorio
mausctl desktop-tools NOMBRE_CONTENEDOR recommended
```

Perfiles disponibles:

- **`basic`**: `thunar`, `mousepad`, `git`, `curl`, `wget`, `jq`, `sqlite3`, `zip`, `unzip`, `p7zip-full`, `htop`.
- **`office`**: `basic` + `libreoffice-writer`, `libreoffice-calc`, `libreoffice-impress`, `evince`, `ristretto`, `poppler-utils`.
- **`dev`**: `basic` + `python3`, `python3-venv`, `python3-pip`, `build-essential`, `ripgrep`.
- **`multimedia`**: `basic` + `ffmpeg`, `imagemagick`, `tesseract-ocr`, `tesseract-ocr-spa`, `tesseract-ocr-eng`.
- **`recommended`** (predeterminado): `basic` + `office` + `multimedia`.

## Persistencia y reaplicación al recrear el escritorio

Los paquetes instalados con `apt` dentro del contenedor no sobreviven cuando OpenMausBot recrea el contenedor desde la imagen base (aunque `/home/cua/workspace` sí persiste). Para facilitar la reaplicación:

1. `desktop-tools.sh` guarda el perfil seleccionado en `/home/cua/workspace/.maus-desktop-profile` y genera `/home/cua/workspace/bin/reapply-desktop-tools.sh`.
2. Tras recrear un escritorio, ejecuta simplemente `mausctl desktop-tools NUEVO_CONTENEDOR recommended` (es idempotente y omite paquetes ya presentes).
3. Para paquetes adicionales ocasionales dentro del usuario `cua`, prefiere instalaciones de usuario (`pip install --user` o binarios en `~/.local/bin`), que sí persisten en el workspace durable.
