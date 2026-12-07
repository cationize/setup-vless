# setup-vless

Provisioning script for deploying a VLESS proxy (WebSocket + TLS) behind Nginx on Ubuntu/Debian. Designed for clean, repeatable setup when moving between VPS providers.

```text
Client --(TLS :443 / WS)--> Nginx --(127.0.0.1:10000)--> Xray
                              |
                              +--> /var/www/<domain> (static fallback)
```

## Requirements

- Ubuntu or Debian VPS with `systemd` and root (`sudo`) access
- A domain with an `A` record pointing to the server's public IPv4 address (if using Cloudflare, keep DNS proxy disabled until the certificate is issued)
- TCP ports `80`, `443`, and your SSH port open at the VPS provider firewall

## Usage

```bash
git clone https://github.com/cationize/setup-vless.git
cd setup-vless
sudo ./setup.sh -d example.com -e admin@example.com
```

If `-d` or `-e` is omitted, the script prompts interactively.

### Options

| Flag / Env | Description | Default |
| --- | --- | --- |
| `-d <domain>` | Domain name pointing to this server | Prompted |
| `-e <email>` | Email address for Let's Encrypt registration | Prompted |
| `-u <uuid>` | VLESS client UUID | Reused if configured, otherwise random |
| `-p <path>` | WebSocket path matching `^/[A-Za-z0-9_-]+$` | Reused if configured, otherwise random `/<16-hex>` |
| `-h` | Show usage help | — |
| `SKIP_DNS_CHECK=1` | Skip the pre-flight A-record vs public IPv4 check | `0` |

At the end of the run, the script prints the `vless://` client URI and writes the connection details to `/root/.vless-info` (mode `0600`, root-only).

## Migrating to a New VPS

To keep existing client configurations working on a new server, pass your previous UUID and WebSocket path:

```bash
sudo ./setup.sh -d example.com -e admin@example.com -u <OLD_UUID> -p <OLD_PATH>
```

Both values can be retrieved from `/root/.vless-info` or `/usr/local/etc/xray/config.json` on the old server. Store them in a password manager rather than in this repository.

Re-running `./setup.sh` on an already configured server automatically reuses the existing UUID and path from `/usr/local/etc/xray/config.json`.

## What It Configures

- **Packages:** Installs `nginx`, `certbot`, `ufw`, `fail2ban`, `curl`, `unzip`, `openssl`, and `ca-certificates`.
- **Firewall:** Detects the active SSH port from `sshd -T` (falls back to `22`), allows SSH, `80/tcp`, and `443/tcp` via `ufw`, and enables `fail2ban`.
- **Xray:** Installs Xray via the official `XTLS/Xray-install` script, renders `templates/xray.json.tpl` to `/usr/local/etc/xray/config.json`, validates the config with `xray run -test`, and enables the service.
- **Nginx & TLS:** Configures Nginx in two stages—HTTP first for Certbot webroot validation, then HTTPS (TLS 1.2/1.3, HTTP/2) proxying WebSocket traffic on `<path>` to `127.0.0.1:10000` and serving static files at `/`.
- **Auto-renewal hook:** Installs `/etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh` so Nginx reloads automatically after certificate renewal.

## Repository Layout

```text
.
├── setup.sh                        # Main provisioning script
├── site/index.html                 # Default static page copied to /var/www/<domain>
└── templates/
    ├── xray.json.tpl               # Xray VLESS + WebSocket inbound template
    ├── nginx-http.conf.tpl         # Temporary HTTP config for ACME validation
    └── nginx-https.conf.tpl        # HTTPS + WebSocket reverse proxy config
```

## Notes & Limitations

- **Customize the landing page:** Replace `site/index.html` with your own static content before deploying. Serving an identical default page across deployments makes hosts easier to fingerprint.
- **SSH hardening:** Password authentication is not disabled automatically. Disable it manually in `/etc/ssh/sshd_config` after verifying SSH key login works.
- **Config permissions:** `/usr/local/etc/xray/config.json` is written with mode `644` so the unprivileged Xray service user can read it. Dedicate the VPS to a single purpose rather than sharing it with untrusted local users.
- **WebSocket transport:** Xray marks WebSocket as deprecated upstream, though it remains functional.
- **Keep secrets out of git:** Never commit your domain, UUID, WebSocket path, `.vless-info`, or TLS keys to this repository.
