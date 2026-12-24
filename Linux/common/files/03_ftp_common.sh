#!/bin/bash
set -euo pipefail

. /etc/ftp-server.env     

if ! id ftpvirt >/dev/null 2>&1; then
  useradd --system --user-group --home-dir /srv/ftp --shell /sbin/nologin ftpvirt
fi
install -d -o root -g root -m 0755 /srv/ftp
install -d -o root -g root -m 0755 /etc/ssl/ftp

cat > /usr/local/sbin/ftp-tls-cert <<'SCRIPT'
#!/bin/bash
set -euo pipefail
NAME="${1:?usage: ftp-tls-cert <ip-or-hostname>}"
if [[ "$NAME" =~ ^[0-9]+(\.[0-9]+){3}$ ]]; then SAN="IP:$NAME"; else SAN="DNS:$NAME"; fi
install -d -m 0755 /etc/ssl/ftp
umask 077
openssl req -x509 -newkey rsa:3072 -sha256 -days 825 -nodes \
  -keyout /etc/ssl/ftp/ftp.key -out /etc/ssl/ftp/ftp.crt \
  -subj "/CN=$NAME" -addext "subjectAltName=$SAN" 2>/dev/null
chmod 600 /etc/ssl/ftp/ftp.key
chmod 644 /etc/ssl/ftp/ftp.crt
openssl x509 -in /etc/ssl/ftp/ftp.crt -noout -subject -enddate -fingerprint -sha256
SCRIPT

cat > /usr/local/sbin/ftp-apply-config <<'SCRIPT'
#!/bin/bash
set -euo pipefail
IP="${1:?usage: ftp-apply-config <passive-ip>}"
. /etc/ftp-server.env
sed "s|__PASV_ADDRESS__|$IP|g" "$FTP_CONFIG.template" > "$FTP_CONFIG"
chmod 644 "$FTP_CONFIG"
echo "$FTP_CONFIG: passive address $IP"
SCRIPT

cat > /usr/local/sbin/ftp-user <<'SCRIPT'
#!/bin/bash
set -euo pipefail
. /etc/ftp-server.env

ACTION="${1:-}"
NAME="${2:-}"
FTP_UID="$(id -u ftpvirt)"
FTP_GID="$(id -g ftpvirt)"

check_name() {
  [[ "$NAME" =~ ^[a-z][a-z0-9_-]{2,31}$ ]] || { echo "Invalid user name: '$NAME' (a-z, 0-9, _ -, 3-32 chars)"; exit 1; }
}

case "$ACTION" in
  add)
    check_name
    PASS="${3:-}"
    GENERATED=no
    if [ -z "$PASS" ]; then
      PASS="$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 16 || true)"
      GENERATED=yes
    fi
    [[ "$PASS" != *:* ]] || { echo "Password must not contain ':'"; exit 1; }
    install -d -o ftpvirt -g ftpvirt -m 0750 "/srv/ftp/$NAME"
    HASH="$(printf '%s' "$PASS" | openssl passwd -6 -stdin)"

    case "$FTP_SERVICE" in
      proftpd)
        F=/etc/proftpd/ftpd.passwd
        touch "$F"; chmod 600 "$F"
        sed -i "/^${NAME}:/d" "$F"
        echo "${NAME}:${HASH}:${FTP_UID}:${FTP_GID}::/srv/ftp/${NAME}:/sbin/nologin" >> "$F"
        ;;
      vsftpd)
        F=/etc/vsftpd/virtual_users.passwd
        touch "$F"; chmod 600 "$F"
        sed -i "/^${NAME}:/d" "$F"
        echo "${NAME}:${HASH}" >> "$F"
        ;;
      pure-ftpd)
        if /usr/local/bin/pure-pw show "$NAME" -f /etc/pure-ftpd/pureftpd.passwd >/dev/null 2>&1; then
          printf '%s\n%s\n' "$PASS" "$PASS" | /usr/local/bin/pure-pw passwd "$NAME" \
            -f /etc/pure-ftpd/pureftpd.passwd -F /etc/pure-ftpd/pureftpd.pdb -m >/dev/null
        else
          printf '%s\n%s\n' "$PASS" "$PASS" | /usr/local/bin/pure-pw useradd "$NAME" -u ftpvirt -g ftpvirt \
            -d "/srv/ftp/$NAME" -f /etc/pure-ftpd/pureftpd.passwd -F /etc/pure-ftpd/pureftpd.pdb -m >/dev/null
        fi
        chmod 600 /etc/pure-ftpd/pureftpd.passwd /etc/pure-ftpd/pureftpd.pdb
        ;;
    esac
    echo "FTP user '$NAME' saved ($FTP_SERVER), home /srv/ftp/$NAME"
    if [ "$GENERATED" = yes ]; then echo "Password: $PASS"; fi
    ;;

  del)
    check_name
    case "$FTP_SERVICE" in
      proftpd)   sed -i "/^${NAME}:/d" /etc/proftpd/ftpd.passwd ;;
      vsftpd)    sed -i "/^${NAME}:/d" /etc/vsftpd/virtual_users.passwd ;;
      pure-ftpd) /usr/local/bin/pure-pw userdel "$NAME" -f /etc/pure-ftpd/pureftpd.passwd -F /etc/pure-ftpd/pureftpd.pdb -m ;;
    esac
    echo "FTP user '$NAME' deleted (files in /srv/ftp/$NAME kept)"
    ;;

  list)
    case "$FTP_SERVICE" in
      proftpd)   F=/etc/proftpd/ftpd.passwd ;;
      vsftpd)    F=/etc/vsftpd/virtual_users.passwd ;;
      pure-ftpd) F=/etc/pure-ftpd/pureftpd.passwd ;;
    esac
    [ -f "$F" ] && cut -d: -f1 "$F" || true
    ;;

  *)
    echo "Usage: ftp-user add <name> [password] | del <name> | list"
    exit 1
    ;;
esac
SCRIPT

chmod 0755 /usr/local/sbin/ftp-tls-cert /usr/local/sbin/ftp-apply-config /usr/local/sbin/ftp-user

for tool in ftp-tls-cert ftp-apply-config ftp-user; do
  ln -sf "/usr/local/sbin/$tool" "/usr/sbin/$tool"
done

if command -v firewall-cmd >/dev/null && systemctl is-active --quiet firewalld; then
  firewall-cmd --permanent --add-port=21/tcp
  firewall-cmd --permanent --add-port=30000-30100/tcp
  firewall-cmd --reload
fi
if command -v ufw >/dev/null && [[ "$(ufw status)" == *"Status: active"* ]]; then
  ufw allow 21/tcp
  ufw allow 30000:30100/tcp
fi
ls -l /usr/local/sbin/ftp-*
