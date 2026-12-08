# Práctica U4-P1: Políticas de seguridad en servicios Docker

**Objetivo:** diseñar, aplicar y verificar políticas de seguridad que mejoran la confiabilidad, la confidencialidad y la disponibilidad de servicios en contenedores Docker.

Las **seis políticas** se aplican con solo **tres contenedores**. Las políticas 5 y 6 no necesitan un servicio propio: se aplican sobre los tres existentes con funciones de Docker y scripts que se ejecutan en Ubuntu.

## División de las políticas

| # | Política | Dónde se aplica | Mecanismo principal | Documento |
| :--- | :--- | :--- | :--- | :--- |
| 1 | Identificación y Autenticación | `ftp` | Cuentas locales, lista blanca de usuarios, sin anónimos | [1-autenticacion.md](politicas/1-autenticacion.md) |
| 2 | Contraseñas | `ssh` | `pam_pwquality`, historial, caducidad y cambio obligatorio | [2-contrasenas.md](politicas/2-contrasenas.md) |
| 3 | Uso Aceptable (AUP) | `ftp` y `ssh` | Avisos antes del login (banners) y después (`motd`) | [3-uso-aceptable.md](politicas/3-uso-aceptable.md) |
| 4 | Acceso Remoto | `web` | `Require ip` en Apache + firewall en la cadena `DOCKER-USER` | [4-acceso-remoto.md](politicas/4-acceso-remoto.md) |
| 5 | Mantenimiento de la Red | `ftp`, `ssh` y `web` | `healthcheck`, reinicio automático y `scripts/mantenimiento.sh` | [5-mantenimiento.md](politicas/5-mantenimiento.md) |
| 6 | Gestión de Incidencias | `ftp`, `ssh` y `web` | `scripts/incidencias.sh`: detecta, registra, alerta y bloquea | [6-incidencias.md](politicas/6-incidencias.md) |

### Qué políticas aplica cada contenedor

| Contenedor | Imagen | Puerto en Ubuntu | 1 | 2 | 3 | 4 | 5 | 6 |
| :--- | :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `ftp` | Propia (`ftp/Dockerfile`, vsftpd) | 21 (pasivos 40000-40009) | ✅ | | ✅ | | ✅ | ✅ |
| `ssh` | Propia (`ssh/Dockerfile`, OpenSSH + PAM) | 2222 | | ✅ | ✅ | | ✅ | ✅ |
| `web` | Oficial `httpd:2.4` + configuración montada | 80 | | | | ✅ | ✅ | ✅ |

| Equipo | Papel |
| :--- | :--- |
| Ubuntu Server | Ejecuta los contenedores y los scripts de las políticas 4, 5 y 6. Solo necesita Docker. |
| Fedora (host principal) | Cliente: hace las pruebas con `curl`, `ssh` y el navegador, que ya vienen instalados. |

> Sustituye `<IP_UBUNTU>` por la IP del servidor Ubuntu (`hostname -I`) y `<IP_FEDORA>` por la de Fedora (`ip a`).
>
> El puerto **22** sigue siendo el SSH del propio Ubuntu (para administrarlo). El **2222** lleva al contenedor `ssh` de la práctica.

---

## Preparación (en Ubuntu)

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u4/p1-politicas
```

Genera el archivo `.env` con la IP de Ubuntu y la red autorizada para la web (por defecto, la red /24 de Ubuntu, donde también está Fedora):

```bash
IP=$(hostname -I | awk '{print $1}'); printf "IP_UBUNTU=%s\nRED_PERMITIDA=%s\n" "$IP" "${IP%.*}.0/24" > .env && cat .env
```

```
IP_UBUNTU=192.168.1.80
RED_PERMITIDA=192.168.1.0/24
```

Levanta los tres servicios:

```bash
docker compose up -d --build
```

Espera unos 20 s, hasta que los tres aparezcan como `healthy`:

```bash
docker compose ps
```

> **ufw:** no hace falta abrir puertos. Docker publica los puertos de los contenedores con sus propias reglas de iptables, que van antes que las de ufw. Por eso la política 4 filtra en Apache y en la cadena `DOCKER-USER`, no en ufw.

Después, sigue cada documento en orden: [1](politicas/1-autenticacion.md) → [2](politicas/2-contrasenas.md) → [3](politicas/3-uso-aceptable.md) → [4](politicas/4-acceso-remoto.md) → [5](politicas/5-mantenimiento.md) → [6](politicas/6-incidencias.md).

---

## Resumen de resultados

| # | Política | Prueba clave | Evidencia en Ubuntu | Resultado |
| :--- | :--- | :--- | :--- | :--- |
| 1 | Identificación y Autenticación | Desde Fedora: `alumno` y `profesor` entran; `invitado`, `root` y anónimo reciben `530` | `/var/log/vsftpd.log`: `OK LOGIN`, `530 Permission denied`, `FAIL LOGIN` | ✅ |
| 2 | Contraseñas | Desde Fedora: cambio obligatorio, `BAD PASSWORD` con contraseñas débiles, historial | `chage -l`, `/etc/shadow`, `/var/log/auth.log` | ✅ |
| 3 | Uso Aceptable | Desde Fedora: aviso antes del login en FTP y SSH | `ftp/aup.txt`, `ssh/aup.txt`, `ssh/motd` | ✅ |
| 4 | Acceso Remoto | Desde Fedora: `200` en la red permitida; `403` (Apache) o sin respuesta (firewall) fuera de ella | `access.log`, `error.log` (`AH01630`), contadores de `DOCKER-USER` | ✅ |
| 5 | Mantenimiento | En Ubuntu: servicios `healthy`, reinicio controlado, recuperación automática, respaldo | `mantenimiento.sh estado`, `bitacora/mantenimiento.log` | ✅ |
| 6 | Gestión de Incidencias | Ataques desde Fedora y caídas en Ubuntu generan alertas; la IP atacante se bloquea | `bitacora/incidencias.log`, `incidencias.sh resumen` | ✅ |

## Archivos de la práctica

| Archivo | Política |
| :--- | :--- |
| `compose.yaml` | 5: `healthcheck`, `restart: unless-stopped`, `init: true`; nombre fijo del puente `br-politicas` (4) |
| `ftp/vsftpd.conf` | 1: lista blanca, sin anónimos, retraso en fallos, registro · 3: `banner_file` |
| `ftp/vsftpd.user_list` | 1: usuarios autorizados |
| `ftp/aup.txt` | 3: aviso de FTP |
| `ssh/pwquality.conf` | 2: longitud y complejidad |
| `ssh/Dockerfile` | 2: historial (`pam_pwhistory`), caducidad (`chage`, `login.defs`), cuentas |
| `ssh/sshd-politicas.conf` | 2: PAM, sin root, 3 intentos · 3: `Banner` |
| `ssh/arranque.sh` | 2 y 6: arranca `rsyslog` (log en `/var/log/auth.log`) y `sshd` |
| `ssh/aup.txt`, `ssh/motd` | 3: aviso y recordatorio de SSH |
| `http/httpd-acceso.conf` | 4: `Require ip`, página 403, logs |
| `http/index.html`, `http/denegado.html` | 4: páginas de acceso permitido y denegado |
| `scripts/firewall.sh` | 4: segunda capa en `DOCKER-USER` |
| `scripts/mantenimiento.sh` | 5: estado, reinicio controlado, actualización, respaldo, bitácora |
| `scripts/incidencias.sh` | 6: detección, registro, alertas, bloqueo y desbloqueo de IPs |
| `.env` | IP de Ubuntu y red permitida (lo genera el comando de la preparación) |
| `bitacora/`, `respaldos/` | Los crean los scripts de las políticas 5 y 6 (no se suben al repositorio) |

---

## Detener

Quita las reglas de firewall que hayan quedado (políticas 4 y 6) y detén los servicios:

```bash
./scripts/firewall.sh desactivar
./scripts/incidencias.sh bloqueadas
```

Si `bloqueadas` muestra alguna IP, quítala con `./scripts/incidencias.sh desbloquear <IP>`.

```bash
docker compose down
```
