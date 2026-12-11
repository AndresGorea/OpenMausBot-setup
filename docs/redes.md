# Redes y firewall de aislamiento

## Topología de red

```mermaid
flowchart TD
    VM["VM maus (192.168.247.10 · eth0 / MAC fijada)"] -->|"virbr-maus"| Guard["nftables table inet maus_guard (priority -10)"]
    Guard -->|"Permitido: DHCP 67/68 + DNS 53 a 192.168.247.1"| HostDNS["dnsmasq libvirt en anfitrión"]
    Guard -->|"Permitido: salida a Internet público (NAT)"| WAN["Internet público"]
    Guard -->|"BLOQUEADO: fib daddr type local"| HostLocal["IPs locales y públicas del anfitrión"]
    Guard -->|"BLOQUEADO: tailscale*, wg*, tun*, docker*, virbr*"| VPN["Interfaces VPN / contenedores / otras VMs"]
    Guard -->|"BLOQUEADO: RFC1918, CGNAT, link-local, 169.254/16"| LAN["LAN doméstica y metadatos cloud"]
    Guard -->|"BLOQUEADO: IPv6 completo"| IPv6["Sin tránsito IPv6"]
```

## Tabla dedicada `inet maus_guard`

- **Nunca vacía reglas ajenas**: solo crea y gestiona `table inet maus_guard` (`config/maus-guard.nft`), preservando intactas las reglas de Tailscale, UFW, Docker o del administrador.
- **Anti-spoofing**: en `transit`, descarta cualquier paquete saliente de `virbr-maus` cuya IP origen no sea exactamente `VM_IP` (`192.168.247.10`).
- **Bloqueo local del anfitrión (`fib daddr type local`)**: impide que la VM alcance los puertos locales del anfitrión incluso si intenta dirigirse a la IP pública actual de la conexión del servidor.
- **Bloqueo de interfaces VPN y puentes**: impide encaminar paquetes de la VM hacia `tailscale*`, `wg*`, `tun*`, `tap*`, `docker*`, `br-*`, `virbr*`, `podman*`.
- **Tráfico entrante a la VM**: `oifname "virbr-maus" ct state != { established, related } counter drop` bloquea conexiones nuevas no solicitadas hacia la VM.

## Persistencia y recuperación ante recarga del firewall (fail-closed)

1. `maus-vm.service` invoca `/usr/local/sbin/maus-vm-start`, que valida (`nft -c -f`) y aplica `maus-guard.nft` **antes** de iniciar `maus-isolated` y `maus`. Si `nft` falla, la VM no arranca.
2. `maus-guard-watchdog.timer` comprueba cada 2 minutos si la tabla `inet maus_guard` sigue cargada mientras `maus` corre. Si una herramienta externa ejecutó `nft flush ruleset`, el watchdog recarga inmediatamente `/etc/maus-homeserver/maus-guard.nft`; si no logra restaurarla, suspende/detiene la VM de inmediato.
