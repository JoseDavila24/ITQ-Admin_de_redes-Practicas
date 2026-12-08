# Política 5: Mantenimiento de la Red

[← Índice de la práctica](../README.md)

| Servicio | Contenedor | Dónde se ejecuta | Archivos |
| :--- | :--- | :--- | :--- |
| Los tres (FTP, SSH y HTTP) | `ftp`, `ssh`, `web` | Ubuntu | `compose.yaml` (`healthcheck`, `restart`, `init`), `scripts/mantenimiento.sh` |

**Qué establece:** las acciones periódicas que mantienen la infraestructura funcionando: vigilar el estado de los servicios, recuperarlos si fallan, reiniciarlos de forma controlada, actualizarlos y respaldar su configuración y sus registros. Cada acción queda documentada en una bitácora.

## Medidas aplicadas

| Actividad | Mecanismo | Configuración | Efecto |
| :--- | :--- | :--- | :--- |
| Monitoreo continuo | `healthcheck` de Docker | `compose.yaml` → `x-salud` | Cada 15 s comprueba que el puerto del servicio esté en escucha. Tras 3 fallos seguidos lo marca `unhealthy` |
| Recuperación automática | Política de reinicio | `restart: unless-stopped` | Si el proceso se cae, Docker vuelve a levantar el contenedor |
| Estabilidad | Proceso `init` | `init: true` en `ftp` y `ssh` | Un proceso mínimo hace de PID 1 y gestiona los procesos hijos (ver [Hallazgo](#hallazgo-durante-la-práctica)) |
| Revisión del estado | `mantenimiento.sh estado` | `scripts/mantenimiento.sh` | Salud, reinicios, CPU/RAM, tamaño de los logs y espacio en disco |
| Reinicio controlado | `mantenimiento.sh reiniciar <servicio>` | | Reinicia un solo servicio y espera a que vuelva a estar `healthy` |
| Actualización | `mantenimiento.sh actualizar` | | Descarga la última imagen de Apache, reconstruye `ftp` y `ssh` sobre la última `ubuntu:22.04` y recrea solo lo que cambió |
| Respaldo | `mantenimiento.sh respaldo` | | Guarda configuración y logs en `respaldos/respaldo-<fecha>.tar.gz` |
| Bitácora | `mantenimiento.sh bitacora` | `bitacora/mantenimiento.log` | Fecha, usuario y resultado de cada acción |

> El healthcheck lee `/proc/net/tcp` en lugar de conectarse al servicio. Así no deja una conexión falsa en los logs cada 15 s.

## Pruebas

Todos los comandos se ejecutan en Ubuntu, dentro de `~/ITQ-Admin_de_redes-Practicas/u4/p1-politicas`.

**1. Monitoreo: estado de los servicios**

```bash
docker compose ps
```

```
NAME   ...   STATUS
ftp    ...   Up 25 seconds (healthy)
ssh    ...   Up 25 seconds (healthy)
web    ...   Up 25 seconds (healthy)
```

Informe completo:

```bash
./scripts/mantenimiento.sh estado
```

```
== Salud de los servicios ==
SERV.  SALUD       ESTADO     REINICIOS  ENCENDIDO DESDE
ftp    healthy     running    0          2026-12-08 20:45:14
ssh    healthy     running    0          2026-12-08 20:45:14
web    healthy     running    0          2026-12-08 20:45:13

== Uso de recursos ==
NAME      CPU %     MEM USAGE / LIMIT     NET I/O
ftp       0.00%     1.676MiB / 15.71GiB   0B / 126B
ssh       0.00%     6.594MiB / 15.71GiB   168B / 126B
web       0.01%     8.93MiB / 15.71GiB    378B / 126B

== Tamaño de los logs ==
ftp    /var/log/vsftpd.log                          4.0K  6 líneas
ssh    /var/log/auth.log                            4.0K  7 líneas
web    /usr/local/apache2/logs/access.log           4.0K  2 líneas
web    /usr/local/apache2/logs/error.log            4.0K  3 líneas

== Espacio en disco de Docker ==
TYPE            TOTAL     ACTIVE    SIZE      RECLAIMABLE
Images          ...
```

Detalle del último chequeo de salud de un servicio:

```bash
docker inspect -f '{{json .State.Health}}' web
```

**2. Reinicio controlado**

Mientras se reinicia, el servicio deja de responder unos segundos. El script no termina hasta comprobar que volvió a estar sano:

```bash
./scripts/mantenimiento.sh reiniciar web
```

```
Reiniciando web ...
 Container web Restarting
 Container web Started
web está healthy (tardó ~8 s)
```

> Desde Fedora puedes ver el corte y la vuelta con un `curl` por segundo: `while true; do curl -s -o /dev/null -w "%{http_code}\n" -m 1 http://<IP_UBUNTU>/; sleep 1; done` (Ctrl+C para salir).

**3. Recuperación automática ante una caída**

Simula que Apache se cae (se detiene el proceso, no el contenedor):

```bash
docker exec web httpd -k stop
```

Unos segundos después, Docker ya lo levantó solo. El contador de reinicios sube a 1:

```bash
docker inspect -f '{{.State.Status}} reinicios={{.RestartCount}}' web
```

```
running reinicios=1
```

> `docker compose stop` es una parada **manual**: con `unless-stopped`, Docker respeta esa decisión y no lo vuelve a levantar.

**4. Actualización**

```bash
./scripts/mantenimiento.sh actualizar
```

Descarga `httpd:2.4` si hay una versión nueva, reconstruye `ftp` y `ssh` con `--pull` (última `ubuntu:22.04` con sus parches de seguridad) y recrea solo los contenedores cuya imagen cambió. Al final muestra la salud de cada servicio y borra las imágenes viejas que quedaron sin uso.

Si no hay internet o Docker Hub rechaza la descarga, los servicios siguen funcionando con su imagen actual y el fallo queda en la bitácora:

```
ATENCIÓN: no se pudo descargar httpd:2.4; web sigue con su imagen actual
```

> Recrear `ssh` vuelve a dejar a `alumno` con la contraseña caducada (política 2). Si la imagen cambia, Fedora puede pedir borrar la huella vieja: `ssh-keygen -R "[<IP_UBUNTU>]:2222"`.

**5. Respaldo**

```bash
./scripts/mantenimiento.sh respaldo
```

```
Respaldo creado: respaldos/respaldo-20261208-204602.tar.gz
  ./
  ./.env
  ./logs/
  ./logs/ftp-vsftpd.log
  ./logs/ssh-auth.log
  ./logs/web-access.log
  ./logs/web-error.log
  ./compose.yaml
  ./ftp/
  ./ftp/vsftpd.conf
  ...
```

Los logs viven dentro de los contenedores y se pierden al recrearlos. El respaldo los conserva.

**6. Bitácora de mantenimiento**

```bash
./scripts/mantenimiento.sh bitacora
```

```
2026-12-08 20:43:14 | chema | estado: ftp=healthy ssh=healthy web=healthy
2026-12-08 20:45:52 | chema | reinicio controlado de web: inicio (estado previo: healthy)
2026-12-08 20:45:59 | chema | reinicio controlado de web: OK, healthy en ~8 s
2026-12-08 20:46:02 | chema | respaldo: respaldos/respaldo-20261208-204602.tar.gz (8.0K)
```

## Hallazgo durante la práctica

Al probar los healthchecks, el contenedor `ftp` se reiniciaba solo. La causa: `vsftpd` corría como **PID 1** del contenedor y, tras varias conexiones que se cierran sin terminar el saludo (lo que hace un escaneo de puertos), se caía con un fallo de segmento (código de salida 139).

| | Sin `init` | Con `init: true` |
| :--- | :--- | :--- |
| PID 1 | `vsftpd` | `docker-init` (y `vsftpd` como hijo) |
| 15 conexiones abortadas seguidas | Se cae en la 3.ª (código 139) | Sigue funcionando |

Medidas: `init: true` lo corrige y `restart: unless-stopped` habría recuperado el servicio de todos modos. Es un ejemplo de por qué el monitoreo y la recuperación automática forman parte del mantenimiento.

## Resultado

| Actividad | Prueba | Esperado |
| :--- | :--- | :--- |
| Monitoreo | `docker compose ps` / `mantenimiento.sh estado` | Los tres servicios `healthy` |
| Reinicio controlado | `mantenimiento.sh reiniciar web` | Vuelve a `healthy` en pocos segundos |
| Recuperación automática | `docker exec web httpd -k stop` | Docker lo levanta solo; `RestartCount` sube |
| Actualización | `mantenimiento.sh actualizar` | Servicios recreados y `healthy` |
| Respaldo | `mantenimiento.sh respaldo` | `.tar.gz` con configuración y logs |
| Registro | `mantenimiento.sh bitacora` | Cada acción con fecha, usuario y resultado |
