> **Language / Idioma:** **English** | [Español](es/administracion.md)

# Daily Administration (`mausctl`)

Once installed, `/usr/local/bin/mausctl` wraps all routine operations without requiring manual `virsh`, `nft`, `podman`, or `systemd` invocations (see also [docs/configuracion.md](configuracion.md) for all units, ports, and FHS paths):

```bash
mausctl status                 # Host, VM, firewall, containers, RAM, and TLS summary
mausctl doctor                 # Active health checks with remediation steps
mausctl start                  # Enforce firewall and start VM
mausctl stop                   # Graceful ACPI shutdown (wait for shut off)
mausctl restart                # Graceful VM restart
mausctl console                # Serial console (Ctrl+] to exit)
mausctl guest                  # Admin SSH shell (mausadmin) inside the VM
mausctl pair                   # Generate OpenMausBot pairing code (or --phone)
mausctl unlock                 # Unlock LUKS2 data disk (strict profile)
mausctl update check           # Check if an eligible stable release exists
mausctl update now             # Run guarded OpenMausBot update now
mausctl update logs            # View logs from last update run
mausctl backup                 # Run encrypted Restic backup now
mausctl restore --snapshot ID  # Restore snapshot from Restic
mausctl diag-export            # Export redacted diagnostic bundle
```

## Credential and Secret Locations (Outside Git)

| Secret / Credential | Path | Permissions |
|---|---|---|
| Admin SSH private key to VM | `/var/lib/maus-homeserver/ssh/guest_ed25519` | `0600` (host) |
| Restic repository passphrase | `/var/lib/maus-homeserver/restic-password` | `0600` (host) |
| LUKS2 keyfile (`standard` profile only) | `/etc/maus-keys/data.key` | `0400` (inside VM) |
| Caddy CA private key | `/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.key` | `caddy` user (inside VM) |
| Sessions, bots & AI provider keys | `/var/lib/maus-data/openmausbot/.openmausbot/` | `0700` `omb` user (inside VM) |
