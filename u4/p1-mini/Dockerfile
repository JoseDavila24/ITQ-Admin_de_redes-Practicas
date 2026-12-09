# Versión mini: Política de contraseñas por SSH + Política 3 (Uso Aceptable)
FROM ubuntu:22.04
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        openssh-server libpam-pwquality cracklib-runtime rsyslog && \
    rm -rf /var/lib/apt/lists/* && \
    mkdir -p /run/sshd && \
# rsyslog sin el módulo del kernel (no existe dentro de un contenedor)
    sed -i '/imklog/s/^/#/' /etc/rsyslog.conf

# --- Cuentas de prueba -------------------------------------------------
#   alumno   -> contraseña temporal CADUCADA: debe cambiarla al entrar
#   profesor -> contraseña vigente, pero A PUNTO DE CADUCAR (arranque.sh
#               la deja cambiada hace 87 días: caduca en 3 y sale el aviso)
RUN useradd -m -s /bin/bash alumno && \
    useradd -m -s /bin/bash profesor && \
    echo 'alumno:Temporal#2026'   | chpasswd && \
    echo 'profesor:Profesor#2026' | chpasswd && \
    chage -M 90 -m 0 -W 7 alumno && \
    chage -M 90 -m 0 -W 7 profesor && \
    chage -d 0 alumno

# --- Política de contraseñas -------------------------------------------
# Calidad: longitud y complejidad
COPY pwquality.conf /etc/security/pwquality.conf
# Intentos ILIMITADOS (en la práctica): retry=3 -> retry=999, para probar
# tantas contraseñas débiles como se quiera sin que se corte el cambio
RUN sed -i 's/pam_pwquality.so retry=3/pam_pwquality.so retry=999/' /etc/pam.d/common-password && \
    grep -q 'retry=999' /etc/pam.d/common-password && \
# Historial: no reutilizar las 3 últimas contraseñas
    sed -i '/pam_unix.so/i password\trequired\t\t\tpam_pwhistory.so remember=3 use_authtok enforce_for_root' /etc/pam.d/common-password && \
    touch /etc/security/opasswd && chmod 600 /etc/security/opasswd && \
# Caducidad por defecto para cuentas nuevas
    sed -i 's/^PASS_MAX_DAYS.*/PASS_MAX_DAYS\t90/; s/^PASS_MIN_DAYS.*/PASS_MIN_DAYS\t0/; s/^PASS_WARN_AGE.*/PASS_WARN_AGE\t7/' /etc/login.defs

# --- sshd y Política 3 (AUP) -------------------------------------------
COPY sshd-politicas.conf /etc/ssh/sshd_config.d/politicas.conf
COPY aup.txt /etc/ssh/aup.txt
COPY motd /etc/motd
RUN rm -f /etc/update-motd.d/* /etc/legal

COPY arranque.sh /usr/local/bin/arranque.sh
RUN chmod +x /usr/local/bin/arranque.sh

EXPOSE 22
CMD ["/usr/local/bin/arranque.sh"]
