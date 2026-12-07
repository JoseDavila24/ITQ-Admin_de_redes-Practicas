FROM ubuntu:22.04
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        openssh-server libpam-pwquality cracklib-runtime rsyslog && \
    rm -rf /var/lib/apt/lists/* && \
    mkdir -p /run/sshd && \
# rsyslog sin el módulo del kernel (no existe dentro de un contenedor)
    sed -i '/imklog/s/^/#/' /etc/rsyslog.conf

# --- Cuentas (se crean ANTES de activar la política) ---------------------
#   alumno   -> contraseña temporal CADUCADA: debe cambiarla al entrar
#   profesor -> contraseña vigente, caduca en 90 días
RUN useradd -m -s /bin/bash alumno && \
    useradd -m -s /bin/bash profesor && \
    echo 'alumno:Temporal#2026'   | chpasswd && \
    echo 'profesor:Profesor#2026' | chpasswd && \
    chage -M 90 -m 0 -W 7 alumno && \
    chage -M 90 -m 0 -W 7 profesor && \
    chage -d 0 alumno

# --- Política de contraseñas -------------------------------------------
# Calidad: pwquality.conf (longitud y complejidad)
COPY pwquality.conf /etc/security/pwquality.conf
# Historial: no reutilizar las 3 últimas contraseñas (pam_pwhistory),
# justo antes de pam_unix, que guarda la nueva contraseña
RUN sed -i '/pam_unix.so/i password\trequired\t\t\tpam_pwhistory.so remember=3 use_authtok enforce_for_root' /etc/pam.d/common-password && \
    touch /etc/security/opasswd && chmod 600 /etc/security/opasswd && \
# Caducidad por defecto para cuentas nuevas
    sed -i 's/^PASS_MAX_DAYS.*/PASS_MAX_DAYS\t90/; s/^PASS_MIN_DAYS.*/PASS_MIN_DAYS\t0/; s/^PASS_WARN_AGE.*/PASS_WARN_AGE\t7/' /etc/login.defs

# --- sshd y AUP ------------------------------------------------------------
COPY sshd-politicas.conf /etc/ssh/sshd_config.d/politicas.conf
COPY aup.txt /etc/ssh/aup.txt
COPY motd /etc/motd
# Quita los mensajes genéricos de Ubuntu para que solo se vea el recordatorio
RUN rm -f /etc/update-motd.d/* /etc/legal

COPY arranque.sh /usr/local/bin/arranque.sh

EXPOSE 22
# Arranca rsyslog (registro en /var/log/auth.log) y sshd
CMD ["/usr/local/bin/arranque.sh"]
