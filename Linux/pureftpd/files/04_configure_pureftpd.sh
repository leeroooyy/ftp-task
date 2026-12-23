#!/bin/bash
set -euo pipefail

install -d -m 0755 /etc/pure-ftpd
touch /etc/pure-ftpd/pureftpd.passwd
chmod 600 /etc/pure-ftpd/pureftpd.passwd
/usr/local/bin/pure-pw mkdb /etc/pure-ftpd/pureftpd.pdb -f /etc/pure-ftpd/pureftpd.passwd
chmod 600 /etc/pure-ftpd/pureftpd.pdb

cat > /etc/pure-ftpd/pure-ftpd.conf.template <<'CONF'
Daemonize                    no
IPV4Only                     yes
NoAnonymous                  yes
ChrootEveryone               yes
DontResolve                  yes
MaxClientsNumber             50
MaxClientsPerIP              8
MaxIdleTime                  15
DisplayDotFiles              yes
SyslogFacility               ftp
Umask                        133:022

PureDB                       /etc/pure-ftpd/pureftpd.pdb
MinUID                       100
CreateHomeDir                yes

PassivePortRange             30000 30100
ForcePassiveIP               __PASV_ADDRESS__

TLS                          2
TLSCipherSuite               HIGH
CertFileAndKey               "/etc/ssl/ftp/ftp.crt" "/etc/ssl/ftp/ftp.key"

PIDFile                      /run/pure-ftpd.pid
CONF

cat > /etc/systemd/system/pure-ftpd.service <<'UNIT'
[Unit]
Description=Pure-FTPd FTP server (FTPS, virtual users)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/sbin/pure-ftpd /etc/pure-ftpd/pure-ftpd.conf
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
ls -l /etc/pure-ftpd
