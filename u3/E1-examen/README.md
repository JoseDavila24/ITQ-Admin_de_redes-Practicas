# Examen E1: Credenciales FTP expuestas en texto claro

**Objetivo:** identificar el usuario y la contraseña de una conexión FTP capturando el tráfico y analizando los logs del servidor, para evidenciar cómo un servicio sin cifrar los expone.

| Rol | Equipo | Detalle |
| :--- | :--- | :--- |
| Servidor FTP inseguro | Contenedor `ftp-inseguro` (`fauria/vsftpd`) en Ubuntu | Puerto 21, red del host |
| Servidor FTPS (comparación) | Contenedor `ftp-seguro` (`bfren/ftps`) en Ubuntu | Puerto 2121, cifrado TLS |
| Cliente | Fedora | `curl` |
| Monitoreo | Fedora | Wireshark en la interfaz Wi-Fi |

Sustituye `<IP_UBUNTU>` por la IP del servidor Ubuntu (`hostname -I`) y `<IP_FEDORA>` por la de Fedora (`ip a`).

---

## 1. Preparación en Ubuntu

```bash
sudo ufw allow 20,21/tcp
sudo ufw allow 40000:40009/tcp
sudo ufw allow 2121/tcp
sudo ufw allow 18700:18710/tcp
```

## 2. Crear los dos servidores (detenidos)

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u3/E1-examen
```

Guarda la IP actual de Ubuntu en `.env`. Es la IP que los servidores anuncian al cliente para las conexiones de datos:

```bash
echo "IP_UBUNTU=$(hostname -I | awk '{print $1}')" > .env && cat .env
```

`create` crea los contenedores sin arrancarlos:

```bash
docker compose create
```

```bash
docker compose ps -a
```

Los dos deben aparecer en estado `created`.

> Si DHCP le cambia la IP a Ubuntu, repite el `echo` y luego `docker compose create --force-recreate`.

### Arrancar el servidor inseguro

```bash
docker compose start ftp-inseguro
```

## 3. Iniciar la captura en Fedora

Wireshark en la interfaz **Wi-Fi**, filtro de captura:

```
port 21 or portrange 40000-40009
```

## 4. Conexión FTP desde Fedora

```bash
echo "Prueba de clase - texto plano visible" > test.txt
```

```bash
# Subir archivo
curl -u alumno:1234 -T test.txt ftp://<IP_UBUNTU>/

# Descargar archivo
curl -u alumno:1234 ftp://<IP_UBUNTU>/test.txt

# Login fallido
curl -u alumno:clave_erronea ftp://<IP_UBUNTU>/
```

Detén la captura.

---

## 5. Evidencias

### 5.1. Tráfico (Wireshark)

| Qué mostrar | Filtro de visualización / dónde mirar |
| :--- | :--- |
| Usuario y contraseña | `ftp.request.command == "USER" \|\| ftp.request.command == "PASS"` |
| IP de origen y destino | Columnas **Source** y **Destination** de esos paquetes: `<IP_FEDORA>` → `<IP_UBUNTU>`, puerto destino 21 |
| Resultado del login | `ftp.response.code == 230` (correcto) · `ftp.response.code == 530` (incorrecto) |
| Diálogo completo | Clic derecho en un paquete `ftp` → **Seguir → Flujo TCP** |
| Contenido del archivo | `ftp-data` → **Seguir → Flujo TCP** |

Lo que se ve en **Seguir → Flujo TCP** del canal de control:

```
220 (vsFTPd 3.0.2)
USER alumno
331 Please specify the password.
PASS 1234
230 Login successful.
```

En el login fallido aparece `PASS clave_erronea` seguido de `530 Login incorrect.`: **la contraseña viaja en claro aunque sea incorrecta**.

### 5.2. Logs del servidor

```bash
docker exec ftp-inseguro cat /var/log/vsftpd.log
```

```bash
docker exec ftp-inseguro tail -f /var/log/vsftpd.log
```

```
Sat Dec  5 19:29:39 2026 [pid 16] CONNECT: Client "<IP_FEDORA>"
Sat Dec  5 19:29:39 2026 [pid 15] [alumno] OK LOGIN: Client "<IP_FEDORA>"
Sat Dec  5 19:29:39 2026 [pid 17] [alumno] OK UPLOAD: Client "<IP_FEDORA>", "/test.txt", 38 bytes, 85.51Kbyte/sec
Sat Dec  5 19:29:39 2026 [pid 18] [alumno] OK LOGIN: Client "<IP_FEDORA>"
Sat Dec  5 19:29:39 2026 [pid 20] [alumno] OK DOWNLOAD: Client "<IP_FEDORA>", "/test.txt", 38 bytes, 123.70Kbyte/sec
Sat Dec  5 19:29:39 2026 [pid 21] [alumno] FAIL LOGIN: Client "<IP_FEDORA>"
```

> El log está en `/var/log/vsftpd.log`. La carpeta `/var/log/vsftpd/` existe, pero queda vacía.

### 5.3. Resumen de evidencias

| Dato | Wireshark | Log del servidor |
| :--- | :--- | :--- |
| IP de origen | `<IP_FEDORA>` (columna Source) | `Client "<IP_FEDORA>"` |
| IP de destino | `<IP_UBUNTU>`, puerto 21 (columna Destination) | – (es el propio servidor) |
| Usuario | `USER alumno` | `[alumno] OK LOGIN` / `FAIL LOGIN` |
| Contraseña | **`PASS 1234`** en texto claro | **No aparece** |

**Conclusión:** el servidor no guarda la contraseña en su log, pero FTP la envía sin cifrar, así que cualquiera que capture el tráfico de la red la obtiene. También se exponen el usuario y el contenido de los archivos.

---

## 6. Comparación con FTPS (cifrado)

Detén el servidor inseguro y arranca el seguro:

```bash
docker compose stop ftp-inseguro
docker compose start ftp-seguro
```

Espera a que aparezca `(healthy)` (unos 15 s; genera su certificado al arrancar):

```bash
docker compose ps
```

Captura en Wireshark con el filtro `port 2121 or portrange 18700-18710` y desde Fedora:

```bash
# -k acepta el certificado autofirmado
curl -k --ssl-reqd -u alumno:1234 -T test.txt ftp://<IP_UBUNTU>:2121/
curl -k --ssl-reqd -u alumno:1234 ftp://<IP_UBUNTU>:2121/test.txt
curl -k --ssl-reqd -u alumno:clave_erronea ftp://<IP_UBUNTU>:2121/
```

- **Wireshark:** con el filtro `tls` se ven `Client Hello`, `Server Hello` y `Application Data`. El filtro `ftp.request.command == "PASS"` no encuentra nada y **Seguir → Flujo TCP** solo muestra bytes ilegibles.
- **Logs:** el servidor registra el comando, pero oculta la contraseña.

```bash
docker exec ftp-seguro cat /var/log/vsftpd.log | grep -v 127.0.0.1
```

```
[alumno] FTP command: Client "<IP_FEDORA>", "PASS <password>"
[alumno] OK LOGIN: Client "<IP_FEDORA>"
[alumno] OK UPLOAD: Client "<IP_FEDORA>", "/test.txt", 38 bytes, 16.69Kbyte/sec
[alumno] FAIL LOGIN: Client "<IP_FEDORA>"
```

> `grep -v 127.0.0.1` oculta las conexiones de prueba de salud (*healthcheck*) que el propio contenedor hace cada pocos segundos.

| Criterio | FTP (`ftp-inseguro`) | FTPS (`ftp-seguro`) |
| :--- | :--- | :--- |
| Puerto de control | 21 | 2121 (21 dentro del contenedor) |
| Usuario en Wireshark | Visible (`USER alumno`) | Cifrado |
| Contraseña en Wireshark | **Visible (`PASS 1234`)** | Cifrada |
| Contenido del archivo | Legible | Cifrado |
| Contraseña en el log | No aparece | Oculta (`PASS <password>`) |
| Log | `docker exec ftp-inseguro cat /var/log/vsftpd.log` | `docker exec ftp-seguro cat /var/log/vsftpd.log` |

---

## 7. Detener y limpiar

Detener sin borrar (para volver a usarlos con `start`):

```bash
docker compose stop
```

Borrar los contenedores:

```bash
docker compose down
```
