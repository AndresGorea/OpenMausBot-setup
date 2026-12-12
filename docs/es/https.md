# Acceso privado y HTTPS

## Principio de autenticación en OpenMausBot

OpenMausBot distingue entre peticiones directas en loopback (tratadas como dueño local sin emparejamiento) y peticiones reenviadas por un proxy inverso con cabeceras `X-Forwarded-For` y `X-Forwarded-Proto` (que exigen sesión emparejada).

Por ello Maus Home Server utiliza **un único proxy Caddy dentro de la VM** (`/etc/caddy/Caddyfile`, puerto `127.0.0.1:8443` en modo SSH o `127.0.0.1:8080` adicional en modo Tailscale), garantizando:

1. **TLS 1.2 / TLS 1.3** obligatorio en el endpoint de cliente (`127.0.0.1:8443`).
2. **Emparejamiento obligatorio**: Caddy inserta `X-Forwarded-For` y `X-Forwarded-Proto: https`, por lo que ninguna sesión remota por túnel SSH ni Tailscale puede eludir el código de emparejamiento.
3. **WebSockets y SSE**: `flush_interval -1` y `header_up -Accept-Encoding` aseguran el streaming de chats y el visor de escritorio remoto sin abrir puertos directos noVNC.
4. **Webhooks cerrados por defecto**: `/hooks/*` responde `404` salvo que configures explícitamente `ENABLE_WEBHOOKS=1`.

## Flujo con túnel SSH + CA privada

```mermaid
sequenceDiagram
    participant C as Cliente (Navegador)
    participant H as Anfitrión (127.0.0.1:18799)
    participant V as VM Caddy (127.0.0.1:8443 TLS)
    participant O as OpenMausBot (127.0.0.1:8799)

    C->>H: ssh -L 127.0.0.1:8443:127.0.0.1:18799
    H->>V: ssh -L 127.0.0.1:18799:127.0.0.1:8443
    C->>V: HTTPS GET / (validado con maus-ca.crt)
    V->>O: HTTP + X-Forwarded-For + X-Forwarded-Proto: https
    O-->>C: Pantalla de emparejamiento / App autenticada
```

### Confianza en la CA privada

- Exporta únicamente el certificado público:
  `ssh usuario@servidor.example '/usr/local/libexec/maus-homeserver/cert.sh' > maus-ca.crt`
- Compara la huella SHA-256 con la mostrada en consola de la VM:
  `mausctl guest sudo openssl x509 -in /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt -noout -fingerprint -sha256`
- Importa `maus-ca.crt` en un perfil dedicado del navegador (o almacén de confianza del sistema). Nunca desactives la validación TLS (`-k` o aceptar avisos).
- **Renovación y revocación**: Caddy renueva el certificado de servidor automáticamente. Si alguna vez necesitas rotar la CA completa, borra `/var/lib/caddy/.local/share/caddy/pki/authorities/local` dentro de la VM, reinicia `caddy`, retira el certificado anterior de tus dispositivos e importa el nuevo.
- **Implicación de instalar una CA propia**: cualquier dispositivo donde confíes en una CA acepta certificados firmados por ella. Por ello la clave privada de la CA permanece exclusivamente en `/var/lib/caddy` (permisos restringidos dentro de la VM) y jamás se exporta ni se copia a Git.
