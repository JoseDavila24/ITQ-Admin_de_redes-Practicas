# Práctica U4-P1: Políticas de seguridad en servicios Docker

**Objetivo:** diseñar, aplicar y verificar políticas de seguridad que mejoran la confiabilidad, confidencialidad y disponibilidad de servicios en contenedores Docker.

| # | Política | Servicio | Contenedor | Puerto en Ubuntu |
| :--- | :--- | :--- | :--- | :--- |
| 1 | Identificación y Autenticación | FTP (vsftpd) | `ftp` | 21 (pasivos 40000-40009) |
| 2 | Contraseñas | SSH (OpenSSH + PAM) | `ssh` | 2222 |
| 3 | Acceso Remoto | HTTP (Apache) | `web` | 80 |
| Extra | Uso Aceptable (AUP) | FTP y SSH | `ftp`, `ssh` | – |

| Equipo | Papel |
| :--- | :--- |
| Ubuntu Server | Ejecuta los tres contenedores. Solo necesita Docker. |
| Fedora (host principal) | Cliente: hace todas las pruebas con `curl`, `ssh` y el navegador, que ya vienen instalados. |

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

```bash
docker compose ps
```

> **ufw:** no hace falta abrir puertos. Docker publica los puertos de los contenedores con sus propias reglas de iptables, que van antes que las de ufw. Por eso la política de acceso remoto se aplica en el propio servicio (Apache) y no en ufw.

---

## Política 1: Identificación y Autenticación (FTP)

**Qué establece:** nadie usa el servicio sin identificarse con una cuenta propia, y solo las cuentas autorizadas pueden entrar.

### Medidas aplicadas

| Medida | Configuración (`ftp/vsftpd.conf`) | Efecto |
| :--- | :--- | :--- |
| Sin acceso anónimo | `anonymous_enable=NO` | Hay que identificarse con usuario y contraseña |
| Solo cuentas locales | `local_enable=YES` + `pam_service_name=vsftpd` | La contraseña la valida PAM contra `/etc/shadow` |
| Lista blanca de usuarios | `userlist_enable=YES`, `userlist_deny=NO`, `ftp/vsftpd.user_list` | Solo `alumno` y `profesor` pueden entrar. Al resto se le rechaza **antes de pedir la contraseña** |
| Cuentas del sistema bloqueadas | `/etc/ftpusers` (PAM) | `root`, `daemon`, etc. nunca entran por FTP |
| Freno a la fuerza bruta | `delay_failed_login=3`, `max_login_fails=3` | Cada fallo tarda 3 s en responderse y la conexión se corta a los 3 fallos |
| Separación entre cuentas | `chroot_local_user=YES` | Cada usuario queda encerrado en su carpeta y no ve la de los demás |
| Registro | `log_ftp_protocol=YES` | Cada intento queda en el log con IP, usuario y respuesta. La contraseña aparece oculta (`PASS <password>`) |

### Cuentas de prueba

| Usuario | Contraseña | ¿En la lista blanca? | Resultado esperado |
| :--- | :--- | :--- | :--- |
| `alumno` | `Alumno#2026` | Sí | Entra |
| `profesor` | `Profesor#2026` | Sí | Entra, pero solo ve su carpeta |
| `invitado` | `Invitado#2026` | **No** | `530 Permission denied.` aunque la contraseña es correcta |
| `root` | cualquiera | No | `530 Permission denied.` |
| anónimo | – | – | `530 Permission denied.` |

### Pruebas desde Fedora

**1. Usuario autorizado (`alumno`)**: lista su carpeta.

```bash
curl -u 'alumno:Alumno#2026' ftp://<IP_UBUNTU>/
```

```
-rw-r--r--    1 1000     1000           32 Dec 07 07:22 bienvenida.txt
```

Sube un archivo:

```bash
echo "Entrega de la practica" > entrega.txt
curl -u 'alumno:Alumno#2026' -T entrega.txt ftp://<IP_UBUNTU>/
curl -u 'alumno:Alumno#2026' ftp://<IP_UBUNTU>/
```

**2. Segundo usuario autorizado (`profesor`)**: entra, pero no ve el archivo de `alumno`. Cada cuenta tiene su propio espacio.

```bash
curl -u 'profesor:Profesor#2026' ftp://<IP_UBUNTU>/
```

**3. Cuenta válida pero no autorizada (`invitado`)**: con `-v` se ve que el servidor responde a `USER` sin llegar a pedir la contraseña.

```bash
curl -v -u 'invitado:Invitado#2026' ftp://<IP_UBUNTU>/ 2>&1 | grep -E "^> (USER|PASS)|^< (331|530)"
```

```
> USER invitado
< 530 Permission denied.
```

**4. `root` y acceso anónimo**:

```bash
curl -v -u 'root:cualquiera' ftp://<IP_UBUNTU>/ 2>&1 | grep -E "^> USER|^< 530"
curl -v ftp://<IP_UBUNTU>/ 2>&1 | grep -E "^> USER|^< 530"
```

```
> USER root
< 530 Permission denied.
> USER anonymous
< 530 Permission denied.
```

**5. Contraseña incorrecta**: ahora sí pide la contraseña (`331`), la valida y la rechaza. `time` muestra el retraso de unos 3 s:

```bash
time curl -v -u 'alumno:incorrecta' ftp://<IP_UBUNTU>/ 2>&1 | grep -E "^> (USER|PASS)|^< (331|530)"
```

```
> USER alumno
< 331 Please specify the password.
> PASS incorrecta
< 530 Login incorrect.

real    0m3.0xs
```

### Evidencia en el servidor (Ubuntu)

```bash
docker exec ftp grep -E "CONNECT|USER|OK LOGIN|FAIL LOGIN|530|UPLOAD" /var/log/vsftpd.log
```

```
CONNECT: Client "<IP_FEDORA>"
FTP command: Client "<IP_FEDORA>", "USER alumno"
[alumno] OK LOGIN: Client "<IP_FEDORA>"
[alumno] OK UPLOAD: Client "<IP_FEDORA>", "/entrega.txt", 23 bytes, ...
FTP command: Client "<IP_FEDORA>", "USER invitado"
[invitado] FTP response: Client "<IP_FEDORA>", "530 Permission denied."
FTP command: Client "<IP_FEDORA>", "USER root"
[root] FTP response: Client "<IP_FEDORA>", "530 Permission denied."
[alumno] FAIL LOGIN: Client "<IP_FEDORA>"
[alumno] FTP response: Client "<IP_FEDORA>", "530 Login incorrect."
```

Para seguirlo en vivo mientras haces las pruebas:

```bash
docker exec ftp tail -f /var/log/vsftpd.log
```

### Resultado

| Prueba | Esperado |
| :--- | :--- |
| `alumno` y `profesor` con su contraseña | `230 Login successful.`, cada uno en su carpeta |
| `invitado` (no autorizado) | `530 Permission denied.` sin pedir contraseña |
| `root` y anónimo | `530 Permission denied.` |
| Contraseña incorrecta | `530 Login incorrect.` tras 3 s, y `FAIL LOGIN` en el log |

> **Para ampliar:** para autorizar a `invitado`, añádelo a `ftp/vsftpd.user_list` y ejecuta `docker compose up -d --build ftp`. Ahora entrará.

---

## Política 2: Contraseñas (SSH)

**Qué establece:** las contraseñas deben ser robustas, caducar periódicamente y no reutilizarse. Las reglas se aplican cada vez que un usuario crea o cambia su contraseña.

### Medidas aplicadas

| Requisito | Configuración | Valor |
| :--- | :--- | :--- |
| Longitud mínima | `ssh/pwquality.conf` → `minlen` | 10 caracteres |
| Complejidad | `ucredit`, `lcredit`, `dcredit`, `ocredit = -1` | Al menos 1 mayúscula, 1 minúscula, 1 número y 1 símbolo |
| Sin secuencias simples ni el nombre de usuario | `dictcheck = 1`, `usercheck = 1` | Rechaza `Abcdef#12345`, `Alumno#2026x`… |
| Diferente a la anterior | `difok = 3` | Al menos 3 caracteres distintos |
| Sin repeticiones | `maxrepeat = 3` | Rechaza `aaaa` |
| Historial | `pam_pwhistory.so remember=3` en `/etc/pam.d/common-password` | No se pueden reutilizar las 3 últimas |
| Caducidad | `chage -M 90 -W 7` y `PASS_MAX_DAYS 90` en `/etc/login.defs` | Caduca a los 90 días, con aviso 7 días antes |
| Cambio obligatorio en el primer acceso | `chage -d 0 alumno` | La contraseña temporal ya está caducada |
| Se aplica también a root | `enforce_for_root` | Ni el administrador puede saltarse las reglas con `passwd` |
| Acceso por SSH | `ssh/sshd-politicas.conf`: `UsePAM yes`, `PermitRootLogin no`, `MaxAuthTries 3`, `LoginGraceTime 30` | SSH pasa por PAM, así que aplica la caducidad y la calidad |

### Cuentas de prueba

| Usuario | Contraseña | Estado |
| :--- | :--- | :--- |
| `alumno` | `Temporal#2026` | **Caducada**: debe cambiarla al entrar |
| `profesor` | `Profesor#2026` | Vigente, caduca en 90 días |

### Pruebas desde Fedora

**1. Cambio obligatorio y contraseñas débiles rechazadas**

```bash
ssh -p 2222 alumno@<IP_UBUNTU>
```

Primero aparece el aviso de uso aceptable (ver [Extra](#extra-política-de-uso-aceptable-aup)). Escribe `Temporal#2026`. El servidor detecta que está caducada y obliga a cambiarla antes de dejarte entrar:

```
(alumno@<IP_UBUNTU>) Password:
(alumno@<IP_UBUNTU>) You are required to change your password immediately (administrator enforced).
Changing password for alumno.
Current password:
```

Escribe de nuevo `Temporal#2026` y prueba estas contraseñas nuevas, una por una, para ver cada regla:

| Nueva contraseña | Regla que incumple | Mensaje |
| :--- | :--- | :--- |
| `Corta#1` | Longitud | `BAD PASSWORD: The password is shorter than 10 characters` |
| `contrasena#2026` | Sin mayúscula | `BAD PASSWORD: The password contains less than 1 uppercase letters` |
| `Contrasena2026` | Sin símbolo | `BAD PASSWORD: The password contains less than 1 non-alphanumeric characters` |
| `Alumno#2026x` | Contiene el usuario | `BAD PASSWORD: The password contains the user name in some form` |
| `Abcdef#12345` | Secuencia simple (diccionario) | `BAD PASSWORD: The password fails the dictionary check - it is too simplistic/systematic` |
| **`Fedora#Lab2026`** | **Cumple todo** | Pide `Retype new password:` y **entra** directamente |

> Cada cambio admite 3 intentos (`retry=3`). Al tercer rechazo vuelve a salir `Password:`: escribe otra vez `Temporal#2026` (sigue siendo la vigente) y continúa con las siguientes de la tabla.

**2. Revisar la caducidad**

Al entrar aparece el recordatorio de la política (`/etc/motd`). Dentro del contenedor:

```bash
chage -l alumno
```

```
Last password change                                : Dec 07, 2026
Password expires                                    : Mar 07, 2027
Password inactive                                   : never
Account expires                                     : never
Minimum number of days between password change      : 0
Maximum number of days between password change      : 90
Number of days of warning before password expires   : 7
```

**3. Historial: no se puede reutilizar una contraseña anterior**

Dentro de la misma sesión:

```bash
passwd
```

Contraseña actual: `Fedora#Lab2026`. Como nueva, escribe la anterior, `Temporal#2026` (dos veces). Cumple las reglas de calidad, pero ya se usó:

```
Password has been already used. Choose another.
passwd: Have exhausted maximum number of retries for service
passwd: password unchanged
```

Sal con `exit` y vuelve a entrar con `Fedora#Lab2026` para comprobar que el acceso ya no pide cambio.

**4. Usuario con contraseña vigente (`profesor`)** y **`root` bloqueado**

```bash
ssh -p 2222 profesor@<IP_UBUNTU>
```

Entra directo, sin cambio obligatorio. Dentro, `chage -l profesor` muestra la caducidad a 90 días. Sal con `exit`.

```bash
ssh -p 2222 root@<IP_UBUNTU>
```

`PermitRootLogin no` rechaza cualquier contraseña de `root`, y a los 3 intentos se corta la conexión (`MaxAuthTries 3`):

```
(root@<IP_UBUNTU>) Password:
(root@<IP_UBUNTU>) Password:
(root@<IP_UBUNTU>) Password:
Received disconnect from <IP_UBUNTU> port 2222:2: Too many authentication failures
```

### Evidencia en el servidor (Ubuntu)

Caducidad de todas las cuentas y hashes guardados (la contraseña nunca se guarda en claro; `$y$` = algoritmo *yescrypt*):

```bash
docker exec ssh chage -l alumno
docker exec ssh grep -E "^(alumno|profesor):" /etc/shadow
```

Las reglas también se aplican al administrador:

```bash
docker exec -it ssh passwd profesor
```

Escribe `1234`: `BAD PASSWORD: The password contains less than 1 uppercase letters`. Pulsa `Ctrl+C` para salir sin cambiarla.

Registro de autenticación dentro del contenedor. `rsyslog` guarda en `/var/log/auth.log`, con fecha y hora, lo que hacen `sshd` y PAM: accesos, contraseñas caducadas, cambios de contraseña y rechazos.

```bash
docker exec ssh cat /var/log/auth.log
```

Solo los eventos de la política:

```bash
docker exec ssh grep -E "expired|password changed|Accepted|Failed|maximum authentication" /var/log/auth.log
```

```
Dec  7 08:07:18 ssh sshd[29]: pam_unix(sshd:account): expired password for user alumno (root enforced)
Dec  7 08:07:18 ssh sshd[29]: pam_unix(sshd:chauthtok): password changed for alumno
Dec  7 08:07:18 ssh sshd[27]: Accepted keyboard-interactive/pam for alumno from <IP_FEDORA> port 47218 ssh2
Dec  7 08:07:27 ssh sshd[51]: Failed keyboard-interactive/pam for root from <IP_FEDORA> port 44194 ssh2
Dec  7 08:07:32 ssh sshd[51]: error: maximum authentication attempts exceeded for root from <IP_FEDORA> port 44194 ssh2 [preauth]
```

| Línea del log | Qué demuestra |
| :--- | :--- |
| `expired password for user alumno` | La contraseña temporal estaba caducada (`chage -d 0`) |
| `password changed for alumno` | El usuario la cambió por una que cumple la política |
| `Accepted ... for alumno from <IP_FEDORA>` | Acceso correcto, con la IP de origen |
| `Failed ... for root` | `root` rechazado (`PermitRootLogin no`) |
| `maximum authentication attempts exceeded` | Conexión cortada a los 3 intentos (`MaxAuthTries 3`) |

En vivo, mientras haces las pruebas desde Fedora:

```bash
docker exec ssh tail -f /var/log/auth.log
```

### Volver a empezar

El cambio de contraseña queda guardado en el contenedor. Para repetir la prueba desde cero (con `alumno` de nuevo caducado):

```bash
docker compose up -d --force-recreate ssh
```

> Si en algún momento reconstruyes la imagen (`--build`) y Fedora muestra `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED`, borra la huella vieja en Fedora: `ssh-keygen -R "[<IP_UBUNTU>]:2222"`.

### Resultado

| Prueba | Esperado |
| :--- | :--- |
| Primer acceso de `alumno` | Obliga a cambiar la contraseña caducada |
| Contraseñas cortas, sin complejidad, con el usuario o simples | `BAD PASSWORD: ...` |
| Contraseña que cumple la política | Se acepta y entra |
| Reutilizar una anterior | `Password has been already used` |
| `chage -l` | Caduca a los 90 días, aviso a los 7 |
| `root` por SSH | Rechazado; se corta a los 3 intentos |

---

## Política 3: Acceso Remoto (HTTP)

**Qué establece:** el servicio web solo es accesible desde la red autorizada. Cualquier otro origen recibe `403 Forbidden` y el intento queda registrado.

### Medidas aplicadas

| Medida | Configuración (`http/httpd-acceso.conf`) | Efecto |
| :--- | :--- | :--- |
| Lista de IPs permitidas | `Require ip ${RED_PERMITIDA}` | Solo responde a la red definida en `.env` |
| Mensaje de rechazo | `ErrorDocument 403 /denegado.html` | Página propia que explica la política |
| Registro | `CustomLog .../access.log` y `ErrorLog .../error.log` | IP de origen, código de respuesta y motivo del rechazo |

La red permitida se cambia en `.env` sin tocar la configuración de Apache:

```bash
cat .env
```

### Pruebas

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

Para dejarlo como al principio, vuelve a ejecutar el comando que genera `.env` (ver [Preparación](#preparación-en-ubuntu)) y `docker compose up -d web`.

### Evidencia en el servidor (Ubuntu)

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

### Resultado

| Origen | Red permitida | Esperado |
| :--- | :--- | :--- |
| Fedora | Red de Fedora (`192.168.1.0/24`) | `200 OK` |
| Ubuntu (`localhost`) | Red de Fedora | `403 Forbidden` |
| Fedora | `10.0.0.0/8` | `403 Forbidden` |
| Fedora / otro equipo | Solo `<IP_FEDORA>` | `200` / `403` |

---

## Extra: Política de Uso Aceptable (AUP)

**Qué establece:** las actividades permitidas y prohibidas al usar los servicios. El usuario recibe el aviso **antes de identificarse**, de modo que no puede alegar que no lo conocía, y se le informa de que sus accesos se registran.

### Medidas aplicadas

| Servicio | Mecanismo | Archivo | Cuándo se muestra |
| :--- | :--- | :--- | :--- |
| FTP | `banner_file=/etc/vsftpd.aup` | `ftp/aup.txt` | Al conectar, en el saludo `220` |
| SSH | `Banner /etc/ssh/aup.txt` | `ssh/aup.txt` | Antes de pedir la contraseña |
| SSH | `/etc/motd` | `ssh/motd` | Después de entrar: recordatorio de la política de contraseñas |

### Pruebas desde Fedora

**FTP:** el aviso llega en las líneas `220-` de bienvenida:

```bash
curl -v -u 'alumno:Alumno#2026' ftp://<IP_UBUNTU>/ 2>&1 | grep "^< 220"
```

```
< 220-******************************************************************
< 220-*  SERVIDOR FTP - LABORATORIO DE ADMINISTRACION DE REDES (ITQ)   *
< 220-*                   POLITICA DE USO ACEPTABLE                     *
< 220-*                                                                 *
< 220-*  Permitido:  subir y descargar archivos de la practica en su    *
< 220-*              carpeta personal, con su propia cuenta.            *
< 220-*  Prohibido:  compartir credenciales, subir software, archivos   *
< 220-*              ajenos al curso o intentar acceder a otras cuentas.*
< 220-*                                                                 *
< 220-*  Todas las conexiones, inicios de sesion y transferencias se    *
< 220-*  registran con IP de origen, usuario y hora.                    *
< 220-******************************************************************
< 220
```

> Con un cliente gráfico como FileZilla, el aviso aparece en el panel de mensajes al conectar.

**SSH:** el aviso aparece antes de la contraseña. Incluso un usuario no autorizado lo ve:

```bash
ssh -p 2222 profesor@<IP_UBUNTU>
```

```
******************************************************************
*   SERVIDOR SSH - LABORATORIO DE ADMINISTRACION DE REDES (ITQ)  *
*                   POLITICA DE USO ACEPTABLE                     *
...
*  Cada intento de acceso se registra. Al continuar, acepta esta  *
*  politica. Si no esta autorizado, desconectese ahora.           *
******************************************************************
(profesor@<IP_UBUNTU>) Password:
```

Tras escribir la contraseña aparece el recordatorio del `motd`:

```
  Recordatorio (Politica de contrasenas del laboratorio):
   - Minimo 10 caracteres con mayuscula, minuscula, numero y simbolo.
   - La contrasena caduca cada 90 dias (aviso 7 dias antes).
   - No se pueden reutilizar las 3 ultimas contrasenas.
   - Consulte su caducidad con:  chage -l $USER
```

> Los avisos van sin acentos para que se vean bien en cualquier terminal o cliente FTP.

---

## Resumen de resultados

| Política | Servicio | Prueba clave desde Fedora | Evidencia en Ubuntu | Resultado |
| :--- | :--- | :--- | :--- | :--- |
| Identificación y Autenticación | FTP | `alumno` entra; `invitado`, `root` y anónimo reciben `530` | `/var/log/vsftpd.log`: `OK LOGIN`, `530 Permission denied`, `FAIL LOGIN` | ✅ |
| Contraseñas | SSH | Cambio obligatorio; `BAD PASSWORD` con contraseñas débiles; historial | `chage -l`, `/etc/shadow`, `/var/log/auth.log` | ✅ |
| Acceso Remoto | HTTP | Fedora `200`; otra red `403` | `access.log` (IP + código), `error.log` (`AH01630`) | ✅ |
| Uso Aceptable (extra) | FTP y SSH | Aviso antes del login | `ftp/aup.txt`, `ssh/aup.txt` | ✅ |

## Archivos de la práctica

| Archivo | Política |
| :--- | :--- |
| `ftp/vsftpd.conf` | 1: lista blanca, sin anónimos, retraso en fallos, registro |
| `ftp/vsftpd.user_list` | 1: usuarios autorizados |
| `ftp/aup.txt` | AUP de FTP |
| `ssh/pwquality.conf` | 2: longitud y complejidad |
| `ssh/Dockerfile` | 2: historial (`pam_pwhistory`), caducidad (`chage`, `login.defs`), cuentas |
| `ssh/sshd-politicas.conf` | 2: PAM, sin root, 3 intentos; AUP con `Banner` |
| `ssh/arranque.sh` | 2: arranca `rsyslog` (log en `/var/log/auth.log`) y `sshd` |
| `ssh/aup.txt`, `ssh/motd` | AUP de SSH |
| `http/httpd-acceso.conf` | 3: `Require ip`, página 403, logs |
| `http/index.html`, `http/denegado.html` | 3: páginas de acceso permitido y denegado |
| `.env` | IP de Ubuntu y red permitida |

---

## Detener

```bash
docker compose down
```
