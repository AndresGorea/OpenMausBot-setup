# ADR-0001: Firmware UEFI (OVMF) y máquina Q35 para VM Debian 13 sin salida gráfica

- **Estado**: Aceptado
- **Fecha**: 2026-12-11

## Contexto

La primera versión del instalador definía la VM Debian 13 (`debian-13-genericcloud-amd64`) con arranque Legacy SeaBIOS y `--graphics none`. En despliegues reales sobre Debian 13 y KVM, la VM quedaba bloqueada indefinidamente tras mostrar `Booting 'Debian GNU/Linux'` en la consola serie, sin obtener concesión DHCP ni responder por SSH.

Las pruebas controladas en KVM demostraron de forma reproducible (`tests/test_kvm_boot.sh`) que la combinación SeaBIOS + `-vga none` falla antes de arrancar el kernel en la imagen cloud de Debian 13, independientemente del estado de HPET. Además, depender únicamente de `net-dhcp-leases` sin `network-config` explícito dificulta el diagnóstico si la MAC o la interfaz cambian.

## Decisión

1. Definir la VM siempre con `--machine q35 --boot uefi` (paquete `ovmf`), manteniendo `--graphics none` y consola serie registrada en `/var/log/maus-homeserver/vm-console.log`.
2. Inyectar en `seed.iso` un archivo `network-config` v2 explícito emparejando la MAC fija `VM_MAC` con DHCPv4 e IPv6/RA desactivados.
3. Conservar en `tests/test_kvm_boot.sh` una prueba real de regresión que reproduce el fallo de SeaBIOS y valida el arranque UEFI.

## Alternativas evaluadas

- **Añadir VGA virtual (`-vga std` / Spice) bajo SeaBIOS**: innecesario para un servidor sin escritorio gráfico en hipervisor y añade superficie gráfica extra en QEMU.
- **Usar imagen ISO con instalador Debian (`preseed`)**: multiplica tiempo, fragilidad de instalación y tamaño frente a `genericcloud` verificado por SHA-512.

## Consecuencias

- Arranque determinista de Debian 13 en modo headless (~6-15 s hasta SSH).
- Requiere el paquete `ovmf` en el anfitrión y limpiar `--nvram` al desinstalar la VM (`uninstall.sh`).

## Referencias

- [install.sh](../../../install.sh)
- [scripts/lib/render.py](../../../scripts/lib/render.py)
- [tests/test_kvm_boot.sh](../../../tests/test_kvm_boot.sh)
