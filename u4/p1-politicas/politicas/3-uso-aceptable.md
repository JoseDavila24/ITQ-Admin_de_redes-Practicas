# Política 3: Uso Aceptable (AUP)

[← Índice de la práctica](../README.md)

| Servicio | Contenedor | Puerto en Ubuntu | Archivos |
| :--- | :--- | :--- | :--- |
| FTP y SSH | `ftp`, `ssh` | 21 y 2222 | `ftp/aup.txt`, `ssh/aup.txt`, `ssh/motd` |

**Qué establece:** las actividades permitidas y prohibidas al usar los servicios. El usuario recibe el aviso **antes de identificarse**, de modo que no puede alegar que no lo conocía, y se le informa de que sus accesos se registran.

## Medidas aplicadas

| Servicio | Mecanismo | Archivo | Cuándo se muestra |
| :--- | :--- | :--- | :--- |
| FTP | `banner_file=/etc/vsftpd.aup` | `ftp/aup.txt` | Al conectar, en el saludo `220` |
| SSH | `Banner /etc/ssh/aup.txt` | `ssh/aup.txt` | Antes de pedir la contraseña |
| SSH | `/etc/motd` | `ssh/motd` | Después de entrar: recordatorio de la política de contraseñas |

## Pruebas desde Fedora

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

## Resultado

| Prueba | Esperado |
| :--- | :--- |
| Conectar por FTP | Aviso de uso aceptable en las líneas `220-`, antes de pedir el usuario |
| Conectar por SSH | Aviso antes de pedir la contraseña, aunque la cuenta no exista |
| Entrar por SSH | Recordatorio de la política de contraseñas (`motd`) |
