# Práctica U3-P2: Monitoreo de tráfico HTTP, DNS y DHCP

Esta práctica reutiliza los servicios de [`u3/p1-log`](../p1-log) y analiza su tráfico con **Wireshark** desde Fedora. En Ubuntu:

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u3/p1-log && docker compose up -d --build
```

> Todos los comandos `docker compose` de esta guía se ejecutan dentro de `u3/p1-log`.

| Parte | Dónde captura Wireshark | Interfaz | Filtro |
| :--- | :--- | :--- | :--- |
| HTTP | Fedora (local) | Wi-Fi de Fedora (`wlp...`) | Puerto 80 y protocolo `http` |
| DNS | Ubuntu, por SSH | Interfaz de red de Ubuntu (`enp...`) | Puerto 53, protocolo `dns` y dominio |
| DHCP | Ubuntu, por SSH | Bridge de Docker `br-dhcp` | Protocolo `dhcp` |

Sustituye `<IP_UBUNTU>` por la IP del servidor Ubuntu (`hostname -I`).

### Captura remota por SSH (Partes 2 y 3)

En Wireshark, en la lista de interfaces, elige **SSH remote capture: sshdump** y pulsa el engranaje:

| Pestaña | Campo | Valor |
| :--- | :--- | :--- |
| Server | Remote SSH server address / port | `<IP_UBUNTU>` / `22` |
| Authentication | Remote SSH server username / password | Tu usuario y contraseña de Ubuntu |
| Capture | Remote interface | `enp...` (Parte 2) o `br-dhcp` (Parte 3) |
| Capture | Remote capture filter | `port 53` (Parte 2) o `port 67 or port 68` (Parte 3) |

> En Ubuntu deben estar instalados `tcpdump` (`sudo apt install tcpdump`) y permisos para capturar sin contraseña.

---

## Parte 1: Análisis del protocolo HTTP

### Preparación: contenido de distintos tipos (en Ubuntu)

`web-server` solo trae la página por defecto ("It works!"). Para comparar tiempos entre tipos de contenido, crea estos archivos dentro del contenedor:

```bash
docker exec web-server sh -c 'cd /usr/local/apache2/htdocs && echo "Hola, esto es texto plano." > texto.txt && echo "{\"practica\": \"p2-monitoreo\", \"ok\": true}" > datos.json && cp ../icons/apache_pb.png imagen.png && dd if=/dev/urandom of=grande.bin bs=1M count=10 2>/dev/null && mkdir -p carpeta && echo "<h1>Carpeta</h1>" > carpeta/index.html && ls -l'
```

| URL | Tipo | Tamaño |
| :--- | :--- | :--- |
| `/` | `text/html` | 191 B |
| `/texto.txt` | `text/plain` | 27 B |
| `/datos.json` | `application/json` | 41 B |
| `/imagen.png` | `image/png` | ~9 KB |
| `/grande.bin` | `application/octet-stream` | 10 MB |
| `/carpeta/` | directorio (para el 301) | – |

> Los archivos se conservan con `docker compose restart`, pero se borran si el contenedor se recrea (`docker compose down` y `up`). En ese caso, repite este comando.

### Captura

Wireshark en Fedora, interfaz **Wi-Fi**, filtro de captura `port 80`.

### Generar tráfico desde Fedora

```bash
# Métodos
curl -i http://<IP_UBUNTU>/
curl -i -X POST -d "dato=prueba" http://<IP_UBUNTU>/
curl -I http://<IP_UBUNTU>/
curl -i -X OPTIONS http://<IP_UBUNTU>/

# Códigos de estado
curl -i http://<IP_UBUNTU>/carpeta
curl -i -r 0-9 http://<IP_UBUNTU>/texto.txt
curl -i http://<IP_UBUNTU>/noexiste
curl -i http://<IP_UBUNTU>/.htaccess

# 304: se envía la fecha Last-Modified del servidor
LM=$(curl -sI http://<IP_UBUNTU>/ | grep -i '^last-modified' | cut -d' ' -f2- | tr -d '\r')
curl -i -H "If-Modified-Since: $LM" http://<IP_UBUNTU>/

# Distintos tipos de contenido
curl -s -o /dev/null http://<IP_UBUNTU>/texto.txt
curl -s -o /dev/null http://<IP_UBUNTU>/datos.json
curl -s -o /dev/null http://<IP_UBUNTU>/imagen.png
curl -s -o /dev/null http://<IP_UBUNTU>/grande.bin
```

| Petición | Método | Código | Significado |
| :--- | :--- | :--- | :--- |
| `/` | GET | 200 OK | Recurso entregado |
| `-X POST` | POST | 200 OK | Datos recibidos (la página es estática) |
| `-I` | HEAD | 200 OK | Solo cabeceras, sin cuerpo |
| `-X OPTIONS` | OPTIONS | 200 OK | Cabecera `Allow` con los métodos permitidos |
| `/carpeta` | GET | 301 Moved Permanently | Redirige a `/carpeta/` (cabecera `Location`) |
| `-r 0-9 /texto.txt` | GET | 206 Partial Content | Solo los bytes 0–9 (cabecera `Range`) |
| `If-Modified-Since` | GET | 304 Not Modified | No cambió; se usa la copia del cliente |
| `/.htaccess` | GET | 403 Forbidden | Acceso prohibido |
| `/noexiste` | GET | 404 Not Found | El recurso no existe |

### Qué observar

| Objetivo | Filtro de visualización / dónde mirar |
| :--- | :--- |
| Estructura del paquete | `http`. Panel de detalle: Ethernet → IPv4 → TCP → Hypertext Transfer Protocol |
| Cabeceras de solicitud y respuesta | Clic derecho → **Seguir → Flujo HTTP**. Solicitud: `Host`, `User-Agent`, `Accept`. Respuesta: `Server`, `Content-Type`, `Content-Length`, `Last-Modified` |
| Métodos | `http.request.method == "POST"` (o `"GET"`, `"HEAD"`, `"OPTIONS"`) |
| Three-way handshake | `tcp.port == 80 && tcp.flags.syn == 1`: SYN → SYN, ACK → ACK. El cierre: `tcp.flags.fin == 1` |
| Códigos de estado | `http.response.code == 404` (o 200, 206, 301, 304, 403) |
| Tiempos por tipo de contenido | En una respuesta, clic derecho en `[Time since request]` → **Aplicar como columna** (`http.time`). Compara `texto.txt`, `datos.json`, `imagen.png` y `grande.bin` |

---

## Parte 2: Análisis del protocolo DNS

### Captura

Wireshark en Fedora con **SSH remote capture** al Ubuntu, interfaz `enp...`, filtro de captura `port 53`. Así se ven los dos tramos de la resolución: Fedora → dnsmasq y dnsmasq → 8.8.8.8.

### Generar tráfico desde Fedora

```bash
# A - dominio local (lo responde dnsmasq sin salir a Internet)
dig A chema.osvp @<IP_UBUNTU>

# A - externo, dos veces seguidas: la 1ª va a 8.8.8.8, la 2ª sale de caché
dig A google.com @<IP_UBUNTU>; dig A google.com @<IP_UBUNTU>

# AAAA, MX, TXT, CNAME
dig AAAA google.com @<IP_UBUNTU>
dig MX gmail.com @<IP_UBUNTU>
dig TXT google.com @<IP_UBUNTU>
dig CNAME www.github.com @<IP_UBUNTU>

# NXDOMAIN
dig A dominio-falso-99999.com @<IP_UBUNTU>

# Bit RD = 0 (sin recursión pedida)
dig A google.com @<IP_UBUNTU> +norecurse
```

En cada `dig`, la línea `;; Query time: N msec` indica el tiempo de resolución.

### Qué observar

| Objetivo | Filtro de visualización / dónde mirar |
| :--- | :--- |
| Estructura de consulta y respuesta | `dns`. Panel **Domain Name System**: cabecera, **Queries**, **Answers**, **Authority RRs**, **Additional RRs** |
| Campos de cabecera | **Transaction ID** (igual en la consulta y su respuesta) y **Flags**: QR, Opcode, AA, TC, RD, RA, Rcode (0 = No error, 3 = NXDOMAIN), más los contadores de cada sección |
| Por dominio | `dns.qry.name == "google.com"` |
| Tipos de registro | `dns.qry.type == 1` A · `28` AAAA · `15` MX · `16` TXT · `5` CNAME |
| Errores | `dns.flags.rcode == 3` (NXDOMAIN) |
| Sin recursión | `dns.flags.recdesired == 0` |
| Resolución completa | `dns.qry.name == "google.com"`. La primera consulta muestra 4 paquetes: Fedora → dnsmasq, dnsmasq → 8.8.8.8, 8.8.8.8 → dnsmasq y dnsmasq → Fedora. dnsmasq usa **otro Transaction ID** hacia 8.8.8.8. `chema.osvp` y la consulta repetida (caché) solo tienen 2: no salen a Internet |
| Tiempos de resolución | En una respuesta, clic derecho en `[Time]` → **Aplicar como columna** (`dns.time`). `chema.osvp` y caché ≈ 0–1 ms; la primera consulta externa tarda decenas de ms |

---

## Parte 3: Análisis del protocolo DHCP

Las PCs `pc1` y `pc2` están en la red aislada `red-dhcp` (192.168.50.0/24) con `kea-server` (192.168.50.2). Kea entrega concesiones de **120 s**, con renovación (T1) a los **60 s** y rebind (T2) a los **90 s**.

### Captura

Wireshark en Fedora con **SSH remote capture** al Ubuntu, interfaz `br-dhcp`, filtro de visualización `dhcp`.

> Inicia la captura **después** de `docker compose up`: cada `up` crea `br-dhcp` de nuevo.

### Generar tráfico (por SSH en Ubuntu, dentro de `u3/p1-log`)

**A. Secuencia completa (DORA)**

```bash
docker exec -it pc1 bash -c "ip addr flush dev eth0 && dhclient -v eth0"
docker exec -it pc2 bash -c "ip addr flush dev eth0 && dhclient -v eth0"
```

**B. Renovación automática**

No hay que ejecutar nada: `dhclient` queda corriendo y renueva solo a los ~50–60 s. En Wireshark aparece un `Request` **unicast** de `192.168.50.10` a `192.168.50.2` y su `ACK`.

**C. Rebind (servidor caído)**

Justo después de ver una renovación, detén Kea:

```bash
docker compose stop kea-server
```

pc1 reintenta la renovación por unicast sin respuesta. Unos 90 s después de la última renovación pasa a **rebind** y envía el `Request` por **broadcast** a `255.255.255.255`. **En cuanto lo veas**, arranca Kea:

```bash
docker compose start kea-server
```

Kea responde `ACK` y pc1 conserva su IP. Si pasan más de 120 s, la concesión vence y pc1 empieza de cero con un `Discover`.

### Qué observar

| Objetivo | Filtro de visualización / dónde mirar |
| :--- | :--- |
| Secuencia completa | `dhcp`. Tipo de mensaje (opción 53): `dhcp.option.dhcp == 1` Discover · `2` Offer · `3` Request · `5` ACK |
| Contenido de cada mensaje | Panel **Dynamic Host Configuration Protocol**: Transaction ID, `Client IP address` (ciaddr), `Your (client) IP address` (yiaddr), `Client MAC address` y opciones: 53 tipo, 50 IP solicitada, 54 servidor, 51 lease, 58 T1, 59 T2, 1 máscara, 3 router, 6 DNS |
| Direcciones MAC | `dhcp.hw.mac_addr == <MAC>` para seguir a una PC |
| Direcciones IP | Discover y Request: `0.0.0.0 → 255.255.255.255` (el cliente aún no tiene IP). Offer y ACK: `192.168.50.2 → 192.168.50.10`. `yiaddr` = IP asignada |
| Tiempos de lease | En Offer y ACK: opción 51 = **120 s**, 58 (T1) = **60 s**, 59 (T2) = **90 s** |
| Renovación | `dhcp.option.dhcp == 3 && dhcp.ip.client != 0.0.0.0`. Renovación: destino `192.168.50.2` (unicast). Rebind: destino `255.255.255.255` (broadcast) |

---

## Detener

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u3/p1-log && docker compose down
```

> Opcional: [IDS-suricata.md](IDS-suricata.md) explica cómo usar Suricata como IDS con esta misma práctica.
