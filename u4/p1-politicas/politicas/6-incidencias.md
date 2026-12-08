# Política 6: Procedimientos de Gestión de Incidencias

[← Índice de la práctica](../README.md)

| Servicio | Contenedor | Dónde se ejecuta | Archivos |
| :--- | :--- | :--- | :--- |
| Los tres (FTP, SSH y HTTP) | `ftp`, `ssh`, `web` | Ubuntu | `scripts/incidencias.sh` |

**Qué establece:** cómo se **detectan**, **registran** y **atienden** los fallos y los eventos anómalos de los servicios, de modo que ninguno pase desapercibido y cada uno quede documentado de principio a fin.

## Procedimiento

| Fase | Qué se hace | Cómo |
| :--- | :--- | :--- |
| 1. Detectar | Revisar los registros de los tres servicios y el estado de los contenedores | `./scripts/incidencias.sh revisar` (una vez) o `vigilar` (cada 30 s) |
| 2. Clasificar | Asignar una severidad según el riesgo | Automático, ver la tabla de severidades |
| 3. Registrar | Anotar fecha, severidad, servicio, IP de origen y descripción | Automático, en `bitacora/incidencias.log` |
| 4. Alertar | Avisar al administrador | Mensaje `[ALERTA]` en color en la terminal |
| 5. Responder | Contener la amenaza o recuperar el servicio | Ataque: `incidencias.sh bloquear <IP>`. Caída: `mantenimiento.sh reiniciar <servicio>` ([política 5](5-mantenimiento.md)) |
| 6. Cerrar | Confirmar que se resolvió y deshacer medidas temporales | `incidencias.sh desbloquear <IP>`. Un servicio recuperado se registra solo como `INFO` |
| 7. Revisar | Analizar lo ocurrido | `incidencias.sh registro` y `incidencias.sh resumen` |

### Severidades

| Severidad | Significado | Ejemplos |
| :--- | :--- | :--- |
| `CRITICA` | Un servicio no está disponible | Contenedor detenido o `unhealthy` |
| `ALTA` | Ataque probable | 3 o más contraseñas fallidas desde una IP, intentos como `root`, conexión cortada por `MaxAuthTries`, 5 o más `403` desde una IP |
| `MEDIA` | Evento anómalo que hay que revisar | Cuenta no autorizada (`invitado`), usuario inexistente, servicio que se cayó y Docker reinició solo |
| `BAJA` | Error puntual | 1 o 2 contraseñas incorrectas, algún `403` aislado |
| `INFO` | Resolución automática | Servicio recuperado |
| `RESPUESTA` / `CIERRE` | Acción del administrador | IP bloqueada / desbloqueada |

### Qué detecta y de dónde lo saca

| Servicio | Fuente | Evento | Severidad |
| :--- | :--- | :--- | :--- |
| FTP | `/var/log/vsftpd.log` | `FAIL LOGIN` desde una IP (3 o más / 1-2) | `ALTA` / `BAJA` |
| FTP | `/var/log/vsftpd.log` | `530 Permission denied` como `root` / otra cuenta | `ALTA` / `MEDIA` |
| SSH | `/var/log/auth.log` | `authentication failure ... user=root` | `ALTA` |
| SSH | `/var/log/auth.log` | `authentication failure` de otra cuenta (3 o más / 1-2) | `ALTA` / `BAJA` |
| SSH | `/var/log/auth.log` | `Invalid user` (la cuenta no existe) | `MEDIA` |
| SSH | `/var/log/auth.log` | `maximum authentication attempts exceeded` | `ALTA` |
| HTTP | `access.log` | Respuestas `403` desde una IP (5 o más / menos) | `ALTA` / `BAJA` |
| Todos | `docker inspect` | Contenedor detenido o `unhealthy` | `CRITICA` |
| Todos | `docker inspect` | `RestartCount` aumentó (se cayó y Docker lo reinició) | `MEDIA` |

El script recuerda hasta qué línea revisó cada log (`bitacora/.incidencias.estado`), así que cada evento se registra **una sola vez**. Si un contenedor se recrea y su log empieza de cero, lo detecta y vuelve a leer desde el principio.

## Pruebas

Usa dos terminales en Ubuntu, dentro de `~/ITQ-Admin_de_redes-Practicas/u4/p1-politicas`, y una en Fedora.

**Terminal 1 de Ubuntu: vigilancia continua (cada 10 s)**

```bash
./scripts/incidencias.sh vigilar 10
```

```
Vigilando cada 10 s (Ctrl+C para salir). Registro: bitacora/incidencias.log
20:47:23 Sin incidencias nuevas
```

> La primera vez revisa los logs completos, así que puede mostrar eventos de pruebas anteriores.

### Incidente 1: ataque de fuerza bruta (desde Fedora)

```bash
for i in 1 2 3 4; do curl -s -u "alumno:intento$i" ftp://<IP_UBUNTU>/; done
curl -s -u 'invitado:Invitado#2026' ftp://<IP_UBUNTU>/
curl -s -u 'root:toor' ftp://<IP_UBUNTU>/
```

```bash
ssh -p 2222 root@<IP_UBUNTU>
```

Escribe tres contraseñas cualquiera. Luego intenta con un usuario que no existe:

```bash
ssh -p 2222 pirata@<IP_UBUNTU>
```

En la terminal 1 aparecen las alertas (en rojo las `ALTA`, en amarillo las `MEDIA`):

```
[ALERTA] 2026-12-08 20:47:23 | ALTA    | ftp | <IP_FEDORA>     | 4 inicios de sesión fallidos como 'alumno': posible ataque de fuerza bruta
[ALERTA] 2026-12-08 20:47:23 | MEDIA   | ftp | <IP_FEDORA>     | 1 intento(s) con la cuenta no autorizada 'invitado'
[ALERTA] 2026-12-08 20:47:23 | ALTA    | ftp | <IP_FEDORA>     | 1 intento(s) de entrar como root (cuenta del sistema)
[ALERTA] 2026-12-08 20:47:33 | ALTA    | ssh | <IP_FEDORA>     | 3 intento(s) fallido(s) de entrar como root
[ALERTA] 2026-12-08 20:47:33 | ALTA    | ssh | <IP_FEDORA>     | Conexión cortada 1 vez/veces por superar MaxAuthTries como 'root'
[ALERTA] 2026-12-08 20:47:43 | MEDIA   | ssh | <IP_FEDORA>     | 1 intento(s) con el usuario inexistente 'pirata'
```

**Respuesta: bloquear la IP atacante.** En la terminal 2 de Ubuntu (pide la contraseña de `sudo`):

```bash
./scripts/incidencias.sh bloquear <IP_FEDORA>
```

```
[ALERTA] 2026-12-08 20:47:39 | RESPUESTA | -   | <IP_FEDORA>     | IP bloqueada en el firewall (DOCKER-USER): sin acceso a ftp, ssh ni web
```

Desde Fedora, ninguno de los tres servicios responde (se agota el tiempo de espera):

```bash
curl -m 5 -u 'alumno:Alumno#2026' ftp://<IP_UBUNTU>/
curl -m 5 http://<IP_UBUNTU>/
ssh -o ConnectTimeout=5 -p 2222 alumno@<IP_UBUNTU>
```

> Tu sesión SSH **al Ubuntu** (puerto 22) sigue funcionando: `DOCKER-USER` solo filtra el tráfico hacia los contenedores.

```bash
./scripts/incidencias.sh bloqueadas
```

```
-A DOCKER-USER -s 192.168.1.73/32 -m comment --comment incidencia -j DROP
```

**Cierre: desbloquear.**

```bash
./scripts/incidencias.sh desbloquear <IP_FEDORA>
```

```
[ALERTA] 2026-12-08 20:47:44 | CIERRE  | -   | <IP_FEDORA>     | IP desbloqueada: incidencia cerrada
```

### Incidente 2: accesos web denegados repetidos (desde Ubuntu)

Desde Ubuntu, la web responde `403` (ver [política 4](4-acceso-remoto.md)). Seis peticiones seguidas:

```bash
for i in 1 2 3 4 5 6; do curl -s -o /dev/null http://localhost/; done
```

```
[ALERTA] 2026-12-08 20:46:48 | ALTA    | web | 172.18.0.1      | 6 accesos denegados (403): IP fuera de la red permitida insistiendo
```

### Incidente 3: caída de servicios (en Ubuntu)

Un servicio detenido:

```bash
docker compose stop ftp
```

```
[ALERTA] 2026-12-08 20:46:48 | CRITICA | ftp | -               | Servicio caído (estado: exited)
```

Respuesta: arrancarlo de nuevo. Al recuperarse se registra solo:

```bash
docker compose start ftp
```

```
[ALERTA] 2026-12-08 20:47:04 | INFO    | ftp | -               | Servicio recuperado (estado: running healthy)
```

Un servicio que se cae y Docker levanta solo ([política 5](5-mantenimiento.md)):

```bash
docker exec web httpd -k stop
```

```
[ALERTA] 2026-12-08 20:46:48 | MEDIA   | web | -               | El servicio se cayó y Docker lo reinició solo (reinicios: 1)
```

### Revisión

Detén la vigilancia con `Ctrl+C`.

```bash
./scripts/incidencias.sh registro
```

```bash
./scripts/incidencias.sh resumen
```

```
Incidencias por severidad:
      7 ALTA
      4 MEDIA
      1 RESPUESTA
      1 INFO
      1 CRITICA
      1 CIERRE
```

## Automatizar la detección (opcional)

Para revisar cada 5 minutos sin dejar una terminal abierta, agrégalo al `cron` de tu usuario en Ubuntu (debe poder usar `docker` sin `sudo`):

```bash
crontab -e
```

```
*/5 * * * * cd ~/ITQ-Admin_de_redes-Practicas/u4/p1-politicas && ./scripts/incidencias.sh revisar > /dev/null
```

Las incidencias quedan en `bitacora/incidencias.log` aunque nadie esté mirando. Para quitarlo, borra la línea con `crontab -e`.

## Resultado

| Incidente | Detección | Respuesta | Registro |
| :--- | :--- | :--- | :--- |
| Fuerza bruta FTP y SSH | `ALTA` con la IP de origen | `bloquear <IP>`: los tres servicios dejan de responder a esa IP | `RESPUESTA` y, al cerrar, `CIERRE` |
| Cuenta no autorizada / inexistente | `MEDIA` | Revisión | Sí |
| Accesos web denegados repetidos | `ALTA` | Revisión o bloqueo | Sí |
| Servicio detenido | `CRITICA` | `docker compose start` | `INFO` al recuperarse |
| Servicio caído y reiniciado por Docker | `MEDIA` | Revisar la causa en sus logs | Sí |
