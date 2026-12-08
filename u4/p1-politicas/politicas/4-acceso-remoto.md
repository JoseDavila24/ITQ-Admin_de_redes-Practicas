# Política 4: Acceso Remoto

[← Índice de la práctica](../README.md)

| Servicio | Contenedor | Puerto en Ubuntu | Archivos |
| :--- | :--- | :--- | :--- |
| HTTP (Apache) | `web` | 80 | `http/httpd-acceso.conf`, `http/denegado.html`, `scripts/firewall.sh` |

**Qué establece:** el servicio web solo es accesible desde la red autorizada. Se aplica en **dos capas**: el servicio (Apache) responde `403 Forbidden` a cualquier otro origen, y el firewall de Ubuntu descarta sus paquetes antes de que lleguen al contenedor.

## Medidas aplicadas

| Capa | Medida | Configuración | Efecto |
| :--- | :--- | :--- | :--- |
| 1. Servicio | Lista de IPs permitidas | `Require ip ${RED_PERMITIDA}` en `http/httpd-acceso.conf` | Apache solo atiende a la red definida en `.env` |
| 1. Servicio | Mensaje de rechazo | `ErrorDocument 403 /denegado.html` | Página propia que explica la política |
| 1. Servicio | Registro | `CustomLog .../access.log` y `ErrorLog .../error.log` | IP de origen, código de respuesta y motivo del rechazo |
| 2. Firewall | Regla en la cadena `DOCKER-USER` | `scripts/firewall.sh activar` | Los paquetes al puerto 80 que no vienen de `RED_PERMITIDA` se descartan: ni siquiera llegan a Apache |

> **¿Por qué `DOCKER-USER` y no ufw?** Docker publica los puertos con sus propias reglas de iptables, que se evalúan antes que las de ufw: un `ufw deny 80` no bloquea al contenedor. `DOCKER-USER` es la cadena que Docker reserva para que el administrador filtre ese tráfico.

La red permitida se cambia en `.env` sin tocar la configuración de Apache:

```bash
cat .env
```

## Pruebas de la capa 1: Apache

**1. Desde Fedora (red permitida) → 200**

En el navegador: `http://<IP_UBUNTU>/`. Muestra *"Acceso permitido"*. Con `curl`:

```bash
curl -i http://<IP_UBUNTU>/
```

```
HTTP/1.1 200 OK
...
<p>Acceso permitido: tu IP está dentro de la red autorizada por la política de acceso remoto.</p>
```

**2. Desde un origen no permitido → 403**

Desde el propio Ubuntu. Docker hace que la petición llegue desde su red interna (`172.x.x.x`), que no está en la lista:

```bash
curl -i http://localhost/
```

```
HTTP/1.1 403 Forbidden
...
<h1>403 - Acceso denegado</h1>
```

**3. Quitar a Fedora de la red permitida (demostración desde Fedora)**

En Ubuntu, autoriza una red que no es la de Fedora y aplica el cambio:

```bash
sed -i 's|^RED_PERMITIDA=.*|RED_PERMITIDA=10.0.0.0/8|' .env
docker compose up -d web
```

Desde Fedora, la misma petición que antes funcionaba ahora se rechaza (en el navegador, recarga con `Ctrl+F5`):

```bash
curl -i http://<IP_UBUNTU>/
```

```
HTTP/1.1 403 Forbidden
```

**4. Autorizar solo a Fedora (una sola IP)**

```bash
sed -i 's|^RED_PERMITIDA=.*|RED_PERMITIDA=<IP_FEDORA>|' .env
docker compose up -d web
```

Fedora recibe `200`. Cualquier otro equipo de la red (por ejemplo, un celular en el mismo Wi-Fi abriendo `http://<IP_UBUNTU>/`) recibe la página de **403**.

Para dejarlo como al principio, vuelve a ejecutar el comando que genera `.env` (ver [Preparación](../README.md#preparación-en-ubuntu)) y `docker compose up -d web`.

## Pruebas de la capa 2: firewall

Parte de la configuración inicial (`.env` con la red de Fedora). Activa el firewall en Ubuntu (pide la contraseña de `sudo`):

```bash
./scripts/firewall.sh activar
```

```
Firewall activo: solo 192.168.1.0/24 llega al puerto 80 (el resto se descarta)
```

```bash
./scripts/firewall.sh ver
```

```
Chain DOCKER-USER (1 references)
num   pkts bytes target  prot opt in  out           source             destination
1        0     0 DROP    6    --  *   br-politicas  !192.168.1.0/24    0.0.0.0/0    tcp dpt:80 /* politica4-web */
```

**5. Fedora dentro de la red permitida → 200.** El firewall deja pasar a Fedora y Apache responde:

```bash
curl -i http://<IP_UBUNTU>/
```

**6. Solo el firewall bloquea a Fedora → sin respuesta.** Cambia la red permitida en `.env` y vuelve a activar **solo el firewall**. El contenedor `web` no se recrea, así que Apache todavía aceptaría a Fedora:

```bash
sed -i 's|^RED_PERMITIDA=.*|RED_PERMITIDA=10.0.0.0/8|' .env
./scripts/firewall.sh activar
```

Desde Fedora:

```bash
curl -m 5 -i http://<IP_UBUNTU>/
```

```
curl: (28) Connection timed out after 5001 milliseconds
```

Ya no llega un `403`: los paquetes se descartan antes de llegar a Apache, y en `access.log` no queda ninguna línea nueva. El contador `pkts` de la regla sí aumenta:

```bash
./scripts/firewall.sh ver
```

| Bloqueo | Qué ve Fedora | ¿Queda en `access.log`? |
| :--- | :--- | :--- |
| Capa 1 (Apache) | Página `403 - Acceso denegado` | Sí, con código 403 |
| Capa 2 (firewall) | Nada: se agota el tiempo de espera | No; solo sube el contador `pkts` de la regla |

**7. Dejarlo como al principio**

```bash
./scripts/firewall.sh desactivar
IP=$(hostname -I | awk '{print $1}'); printf "IP_UBUNTU=%s\nRED_PERMITIDA=%s\n" "$IP" "${IP%.*}.0/24" > .env
docker compose up -d web
```

> La regla del firewall no se guarda: desaparece al reiniciar Ubuntu. Tu SSH al Ubuntu (puerto 22) nunca se ve afectado, porque `DOCKER-USER` solo filtra el tráfico hacia los contenedores.

## Evidencia en el servidor (Ubuntu)

> `docker compose up -d web` recrea el contenedor y **vacía sus logs**. Revisa los logs después de cada prueba, antes de cambiar `RED_PERMITIDA`.

Accesos con IP de origen y código de respuesta:

```bash
docker exec web cat /usr/local/apache2/logs/access.log
```

```
<IP_FEDORA> - - [07/Dec/2026:08:10:01 +0000] "GET / HTTP/1.1" 200 245 "curl/8.9.1"
172.18.0.1 - - [07/Dec/2026:08:10:15 +0000] "GET / HTTP/1.1" 403 289 "curl/8.5.0"
<IP_FEDORA> - - [07/Dec/2026:08:11:02 +0000] "GET / HTTP/1.1" 403 289 "curl/8.9.1"
```

Motivo de cada rechazo:

```bash
docker exec web grep AH01630 /usr/local/apache2/logs/error.log
```

```
[authz_core:error] [client <IP_FEDORA>:53422] AH01630: client denied by server configuration: /usr/local/apache2/htdocs/
```

## Resultado

| Origen | Red permitida | Esperado |
| :--- | :--- | :--- |
| Fedora | Red de Fedora (`192.168.1.0/24`) | `200 OK` |
| Ubuntu (`localhost`) | Red de Fedora | `403 Forbidden` |
| Fedora | `10.0.0.0/8` | `403 Forbidden` |
| Fedora / otro equipo | Solo `<IP_FEDORA>` | `200` / `403` |
| Fedora, con firewall activo | Red de Fedora | `200 OK` |
| Fedora, con firewall activo | `10.0.0.0/8` (solo en el firewall) | Sin respuesta (tiempo agotado) |
