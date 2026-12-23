#!/bin/bash
set -euo pipefail

install -d -m 0755 /etc/vsftpd
install -d -o root -g root -m 0755 /usr/local/share/vsftpd/empty
touch /etc/vsftpd/virtual_users.passwd
chmod 600 /etc/vsftpd/virtual_users.passwd

cat > /usr/local/sbin/vsftpd-virtual-auth <<'SCRIPT'
#!/bin/bash
set -uo pipefail
FILE=/etc/vsftpd/virtual_users.passwd
IFS= read -r -d '' PASS || true
HASH="$(awk -F: -v u="${PAM_USER:-}" '$1 == u { print $2; exit }' "$FILE")"
[ -n "$HASH" ] || exit 1
SALT="$(cut -d'$' -f3 <<<"$HASH")"
[ "$(printf '%s' "$PASS" | openssl passwd -6 -salt "$SALT" -stdin)" = "$HASH" ]
SCRIPT
chmod 0700 /usr/local/sbin/vsftpd-virtual-auth

cat > /etc/pam.d/vsftpd-virtual <<'PAM'
auth     required pam_exec.so expose_authtok quiet type=auth /usr/local/sbin/vsftpd-virtual-auth
auth     required pam_permit.so
account  required pam_permit.so
session  required pam_permit.so
PAM

cat > /etc/vsftpd/vsftpd.conf.template <<'CONF'
listen=YES
listen_ipv6=NO
background=NO
anonymous_enable=NO
local_enable=YES
write_enable=YES
local_umask=022
use_localtime=YES

pam_service_name=vsftpd-virtual
guest_enable=YES
guest_username=ftpvirt
virtual_use_local_privs=YES
user_sub_token=$USER
local_root=/srv/ftp/$USER
chroot_local_user=YES
allow_writeable_chroot=YES
secure_chroot_dir=/usr/local/share/vsftpd/empty
seccomp_sandbox=NO

pasv_enable=YES
pasv_min_port=30000
pasv_max_port=30100
pasv_address=__PASV_ADDRESS__

ssl_enable=YES
allow_anon_ssl=NO
force_local_logins_ssl=YES
force_local_data_ssl=YES
ssl_sslv2=NO
ssl_sslv3=NO
ssl_tlsv1=NO
require_ssl_reuse=NO
ssl_ciphers=HIGH
rsa_cert_file=/etc/ssl/ftp/ftp.crt
rsa_private_key_file=/etc/ssl/ftp/ftp.key

xferlog_enable=YES
dual_log_enable=YES
vsftpd_log_file=/var/log/vsftpd.log
xferlog_file=/var/log/xferlog
CONF

cat > /etc/systemd/system/vsftpd.service <<'UNIT'
[Unit]
Description=vsftpd FTP server (FTPS, virtual users)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/sbin/vsftpd /etc/vsftpd/vsftpd.conf
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
ls -l /etc/vsftpd /etc/pam.d/vsftpd-virtual
