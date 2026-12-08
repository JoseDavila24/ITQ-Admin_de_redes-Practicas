#!/bin/bash
# ======================================================================
# Política 4: Acceso Remoto - segunda capa (firewall)
#
# Docker publica los puertos de los contenedores con sus propias reglas de
# iptables, por delante de ufw. La cadena DOCKER-USER es el lugar que Docker
# reserva para que el administrador filtre ese tráfico.
#
# Uso (desde la carpeta u4/p1-politicas):
#   ./scripts/firewall.sh activar      Solo RED_PERMITIDA (.env) llega al puerto 80
#   ./scripts/firewall.sh desactivar   Quita la regla
#   ./scripts/firewall.sh ver          Muestra la cadena DOCKER-USER con contadores
# ======================================================================

cd "$(dirname "$0")/.." || exit 1

# Interfaz de la red de la práctica (com.docker.network.bridge.name en compose.yaml)
PUENTE="br-politicas"
COMENTARIO="politica4-web"

como_root() { if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi; }

RED=$(grep '^RED_PERMITIDA=' .env 2>/dev/null | cut -d= -f2)
[ -z "$RED" ] && [ "$1" = "activar" ] && { echo "Falta RED_PERMITIDA en .env (ver README)"; exit 1; }

# Paquetes hacia el puerto 80 de la red de la práctica que NO vienen de RED_PERMITIDA
REGLA=(-o "$PUENTE" -p tcp --dport 80 ! -s "$RED" -m comment --comment "$COMENTARIO" -j DROP)

quitar() {
  # Borra cualquier regla anterior de esta política (aunque RED_PERMITIDA haya cambiado)
  como_root iptables -S DOCKER-USER | grep -- "--comment $COMENTARIO" | sed 's/^-A/-D/' |
  while read -r r; do eval como_root iptables "$r"; done
}

case "$1" in
  activar)
    quitar
    como_root iptables -I DOCKER-USER "${REGLA[@]}" &&
    echo "Firewall activo: solo $RED llega al puerto 80 (el resto se descarta)" ;;
  desactivar)
    quitar
    echo "Firewall de la política 4 desactivado (solo queda la capa de Apache)" ;;
  ver)
    como_root iptables -L DOCKER-USER -n -v --line-numbers ;;
  *)
    sed -n '9,12p' "$0" | sed 's/^# //'; exit 1 ;;
esac
