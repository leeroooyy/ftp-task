#!/bin/bash
set -euo pipefail

WORK=/tmp/ftp-build
mkdir -p "$WORK"
RELEASES=https://download.pureftpd.org/pub/pure-ftpd/releases/

VERSION="$(curl -fsSL --retry 5 "$RELEASES" | grep -oE 'pure-ftpd-[0-9]+\.[0-9]+\.[0-9]+\.tar\.gz' \
  | sed -E 's/^pure-ftpd-(.*)\.tar\.gz$/\1/' | sort -uV | tail -n 1)"
[ -n "$VERSION" ] || { echo "Pure-FTPd version not found"; exit 1; }
echo "Latest Pure-FTPd: $VERSION"

curl -fsSL --retry 5 "${RELEASES}pure-ftpd-${VERSION}.tar.gz" -o "$WORK/pure-ftpd.tar.gz"
rm -rf "$WORK/pure-ftpd"
mkdir -p "$WORK/pure-ftpd"
tar -xzf "$WORK/pure-ftpd.tar.gz" -C "$WORK/pure-ftpd" --strip-components=1
cd "$WORK/pure-ftpd"

export CFLAGS="-O2 -std=gnu17"
./configure --prefix=/usr/local --sysconfdir=/etc/pure-ftpd --with-tls --with-puredb --with-virtualchroot
make -j"$(nproc)"
make install

/usr/local/sbin/pure-ftpd --help 2>&1 | head -n 1 || true
test -x /usr/local/bin/pure-pw

cat > /etc/ftp-server.env <<ENV
FTP_SERVER=Pure-FTPd
FTP_SERVICE=pure-ftpd
FTP_VERSION=$VERSION
FTP_CONFIG=/etc/pure-ftpd/pure-ftpd.conf
ENV
cat /etc/ftp-server.env
