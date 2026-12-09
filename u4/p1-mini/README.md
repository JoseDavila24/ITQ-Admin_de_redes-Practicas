# U4-P1 (versión mini): Política de contraseñas por SSH

Un solo servicio, `ssh`, con la política de contraseñas y el aviso de uso aceptable ya configurados. Solo hay que levantarlo y hacer las pruebas desde el host principal.

## Levantar

En la máquina con Docker (Ubuntu Server), dentro de esta carpeta:

```bash
cd ~/ITQ-Admin_de_redes-Practicas/u4/p1-mini
docker compose up -d
```

La primera vez construye la imagen (tarda un poco). Comprueba que está arriba:

```bash
docker compose ps
```

```
NAME   IMAGE                SERVICE   STATUS         PORTS
ssh    ssh-politicas-mini   ssh       Up 3 seconds   0.0.0.0:2222->22/tcp
```

El puerto **2222** del servidor lleva al **22** del contenedor `ssh`. El 22 normal sigue siendo el SSH del propio Ubuntu.

## Cuentas de prueba

| Usuario | Contraseña | Qué pasa al entrar |
| :--- | :--- | :--- |
| `alumno` | `Temporal#2026` | Está **caducada**: obliga a cambiarla. Puedes equivocarte **todas las veces que quieras** |
| `profesor` | `Profesor#2026` | Vigente, pero **caduca en 3 días**: sale el aviso |
| `root` | (cualquiera) | **Rechazado** siempre. A los 3 intentos se corta |

## Reglas de la política

| Regla | Valor | Dónde |
| :--- | :--- | :--- |
| Longitud mínima | 10 caracteres | `pwquality.conf` → `minlen = 10` |
| Complejidad | 1 mayúscula, 1 minúscula, 1 número y 1 símbolo | `ucredit`, `lcredit`, `dcredit`, `ocredit = -1` |
| Sin el nombre de usuario ni secuencias simples | `Alumno#...`, `Abcdef#12345` se rechazan | `usercheck = 1`, `dictcheck = 1` |
| Distinta a la anterior | al menos 3 caracteres diferentes | `difok = 3` |
| Historial | no reutilizar las 3 últimas | `Dockerfile` → `pam_pwhistory remember=3` |
| Caducidad | 90 días, aviso 7 días antes | `Dockerfile` → `chage -M 90 -W 7` |
| Cambio en el primer acceso | contraseña temporal ya caducada | `Dockerfile` → `chage -d 0 alumno` |
| Reintentos en el cambio | ilimitados | `Dockerfile` → `pam_pwquality retry=999`; `sshd-politicas.conf` → `LoginGraceTime 0` |
| root por SSH | prohibido, máximo 3 intentos | `sshd-politicas.conf` → `PermitRootLogin no`, `MaxAuthTries 3` |
| Aviso de uso aceptable | antes de la contraseña | `sshd-politicas.conf` → `Banner`, `aup.txt` |

## Pruebas desde el host principal (Fedora)

Cambia `<IP_SERVIDOR>` por la IP de Ubuntu (`hostname -I`).

### 1. Cambio obligatorio con contraseñas erróneas (`alumno`)

```bash
ssh -p 2222 alumno@<IP_SERVIDOR>
```

Primero sale el aviso de uso aceptable. Escribe `Temporal#2026`. Como está caducada, pide cambiarla: escribe otra vez `Temporal#2026` en `Current password:` y en `New password:` prueba estas, una tras otra. Cada rechazo vuelve a pedir `New password:` **sin cortar la conexión**:

| Escribe | Por qué falla | Mensaje |
| :--- | :--- | :--- |
| `Corta#1` | Menos de 10 caracteres | `BAD PASSWORD: The password is shorter than 10 characters` |
| `contrasena#2026` | Sin mayúscula | `BAD PASSWORD: The password contains less than 1 uppercase letters` |
| `Contrasena2026` | Sin símbolo | `BAD PASSWORD: The password contains less than 1 non-alphanumeric characters` |
| `Contrasena#abc` | Sin número | `BAD PASSWORD: The password contains less than 1 digits` |
| `Alumno#2026x` | Contiene el usuario | `BAD PASSWORD: The password contains the user name in some form` |
| `Abcdef#12345` | Secuencia simple | `BAD PASSWORD: The password fails the dictionary check - it is too simplistic/systematic` |
| `Temporal#2026` | Igual a la anterior | `BAD PASSWORD: The password is the same as the old one` |
| **`Fedora#Lab2026`** | **Cumple todo** | Pide `Retype new password:` y entra |

Así se ve:

```
(alumno@<IP_SERVIDOR>) Password:
(alumno@<IP_SERVIDOR>) You are required to change your password immediately (administrator enforced).
Changing password for alumno.
Current password:
(alumno@<IP_SERVIDOR>) New password:
(alumno@<IP_SERVIDOR>) BAD PASSWORD: The password is shorter than 10 characters
New password:
(alumno@<IP_SERVIDOR>) BAD PASSWORD: The password contains less than 1 uppercase letters
New password:
(alumno@<IP_SERVIDOR>) Retype new password:

  Recordatorio (Politica de contrasenas del laboratorio):
   - Minimo 10 caracteres con mayuscula, minuscula, numero y simbolo.
   ...
alumno@ssh:~$
```

> Si en `Retype new password:` escribes algo distinto, sale `Sorry, passwords do not match.` y vuelve a pedir la nueva.

### 2. Ver la caducidad

Ya dentro, como `alumno`:

```bash
chage -l alumno
```

```
Last password change                                : Dec 09, 2026
Password expires                                    : Mar 09, 2027
Password inactive                                   : never
Account expires                                     : never
Minimum number of days between password change      : 0
Maximum number of days between password change      : 90
Number of days of warning before password expires   : 7
```

La contraseña recién puesta caduca a los **90 días** y avisa **7 días antes**.

### 3. Historial: no se puede volver a la anterior

En la misma sesión:

```bash
passwd
```

Actual: `Fedora#Lab2026`. Nueva (dos veces): `Temporal#2026`.

```
Password has been already used. Choose another.
passwd: Have exhausted maximum number of retries for service
passwd: password unchanged
```

Sal con `exit`. Si vuelves a entrar con `Fedora#Lab2026`, ya no pide cambio.

### 4. Aviso de caducidad (`profesor`)

```bash
ssh -p 2222 profesor@<IP_SERVIDOR>
```

Contraseña `Profesor#2026`. Entra, pero avisa que está por caducar:

```
Warning: your password will expire in 3 days.
```

```bash
chage -l profesor
```

```
Last password change                                : Sep 13, 2026
Password expires                                    : Dec 12, 2026
...
Maximum number of days between password change      : 90
Number of days of warning before password expires   : 7
```

> Las fechas dependen del día en que levantes el contenedor: siempre queda a 3 días de caducar.

### 5. root bloqueado

```bash
ssh -p 2222 root@<IP_SERVIDOR>
```

Escribe cualquier cosa tres veces:

```
(root@<IP_SERVIDOR>) Password:
(root@<IP_SERVIDOR>) Password:
(root@<IP_SERVIDOR>) Password:
Received disconnect from <IP_SERVIDOR> port 2222:2: Too many authentication failures
```

## Ver los logs en tiempo real

En Ubuntu, en otra terminal, antes de empezar las pruebas:

```bash
docker exec ssh tail -f /var/log/auth.log
```

```
... ssh sshd[25]: pam_unix(sshd:account): expired password for user alumno (root enforced)
... ssh sshd[25]: pam_unix(sshd:chauthtok): password changed for alumno
... ssh sshd[23]: Accepted keyboard-interactive/pam for alumno from <IP_FEDORA> port 38330 ssh2
... ssh sshd[18]: Failed keyboard-interactive/pam for root from <IP_FEDORA> port 53118 ssh2
... ssh sshd[18]: error: maximum authentication attempts exceeded for root from <IP_FEDORA> port 53118 ssh2 [preauth]
```

Sal con `Ctrl+C`.

## Parar

```bash
docker compose down
```

**Volver a empezar desde cero** (`alumno` otra vez caducada y `profesor` otra vez a 3 días): `docker compose down` y luego `docker compose up -d`.

> Si cambiaste algún archivo de configuración, levanta con `docker compose up -d --build`. Si Fedora muestra `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED`, borra la huella vieja: `ssh-keygen -R "[<IP_SERVIDOR>]:2222"`.

## Archivos

```
u4/p1-mini/
├── compose.yaml          # Servicio "ssh", puerto 2222 -> 22
├── Dockerfile            # Ubuntu 22.04 + OpenSSH + PAM; cuentas, historial, caducidad, reintentos
├── pwquality.conf        # Longitud y complejidad
├── sshd-politicas.conf   # PAM, sin root, 3 intentos, sin límite de tiempo, Banner
├── arranque.sh           # Deja a "profesor" a 3 días de caducar; arranca rsyslog y sshd
├── aup.txt               # Aviso de uso aceptable (antes de la contraseña)
├── motd                  # Recordatorio de la política (al entrar)
└── README.md
```
