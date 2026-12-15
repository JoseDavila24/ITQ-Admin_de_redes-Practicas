# Examen U2-E1: SSH, FTP, DNS y DHCP

El laboratorio se crea dentro de un **Ubuntu Server** con Docker y Docker Compose. El **host principal** desde el que se entra a PC1 por SSH puede ser cualquier equipo que llegue al Ubuntu por red (Windows, Linux o macOS con cliente `ssh`).

Cinco contenedores en la red Docker aislada `red-examen` (192.168.50.0/24):

| Contenedor | IP | Función |
| :--- | :--- | :--- |
| `dns` | 192.168.50.2 | BIND9, zona `<alumno>.osvp` |
| `dhcp` | 192.168.50.3 | ISC DHCP, rango 192.168.50.100 – 192.168.50.200 |
| `pc1` | 192.168.50.11 | SSH publicado en el puerto `2221` del Ubuntu |
| `pc2` | 192.168.50.12 | Servidor FTP de destino |
| `pc3` | por DHCP | Se crea después del compose y pide IP al servidor DHCP |

Las tres PCs (Ubuntu 22.04) tienen `ssh`, `ftp`, `dhclient`, `ip`, `ping`, `dig` y `nano`, con servidor SSH y FTP.

| Usuario | Contraseña |
| :--- | :--- |
| `alumno` | `osvp2026` |
| `root` | `osvp2026` |

> La contraseña y el puerto SSH se cambian en `.env`. Sustituye `<IP_UBUNTU>` por la IP del servidor Ubuntu (`hostname -I`).

---

## Nombre de dominio: `<alumno>.osvp`

El dominio se arma con la variable `ALUMNO` de `.env`. Cámbiala por tu nombre:

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u2/E1-examen
nano .env
```

```
ALUMNO=chema
```

Solo minúsculas, números y guiones: sin espacios, acentos, `ñ`, puntos ni `.osvp` (se agrega solo). Con `ALUMNO=chema` el dominio queda `chema.osvp`.

El script `iniciar.sh` revisa que `ALUMNO` esté bien escrito y, si no, se detiene y explica el error. Si está bien, genera desde `plantillas/` los archivos del dominio y levanta el laboratorio:

| Plantilla | Archivo generado |
| :--- | :--- |
| `plantillas/named.conf.local` | `dns/named.conf.local` |
| `plantillas/db.zona` | `dns/db.<alumno>.osvp` |
| `plantillas/dhcpd.conf` | `dhcp/dhcpd.conf` |

> Los archivos generados se rehacen cada vez que se ejecuta `iniciar.sh`. Para un cambio permanente edita la plantilla; para un cambio durante el examen edita el archivo generado y reinicia el servicio. Con `./iniciar.sh --generar` solo se validan y generan los archivos, sin levantar nada.

---

## Levantar el laboratorio

`u3/p1-log` usa la misma subred y los nombres `pc1`/`pc2`. Si está levantado, detenlo primero:

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u3/p1-log && docker compose down
```

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u2/E1-examen
./iniciar.sh
```

```
Dominio: chema.osvp (serial 2026121501)
Generados: dns/named.conf.local, dns/db.chema.osvp, dhcp/dhcpd.conf
```

Levanta `dns`, `dhcp`, `pc1` y `pc2`. PC3 se crea después, en el punto 4.

Para copiar y pegar los comandos de este README, carga el dominio en la terminal del Ubuntu (una vez por terminal):

```bash
source .env && export DOMINIO=$ALUMNO.osvp && echo $DOMINIO
```

---

## 1. Conexión SSH a PC1 (25 pts)

Desde el host principal (cualquier equipo que llegue al Ubuntu por red; en Windows sirve PowerShell o CMD):

```bash
ssh -p 2221 alumno@<IP_UBUNTU>
```

Desde el mismo Ubuntu también se puede entrar directo por la red de Docker:

```bash
ssh alumno@192.168.50.11
```

Ya dentro de PC1:

```bash
hostname
ip a show eth0
```

Debe mostrar `pc1` y la IP `192.168.50.11/24`.

---

## 2. Transferencia de archivos por FTP de PC1 a PC2 (25 pts)

Dentro de PC1 (la sesión SSH del punto anterior), crea el archivo:

```bash
echo "Archivo enviado desde pc1" > reporte.txt
ls -l reporte.txt
```

Comprueba que PC2 responde y conéctate por FTP:

```bash
ping -c 2 pc2
ftp pc2
```

```
Name: alumno
Password: osvp2026
ftp> put reporte.txt
ftp> ls
ftp> bye
```

Respuestas esperadas: `230 Login successful.` y `226 Transfer complete.`

### Verificar en PC2 (desde Ubuntu)

Archivo recibido, dueño y permisos (`-rw-r--r-- alumno alumno`):

```bash
docker exec pc2 ls -l /home/alumno
docker exec pc2 cat /home/alumno/reporte.txt
```

Log del servidor FTP:

```bash
docker exec pc2 cat /var/log/vsftpd.log
```

```
CONNECT: Client "192.168.50.11"
[alumno] OK LOGIN: Client "192.168.50.11"
[alumno] OK UPLOAD: Client "192.168.50.11", "/home/alumno/reporte.txt", 26 bytes, ...
```

> **Permisos:** el usuario `alumno` solo puede escribir en su carpeta `/home/alumno`. Si se intenta subir a otra (por ejemplo `cd /tmp` dentro de `ftp` funciona, pero `cd /etc` + `put` no), el servidor responde `553 Could not create file.` Los archivos subidos quedan con permisos `644` (`local_umask=022`). Para cambiarlos: `docker exec pc2 chmod 600 /home/alumno/reporte.txt`.

---

## 3. Configuración de DNS: dominio `<alumno>.osvp` (25 pts)

Archivos (en el Ubuntu, carpeta `dns/`, montada en `/etc/bind/examen` del contenedor):

| Archivo | Contenido |
| :--- | :--- |
| `dns/named.conf` | Opciones (`querylog yes`, sin recursión) |
| `dns/named.conf.local` | Declaración de la zona `<alumno>.osvp` |
| `dns/db.<alumno>.osvp` | Registros: `ns1`, `dns`, `dhcp`, `pc1`, `pc2` |

Para agregar o cambiar registros, edita el archivo de zona, **sube el Serial** y reinicia:

```bash
nano dns/db.$DOMINIO
```

```bash
docker exec dns named-checkconf /etc/bind/examen/named.conf
docker exec dns named-checkzone $DOMINIO /etc/bind/examen/db.$DOMINIO
docker compose restart dns
```

Pruebas desde PC1:

```bash
docker exec -it pc1 dig $DOMINIO @192.168.50.2
docker exec -it pc1 dig pc2.$DOMINIO @192.168.50.2
docker exec -it pc1 nslookup dhcp.$DOMINIO
```

La respuesta trae `flags: qr aa` (*authoritative answer*: el servidor es dueño de la zona) y `chema.osvp. 86400 IN A 192.168.50.2` (con tu dominio).

> Las PCs ya usan `dns` (192.168.50.2) como servidor y `<alumno>.osvp` como dominio de búsqueda, así que dentro de PC1 `ping pc2.<alumno>.osvp` también funciona.

Consultas registradas en el log:

```bash
docker logs dns 2>&1 | grep -E "loaded serial|query:"
```

```
zone chema.osvp/IN: loaded serial 2026121501
client ... 192.168.50.11#48925 (pc2.chema.osvp): query: pc2.chema.osvp IN A +E(0)K (192.168.50.2)
```

---

## 4. Segmento DHCP 192.168.50.0/24 y PC3 (25 pts)

Configuración en `dhcp/dhcpd.conf` (generado por `iniciar.sh`):

```
subnet 192.168.50.0 netmask 255.255.255.0 {
    range 192.168.50.100 192.168.50.200;
    option routers 192.168.50.1;
    option domain-name-servers 192.168.50.2;
    option domain-name "<alumno>.osvp";
}
```

Si la modificas, comprueba y reinicia:

```bash
nano dhcp/dhcpd.conf
docker exec dhcp dhcpd -t -cf /data/dhcpd.conf
docker compose restart dhcp
```

### Crear PC3 en la red del servidor DHCP

Con el laboratorio ya levantado, PC3 se crea aparte, conectada a `red-examen`, con la misma imagen que PC1 y PC2 (`examen-u2-pc`, la construye `iniciar.sh`):

```bash
docker run -d --name pc3 --hostname pc3 \
  --network red-examen \
  --cap-add NET_ADMIN \
  --dns 192.168.50.2 --dns-search $DOMINIO \
  examen-u2-pc:latest
```

`NET_ADMIN` es necesario para que PC3 pueda borrar su IP y ejecutar `dhclient`.

### PC3 pide su IP

PC3 arranca con una IP temporal de Docker (192.168.50.240 – .254):

```bash
docker exec -it pc3 ip a show eth0
```

Se borra y se pide una nueva al servidor DHCP:

```bash
docker exec -it pc3 bash -c "ip addr flush dev eth0 && dhclient -v eth0"
```

```
DHCPDISCOVER on eth0 to 255.255.255.255 port 67
DHCPOFFER of 192.168.50.100 from 192.168.50.3
DHCPREQUEST for 192.168.50.100 on eth0 to 255.255.255.255 port 67
DHCPACK of 192.168.50.100 from 192.168.50.3
bound to 192.168.50.100 -- renewal in 288 seconds.
```

> El aviso `mv: cannot move '/etc/resolv.conf...': Device or resource busy` es normal en Docker y no afecta.

Verificar la IP dentro del rango:

```bash
docker exec -it pc3 ip a show eth0
```

Debe aparecer `inet 192.168.50.1xx/24 ... dynamic eth0`. Comprueba que ya resuelve nombres con el DNS:

```bash
docker exec -it pc3 ping -c 2 pc2.$DOMINIO
```

### Logs del servidor DHCP

```bash
docker exec dhcp cat /var/log/dhcpd.log
```

```bash
docker exec dhcp cat /data/dhcpd.leases
```

```
DHCPDISCOVER from 8a:07:ab:f3:ab:e6 via eth0
DHCPOFFER on 192.168.50.100 to 8a:07:ab:f3:ab:e6 (pc3) via eth0
DHCPREQUEST for 192.168.50.100 (192.168.50.3) from 8a:07:ab:f3:ab:e6 (pc3) via eth0
DHCPACK on 192.168.50.100 to 8a:07:ab:f3:ab:e6 (pc3) via eth0
```

> Para verlo en Wireshark, captura en la interfaz `br-examen` del Ubuntu con el filtro `dhcp`.

---

## Detener

PC3 no la creó el compose, así que se borra primero (si no, la red `red-examen` queda en uso):

```bash
docker rm -f pc3
docker compose down
```
