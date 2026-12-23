#!/bin/bash
set -euo pipefail

WORK=/tmp/ftp-build
mkdir -p "$WORK"

curl -fsSL --retry 5 -H 'Accept: application/vnd.github+json' \
  "https://api.github.com/repos/proftpd/proftpd/git/matching-refs/tags/v" -o "$WORK/tags.json"
VERSION="$(jq -r '.[].ref | sub("^refs/tags/v"; "")' "$WORK/tags.json" \
  | grep -E '^[0-9]+\.[0-9]+\.[0-9]+[a-z]?$' | sort -V | tail -n 1)"
[ -n "$VERSION" ] || { echo "ProFTPD stable version not found"; exit 1; }
echo "Latest stable ProFTPD: $VERSION"

curl -fsSL --retry 5 "https://github.com/proftpd/proftpd/archive/refs/tags/v${VERSION}.tar.gz" -o "$WORK/proftpd.tar.gz"
rm -rf "$WORK/proftpd"
mkdir -p "$WORK/proftpd"
tar -xzf "$WORK/proftpd.tar.gz" -C "$WORK/proftpd" --strip-components=1
cd "$WORK/proftpd"

export CFLAGS="-O2 -std=gnu17"
./configure --prefix=/usr/local --sysconfdir=/etc/proftpd --localstatedir=/run/proftpd \
  --with-modules=mod_tls --enable-openssl --disable-auth-pam --disable-ident
make -j"$(nproc)"
make install

if ! id proftpd >/dev/null 2>&1; then
  useradd --system --user-group --no-create-home --home-dir /nonexistent --shell /sbin/nologin proftpd
fi
install -d -m 0755 /var/log/proftpd

/usr/local/sbin/proftpd -V | head -n 5
/usr/local/sbin/proftpd -l | grep -q mod_tls.c || { echo "mod_tls is not compiled in"; exit 1; }

cat > /etc/ftp-server.env <<ENV
FTP_SERVER=ProFTPD
FTP_SERVICE=proftpd
FTP_VERSION=$VERSION
FTP_CONFIG=/etc/proftpd/proftpd.conf
ENV
cat /etc/ftp-server.env
