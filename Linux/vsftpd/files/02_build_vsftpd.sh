#!/bin/bash
set -euo pipefail

WORK=/tmp/ftp-build
mkdir -p "$WORK"
SITE=https://security.appspot.com

VERSION="$(curl -fsSL --retry 5 "$SITE/vsftpd.html" | grep -oE 'vsftpd-[0-9]+\.[0-9]+\.[0-9]+\.tar\.gz' \
  | sed -E 's/^vsftpd-(.*)\.tar\.gz$/\1/' | sort -uV | tail -n 1)"
[ -n "$VERSION" ] || { echo "vsftpd version not found"; exit 1; }
echo "Latest vsftpd: $VERSION"

curl -fsSL --retry 5 "$SITE/downloads/vsftpd-${VERSION}.tar.gz" -o "$WORK/vsftpd.tar.gz"
rm -rf "$WORK/vsftpd"
mkdir -p "$WORK/vsftpd"
tar -xzf "$WORK/vsftpd.tar.gz" -C "$WORK/vsftpd" --strip-components=1
cd "$WORK/vsftpd"

sed -i 's/^#undef VSF_BUILD_SSL/#define VSF_BUILD_SSL/' builddefs.h
grep -E 'VSF_BUILD_(SSL|PAM)' builddefs.h

make CFLAGS="-O2 -fPIE -fstack-protector-strong -std=gnu99 -Wall -D_FORTIFY_SOURCE=2" \
     LIBS="-lpam -lcap -lcrypt -lssl -lcrypto"
install -m 0755 vsftpd /usr/local/sbin/vsftpd
install -d /usr/local/share/man/man5 /usr/local/share/man/man8
install -m 0644 vsftpd.conf.5 /usr/local/share/man/man5/
install -m 0644 vsftpd.8 /usr/local/share/man/man8/

/usr/local/sbin/vsftpd -v 0>&1 || true
ldd /usr/local/sbin/vsftpd | grep -E 'libssl|libpam' || { echo "vsftpd built without SSL/PAM"; exit 1; }

cat > /etc/ftp-server.env <<ENV
FTP_SERVER=vsftpd
FTP_SERVICE=vsftpd
FTP_VERSION=$VERSION
FTP_CONFIG=/etc/vsftpd/vsftpd.conf
ENV
cat /etc/ftp-server.env
