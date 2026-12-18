> **Language / Idioma:** **English** | [Español](es/resolucion-problemas.md)

# Troubleshooting

## 1. Quick Diagnostics

Always start with:

```bash
mausctl doctor
```

To share sanitized logs without leaking secrets, emails, IPs, or `*.ts.net` names:

```bash
mausctl diag-export /tmp/maus-diag.tar.gz
```

## 2. Common Issues and Fixes

| Symptom | Typical Cause | Resolution |
|---|---|---|
| VM hangs at `Booting 'Debian GNU/Linux'` (v1 prototype) | Legacy SeaBIOS with `-vga none` on `debian-13-genericcloud` | v2 enforces `--boot uefi` (OVMF) + `--machine q35`. Check `sudo virsh dumpxml maus` contains `<loader ... OVMF>` |
| `mausctl doctor` shows `Data disk NOT mounted` | `strict` profile after reboot or detached `virtio-MAUS_DATA` | Under `strict`, run `mausctl unlock` and enter your LUKS2 passphrase |
| `preflight.sh` fails on IPv4 route conflict | Another LAN/VPN/Docker subnet uses `192.168.247.0/24` | Override `VM_SUBNET`, `VM_GATEWAY`, `VM_IP`, and `VM_DHCP_*` in your `--config` file |
| OpenMausBot does not answer on `/api/health` | First image pull still running or startup error | Check inside VM: `mausctl guest sudo runuser -u omb -- journalctl --user -u openmausbot -n 80` |
| Browser TLS warning over SSH tunnel | Caddy public CA cert not imported or regenerated | Export `maus-ca.crt` via `mausctl cert-export`, verify SHA-256 fingerprint, and import into browser |
| `inet maus_guard` disappeared after external firewall reload | External tool ran `nft flush ruleset` | `maus-guard-watchdog.timer` restores it automatically or stops the VM; run `sudo systemctl restart maus-vm.service` |
| Interrupted weekly update (`in-progress` marker) | Power loss or failure during update | Check `mausctl update logs` and run `mausctl update rollback` |
| `mausctl pair` shows `Reach ✗ ... doesn't reach this server` | Normal behavior: VM is isolated from tailnet/LAN by `inet maus_guard` | Confirm host edge (`mausctl tailscale status` or SSH tunnel) is active and open the URL from your client |
| `tailscale apply` reports HTTPS Certificates disabled | MagicDNS or HTTPS Certificates disabled in Tailscale admin | Enable both at `https://login.tailscale.com/admin/dns` and re-run `mausctl tailscale apply` |
| `systemctl reload caddy` fails with `connection refused` on `:2019` | `Caddyfile` disables `admin off` by design | Validate with `sudo caddy validate --config /etc/caddy/Caddyfile` and run `sudo systemctl restart caddy` |
| `mausctl doctor` reports VM/firewall `[FAIL]` without prompt | Expired `sudo` cache in non-interactive shell | Refresh `sudo -v` in an interactive shell and re-run `mausctl doctor` |
| Reinstall `--keep-data` missing keyfile for prior `data.qcow2` | `system.qcow2` (`/etc/maus-keys/data.key`) was removed under `standard` profile without backup | Restore keyfile backup or run `./uninstall.sh --purge-data` if old disk was empty before reinstalling |
| After host reboot, guest root is read-only, `data.qcow2` is unmounted, and `maus-tunnel.service` is `failed` | Missing `systemd-cryptsetup` in Debian 13 guest (split from `systemd` package) caused `/etc/crypttab` timeout; `maus-tunnel.service` hit `StartLimitBurst` before VM SSH came up | Install `systemd-cryptsetup` in the guest (`sudo mount -o remount,rw / && sudo apt-get install -y systemd-cryptsetup`), update `maus-tunnel.service` (`StartLimitIntervalSec=0`, `Restart=always`), and reboot |

## 3. Serial Console Debugging

```bash
tail -n 60 /var/log/maus-homeserver/vm-console.log
mausctl console   # Press Ctrl+] to detach
```
