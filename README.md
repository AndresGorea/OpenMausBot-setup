# Maus Home Server — KVM + Podman rootless

Instalador por etapas para un Debian anfitrión de 8 GiB. VM Debian 13 minimal (amd64), 3584 MiB, 2 vCPU, disco QCOW2 de 50 GiB, swap invitada 2 GiB. OpenMausBot con su receta upstream de Podman y un único escritorio privado XFCE (2 GiB). No se instala un segundo escritorio en el invitado. El navegador es el incluido por la imagen oficial; Chromium concreto depende de la distribución de esa imagen.

**Estado: prototipo revisado estáticamente, NO desplegado ni probado de extremo a extremo.** No se pudo acceder al servidor privado desde el entorno de creación. No se incluyen claves, contraseñas ni tokens. No se abre ningún puerto web en LAN ni Internet. El SSH existente del host no se modifica. No es una auditoría de seguridad de OpenMausBot.

## Instalación

Desde un ordenador que ya pueda acceder por SSH al servidor, copia el archivo `maus-homeserver.zip` y descomprímelo:

```bash
scp maus-homeserver.zip andres@192.168.1.50:~/
ssh andres@192.168.1.50
cd ~
unzip maus-homeserver.zip
cd maus-homeserver
chmod 700 .
chmod +x install.sh scripts/*.sh scripts/vm-start scripts/release-select.py
git log -1 --oneline
./install.sh --check
```

La comprobación no instala nada. Exige Debian amd64, /dev/kvm, 2 CPU lógicas, 4096 MiB de MemAvailable (no RAM libre solamente), 60 GiB disponibles en /var/lib, y que la red 192.168.247.0/24 no coincida con rutas existentes. Si falla, **no fuerces** la instalación; revisa los servicios y la capacidad del disco. Si falta unzip, python3 o ip, instala los paquetes unzip, python3 o iproute2 según corresponda antes de repetir. La carpeta debe ser privada: `chmod 700 ~/maus-homeserver`.

```bash
./install.sh --apply
```

Esto instala paquetes KVM/libvirt en el host, descarga la imagen Debian cloud por HTTPS, verifica SHA512 contra el manifiesto Debian, crea la VM y su red NAT dedicada, carga reglas nftables exclusivas para ella, configura cloud-init con una clave SSH nueva y arranca el invitado. Puede solicitar tu contraseña sudo localmente. **No ejecuta actualización general del host** ni reinicia Docker. Instalar libvirt puede iniciar la red default de libvirt; revisa el resultado. No usa Proxmox ni escritorio en el host. La VM se inicia con systemd tras cargar su firewall, no con el autostart nativo de libvirt.

### Punto de control de compatibilidad

La receta upstream, a fecha de revisión, apunta a Podman 5.8.3 y podman-compose 1.6.0; la validación principal fue WSL2. Debian 13 estable puede ofrecer versiones anteriores (5.4.2 / 1.3.0). El instalador se detiene después de preparar el invitado si son inferiores. No se mezclan repositorios testing/sid ni se desactivan mecanismos de seguridad.

Si aceptas probar esas versiones dentro de la VM aislada:

```bash
./scripts/resume.sh --allow-untested-podman
```

También se puede ejecutar todo con `./install.sh --apply --allow-untested-podman` desde una instalación limpia, pero es preferible hacerlo por etapas. Si falla Compose, conserva logs, no añadas `--privileged` ni un socket Docker del anfitrión. La compilación desde fuentes puede agotar 3,5 GiB; la swap de 2 GiB es un colchón, no una garantía. No ampliar la VM sin comprobar recursos del host. El checkout registra el commit en `/home/omb/omb-commit.txt`. Se parte del tag v0.1.201 publicado el 10/12/2026; no se ha verificado criptográficamente su firma. La versión inicial está fijada a v0.1.201; después se aplica el mantenimiento semanal descrito abajo.

## Acceso desde tu ordenador

En una terminal de tu ordenador (no en el servidor):

```bash
ssh -o ExitOnForwardFailure=yes -L 127.0.0.1:8443:127.0.0.1:18799 andres@192.168.1.50 '~/maus-homeserver/scripts/tunnel.sh'
```

Mantén la terminal abierta y visita `https://localhost:8443`. El primer túnel enlaza tu equipo al host y el segundo al Caddy TLS local de la VM. Ningún puerto web queda publicado en LAN o WAN. El puerto 8443 local y 18799 en loopback del host deben estar libres. Si no puedes conectar, comprueba el reenvío TCP de SSH (no lo abras a Internet).

Antes de abrir la web, desde el ordenador cliente exporta **solo el certificado público** de la CA privada:

```bash
ssh andres@192.168.1.50 '~/maus-homeserver/scripts/cert.sh' > maus-ca.crt
openssl x509 -in maus-ca.crt -noout -subject -fingerprint -sha256
```

Compara la huella con la que obtienes directamente en la consola del invitado (`sudo openssl x509 -in /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt -noout -fingerprint -sha256`). Importa el certificado como autoridad de confianza en un perfil de navegador dedicado si es posible (Firefox: Ajustes → Privacidad y seguridad → Certificados → Ver certificados → Autoridades → Importar). En Chromium puede ser necesario instalarlo en el almacén de certificados del sistema. No aceptes avisos de certificado ni uses `curl -k`. Prueba `curl --cacert maus-ca.crt https://localhost:8443/api/health` mientras el túnel está abierto. Caddy renueva los certificados de servidor automáticamente; si se regenera la CA, verifica e importa la nueva. La clave privada de CA queda en el invitado y nunca se publica. Retira la CA del almacén de confianza si dejas de usar el servicio.

HTTPS y SSH cifran el tráfico del cliente al invitado. El proxy local reenvía HTTP solo por loopback. No ocultan IP, horarios, volumen de tráfico, ni lo que ven la aplicación, el administrador del host, los sitios visitados y el proveedor de IA. No es anonimato, ni cifrado de extremo a extremo frente al propio servidor. El disco virtual no está cifrado por este instalador. El DNS de la VM usa el gateway y puede revelar dominios. Para acceso exterior, emplea una VPN privada ya configurada; no redirijas puertos desde el router. Usa una clave SSH en el host, cambia cualquier contraseña débil y verifica las huellas SSH antes de aceptar. No desactives la autenticación por contraseña del host hasta haber probado el acceso por clave en otra sesión.

Para generar un código de emparejamiento, desde el host:

```bash
./scripts/guest.sh
sudo -iu omb
export XDG_RUNTIME_DIR=/run/user/$(id -u)
cd ~/OpenMausBot/deploy/podman
PODMAN_COMPOSE_PROVIDER=podman-compose podman compose --env-file .env -f compose.yaml exec omb openmausbot pair
```

El código y la sesión son secretos; no los copies a Git. Utiliza el acceso autenticado de la aplicación. No confíes en que la interfaz considere automáticamente seguro un cliente que llega por loopback. Comprueba el comportamiento de emparejamiento siguiendo `docs/acceptance.md`.

## Motor de IA

Por defecto `ENGINES=` está vacío: no se instala automáticamente ningún CLI de IA de terceros, ni se contratan servicios. Elige un proveedor remoto. Dentro del usuario `omb`, edita `~/OpenMausBot/deploy/podman/.env` y fija versiones de los paquetes que decidas instalar según upstream (por ejemplo, `@openai/codex@VERSION` o `@anthropic-ai/claude-code@VERSION`, sustituyendo VERSION por una versión real revisada). Después ejecuta, desde esa carpeta:

```bash
export PODMAN_COMPOSE_PROVIDER=podman-compose
podman compose --env-file .env -f compose.yaml up -d --build
```

Sigue el proceso de autenticación oficial de tu proveedor dentro del contenedor `omb`. No pongas claves API en el repositorio ni uses cuentas con acceso irrestricto. Establece límites de gasto y permisos de aprobación. No presupongas que una suscripción de chat cubre las llamadas del agente.

## Escritorio y utilidades

En OpenMausBot: Settings → Desktops & browser → Private desktops → Set up/Manage → Details. Prepara la imagen, selecciona **Per bot**, máximo 1. Asigna **Private desktop** al bot y créalo desde Screen. Los nombres pueden cambiar entre versiones. El escritorio utiliza un contenedor, no KVM anidado. Los 2 GiB del escritorio están dentro de los 3,5 GiB de la VM. En el config inicial se fija el mínimo de 2 GiB, con 2 CPUs. Revisa esos valores después de iniciar el servidor; no se sobrescribe una configuración existente.

Usa el navegador de la imagen gestionada antes de instalar otro. Para utilidades básicas, abre una terminal del escritorio como `cua`, copia allí el contenido de `scripts/desktop-tools.sh` (por ejemplo mediante el editor del escritorio o al espacio de trabajo) y ejecútalo allí. **No ejecutes este script en el host ni en el Linux base del invitado**. También puedes ejecutar `./scripts/status.sh` para identificar el nombre del contenedor del escritorio y, desde el host, `./scripts/install-desktop-tools.sh NOMBRE_DEL_CONTENEDOR` para instalar las herramientas sin abrir una terminal gráfica. Contiene LibreOffice Writer/Calc/Impress, Thunar, Mousepad, visor PDF, imagen, FFmpeg, ImageMagick, OCR español, Python y CLI. Algunos ya estarán instalados o pueden no existir con esos nombres según la base de la imagen. Si necesitas GIMP, instálalo posteriormente con `sudo apt-get install gimp`. Si la imagen no tiene Chromium y lo necesitas específicamente, comprueba `apt-cache policy chromium` antes de instalarlo; no dupliques navegadores innecesariamente. Las aplicaciones instaladas dentro del contenedor se pierden al recrearlo; el espacio de trabajo/perfil es persistente según upstream. Guarda documentos allí. No se modifica la imagen oficial ni se presupone que una imagen derivada pase las validaciones de seguridad de MausBot.

## Uso habitual

```bash
./scripts/status.sh      # RAM, VM, reglas, contenedores, health
./scripts/guest.sh       # shell de administración del invitado
sudo systemctl status maus-vm.service
sudo virsh -c qemu:///system dominfo maus
```

Para administración interna, `sudo -iu omb` en la VM y `export XDG_RUNTIME_DIR=/run/user/$(id -u)`. Evita ejecutar Podman como root. El usuario omb no tiene sudo en el invitado; `mausadmin` es una cuenta separada para gestión. El socket Podman da al servidor control sobre todos los contenedores de omb; por eso la VM sigue siendo necesaria. El código de la aplicación no debe recibir acceso al usuario administrador ni al host.

## Límites y decisiones

- 3584 MiB es RAM del invitado, **no** límite absoluto del proceso QEMU ni del servidor físico. QEMU y cachés pueden superar el presupuesto de 4 GiB total; mide antes de activar otros trabajos. Si el máximo de 4 GiB físicos es estricto, comienza con 3072 MiB (modifica `--memory 3584` antes de crear la VM), aceptando más riesgo de OOM. No se configura un cgroup hard limit de QEMU porque matarlo puede corromper sesiones y datos.
- Un escritorio puede quedarse sin RAM antes que el invitado: upstream impone 2 GiB mínimo y no ofrece swap adicional al contenedor. Chrome con varias pestañas puede agotar ese límite. Evita navegación paralela y cierra sesiones inactivas. No se instala un segundo escritorio. No está confirmado un apagado automático del escritorio por inactividad.
- El disco virtual puede crecer a 50 GiB; no es una reserva fija. Deja margen físico y evita snapshots ilimitados. No se impone cuota independiente por contenedor.
- La imagen Debian se verifica contra manifiesto HTTPS de la misma fuente; eso comprueba integridad, no una firma independiente. Para fijar una imagen previamente verificada, exporta `DEBIAN_IMAGE_SHA512` con el SHA512 esperado antes de instalar. No se ha comprobado una firma GPG aquí.
- Se bloquean conexiones nuevas VM→host excepto DNS/DHCP y VM→rangos privados/reservados; IPv6 en el tránsito se bloquea. Internet saliente sigue disponible. El firewall no evita exfiltración a Internet ni acceso a destinos internos que usen IP públicas, proxies o NAT hairpin. Revisa rutas públicas internas y DNS. El host debe conservar la tabla al recargar firewalls; `nft flush ruleset` la elimina. No se toca el firewall existente fuera de la tabla dedicada. Si Docker/UFW rechaza el tránsito, no se deshabilita su política global: revisa reglas específicas y `docs/acceptance.md`.
- La clave de administración se genera localmente en `.state/` y queda excluida de Git. Se usa TOFU para el primer host key SSH; verifica la huella desde consola si tu modelo de amenazas lo requiere. No se monta ninguna carpeta host dentro de la VM.

## Referencias oficiales

- https://github.com/milind-soni/OpenMausBot/tree/main/deploy/podman
- https://github.com/milind-soni/OpenMausBot/blob/main/docs/verification/podman-self-hosting.md
- https://docs.openmausbot.com/docs/computers/local-vm
- https://www.debian.org/distrib/
- https://cloud.debian.org/images/cloud/trixie/
- https://libvirt.org/formatnetwork.html
- https://docs.podman.io/

Consulta `docs/acceptance.md` y `docs/recovery.md` antes de incorporar datos reales.

## Mantenimiento automático (v2)

- La VM instala actualizaciones de seguridad de Debian mediante unattended-upgrades, sin reinicios automáticos. El host no se actualiza ni reinicia automáticamente por este proyecto.
- `maus-update.timer` comprueba cada domingo a las 04:00 UTC del invitado (+ hasta 15 min). Selecciona releases oficiales no preliminares con al menos 48 h de antigüedad, sin hacer `git pull` de main. **No equivale al canal estable oficial** de la imagen Docker. El stack completo Podman se construye desde código, por lo que este actualizador es propio y experimental.
- Antes de cambiar la versión construye una imagen etiquetada en un worktree temporal; si falla, la versión anterior permanece. Aplaza si hay escritorios u otros contenedores en ejecución, espacio insuficiente o checkout modificado. No detecta todos los chats activos: puede interrumpir tareas. Para permitir actualizaciones, cierra el escritorio al menos una vez a la semana.
- Detiene la app, copia sus datos a un archivo tar privado, cambia a la nueva versión y comprueba la salud. Si falla, intenta restaurar revisión, entorno y copia de datos. No garantiza compatibilidad funcional de motores/escritorio; una interrupción eléctrica o fallo de recuperación requiere intervención. Conserva imágenes y copias recientes; revisa el espacio libre. No ejecuta podman system prune. Una actualización fallida no se reintenta automáticamente para ese tag.
- Las herramientas de escritorio instaladas con apt no son parte de la imagen del servidor; pueden perderse al recrear el escritorio. El script de utilidades se puede volver a ejecutar. El navegador gestionado y sus imágenes se actualizan por el mecanismo de OpenMausBot, no por el temporizador del servidor. Revisa actualizaciones de escritorio en su panel. Los paquetes de motor fijados en ENGINES requieren revisión manual.

```bash
./scripts/update.sh now      # comprobar/actualizar ahora (puede tardar en compilar)
./scripts/update.sh logs     # ver resultado
./scripts/update.sh pause    # pausar actualización automática
./scripts/update.sh enable   # reactivar
./scripts/status.sh          # estado y consumo
```

No se incluyen contraseñas, tokens ni la clave CA. `.state/`, certificados, imágenes y archivos de datos están excluidos por `.gitignore`. Sube únicamente archivos del repositorio; no copies datos del invitado. Revisa `git status --ignored` antes de publicar. Para subirlo, crea un repositorio vacío en tu cuenta y ejecuta:

```bash
git remote add origin https://github.com/TU_USUARIO/TU_REPOSITORIO.git
git push -u origin HEAD:main
```

No se concede acceso a una cuenta Git ni se sube el repo automáticamente. Consulta `docs/recovery.md` para recuperación de actualizaciones y `docs/acceptance.md` para pruebas HTTPS y aislamiento. La validación local solo cubre sintaxis y selección de releases, no un despliegue real.
