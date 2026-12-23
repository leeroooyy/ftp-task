#!/bin/bash
set -euo pipefail

FTP_GID="$(id -g ftpvirt)"
install -d -m 0755 /etc/proftpd

touch /etc/proftpd/ftpd.passwd
chmod 600 /etc/proftpd/ftpd.passwd
echo "ftpvirt:x:${FTP_GID}:" > /etc/proftpd/ftpd.group
chmod 644 /etc/proftpd/ftpd.group

cat > /etc/proftpd/proftpd.conf.template <<'CONF'

ServerName              "ProFTPD"
ServerType              standalone
DefaultServer           on
Port                    21
UseIPv6                 off
UseReverseDNS           off
Umask                   022
MaxInstances            30
TimeoutIdle             600

User                    proftpd
Group                   proftpd

AuthOrder               mod_auth_file.c
AuthUserFile            /etc/proftpd/ftpd.passwd
AuthGroupFile           /etc/proftpd/ftpd.group
RequireValidShell       off
DefaultRoot             ~

PassivePorts            30000 30100
MasqueradeAddress       __PASV_ADDRESS__

PidFile                 /run/proftpd/proftpd.pid
ScoreboardFile          /run/proftpd/proftpd.scoreboard
DelayTable              /run/proftpd/proftpd.delay
SystemLog               /var/log/proftpd/proftpd.log
TransferLog             /var/log/proftpd/xferlog

TLSEngine               on
TLSRequired             on
TLSProtocol             TLSv1.2 TLSv1.3
TLSRSACertificateFile   /etc/ssl/ftp/ftp.crt
TLSRSACertificateKeyFile /etc/ssl/ftp/ftp.key
TLSVerifyClient         off
TLSRenegotiate          none
TLSOptions              NoSessionReuseRequired
TLSLog                  /var/log/proftpd/tls.log

<Directory ~>
  AllowOverwrite        on
</Directory>
CONF

cat > /etc/systemd/system/proftpd.service <<'UNIT'
[Unit]
Description=ProFTPD FTP server (FTPS, virtual users)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
RuntimeDirectory=proftpd
ExecStartPre=/usr/local/sbin/proftpd -t -c /etc/proftpd/proftpd.conf
ExecStart=/usr/local/sbin/proftpd -n -c /etc/proftpd/proftpd.conf
ExecReload=/bin/kill -HUP $MAINPID
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
ls -l /etc/proftpd
