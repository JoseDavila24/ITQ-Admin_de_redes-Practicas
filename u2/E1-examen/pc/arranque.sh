#!/bin/bash
# Arranca el servidor FTP en segundo plano y el SSH en primer plano
mkdir -p /var/run/vsftpd/empty /run/sshd
/usr/sbin/vsftpd /etc/vsftpd.conf &
exec /usr/sbin/sshd -D
