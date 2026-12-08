# Política 1: Identificación y Autenticación

[← Índice de la práctica](../README.md)

| Servicio | Contenedor | Puerto en Ubuntu | Archivos |
| :--- | :--- | :--- | :--- |
| FTP (vsftpd) | `ftp` | 21 (pasivos 40000-40009) | `ftp/vsftpd.conf`, `ftp/vsftpd.user_list`, `ftp/Dockerfile` |

**Qué establece:** nadie usa el servicio sin identificarse con una cuenta propia, y solo las cuentas autorizadas pueden entrar.

## Medidas aplicadas

| Medida | Configuración (`ftp/vsftpd.conf`) | Efecto |
| :--- | :--- | :--- |
| Sin acceso anónimo | `anonymous_enable=NO` | Hay que identificarse con usuario y contraseña |
| Solo cuentas locales | `local_enable=YES` + `pam_service_name=vsftpd` | La contraseña la valida PAM contra `/etc/shadow` |
| Lista blanca de usuarios | `userlist_enable=YES`, `userlist_deny=NO`, `ftp/vsftpd.user_list` | Solo `alumno` y `profesor` pueden entrar. Al resto se le rechaza **antes de pedir la contraseña** |
| Cuentas del sistema bloqueadas | `/etc/ftpusers` (PAM) | `root`, `daemon`, etc. nunca entran por FTP |
| Freno a la fuerza bruta | `delay_failed_login=3`, `max_login_fails=3` | Cada fallo tarda 3 s en responderse y la conexión se corta a los 3 fallos |
| Separación entre cuentas | `chroot_local_user=YES` | Cada usuario queda encerrado en su carpeta y no ve la de los demás |
| Registro | `log_ftp_protocol=YES` | Cada intento queda en el log con IP, usuario y respuesta. La contraseña aparece oculta (`PASS <password>`) |

## Cuentas de prueba

| Usuario | Contraseña | ¿En la lista blanca? | Resultado esperado |
| :--- | :--- | :--- | :--- |
| `alumno` | `Alumno#2026` | Sí | Entra |
| `profesor` | `Profesor#2026` | Sí | Entra, pero solo ve su carpeta |
| `invitado` | `Invitado#2026` | **No** | `530 Permission denied.` aunque la contraseña es correcta |
| `root` | cualquiera | No | `530 Permission denied.` |
| anónimo | – | – | `530 Permission denied.` |

## Pruebas desde Fedora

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

## Evidencia en el servidor (Ubuntu)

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

## Resultado

| Prueba | Esperado |
| :--- | :--- |
| `alumno` y `profesor` con su contraseña | `230 Login successful.`, cada uno en su carpeta |
| `invitado` (no autorizado) | `530 Permission denied.` sin pedir contraseña |
| `root` y anónimo | `530 Permission denied.` |
| Contraseña incorrecta | `530 Login incorrect.` tras 3 s, y `FAIL LOGIN` en el log |

> **Para ampliar:** para autorizar a `invitado`, añádelo a `ftp/vsftpd.user_list` y ejecuta `docker compose up -d --build ftp`. Ahora entrará.
