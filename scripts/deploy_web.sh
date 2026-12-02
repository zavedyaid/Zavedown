#!/usr/bin/env bash
# Pasang / perbarui situs unduh ZaveDown di host ini.
#
#   sudo bash scripts/deploy_web.sh
#
# Idempotent: aman dijalankan ulang setelah `git pull`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="zavedown.zavedya.id"

echo "==> service unit"
install -m 644 "$ROOT/server/zavedown-web.service" /etc/systemd/system/zavedown-web.service
mkdir -p /var/lib/zavedown-web/cache

echo "==> nginx vhost"
install -m 644 "$ROOT/server/nginx.conf" /etc/nginx/sites-available/zavedown.conf
ln -sf /etc/nginx/sites-available/zavedown.conf /etc/nginx/sites-enabled/zavedown.conf

echo "==> systemd"
systemctl daemon-reload
systemctl enable --now zavedown-web
systemctl --no-pager --lines=3 status zavedown-web || true

echo "==> TLS"
if [ -d "/etc/letsencrypt/live/$HOST" ]; then
  echo "sertifikat $HOST sudah ada"
else
  certbot --nginx -d "$HOST" --non-interactive --agree-tos -m dev@zavedya.id --redirect
fi

nginx -t
systemctl reload nginx

echo "==> cek"
curl -s "https://$HOST/healthz" || true
echo
curl -s -o /dev/null -w "halaman: %{http_code}\n" "https://$HOST/"
curl -s -o /dev/null -w "manifest: %{http_code}\n" "https://$HOST/latest.json"
