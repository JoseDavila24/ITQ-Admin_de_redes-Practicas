#!/bin/bash
# rsyslog guarda el registro de sshd y PAM en /var/log/auth.log (con fecha y hora)
mkdir -p /run/sshd
rsyslogd
exec /usr/sbin/sshd -D
