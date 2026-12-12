#!/usr/bin/env python3
"""Safe template, Caddyfile, and cloud-init renderer for Maus Home Server."""

from __future__ import annotations

import argparse
import json
import pathlib
import re

PLACEHOLDER_RE = re.compile(r"\{\{([A-Z0-9_]+)\}\}")


def render_template(template_text: str, values: dict[str, str]) -> str:
    """Replace ``{{KEY}}`` placeholders while enforcing complete variable coverage.

    Args:
        template_text: Raw template content.
        values: Substitution mapping ``KEY -> value``.

    Returns:
        Rendered text with no unresolved placeholders.

    Raises:
        KeyError: If any key referenced in the template is missing from ``values``.
        ValueError: If any placeholder remains unresolved after substitution.
    """
    def repl(match: re.Match[str]) -> str:
        key = match.group(1)
        if key not in values:
            raise KeyError(f"Missing template variable: {key}")
        return values[key]

    rendered = PLACEHOLDER_RE.sub(repl, template_text)
    leftover = PLACEHOLDER_RE.findall(rendered)
    if leftover:
        raise ValueError(f"Unresolved placeholders: {leftover}")
    return rendered


def build_caddyfile(
    template_path: pathlib.Path,
    client_https_port: int,
    enable_webhooks: bool,
    access_mode: str,
    tailscale_fqdn: str,
) -> str:
    """Generate the guest ``Caddyfile`` for SSH tunnel or Tailscale Serve access.

    In ``tailscale`` mode, the site block uses ``:8080`` combined with
    ``bind 127.0.0.1`` instead of ``http://127.0.0.1:8080`` so Caddy accepts the
    ``Host`` header forwarded by Tailscale Serve and validates it against
    ``@allowed_host host <tailscale_fqdn>``, returning ``421`` otherwise.

    Args:
        template_path: Path to ``templates/Caddyfile.tmpl``.
        client_https_port: Internal loopback HTTPS port inside the VM.
        enable_webhooks: Whether to proxy ``/hooks/*`` or respond with ``404``.
        access_mode: ``"ssh"`` or ``"tailscale"``.
        tailscale_fqdn: Full MagicDNS hostname when ``access_mode == "tailscale"``.

    Returns:
        Complete ``Caddyfile`` content ready for ``caddy validate``.

    Raises:
        ValueError: If ``access_mode == "tailscale"`` and ``tailscale_fqdn`` is empty.
    """
    if enable_webhooks:
        webhook_directive = "        reverse_proxy 127.0.0.1:8800"
    else:
        webhook_directive = "        respond 404"

    tailscale_block = ""
    if access_mode == "tailscale":
        if not tailscale_fqdn:
            raise ValueError("TAILSCALE_FQDN is required when access_mode=tailscale")
        tailscale_block = f"""
# Loopback-only listener for Tailscale Serve (enforces exact Host and pairing).
:8080 {{
    bind 127.0.0.1
    @allowed_host host {tailscale_fqdn}
    handle @allowed_host {{
        encode zstd gzip
        header {{
            -Server
            X-Content-Type-Options nosniff
            Referrer-Policy no-referrer
        }}
        handle /hooks/* {{
{webhook_directive}
        }}
        handle {{
            reverse_proxy 127.0.0.1:8799 {{
                header_up X-Forwarded-Proto https
                header_up -Accept-Encoding
                flush_interval -1
            }}
        }}
    }}
    handle {{
        respond "Misdirected Request" 421
    }}
}}
"""

    return render_template(
        template_path.read_text(encoding="utf-8"),
        {
            "CLIENT_HTTPS_PORT": str(client_https_port),
            "WEBHOOK_DIRECTIVE": webhook_directive,
            "TAILSCALE_SITE_BLOCK": tailscale_block,
        },
    )


def build_cloud_init(
    out_dir: pathlib.Path,
    hostname: str,
    ssh_pub_key: str,
    vm_mac: str,
    instance_id: str,
) -> None:
    """Generate NoCloud ``cloud-init`` artifacts in a target directory.

    Writes an explicit v2 ``network-config`` matching the fixed VirtIO MAC address
    with DHCPv4 enabled and IPv6/RA disabled for deterministic UEFI boot.

    Args:
        out_dir: Destination directory for ``user-data``, ``meta-data``,
            and ``network-config``.
        hostname: Short hostname for the guest VM.
        ssh_pub_key: Ed25519 SSH public key authorized for ``mausadmin``.
        vm_mac: Primary VirtIO NIC MAC address.
        instance_id: Unique instance identifier for ``cloud-init``.
    """
    out_dir.mkdir(parents=True, exist_ok=True)
    user_data = {
        "hostname": hostname,
        "manage_etc_hosts": True,
        "disable_root": True,
        "ssh_pwauth": False,
        "users": [
            {
                "name": "mausadmin",
                "groups": ["sudo"],
                "shell": "/bin/bash",
                "sudo": "ALL=(ALL) NOPASSWD:ALL",
                "lock_passwd": True,
                "ssh_authorized_keys": [ssh_pub_key.strip()],
            }
        ],
        "growpart": {"mode": "auto", "devices": ["/"]},
        "resize_rootfs": True,
        "package_update": False,
        "package_upgrade": False,
    }
    (out_dir / "user-data").write_text(
        "#cloud-config\n" + json.dumps(user_data, indent=2) + "\n",
        encoding="utf-8",
    )
    (out_dir / "meta-data").write_text(
        f"instance-id: {instance_id}\nlocal-hostname: {hostname}\n",
        encoding="utf-8",
    )
    network_config = {
        "version": 2,
        "ethernets": {
            "primary0": {
                "match": {"macaddress": vm_mac.lower()},
                "dhcp4": True,
                "dhcp6": False,
                "accept-ra": False,
            }
        },
    }
    (out_dir / "network-config").write_text(
        json.dumps(network_config, indent=2) + "\n",
        encoding="utf-8",
    )


def main() -> int:
    """CLI entry point for rendering templates, Caddyfile, and cloud-init files."""
    parser = argparse.ArgumentParser(description="Maus Home Server template renderer")
    sub = parser.add_subparsers(dest="cmd", required=True)

    st = sub.add_parser("template")
    st.add_argument("--template", required=True)
    st.add_argument("--out", required=True)
    st.add_argument("--var", action="append", default=[])

    sc = sub.add_parser("caddyfile")
    sc.add_argument("--template", required=True)
    sc.add_argument("--out", required=True)
    sc.add_argument("--port", type=int, default=8443)
    sc.add_argument("--webhooks", type=int, choices=[0, 1], default=0)
    sc.add_argument("--access-mode", choices=["ssh", "tailscale"], default="ssh")
    sc.add_argument("--tailscale-fqdn", default="")

    sci = sub.add_parser("cloud-init")
    sci.add_argument("--out-dir", required=True)
    sci.add_argument("--hostname", required=True)
    sci.add_argument("--ssh-pub-key-file", required=True)
    sci.add_argument("--mac", required=True)
    sci.add_argument("--instance-id", default="maus-homeserver-v2")

    args = parser.parse_args()
    if args.cmd == "template":
        values: dict[str, str] = {}
        for item in args.var:
            if "=" not in item:
                raise ValueError(f"Invalid --var argument: {item}")
            k, v = item.split("=", 1)
            values[k] = v
        rendered = render_template(pathlib.Path(args.template).read_text(encoding="utf-8"), values)
        pathlib.Path(args.out).write_text(rendered, encoding="utf-8")
    elif args.cmd == "caddyfile":
        rendered = build_caddyfile(
            pathlib.Path(args.template),
            args.port,
            bool(args.webhooks),
            args.access_mode,
            args.tailscale_fqdn,
        )
        pathlib.Path(args.out).write_text(rendered, encoding="utf-8")
    elif args.cmd == "cloud-init":
        key = pathlib.Path(args.ssh_pub_key_file).read_text(encoding="utf-8").strip()
        build_cloud_init(pathlib.Path(args.out_dir), args.hostname, key, args.mac, args.instance_id)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
