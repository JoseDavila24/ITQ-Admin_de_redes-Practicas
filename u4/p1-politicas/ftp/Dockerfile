FROM ubuntu:22.04
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && \
    apt-get install -y --no-install-recommends vsftpd && \
    rm -rf /var/lib/apt/lists/*

# Tres cuentas para probar la política de identificación y autenticación:
#   alumno   -> autorizado (está en la lista blanca)
#   profesor -> autorizado (está en la lista blanca)
#   invitado -> cuenta válida del sistema, pero NO autorizada para FTP
RUN for u in alumno profesor invitado; do useradd -m -s /bin/bash "$u"; done && \
    echo 'alumno:Alumno#2026'     | chpasswd && \
    echo 'profesor:Profesor#2026' | chpasswd && \
    echo 'invitado:Invitado#2026' | chpasswd && \
    echo "Archivo de bienvenida de alumno"   > /home/alumno/bienvenida.txt && \
    echo "Archivo de bienvenida de profesor" > /home/profesor/bienvenida.txt && \
    chown alumno:alumno /home/alumno/bienvenida.txt && \
    chown profesor:profesor /home/profesor/bienvenida.txt

COPY vsftpd.conf       /etc/vsftpd.conf
COPY vsftpd.user_list  /etc/vsftpd.user_list
COPY aup.txt           /etc/vsftpd.aup
COPY arranque.sh       /usr/local/bin/arranque.sh

EXPOSE 21 40000-40009
CMD ["/usr/local/bin/arranque.sh"]
