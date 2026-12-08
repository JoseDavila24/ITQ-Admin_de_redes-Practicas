#!/bin/bash
# ======================================================================
# Política 5: Mantenimiento de la Red
#
# Uso (desde la carpeta u4/p1-politicas):
#   ./scripts/mantenimiento.sh estado               Salud, recursos y logs
#   ./scripts/mantenimiento.sh reiniciar <servicio> Reinicio controlado
#   ./scripts/mantenimiento.sh actualizar           Imágenes nuevas y recreación
#   ./scripts/mantenimiento.sh respaldo             Copia de configuración y logs
#   ./scripts/mantenimiento.sh bitacora             Historial de mantenimiento
#
# Cada acción queda registrada en bitacora/mantenimiento.log
# ======================================================================

cd "$(dirname "$0")/.." || exit 1

SERVICIOS="ftp ssh web"
BITACORA="bitacora/mantenimiento.log"
mkdir -p bitacora respaldos

# Logs que guarda cada contenedor
declare -A LOGS=(
  [ftp]="/var/log/vsftpd.log"
  [ssh]="/var/log/auth.log"
  [web]="/usr/local/apache2/logs/access.log /usr/local/apache2/logs/error.log"
)

registrar() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') | ${USER:-$(whoami)} | $*" >> "$BITACORA"
}

salud() {
  docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$1" 2>/dev/null || echo "no existe"
}

estado() {
  echo "== Salud de los servicios =="
  printf "%-6s %-11s %-10s %-10s %s\n" "SERV." "SALUD" "ESTADO" "REINICIOS" "ENCENDIDO DESDE"
  for s in $SERVICIOS; do
    if docker inspect "$s" >/dev/null 2>&1; then
      printf "%-6s %-11s %-10s %-10s %s\n" "$s" "$(salud "$s")" \
        "$(docker inspect -f '{{.State.Status}}' "$s")" \
        "$(docker inspect -f '{{.RestartCount}}' "$s")" \
        "$(docker inspect -f '{{.State.StartedAt}}' "$s" | cut -c1-19 | tr T ' ')"
    else
      printf "%-6s %-11s\n" "$s" "no existe"
    fi
  done

  echo
  echo "== Uso de recursos =="
  docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}" $SERVICIOS 2>/dev/null

  echo
  echo "== Tamaño de los logs =="
  for s in $SERVICIOS; do
    for f in ${LOGS[$s]}; do
      tam=$(docker exec "$s" du -h "$f" 2>/dev/null | cut -f1)
      lineas=$(docker exec "$s" wc -l "$f" 2>/dev/null | awk '{print $1}')
      printf "%-6s %-42s %6s  %s líneas\n" "$s" "$f" "${tam:--}" "${lineas:--}"
    done
  done

  echo
  echo "== Espacio en disco de Docker =="
  docker system df

  registrar "estado: ftp=$(salud ftp) ssh=$(salud ssh) web=$(salud web)"
}

reiniciar() {
  local s="$1"
  if [[ ! " $SERVICIOS " =~ " $s " ]]; then
    echo "Uso: $0 reiniciar <ftp|ssh|web>"; exit 1
  fi
  echo "Reiniciando $s ..."
  registrar "reinicio controlado de $s: inicio (estado previo: $(salud "$s"))"
  docker compose restart "$s"

  # Espera hasta 60 s a que el healthcheck lo marque como sano
  for i in $(seq 1 30); do
    if [ "$(salud "$s")" = "healthy" ]; then
      echo "$s está healthy (tardó ~$((i * 2)) s)"
      registrar "reinicio controlado de $s: OK, healthy en ~$((i * 2)) s"
      return 0
    fi
    sleep 2
  done
  echo "ATENCIÓN: $s no volvió a estar healthy. Revisa: docker compose logs $s"
  registrar "reinicio controlado de $s: FALLO, estado $(salud "$s")"
  return 1
}

actualizar() {
  registrar "actualización: inicio"
  echo "== Descargando imágenes nuevas (Apache) =="
  if ! docker compose pull web; then
    echo "ATENCIÓN: no se pudo descargar httpd:2.4; web sigue con su imagen actual"
    registrar "actualización: FALLO al descargar httpd:2.4 (sin red o límite de Docker Hub)"
  fi
  echo
  echo "== Reconstruyendo ftp y ssh sobre la última ubuntu:22.04 =="
  if ! docker compose build --pull; then
    echo "ATENCIÓN: no se pudieron reconstruir ftp y ssh; siguen con su imagen actual"
    registrar "actualización: FALLO al reconstruir ftp/ssh (sin red o límite de Docker Hub)"
  fi
  echo
  echo "== Recreando solo los servicios que cambiaron =="
  docker compose up -d
  echo
  echo "Esperando a que los servicios estén healthy..."
  sleep 15
  for s in $SERVICIOS; do echo "  $s: $(salud "$s")"; done
  echo
  echo "== Imágenes que quedaron sin uso =="
  docker image prune -f
  registrar "actualización: fin (ftp=$(salud ftp) ssh=$(salud ssh) web=$(salud web))"
}

respaldo() {
  local fecha tmp archivo
  fecha=$(date '+%Y%m%d-%H%M%S')
  tmp=$(mktemp -d)
  archivo="respaldos/respaldo-$fecha.tar.gz"

  mkdir -p "$tmp/logs"
  for s in $SERVICIOS; do
    for f in ${LOGS[$s]}; do
      docker cp "$s:$f" "$tmp/logs/$s-$(basename "$f")" 2>/dev/null
    done
  done
  cp -r compose.yaml ftp ssh http "$tmp/"
  [ -f .env ] && cp .env "$tmp/"

  tar -czf "$archivo" -C "$tmp" .
  rm -rf "$tmp"
  echo "Respaldo creado: $archivo"
  tar -tzf "$archivo" | sed 's/^/  /'
  registrar "respaldo: $archivo ($(du -h "$archivo" | cut -f1))"
}

case "$1" in
  estado)     estado ;;
  reiniciar)  reiniciar "$2" ;;
  actualizar) actualizar ;;
  respaldo)   respaldo ;;
  bitacora)   cat "$BITACORA" 2>/dev/null || echo "Bitácora vacía" ;;
  *)          sed -n '5,10p' "$0" | sed 's/^# //' ; exit 1 ;;
esac
