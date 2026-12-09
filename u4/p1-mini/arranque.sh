#!/bin/bash
# Solo la primera vez que arranca el contenedor: simula que "profesor"
# cambió su contraseña hace 87 días (caduca a los 90, aviso 7 días antes),
# así al entrar ve "Your password will expire in 3 days".
if [ ! -f /etc/.caducidad-lista ]; then
    chage -d "$(date -d '-87 days' +%F)" profesor
    touch /etc/.caducidad-lista
fi

# rsyslog guarda el registro de sshd y PAM en /var/log/auth.log (con fecha y hora)
mkdir -p /run/sshd
rsyslogd
exec /usr/sbin/sshd -D
