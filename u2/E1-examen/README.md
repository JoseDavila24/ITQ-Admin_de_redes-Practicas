# Examen U2-E1: SSH, FTP, DNS y DHCP

Cinco contenedores en la red Docker aislada `red-examen` (192.168.50.0/24), dentro del servidor Ubuntu:

| Contenedor | IP | Función |
| :--- | :--- | :--- |
| `dns` | 192.168.50.2 | BIND9, zona `chema.osvp` |
| `dhcp` | 192.168.50.3 | ISC DHCP, rango 192.168.50.100 – 192.168.50.200 |
| `pc1` | 192.168.50.11 | SSH publicado en el puerto `2221` del Ubuntu |
| `pc2` | 192.168.50.12 | Servidor FTP de destino |
| `pc3` | por DHCP | PC nueva que pide IP al servidor DHCP |

Las tres PCs (Ubuntu 22.04) tienen `ssh`, `ftp`, `dhclient`, `ip`, `ping`, `dig` y `nano`, con servidor SSH y FTP.

| Usuario | Contraseña |
| :--- | :--- |
| `alumno` | `osvp2026` |
| `root` | `osvp2026` |

> La contraseña y el puerto SSH se cambian en `.env`. Sustituye `<IP_UBUNTU>` por la IP del servidor Ubuntu (`hostname -I`).

---

## Levantar el laboratorio

`u3/p1-log` usa la misma subred y los nombres `pc1`/`pc2`. Si está levantado, detenlo primero:

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u3/p1-log && docker compose down
```

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u2/E1-examen
docker compose up -d --build
```

```bash
docker compose ps
```

---

## 1. Conexión SSH a PC1 (25 pts)

Desde Fedora (o cualquier equipo de la red):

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

## 3. Configuración de DNS: dominio `chema.osvp` (25 pts)

Archivos (en el Ubuntu, carpeta `dns/`, montada en `/etc/bind/examen` del contenedor):

| Archivo | Contenido |
| :--- | :--- |
| `dns/named.conf` | Opciones (`querylog yes`, sin recursión) |
| `dns/named.conf.local` | Declaración de la zona `chema.osvp` |
| `dns/db.chema.osvp` | Registros: `ns1`, `dns`, `dhcp`, `pc1`, `pc2` |

Para agregar o cambiar registros, edita el archivo de zona, **sube el Serial** y reinicia:

```bash
nano dns/db.chema.osvp
```

```bash
docker exec dns named-checkconf /etc/bind/examen/named.conf
docker exec dns named-checkzone chema.osvp /etc/bind/examen/db.chema.osvp
docker compose restart dns
```

Pruebas desde PC1:

```bash
docker exec -it pc1 dig chema.osvp @192.168.50.2
docker exec -it pc1 dig pc2.chema.osvp @192.168.50.2
docker exec -it pc1 nslookup dhcp.chema.osvp
```

La respuesta trae `flags: qr aa` (*authoritative answer*: el servidor es dueño de la zona) y `chema.osvp. 86400 IN A 192.168.50.2`.

> Las PCs ya usan `dns` (192.168.50.2) como servidor y `chema.osvp` como dominio de búsqueda, así que `ping pc2.chema.osvp` también funciona.

Consultas registradas en el log:

```bash
docker logs dns 2>&1 | grep -E "loaded serial|query:"
```

```
zone chema.osvp/IN: loaded serial 1
client ... 192.168.50.11#48925 (pc2.chema.osvp): query: pc2.chema.osvp IN A +E(0)K (192.168.50.2)
```

---

## 4. Segmento DHCP 192.168.50.0/24 y PC3 (25 pts)

Configuración en `dhcp/dhcpd.conf`:

```
subnet 192.168.50.0 netmask 255.255.255.0 {
    range 192.168.50.100 192.168.50.200;
    option routers 192.168.50.1;
    option domain-name-servers 192.168.50.2;
    option domain-name "chema.osvp";
}
```

Si la modificas, comprueba y reinicia:

```bash
nano dhcp/dhcpd.conf
docker exec dhcp dhcpd -t -cf /data/dhcpd.conf
docker compose restart dhcp
```

### PC3 pide su IP

PC3 arranca con una IP temporal de Docker (192.168.50.240 – .254). Se borra y se pide una nueva al servidor DHCP:

```bash
docker exec -it pc3 ip a show eth0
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

Debe aparecer `inet 192.168.50.1xx/24 ... dynamic eth0`.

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

```bash
docker compose down
```
