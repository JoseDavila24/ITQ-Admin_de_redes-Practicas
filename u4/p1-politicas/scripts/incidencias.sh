#!/bin/bash
# ======================================================================
# Política 6: Procedimientos de Gestión de Incidencias
#
# Uso (desde la carpeta u4/p1-politicas):
#   ./scripts/incidencias.sh revisar             Detecta y registra incidencias nuevas
#   ./scripts/incidencias.sh vigilar [seg]       Revisa en bucle (30 s por defecto)
#   ./scripts/incidencias.sh registro            Muestra el registro de incidencias
#   ./scripts/incidencias.sh resumen             Cuenta incidencias por severidad
#   ./scripts/incidencias.sh bloquear <IP>       Respuesta: bloquea la IP (firewall)
#   ./scripts/incidencias.sh desbloquear <IP>    Cierre: quita el bloqueo
#   ./scripts/incidencias.sh bloqueadas          Lista las IPs bloqueadas
#
# Registro: bitacora/incidencias.log
# Formato:  FECHA | SEVERIDAD | SERVICIO | ORIGEN | DESCRIPCIÓN
# ======================================================================

cd "$(dirname "$0")/.." || exit 1

SERVICIOS="ftp ssh web"
REGISTRO="bitacora/incidencias.log"
ESTADO="bitacora/.incidencias.estado"
mkdir -p bitacora

# Umbrales de detección
UMBRAL_FALLOS=3      # inicios de sesión fallidos desde una IP (FTP/SSH)
UMBRAL_403=5         # accesos web denegados desde una IP

declare -A LOG=(
  [ftp]="/var/log/vsftpd.log"
  [ssh]="/var/log/auth.log"
  [web]="/usr/local/apache2/logs/access.log"
)

ROJO=$'\e[1;31m'; AMARILLO=$'\e[1;33m'; CIAN=$'\e[36m'; VERDE=$'\e[32m'; NORMAL=$'\e[0m'

# --------------------------- Registro y alerta ---------------------------
incidencia() {   # severidad servicio origen descripción
  local linea color
  linea="$(date '+%Y-%m-%d %H:%M:%S') | $(printf '%-7s' "$1") | $(printf '%-3s' "$2") | $(printf '%-15s' "$3") | $4"
  echo "$linea" >> "$REGISTRO"
  case "$1" in
    CRITICA|ALTA) color=$ROJO ;;
    MEDIA)        color=$AMARILLO ;;
    BAJA)         color=$CIAN ;;
    *)            color=$VERDE ;;
  esac
  echo "${color}[ALERTA] ${linea}${NORMAL}"
}

# ----------------------- Estado entre revisiones -------------------------
declare -A E
cargar_estado() {
  [ -f "$ESTADO" ] || return
  while IFS='=' read -r k v; do E[$k]=$v; done < "$ESTADO"
}
guardar_estado() {
  : > "$ESTADO"
  for k in "${!E[@]}"; do echo "$k=${E[$k]}" >> "$ESTADO"; done
}

# Deja en NUEVAS solo las líneas del log que no se habían revisado.
# (Se usa una variable global y no $(...) para que E[...] se conserve.)
lineas_nuevas() {
  local s=$1 total previas
  NUEVAS=""
  total=$(docker exec "$s" wc -l "${LOG[$s]}" 2>/dev/null | awk '{print $1}')
  [ -z "$total" ] && return
  previas=${E[${s}_lineas]:-0}
  # Si el log es más corto que antes, el contenedor se recreó: empieza de cero
  [ "$total" -lt "$previas" ] && previas=0
  E[${s}_lineas]=$total
  [ "$total" -gt "$previas" ] && NUEVAS=$(docker exec "$s" sed -n "$((previas + 1)),${total}p" "${LOG[$s]}")
}

# ------------------------------ Detección --------------------------------
revisar_contenedores() {
  local s st salud reinicios antes
  for s in $SERVICIOS; do
    st=$(docker inspect -f '{{.State.Status}}' "$s" 2>/dev/null || echo "no-existe")
    salud=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$s" 2>/dev/null)
    reinicios=$(docker inspect -f '{{.RestartCount}}' "$s" 2>/dev/null || echo 0)
    antes=${E[${s}_estado]:-ok}

    if [ "$st" != "running" ]; then
      [ "$antes" != "caido" ] && incidencia CRITICA "$s" "-" "Servicio caído (estado: $st)"
      E[${s}_estado]=caido
    elif [ "$salud" = "unhealthy" ]; then
      [ "$antes" != "unhealthy" ] && incidencia CRITICA "$s" "-" "Servicio sin responder (healthcheck: unhealthy)"
      E[${s}_estado]=unhealthy
    else
      [ "$antes" != "ok" ] && incidencia INFO "$s" "-" "Servicio recuperado (estado: $st ${salud})"
      E[${s}_estado]=ok
    fi

    if [ "$reinicios" -gt "${E[${s}_reinicios]:-$reinicios}" ]; then
      incidencia MEDIA "$s" "-" "El servicio se cayó y Docker lo reinició solo (reinicios: $reinicios)"
    fi
    E[${s}_reinicios]=$reinicios
  done
}

revisar_ftp() {
  lineas_nuevas ftp
  [ -z "$NUEVAS" ] && return

  # Contraseñas incorrectas: [usuario] FAIL LOGIN: Client "IP"
  echo "$NUEVAS" | sed -n 's/.*\[\(.*\)\] FAIL LOGIN: Client "\([^"]*\)".*/\2 \1/p' | sort | uniq -c |
  while read -r n ip usuario; do
    if [ "$n" -ge "$UMBRAL_FALLOS" ]; then
      incidencia ALTA ftp "$ip" "$n inicios de sesión fallidos como '$usuario': posible ataque de fuerza bruta"
    else
      incidencia BAJA ftp "$ip" "$n contraseña(s) incorrecta(s) para '$usuario'"
    fi
  done

  # Cuentas no autorizadas: [usuario] FTP response: Client "IP", "530 Permission denied."
  echo "$NUEVAS" | sed -n 's/.*\[\(.*\)\] FTP response: Client "\([^"]*\)", "530 Permission denied.".*/\2 \1/p' | sort | uniq -c |
  while read -r n ip usuario; do
    if [ "$usuario" = "root" ]; then
      incidencia ALTA ftp "$ip" "$n intento(s) de entrar como root (cuenta del sistema)"
    else
      incidencia MEDIA ftp "$ip" "$n intento(s) con la cuenta no autorizada '$usuario'"
    fi
  done
}

revisar_ssh() {
  lineas_nuevas ssh
  [ -z "$NUEVAS" ] && return

  # Contraseña incorrecta de una cuenta que existe (una línea por intento):
  # pam_unix(sshd:auth): authentication failure; ... rhost=IP  user=USUARIO
  echo "$NUEVAS" | sed -n 's/.*pam_unix(sshd:auth): authentication failure;.*rhost=\([^ ]*\) *user=\([^ ]*\).*/\1 \2/p' | sort | uniq -c |
  while read -r n ip usuario; do
    if [ "$usuario" = "root" ]; then
      incidencia ALTA ssh "$ip" "$n intento(s) fallido(s) de entrar como root"
    elif [ "$n" -ge "$UMBRAL_FALLOS" ]; then
      incidencia ALTA ssh "$ip" "$n inicios de sesión fallidos como '$usuario': posible ataque de fuerza bruta"
    else
      incidencia BAJA ssh "$ip" "$n contraseña(s) incorrecta(s) para '$usuario'"
    fi
  done

  # Invalid user USUARIO from IP (la cuenta no existe)
  echo "$NUEVAS" | sed -n 's/.*Invalid user \([^ ]*\) from \([^ ]*\).*/\2 \1/p' | sort | uniq -c |
  while read -r n ip usuario; do
    incidencia MEDIA ssh "$ip" "$n intento(s) con el usuario inexistente '$usuario'"
  done

  # maximum authentication attempts exceeded for USUARIO from IP
  echo "$NUEVAS" | sed -n 's/.*maximum authentication attempts exceeded for \(invalid user \)\{0,1\}\([^ ]*\) from \([^ ]*\).*/\3 \2/p' | sort | uniq -c |
  while read -r n ip usuario; do
    incidencia ALTA ssh "$ip" "Conexión cortada $n vez/veces por superar MaxAuthTries como '$usuario'"
  done
}

revisar_web() {
  lineas_nuevas web
  [ -z "$NUEVAS" ] && return

  # IP - - [fecha] "GET / HTTP/1.1" 403 ...
  echo "$NUEVAS" | awk -F'"' '{split($3, r, " "); if (r[1] == "403") { split($1, o, " "); print o[1] }}' | sort | uniq -c |
  while read -r n ip; do
    if [ "$n" -ge "$UMBRAL_403" ]; then
      incidencia ALTA web "$ip" "$n accesos denegados (403): IP fuera de la red permitida insistiendo"
    else
      incidencia BAJA web "$ip" "$n acceso(s) denegado(s) (403) desde una IP no permitida"
    fi
  done
}

revisar() {
  local antes
  antes=$(cat "$REGISTRO" 2>/dev/null | wc -l)
  cargar_estado
  revisar_contenedores
  revisar_ftp
  revisar_ssh
  revisar_web
  guardar_estado
  [ "$(cat "$REGISTRO" 2>/dev/null | wc -l)" -eq "$antes" ] && echo "$(date '+%H:%M:%S') Sin incidencias nuevas"
}

# ------------------------------- Respuesta -------------------------------
como_root() { if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi; }

validar_ip() {
  [[ "$1" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || { echo "IP no válida: '$1'"; exit 1; }
}

bloquear() {
  validar_ip "$1"
  if como_root iptables -C DOCKER-USER -s "$1" -m comment --comment "incidencia" -j DROP 2>/dev/null; then
    echo "$1 ya estaba bloqueada"; return
  fi
  como_root iptables -I DOCKER-USER -s "$1" -m comment --comment "incidencia" -j DROP &&
  incidencia RESPUESTA "-" "$1" "IP bloqueada en el firewall (DOCKER-USER): sin acceso a ftp, ssh ni web"
}

desbloquear() {
  validar_ip "$1"
  como_root iptables -D DOCKER-USER -s "$1" -m comment --comment "incidencia" -j DROP 2>/dev/null &&
  incidencia CIERRE "-" "$1" "IP desbloqueada: incidencia cerrada" ||
  echo "$1 no estaba bloqueada"
}

case "$1" in
  revisar)     revisar ;;
  vigilar)
    echo "Vigilando cada ${2:-30} s (Ctrl+C para salir). Registro: $REGISTRO"
    while true; do revisar; sleep "${2:-30}"; done ;;
  registro)    cat "$REGISTRO" 2>/dev/null || echo "Sin incidencias registradas" ;;
  resumen)
    echo "Incidencias por severidad:"
    awk -F' [|] ' '{gsub(/ /, "", $2); print $2}' "$REGISTRO" 2>/dev/null | sort | uniq -c | sort -rn ;;
  bloquear)    bloquear "$2" ;;
  desbloquear) desbloquear "$2" ;;
  bloqueadas)  como_root iptables -S DOCKER-USER | grep incidencia || echo "No hay IPs bloqueadas" ;;
  *)           sed -n '5,12p' "$0" | sed 's/^# //'; exit 1 ;;
esac
