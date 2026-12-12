# Modelo de amenazas

## Activos protegidos

1. Servicios del servidor físico anfitrión (SSH, Tailscale, servicios locales, archivos del administrador).
2. Dispositivos de la red doméstica (router, NAS, cámaras, impresoras, equipos personales).
3. Conversaciones, archivos de trabajo, credenciales de proveedores IA y sesiones de navegador almacenadas en OpenMausBot.

## Qué protege cada capa (y qué NO promete)

| Amenaza | Protección real | Limitaciones y riesgo residual |
|---|---|---|
| **Bot comprometido o prompt injection web** | Contenedor rootless sin `sudo` + aislamiento dentro de VM KVM + `inet maus_guard` | Puede acceder a Internet público saliente; puede acceder a destinos internos si se configuran proxies públicos o NAT hairpin en router |
| **Escaneo o conexión desde VM hacia anfitrión / LAN / VPN** | Bloqueo `host_input`, `fib daddr type local`, rangos privados/CGNAT/link-local y `oifname` VPN/puentes | DNS saliente pasa por el gateway virtual (`192.168.247.1:53`), que usa los DNS configurados en el anfitrión |
| **Interceptación de tráfico cliente↔servidor en Wi-Fi / LAN / Internet** | Túnel SSH + Caddy TLS 1.2/1.3 (o Tailscale WireGuard + HTTPS) + emparejamiento | **No es anonimato**: no oculta horas de conexión, volumen ni IP pública frente a ISP, proveedores IA o sitios web visitados |
| **Robo físico o copia offline de `data.qcow2`** | Cifrado LUKS2 (perfil `standard` o `strict`) + swap cifrada efímera | Con perfil `standard` (keyfile en `system.qcow2`), si el atacante obtiene ambos discos o acceso `root` al anfitrión puede abrir los datos; con perfil `strict` el disco queda cerrado tras apagado |
| **Telemetría hacia terceros** | `OMB_OFF_THE_GRID=1` en OpenMausBot | Los proveedores de IA elegidos (OpenAI, Anthropic, etc.) reciben los prompts y archivos que tú o el bot les enviéis |
| **Pérdida por actualización fallida o borrado accidental** | Rollback automático de imagen/entorno/datos + backups Restic pull cifrados en anfitrión | Un backup guardado únicamente en el mismo NVMe físico no protege frente a fallo eléctrico/físico total de ese NVMe: copia el repositorio Restic a un medio externo |

## Regla sobre DNS y privacidad de red

- La VM resuelve nombres a través del gateway virtual (`192.168.247.1`), por lo que el resolvedor configurado en el anfitrión ve los dominios consultados por el asistente y su navegador.
- El acceso HTTPS de Tailscale publica el nombre DNS del nodo (`*.ts.net`) en registros públicos de **Certificate Transparency (CT)**. Usa un nombre neutro en Tailscale si no quieres asociar datos personales al nombre de máquina.
