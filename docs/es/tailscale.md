# Acceso remoto con Tailscale Serve

## Diseño seguro sin exponer la VM

Cuando seleccionas `ACCESS_MODE=tailscale`, **no** se instala Tailscale dentro de la VM ni se modifican las ACL, rutas de subred ni opciones de exit node de tu tailnet. Tampoco se activa jamás **Tailscale Funnel** (Internet público).

En su lugar:

1. El anfitrión mantiene un túnel SSH interno en loopback (`maus-tunnel.service`, `127.0.0.1:18799 -> VM 127.0.0.1:8080`).
2. `tailscale serve --bg --https=443 http://127.0.0.1:18799` termina HTTPS con el certificado MagicDNS del anfitrión y reenvía el tráfico únicamente desde dispositivos autorizados de tu tailnet.
3. Caddy en la VM escucha en `127.0.0.1:8080`, comprueba que la cabecera `Host` coincida exactamente con `TAILSCALE_FQDN` (rechazando cualquier otro `Host` con `421`) y añade `X-Forwarded-Proto: https` para que OpenMausBot exija emparejamiento y cookies `Secure`.

## Requisitos en tu cuenta Tailscale

1. El servidor físico debe tener Tailscale conectado (`tailscale status`).
2. **MagicDNS** y **HTTPS Certificates** deben estar habilitados en `https://login.tailscale.com/admin/dns`.
3. Ejecuta:

```bash
mausctl tailscale apply
```

Para desactivarlo en cualquier momento:

```bash
mausctl tailscale off
```

## Privacidad y registros de Certificate Transparency (CT)

Al emitir certificados TLS válidos mediante Tailscale (`*.ts.net`), la autoridad certificadora pública registra el FQDN completo del nodo (por ejemplo `nombre-maquina.tailnet.ts.net`) en los **registros públicos de Certificate Transparency (CT)**. Aunque el acceso siga restringido a tu tailnet privada, el **nombre del dispositivo** es visible públicamente en buscadores como `crt.sh`. Utiliza un nombre de máquina genérico en Tailscale si deseas evitar revelar información sobre el propósito del servidor.
