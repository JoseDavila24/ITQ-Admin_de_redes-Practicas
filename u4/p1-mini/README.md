# Práctica U4-P1 (versión mini): Contraseñas por SSH + Uso Aceptable

Versión reducida de [p1-politicas](../p1-politicas/README.md). Solo un contenedor, sin `docker compose`, con dos políticas:

| # | Política | Qué hace | Archivos |
| :--- | :--- | :--- | :--- |
| 2 | Contraseñas | Cambio obligatorio en el primer acceso, longitud y complejidad (`pam_pwquality`), historial, caducidad a 90 días | `pwquality.conf`, `Dockerfile`, `sshd-politicas.conf` |
| 3 | Uso Aceptable (AUP) | Aviso **antes** de pedir la contraseña (`Banner`) y recordatorio **después** de entrar (`motd`) | `aup.txt`, `motd`, `sshd-politicas.conf` |

> **Intentos ilimitados:** en esta versión el cambio de contraseña obligatorio **no se corta** al rechazar contraseñas débiles (`retry=999` en PAM y `LoginGraceTime 0` en sshd). Así puedes probar todas las contraseñas erróneas que quieras en la misma sesión.

## Estructura

```
u4/p1-mini/
├── Dockerfile            # Imagen Ubuntu 22.04 + OpenSSH + PAM; crea la cuenta "alumno"
├── pwquality.conf        # Política 2: longitud y complejidad de las contraseñas
├── sshd-politicas.conf   # sshd: PAM, sin root, sin límite de tiempo + Banner (política 3)
├── aup.txt               # Política 3: aviso de uso aceptable (antes del login)
├── motd                  # Política 3: recordatorio de la política (después del login)
├── arranque.sh           # Arranca rsyslog (/var/log/auth.log) y sshd
└── README.md
```

## Cuenta de prueba

| Usuario | Contraseña temporal | Estado |
| :--- | :--- | :--- |
| `alumno` | `Temporal#2026` | **Caducada**: obliga a cambiarla al entrar por primera vez |

## 1. Construir la imagen

En la máquina que tiene Docker (por ejemplo, Ubuntu Server):

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u4/p1-mini
docker build -t ssh-politicas-mini .
```

## 2. Levantar el contenedor

El puerto **2222** de la máquina se mapea al **22** del contenedor (`--hostname` solo pone un nombre fijo al prompt):

```bash
docker run -d --name ssh-mini --hostname ssh-mini -p 2222:22 ssh-politicas-mini
```

Comprueba que está en marcha:

```bash
docker ps --filter name=ssh-mini
```

```
CONTAINER ID   IMAGE                COMMAND                  STATUS         PORTS                                     NAMES
c3a8eb54e7e7   ssh-politicas-mini   "/usr/local/bin/arra…"   Up 5 seconds   0.0.0.0:2222->22/tcp, [::]:2222->22/tcp   ssh-mini
```

> El puerto 22 sigue siendo el SSH de la propia máquina. El 2222 lleva al contenedor.

## 3. Conectarse desde el host principal

Desde Fedora (o cualquier equipo de la red), sustituye `<IP_SERVIDOR>` por la IP de la máquina con Docker (`hostname -I`). Si Docker corre en la misma máquina, usa `localhost`.

```bash
ssh -p 2222 alumno@<IP_SERVIDOR>
```

**Política 3:** lo primero que aparece es el aviso de uso aceptable, antes de pedir la contraseña:

```
******************************************************************
*   SERVIDOR SSH - LABORATORIO DE ADMINISTRACION DE REDES (ITQ)  *
*                   POLITICA DE USO ACEPTABLE                     *
*                                                                 *
*  Acceso exclusivo para usuarios autorizados del laboratorio.    *
*  Permitido:  tareas de la practica con su propia cuenta.        *
*  Prohibido:  compartir la cuenta, escalar privilegios, escanear *
*              la red o usar el equipo para fines personales.     *
*                                                                 *
*  Cada intento de acceso se registra. Al continuar, acepta esta  *
*  politica. Si no esta autorizado, desconectese ahora.           *
******************************************************************
(alumno@<IP_SERVIDOR>) Password:
```

**Política 2:** escribe `Temporal#2026`. Como está caducada, el servidor obliga a cambiarla. Pide otra vez la actual (`Temporal#2026`) y luego la nueva:

```
(alumno@<IP_SERVIDOR>) You are required to change your password immediately (administrator enforced).
Changing password for alumno.
Current password:
(alumno@<IP_SERVIDOR>) New password:
```

## 4. Ejemplos de contraseñas erróneas

En `New password:` prueba estas, una tras otra. Cada una se rechaza con un `BAD PASSWORD` y vuelve a pedir `New password:` **sin cerrar la conexión**, las veces que quieras:

| Nueva contraseña | Regla que incumple | Mensaje |
| :--- | :--- | :--- |
| `Corta#1` | Menos de 10 caracteres | `BAD PASSWORD: The password is shorter than 10 characters` |
| `contrasena#2026` | Sin mayúscula | `BAD PASSWORD: The password contains less than 1 uppercase letters` |
| `Contrasena2026` | Sin símbolo | `BAD PASSWORD: The password contains less than 1 non-alphanumeric characters` |
| `Contrasena#abc` | Sin número | `BAD PASSWORD: The password contains less than 1 digits` |
| `Alumno#2026x` | Contiene el nombre de usuario | `BAD PASSWORD: The password contains the user name in some form` |
| `Abcdef#12345` | Secuencia simple (diccionario) | `BAD PASSWORD: The password fails the dictionary check - it is too simplistic/systematic` |
| `Temporal#2026` | Es la misma que la anterior | `BAD PASSWORD: The password is the same as the old one` |
| `1234` | Sin mayúscula (y muy corta) | `BAD PASSWORD: The password contains less than 1 uppercase letters` |
| **`Fedora#Lab2026`** | **Cumple todo** | Pide `Retype new password:` y **entra** |

Así se ve en la terminal:

```
(alumno@<IP_SERVIDOR>) New password:
(alumno@<IP_SERVIDOR>) BAD PASSWORD: The password is shorter than 10 characters
New password:
(alumno@<IP_SERVIDOR>) BAD PASSWORD: The password contains less than 1 uppercase letters
New password:
(alumno@<IP_SERVIDOR>) BAD PASSWORD: The password contains the user name in some form
New password:
(alumno@<IP_SERVIDOR>) BAD PASSWORD: The password is the same as the old one
New password:
(alumno@<IP_SERVIDOR>) Retype new password:
```

> Si en `Retype new password:` escribes algo distinto, sale `Sorry, passwords do not match.` y vuelve a pedir la nueva.

Al aceptar una contraseña válida entras y aparece el recordatorio de la política (`motd`, política 3):

```
  Recordatorio (Politica de contrasenas del laboratorio):
   - Minimo 10 caracteres con mayuscula, minuscula, numero y simbolo.
   - La contrasena caduca cada 90 dias (aviso 7 dias antes).
   - No se pueden reutilizar las 3 ultimas contrasenas.
   - Consulte su caducidad con:  chage -l $USER

alumno@ssh-mini:~$
```

Dentro, revisa la caducidad y sal:

```bash
chage -l alumno
exit
```

```
Last password change                                : Dec 09, 2026
Password expires                                    : Mar 09, 2027
...
Maximum number of days between password change      : 90
Number of days of warning before password expires   : 7
```

## 5. Evidencia en el servidor (opcional)

Registro de los accesos y del cambio de contraseña:

```bash
docker exec ssh-mini grep -E "expired|password changed|Accepted|Failed" /var/log/auth.log
```

```
Dec  9 19:25:09 ssh-mini sshd[25]: pam_unix(sshd:account): expired password for user alumno (root enforced)
Dec  9 19:25:09 ssh-mini sshd[25]: pam_unix(sshd:chauthtok): password changed for alumno
Dec  9 19:25:09 ssh-mini sshd[23]: Accepted keyboard-interactive/pam for alumno from <IP_FEDORA> port 47218 ssh2
```

## 6. Parar y eliminar

Detener el contenedor (se puede volver a arrancar con `docker start ssh-mini`; la nueva contraseña se conserva):

```bash
docker stop ssh-mini
```

Eliminarlo por completo (y la imagen, si ya no la necesitas):

```bash
docker rm -f ssh-mini
docker rmi ssh-politicas-mini
```

**Repetir la prueba desde cero** (con `alumno` otra vez caducada): elimina el contenedor y vuelve a crearlo.

```bash
docker rm -f ssh-mini
docker run -d --name ssh-mini --hostname ssh-mini -p 2222:22 ssh-politicas-mini
```

> Si al reconstruir la imagen aparece `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED` al conectar, borra la huella vieja en el cliente: `ssh-keygen -R "[<IP_SERVIDOR>]:2222"`.

## Configuración clave

| Archivo | Línea | Para qué |
| :--- | :--- | :--- |
| `pwquality.conf` | `minlen = 10`, `ucredit/lcredit/dcredit/ocredit = -1` | Longitud y complejidad |
| `pwquality.conf` | `dictcheck = 1`, `usercheck = 1`, `difok = 3`, `maxrepeat = 3` | Sin diccionario, sin el usuario, distinta a la anterior, sin repeticiones |
| `Dockerfile` | `pam_pwquality.so retry=999` | **Intentos ilimitados** en el cambio de contraseña |
| `Dockerfile` | `pam_pwhistory.so remember=3` | No reutilizar las 3 últimas |
| `Dockerfile` | `chage -d 0 alumno`, `chage -M 90 -W 7` | Cambio obligatorio y caducidad |
| `sshd-politicas.conf` | `UsePAM yes`, `PermitRootLogin no` | SSH pasa por PAM; root no entra |
| `sshd-politicas.conf` | `LoginGraceTime 0` | Sin límite de tiempo durante el cambio |
| `sshd-politicas.conf` | `Banner /etc/ssh/aup.txt` | Aviso de uso aceptable antes del login |
