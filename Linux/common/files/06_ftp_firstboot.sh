#!/bin/bash
set -euo pipefail

CREDS_DIR=/root/FTP_creds
CREDS="$CREDS_DIR/credentials.txt"
if [ -f "$CREDS" ]; then
  exit 0
fi
install -d -m 0700 "$CREDS_DIR"
. /etc/ftp-server.env

TOKEN="$(curl -sf -m 5 -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' || true)"
meta() { curl -sf -m 5 -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/$1" || true; }
IP="$(meta public-ipv4)"
[[ "$IP" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || IP="$(meta local-ipv4)"
[[ "$IP" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || IP="$(hostname -I | awk '{print $1}')"

ftp-tls-cert "$IP"
ftp-apply-config "$IP"

FTP_USER=ftpuser
LEN=$(( 12 + RANDOM % 6 ))
FTP_PASS="$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c "$LEN" || true)"
ftp-user add "$FTP_USER" "$FTP_PASS"

systemctl enable --now "$FTP_SERVICE"
systemctl is-active "$FTP_SERVICE"

FINGERPRINT="$(openssl x509 -in /etc/ssl/ftp/ftp.crt -noout -fingerprint -sha256 | cut -d= -f2)"
umask 077
cat > "$CREDS" <<EOF
FTP_SERVER=$FTP_SERVER
FTP_VERSION=$FTP_VERSION
HOST=$IP
PORT=21
ENCRYPTION=Explicit FTP over TLS (AUTH TLS), plain FTP is refused
PASSIVE_PORTS=30000-30100
FTP_USER=$FTP_USER
FTP_PASSWORD=$FTP_PASS
HOME_DIR=/srv/ftp/$FTP_USER
TLS_CERT=/etc/ssl/ftp/ftp.crt (self-signed)
TLS_SHA256=$FINGERPRINT
ADD_USER=sudo ftp-user add <name> [password]
EOF
chmod 600 "$CREDS"
ls -la "$CREDS_DIR"
