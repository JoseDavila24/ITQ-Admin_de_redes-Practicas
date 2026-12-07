#!/bin/bash
# Añade la IP que el servidor anuncia en modo pasivo y arranca vsftpd
mkdir -p /var/run/vsftpd/empty
sed -i '/^pasv_address=/d' /etc/vsftpd.conf
echo "pasv_address=${IP_UBUNTU}" >> /etc/vsftpd.conf
touch /var/log/vsftpd.log
exec /usr/sbin/vsftpd /etc/vsftpd.conf
