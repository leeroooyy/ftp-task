#!/bin/bash
set -euo pipefail

. /etc/ftp-server.env

TEST_USER=buildtest
set +x
TEST_PASS="$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 16 || true)"
set -x
WORK=/tmp/ftp-build/verify
rm -rf "$WORK"
mkdir -p "$WORK"
echo "ftp test $(date)" > "$WORK/upload.txt"

ftp-tls-cert 127.0.0.1
ftp-apply-config 127.0.0.1
set +x
ftp-user add "$TEST_USER" "$TEST_PASS"
set -x
ftp-user list

systemctl start "$FTP_SERVICE"
for i in $(seq 1 30); do
  [ -n "$(ss -Hltn 'sport = :21')" ] && break
  [ "$i" -eq 30 ] && { journalctl -u "$FTP_SERVICE" -n 50 --no-pager; exit 1; }
  sleep 1
done
systemctl is-active "$FTP_SERVICE"

CURL=(curl -sS --ssl-reqd -k --connect-timeout 10 --max-time 60)
URL=ftp://127.0.0.1

set +x
"${CURL[@]}" -u "$TEST_USER:$TEST_PASS" -T "$WORK/upload.txt" "$URL/upload.txt"
"${CURL[@]}" -u "$TEST_USER:$TEST_PASS" --list-only "$URL/" | tee "$WORK/list.txt"
"${CURL[@]}" -u "$TEST_USER:$TEST_PASS" "$URL/upload.txt" -o "$WORK/download.txt"
set -x
grep -qx 'upload.txt' "$WORK/list.txt"
cmp "$WORK/upload.txt" "$WORK/download.txt"
echo "FTPS upload / list / download: ok"

stat -c '%U %n' "/srv/ftp/$TEST_USER/upload.txt" | grep -q '^ftpvirt '
echo "Chroot /srv/ftp/$TEST_USER, owner ftpvirt: ok"

set +x
if curl -sS --connect-timeout 10 --max-time 30 -u "$TEST_USER:$TEST_PASS" --list-only "$URL/" >/dev/null 2>&1; then
  echo "ERROR: plain FTP login without TLS works"; exit 1
fi
if "${CURL[@]}" -u "$TEST_USER:wrong-password" --list-only "$URL/" >/dev/null 2>&1; then
  echo "ERROR: login with a wrong password works"; exit 1
fi
set -x
echo "Plain FTP refused, wrong password refused: ok"

systemctl stop "$FTP_SERVICE"
ftp-user del "$TEST_USER"
rm -rf "/srv/ftp/$TEST_USER" "$WORK" /etc/ssl/ftp/ftp.crt /etc/ssl/ftp/ftp.key "$FTP_CONFIG"
[ -z "$(ftp-user list)" ]
systemctl is-enabled "$FTP_SERVICE" || true

echo "BUILD_SUMMARY ftp=$FTP_SERVER version=$FTP_VERSION openssl=$(openssl version | awk '{print $2}')"
