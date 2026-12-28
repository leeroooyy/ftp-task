#!/bin/bash
set -euo pipefail

WORK=/tmp/ftp-build
mkdir -p "$WORK"
SITE=https://security.appspot.com

VERSION=""
for i in $(seq 1 10); do
  curl -fsSL --compressed "$SITE/vsftpd.html" -o "$WORK/vsftpd.html" || true
  VERSION="$(grep -aoE 'vsftpd-[0-9]+\.[0-9]+\.[0-9]+\.tar\.gz' "$WORK/vsftpd.html" \
    | sed -E 's/^vsftpd-(.*)\.tar\.gz$/\1/' | sort -uV | tail -n 1 || true)"
  if [ -n "$VERSION" ]; then break; fi
  echo "vsftpd version not found, retry $i/10 in 15s"
  head -c 300 "$WORK/vsftpd.html" | tr -cd '[:print:]' || true
  sleep 15
done
[ -n "$VERSION" ] || { echo "vsftpd version not found"; exit 1; }
echo "Latest vsftpd: $VERSION"

for i in $(seq 1 10); do
  curl -fsSL "$SITE/downloads/vsftpd-${VERSION}.tar.gz" -o "$WORK/vsftpd.tar.gz" || true
  if tar -tzf "$WORK/vsftpd.tar.gz" >/dev/null 2>&1; then break; fi
  if [ "$i" -eq 10 ]; then echo "vsftpd-${VERSION}.tar.gz download failed"; exit 1; fi
  echo "vsftpd download failed, retry $i/10 in 15s"
  sleep 15
done

rm -rf "$WORK/vsftpd"
mkdir -p "$WORK/vsftpd"
tar -xzf "$WORK/vsftpd.tar.gz" -C "$WORK/vsftpd" --strip-components=1
cd "$WORK/vsftpd"

sed -i 's/^#undef VSF_BUILD_SSL/#define VSF_BUILD_SSL/' builddefs.h
grep -E 'VSF_BUILD_(SSL|PAM)' builddefs.h

sed -i 's/^    e_login_result = vsf_privop_do_login(p_sess, &password_str);/    vsf_sysutil_default_sig(kVSFSysUtilSigCHLD);\n&\n    vsf_sysutil_install_sighandler(kVSFSysUtilSigCHLD, handle_sigchld, 0, 1);/' twoprocess.c
grep -A2 'vsf_sysutil_default_sig(kVSFSysUtilSigCHLD)' twoprocess.c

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
