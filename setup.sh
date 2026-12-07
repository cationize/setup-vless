#!/usr/bin/env bash
# Pasang Xray (VLESS over WebSocket) di belakang nginx + sertifikat Let's Encrypt.
# Ubuntu/Debian. Contoh: sudo ./setup.sh -d vpn.contoh.com -e kamu@contoh.com
set -euo pipefail
cd "$(dirname "$0")"

usage() {
  cat <<'EOF'
Pemakaian: sudo ./setup.sh [-d domain] [-e email] [-u uuid] [-p path]

  -d  domain yang sudah diarahkan ke IP server ini
  -e  email untuk Let's Encrypt
  -u  UUID (kosong = dibuat otomatis, atau dipakai ulang kalau Xray sudah terpasang)
  -p  path WebSocket, mis. /a1b2c3d4 (kosong = dibuat acak, atau dipakai ulang)

Kalau -d atau -e tidak diisi, skrip menanyakannya.
EOF
}

die() { echo "error: $*" >&2; exit 1; }
say() { echo "==> $*"; }

DOMAIN=""; EMAIL=""; UUID=""; WSPATH=""
while getopts ":d:e:u:p:h" opt; do
  case $opt in
    d) DOMAIN=$OPTARG ;;
    e) EMAIL=$OPTARG ;;
    u) UUID=$OPTARG ;;
    p) WSPATH=$OPTARG ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 1 ;;
  esac
done

[[ $EUID -eq 0 ]] || die "jalankan dengan sudo"
command -v apt-get >/dev/null || die "hanya untuk Ubuntu/Debian"

if [[ -z $DOMAIN || -z $EMAIL ]]; then
  [[ -t 0 ]] || die "isi -d dan -e"
  [[ -n $DOMAIN ]] || read -r -p "Domain: " DOMAIN
  [[ -n $EMAIL ]] || read -r -p "Email: " EMAIL
fi

[[ $DOMAIN =~ ^([a-z0-9-]+\.)+[a-z]{2,}$ ]] || die "domain tidak valid: $DOMAIN"
[[ $EMAIL == *@*.* ]] || die "email tidak valid: $EMAIL"

CONF=/usr/local/etc/xray/config.json
if [[ -f $CONF ]]; then
  [[ -n $UUID ]]   || UUID=$(sed -n '/"id":/{s/.*"id": *"\([^"]*\)".*/\1/;p;q}' "$CONF")
  [[ -n $WSPATH ]] || WSPATH=$(sed -n '/"path":/{s/.*"path": *"\([^"]*\)".*/\1/;p;q}' "$CONF")
fi

say "pasang paket"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq nginx certbot ufw curl unzip openssl ca-certificates fail2ban

[[ -n $UUID ]]   || UUID=$(cat /proc/sys/kernel/random/uuid)
[[ -n $WSPATH ]] || WSPATH="/$(openssl rand -hex 8)"

[[ $UUID =~ ^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$ ]] || die "UUID tidak valid"
[[ $WSPATH =~ ^/[A-Za-z0-9_-]+$ ]] || die "path harus diawali / dan hanya huruf, angka, - atau _"

ip_publik=$(curl -4 -fsS --max-time 10 https://ifconfig.me 2>/dev/null || true)
ip_dns=$(getent ahostsv4 "$DOMAIN" 2>/dev/null | awk '{print $1}' | sort -u | tr '\n' ' ' || true)
if [[ -n $ip_publik && $ip_dns != *"$ip_publik"* ]]; then
  echo "DNS $DOMAIN mengarah ke [${ip_dns:-kosong}], IP server ini $ip_publik" >&2
  [[ ${SKIP_DNS_CHECK:-0} == 1 ]] || die "perbaiki A record dulu, atau jalankan dengan SKIP_DNS_CHECK=1"
fi

ssh_port=$(sshd -T 2>/dev/null | awk '/^port /{print $2; exit}' || true)
ssh_port=${ssh_port:-22}
say "firewall (ssh $ssh_port, 80, 443)"
ufw allow "$ssh_port/tcp" >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw --force enable >/dev/null

render() {
  sed -e "s|@@UUID@@|$UUID|g" -e "s|@@WSPATH@@|$WSPATH|g" -e "s|@@DOMAIN@@|$DOMAIN|g" "$1" > "$2"
}

if ! command -v xray >/dev/null; then
  say "pasang xray"
  tmp=$(mktemp)
  curl -fsSL -o "$tmp" https://github.com/XTLS/Xray-install/raw/main/install-release.sh
  bash "$tmp" install
  rm -f "$tmp"
fi

say "konfigurasi xray"
mkdir -p "$(dirname "$CONF")"
render templates/xray.json.tpl "$CONF"
chmod 644 "$CONF"
xray run -test -c "$CONF" >/dev/null || die "config xray tidak valid ($CONF)"
systemctl enable xray >/dev/null 2>&1 || true
systemctl restart xray

say "nginx"
mkdir -p "/var/www/$DOMAIN"
cp -r site/. "/var/www/$DOMAIN/"
rm -f /etc/nginx/sites-enabled/default
site=/etc/nginx/sites-available/$DOMAIN

if [[ ! -d /etc/letsencrypt/live/$DOMAIN ]]; then
  render templates/nginx-http.conf.tpl "$site"
  ln -sf "$site" "/etc/nginx/sites-enabled/$DOMAIN"
  nginx -t
  systemctl reload-or-restart nginx
  say "minta sertifikat"
  certbot certonly --webroot -w "/var/www/$DOMAIN" -d "$DOMAIN" \
    -m "$EMAIL" --agree-tos --no-eff-email --non-interactive
fi

mkdir -p /etc/letsencrypt/renewal-hooks/deploy
printf '#!/bin/sh\nsystemctl reload nginx\n' > /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh
chmod +x /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh

render templates/nginx-https.conf.tpl "$site"
ln -sf "$site" "/etc/nginx/sites-enabled/$DOMAIN"
nginx -t
systemctl enable nginx >/dev/null 2>&1 || true
systemctl reload-or-restart nginx
systemctl enable --now fail2ban >/dev/null 2>&1 || true

for s in xray nginx; do
  systemctl is-active --quiet "$s" || echo "peringatan: $s tidak aktif (journalctl -u $s -n 30)" >&2
done
kode=$(curl -s -o /dev/null -w '%{http_code}' "https://$DOMAIN/" || true)
say "https://$DOMAIN/ -> HTTP $kode"

link="vless://${UUID}@${DOMAIN}:443?encryption=none&security=tls&sni=${DOMAIN}&type=ws&host=${DOMAIN}&path=%2F${WSPATH#/}#${DOMAIN}"
umask 077
{
  echo "domain: $DOMAIN"
  echo "uuid:   $UUID"
  echo "path:   $WSPATH"
  echo "link:   $link"
} > /root/.vless-info

echo
echo "$link"
echo
echo "Disimpan di /root/.vless-info. Catat uuid dan path kalau nanti mau pindah server."
