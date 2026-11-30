#!/bin/sh
set -eu
: "${DOMAIN:?DOMAIN not set}"

CERT_DIR="/etc/letsencrypt/live/$DOMAIN"
RELOAD_MARKER="/etc/letsencrypt/.nginx-reload"

if [ -f "$CERT_DIR/fullchain.pem" ] && [ -f "$CERT_DIR/privkey.pem" ]; then
  # certificates already present -> use SSL configuration
  envsubst '$DOMAIN' < /etc/nginx/templates/ssl.conf.template > /etc/nginx/conf.d/default.conf
else
  # No certificates -> use HTTP-only bootstrap to enable only port 80 and allow certbot to
  # perform the HTTP challenge
  envsubst '$DOMAIN' < /etc/nginx/templates/http.conf.template > /etc/nginx/conf.d/default.conf
fi

# Certbot and nginx share /etc/letsencrypt. Certbot touches this marker only
# after a certificate has actually been issued or renewed; reload nginx when
# its timestamp changes so the new certificate is picked up without downtime.
watch_certificate_reload() {
  last_marker_mtime="$(stat -c %Y "$RELOAD_MARKER" 2>/dev/null || echo 0)"

  while sleep 60; do
    marker_mtime="$(stat -c %Y "$RELOAD_MARKER" 2>/dev/null || echo 0)"
    if [ "$marker_mtime" != "$last_marker_mtime" ]; then
      echo "[nginx] Certificate update detected; reloading nginx"
      if nginx -t && nginx -s reload; then
        last_marker_mtime="$marker_mtime"
      else
        echo "[nginx] Certificate reload failed; will retry" >&2
      fi
    fi
  done
}

watch_certificate_reload &

exec nginx -g 'daemon off;'
