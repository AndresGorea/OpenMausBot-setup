# ADR-0002: Podman rootless Quadlet con imagen oficial fijada por digest `@sha256`

- **Estado**: Aceptado
- **Fecha**: 2026-12-11

## Contexto

OpenMausBot debe correr en un servidor físico compartido con **8 GiB de RAM**, asignando **3584 MiB** a la VM. Compilar la imagen localmente dentro de la VM (`podman-compose --build` con dependencias Node/Chromium) saturaba la memoria y elevaba enormemente el tiempo de despliegue y la superficie de dependencias.

Al mismo tiempo, OpenMausBot upstream soporta oficialmente Podman >= 4.9 mediante `deploy/podman/install.sh --local-vm` e imagen precompilada publicada en GHCR, y Debian 13 incluye Podman `5.4.2` con soporte nativo de generadores Quadlet (`systemd`).

## Decisión

1. Ejecutar OpenMausBot exclusivamente dentro de la VM bajo el usuario sin privilegios `omb` (sin `sudo`) mediante Podman rootless y archivo Quadlet `~/.config/containers/systemd/openmausbot.container`.
2. Descargar el tag inicial configurado (`OMB_INITIAL_TAG`), resolver su `@sha256:...` real mediante `podman image inspect` y fijar la unidad Quadlet al digest inmutable (`ghcr.io/milind-soni/openmausbot@sha256:...`).
3. Descargar `podman-remote` estático `v5.8.3` verificado por SHA-256 para que el contenedor gestione escritorios `localVm` vía socket de usuario `omb`.
4. Iniciar y reiniciar `openmausbot.service` con `systemctl --user restart` tras `daemon-reload`, ya que las unidades generadas por Quadlet quedan habilitadas por el generador y fallan ante `systemctl enable`.

## Alternativas evaluadas

- **Docker Engine con daemon root en la VM**: innecesario existiendo soporte oficial Podman rootless en Debian 13; añade daemon privilegiado persistente.
- **Compilación local desde Git**: incompatible con presupuesto de RAM de 3584 MiB y sin beneficios frente al digest publicado.

## Consecuencias

- Consumo en reposo verificado dentro de la VM: ~673 MiB RAM totales en el invitado incluyendo `openmausbot` y `caddy`.
- Las actualizaciones automáticas solo cambian el digest fijado y pueden revertirse exactamente a la imagen previa.

## Referencias

- [scripts/guest-bootstrap.sh](../../../scripts/guest-bootstrap.sh)
- [scripts/guest-update.sh](../../../scripts/guest-update.sh)
