# Política 2: Contraseñas

[← Índice de la práctica](../README.md)

| Servicio | Contenedor | Puerto en Ubuntu | Archivos |
| :--- | :--- | :--- | :--- |
| SSH (OpenSSH + PAM) | `ssh` | 2222 | `ssh/pwquality.conf`, `ssh/sshd-politicas.conf`, `ssh/Dockerfile` |

**Qué establece:** las contraseñas deben ser robustas, caducar periódicamente y no reutilizarse. Las reglas se aplican cada vez que un usuario crea o cambia su contraseña.

## Medidas aplicadas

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

## Cuentas de prueba

| Usuario | Contraseña | Estado |
| :--- | :--- | :--- |
| `alumno` | `Temporal#2026` | **Caducada**: debe cambiarla al entrar |
| `profesor` | `Profesor#2026` | Vigente, caduca en 90 días |

## Pruebas desde Fedora

**1. Cambio obligatorio y contraseñas débiles rechazadas**

```bash
ssh -p 2222 alumno@<IP_UBUNTU>
```

Primero aparece el aviso de uso aceptable (ver [Política 3](3-uso-aceptable.md)). Escribe `Temporal#2026`. El servidor detecta que está caducada y obliga a cambiarla antes de dejarte entrar:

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

## Evidencia en el servidor (Ubuntu)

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

## Volver a empezar

El cambio de contraseña queda guardado en el contenedor. Para repetir la prueba desde cero (con `alumno` de nuevo caducado):

```bash
docker compose up -d --force-recreate ssh
```

> Si en algún momento reconstruyes la imagen (`--build`) y Fedora muestra `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED`, borra la huella vieja en Fedora: `ssh-keygen -R "[<IP_UBUNTU>]:2222"`.

## Resultado

| Prueba | Esperado |
| :--- | :--- |
| Primer acceso de `alumno` | Obliga a cambiar la contraseña caducada |
| Contraseñas cortas, sin complejidad, con el usuario o simples | `BAD PASSWORD: ...` |
| Contraseña que cumple la política | Se acepta y entra |
| Reutilizar una anterior | `Password has been already used` |
| `chage -l` | Caduca a los 90 días, aviso a los 7 |
| `root` por SSH | Rechazado; se corta a los 3 intentos |
