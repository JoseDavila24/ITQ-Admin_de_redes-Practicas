#!/bin/bash
# ---------------------------------------------------------------------------
# Examen U2-E1: valida el nombre del alumno en .env, genera la configuración
# de DNS y DHCP para el dominio <ALUMNO>.osvp y levanta el laboratorio.
#
#   ./iniciar.sh              valida, genera y hace "docker compose up"
#   ./iniciar.sh --generar    solo valida y genera los archivos
# ---------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "$0")"

if [ ! -f .env ]; then
    echo "ERROR: no existe el archivo .env en $(pwd)" >&2
    exit 1
fi

# Lee ALUMNO de .env sin ejecutar el archivo (quita comillas, espacios y \r de Windows)
ALUMNO=$(grep -E '^[[:space:]]*ALUMNO[[:space:]]*=' .env | tail -n 1 | cut -d= -f2- \
         | tr -d '\r"'"'" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')

if [ -z "$ALUMNO" ]; then
    echo "ERROR: falta ALUMNO en .env (ejemplo: ALUMNO=chema)" >&2
    exit 1
fi

# Una etiqueta DNS válida: minúsculas, números y guiones, sin guion al inicio ni al final
if ! [[ "$ALUMNO" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]; then
    echo "ERROR: ALUMNO=\"$ALUMNO\" no es un nombre de dominio válido." >&2
    echo "  - Solo minúsculas (a-z), números (0-9) y guiones (-)" >&2
    echo "  - Sin espacios, acentos, ñ, puntos ni \".osvp\" (se agrega solo)" >&2
    echo "  - No puede empezar ni terminar con guion; máximo 63 caracteres" >&2
    echo "  Ejemplo: ALUMNO=chema  ->  chema.osvp" >&2
    exit 1
fi

DOMINIO="${ALUMNO}.osvp"
SERIAL="$(date +%Y%m%d)01"
echo "Dominio: $DOMINIO (serial $SERIAL)"

# Borra la zona de un dominio anterior y genera los archivos nuevos
mkdir -p dns dhcp
rm -f dns/db.*.osvp
sed "s/DOMINIO/$DOMINIO/g" plantillas/named.conf.local > dns/named.conf.local
sed "s/DOMINIO/$DOMINIO/g; s/SERIAL/$SERIAL/" plantillas/db.zona > "dns/db.$DOMINIO"
sed "s/DOMINIO/$DOMINIO/g" plantillas/dhcpd.conf > dhcp/dhcpd.conf

echo "Generados: dns/named.conf.local, dns/db.$DOMINIO, dhcp/dhcpd.conf"

if [ "${1:-}" = "--generar" ]; then
    exit 0
fi

docker compose up -d --build
docker compose ps
