# ADR-0005: Caddy único en loopback dentro de la VM con modos SSH y Tailscale Serve

- **Estado**: Aceptado
- **Fecha**: 2026-12-12

## Contexto

Exponer OpenMausBot directamente en `0.0.0.0:8799` dentro de la VM o en interfaces LAN del anfitrión rompería el requisito de privacidad y haría que OpenMausBot considerase locales ciertas peticiones no autenticadas. Se requiere cifrado TLS extremo a extremo, soporte para WebSockets/SSE sin buffering, bloqueo por defecto de webhooks y compatibilidad tanto con túneles SSH como con **Tailscale Serve** del anfitrión.

Adicionalmente, durante las pruebas reales en servidor físico con Tailscale Serve se detectó que definir `http://127.0.0.1:8080` en el `Caddyfile` restringía el listener únicamente a `Host: 127.0.0.1`, devolviendo un `200 OK` vacío ante peticiones reenviadas por Tailscale Serve con `Host: <TAILSCALE_FQDN>`. Y con `admin off`, systemd `reload caddy` falla al intentar contactar `localhost:2019`.

## Decisión

1. Ejecutar un **único** servidor Caddy en loopback dentro de la VM (`bind 127.0.0.1`) con `admin off` y dos bloques opcionales:
   - `https://localhost:8443` (`tls internal` TLS 1.2/1.3) para acceso por túnel SSH (`tunnel.sh` / `connect.sh`).
   - `:8080` + `bind 127.0.0.1` + matcher `@allowed_host host <TAILSCALE_FQDN>` cuando `ACCESS_MODE=tailscale` (devuelve `421 Misdirected Request` a cualquier otro `Host`), alcanzable únicamente mediante el túnel loopback del anfitrión (`maus-tunnel.service` en `127.0.0.1:18799`) servido por `tailscale serve --bg http://127.0.0.1:18799`.
2. Inyectar siempre `header_up X-Forwarded-Proto https` y deshabilitar compresión intermedia (`-Accept-Encoding`) y buffering (`flush_interval -1`).
3. Bloquear `/hooks/*` con `404` salvo `ENABLE_WEBHOOKS=1`, y no habilitar jamás Tailscale Funnel.
4. Usar `systemctl restart caddy` en todos los scripts que actualizan o reinician Caddy.

## Alternativas evaluadas

- **Doble Caddy (anfitrión + VM)**: duplica configuración TLS, certificados y superficie de ataque en el anfitrión.
- **Reenvío `iptables` DNAT hacia la VM**: evita la abstracción explícita en loopback y exige reglas adicionales de encaminamiento.

## Consecuencias

- Cero puertos HTTP/HTTPS abiertos en la LAN del servidor físico.
- Tailscale Serve provee TLS válido para navegadores/móviles dentro del tailnet sin modificar el aislamiento de la VM.

## Referencias

- [templates/Caddyfile.tmpl](../../../templates/Caddyfile.tmpl)
- [scripts/lib/render.py](../../../scripts/lib/render.py)
- [scripts/tailscale-setup.sh](../../../scripts/tailscale-setup.sh)
- [docs/https.md](../https.md) · [docs/tailscale.md](../tailscale.md)
