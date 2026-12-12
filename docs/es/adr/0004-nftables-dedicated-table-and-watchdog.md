# ADR-0004: Tabla `nftables` dedicada `inet maus_guard` y watchdog fail-closed

- **Estado**: Aceptado
- **Fecha**: 2026-12-11

## Contexto

El anfitrión físico es un servidor compartido donde coexisten Docker, Tailscale, acceso SSH de administración y conectividad Wi-Fi en LAN. Las reglas de aislamiento de la VM no deben interferir con el tráfico del anfitrión ni borrar tablas existentes (`nft flush ruleset`), pero deben impedir de forma absoluta que un proceso comprometido dentro de la VM alcance la LAN, el propio anfitrión o interfaces VPN/contenedores.

## Decisión

1. Gestionar exclusivamente `table inet maus_guard` (`add table` + `flush table inet maus_guard` sobre el mismo identificador), validada sintácticamente con `nft -c -f` antes de aplicarse.
2. Evaluar con prioridad `-10` tanto `host_input` como `transit`:
   - Permitir únicamente DHCPv4 (`67/68`) y DNS (`53`) hacia el gateway virtual y tráfico saliente hacia Internet público desde `VM_IP`.
   - Bloquear todo IPv6, falsificación de IP origen (`ip saddr != VM_IP`), direcciones locales del anfitrión (`fib daddr type local`), saltos a interfaces `tailscale*`, `wg*`, `tun*`, `tap*`, `docker*`, `br-*`, `virbr*`, `podman*` y rangos privados/CGNAT/loopback/link-local/metadatos cloud (`169.254.0.0/16`)/documentación/multicast.
3. Aplicar la tabla **antes** de `virsh net-start` y `virsh start` en `scripts/vm-start` (`maus-vm.service`).
4. Ejecutar `maus-guard-watchdog.timer` cada 2 minutos: si la VM está en ejecución y falta `inet maus_guard`, restaura la tabla de inmediato o suspende/destruye la VM (fail-closed).

## Alternativas evaluadas

- **Filtros únicamente en `nwfilter` de libvirt**: no cubre `fib daddr type local` ni bloqueos por interfaz de salida en el enrutamiento del anfitrión con la misma claridad y atomicidad.
- **Unificado mediante `ufw`/`iptables-legacy`**: mezclaría cadenas ajenas del anfitrión/Docker y carece de la atomicidad de tabla dedicada en `nftables`.

## Consecuencias

- El aislamiento permanece operativo y auditable con `sudo nft list table inet maus_guard` sin perturbar Docker ni Tailscale en el anfitrión.
- Efecto esperado: desde dentro de la VM no es alcanzable la red tailnet ni la LAN (incluyendo el autocomprobador `Reach` de `openmausbot pair`).

## Referencias

- [templates/maus-guard.nft.tmpl](../../../templates/maus-guard.nft.tmpl)
- [scripts/vm-start](../../../scripts/vm-start)
- [scripts/guard-watchdog.sh](../../../scripts/guard-watchdog.sh)
- [docs/redes.md](../redes.md)
