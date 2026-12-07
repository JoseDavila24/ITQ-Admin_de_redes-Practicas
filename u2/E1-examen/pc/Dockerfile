FROM ubuntu:22.04

ARG PC_PASSWORD=osvp2026
ENV DEBIAN_FRONTEND=noninteractive

# SSH (cliente y servidor), FTP (cliente y servidor), DHCP (dhclient),
# red (ip, ping) y DNS (dig, nslookup)
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        openssh-server openssh-client \
        vsftpd ftp \
        isc-dhcp-client \
        iproute2 iputils-ping \
        dnsutils \
        nano && \
    rm -rf /var/lib/apt/lists/* && \
    useradd -m -s /bin/bash alumno && \
    echo "alumno:${PC_PASSWORD}" | chpasswd && \
    echo "root:${PC_PASSWORD}" | chpasswd && \
    sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config && \
    sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config

COPY vsftpd.conf /etc/vsftpd.conf
COPY arranque.sh /usr/local/bin/arranque.sh

EXPOSE 21 22
CMD ["/usr/local/bin/arranque.sh"]
