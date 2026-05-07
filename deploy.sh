#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

CONFIG_FILE="config/stack/ttn-lw-stack-docker.yml"
DOCKER_CONFIG="/config/ttn-lw-stack-docker.yml"
ENV_FILE=".env"

[[ -f "$ENV_FILE" ]] || { echo "ERROR: no existe $ENV_FILE"; exit 1; }
[[ -f "$CONFIG_FILE" ]] || { echo "ERROR: no existe $CONFIG_FILE"; exit 1; }

command -v docker >/dev/null 2>&1 || { echo "ERROR: Docker no está instalado"; exit 1; }
docker info >/dev/null 2>&1 || { echo "ERROR: Docker no está corriendo"; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "ERROR: python3 no está instalado"; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "ERROR: curl no está instalado"; exit 1; }

# Cargar variables del .env
set -a
source "$ENV_FILE"
set +a

: "${BASE_HOST:?Falta BASE_HOST en .env}"
: "${WEB_PORT:?Falta WEB_PORT en .env}"
: "${MQTT_PORT:?Falta MQTT_PORT en .env}"
: "${MQTT_TLS_PORT:?Falta MQTT_TLS_PORT en .env}"
: "${BASICSTATION_TLS_PORT:?Falta BASICSTATION_TLS_PORT en .env}"
: "${CONSOLE_SECRET:?Falta CONSOLE_SECRET en .env}"
: "${ADMIN_ID:?Falta ADMIN_ID en .env}"
: "${ADMIN_EMAIL:?Falta ADMIN_EMAIL en .env}"
: "${POSTGRES_USER:?Falta POSTGRES_USER en .env}"
: "${POSTGRES_DB:?Falta POSTGRES_DB en .env}"

DEFAULT_BASE_HOST="$BASE_HOST"
echo "Host configurado por defecto en .env: $DEFAULT_BASE_HOST"
read -r -p "IP o dominio a usar [${DEFAULT_BASE_HOST}]: " INPUT_BASE_HOST
BASE_HOST="${INPUT_BASE_HOST:-$DEFAULT_BASE_HOST}"

BASE_URL="http://${BASE_HOST}:${WEB_PORT}"
HEALTH_URL="${BASE_URL}/healthz"

MODE="${1:-deploy}"   # deploy | reset
RESET_DATA="false"
if [[ "$MODE" == "reset" ]]; then
  RESET_DATA="true"
fi

echo "========================================="
echo " TTS DEPLOY PARAMETRIZADO"
echo "========================================="
echo "Host            : $BASE_HOST"
echo "Base URL        : $BASE_URL"
echo "Admin ID        : $ADMIN_ID"
echo "Admin Email     : $ADMIN_EMAIL"
echo "Console Secret  : $CONSOLE_SECRET"
echo "Modo            : $MODE"
echo "========================================="

read -r -p "¿Continuar? [S/N]: " CONFIRM
[[ "$CONFIRM" =~ ^[sS]$ ]] || { echo "Cancelado."; exit 0; }

echo "[1/11] Verificando red Docker..."
docker network ls --format '{{.Name}}' | grep -qx "tts_net" || docker network create tts_net

echo "[2/11] Respaldando YAML..."
cp "$CONFIG_FILE" "${CONFIG_FILE}.bak.$(date +%Y%m%d_%H%M%S)"

echo "[3/11] Actualizando YAML con el host seleccionado..."
python3 - <<PY
from pathlib import Path
import re
import sys

p = Path("$CONFIG_FILE")
text = p.read_text(encoding="utf-8")

base_host = "$BASE_HOST"
web_port = "$WEB_PORT"
mqtt_port = "$MQTT_PORT"
mqtt_tls_port = "$MQTT_TLS_PORT"
basicstation_tls_port = "$BASICSTATION_TLS_PORT"
console_secret = "$CONSOLE_SECRET"

base_url = f"http://{base_host}:{web_port}"
api_url = f"{base_url}/api/v3"
oauth_url = f"{base_url}/oauth"
console_url = f"{base_url}/console"

patterns = [
    # Sender address
    (r'sender-address:\s*"[^"]+"', f'sender-address: "noreply@{base_host}"'),

    # OAuth IS
    (r'canonical-url:\s*"http://[^"]+/oauth"', f'canonical-url: "{oauth_url}"'),
    (r'base-url:\s*"http://[^"]+/api/v3"', f'base-url: "{api_url}"'),

    # Console UI / account URL
    (r'canonical-url:\s*"http://[^"]+/console"', f'canonical-url: "{console_url}"'),
    (r'account-url:\s*"http://[^"]+/oauth"', f'account-url: "{oauth_url}"'),

    # OAuth client URLs
    (r'authorize-url:\s*"http://[^"]+/oauth/authorize"', f'authorize-url: "{base_url}/oauth/authorize"'),
    (r'token-url:\s*"http://[^"]+/oauth/token"', f'token-url: "{base_url}/oauth/token"'),
    (r'logout-url:\s*"http://[^"]+/oauth/logout"', f'logout-url: "{base_url}/oauth/logout"'),
    (r'client-secret:\s*"[^"]*"', f'client-secret: "{console_secret}"'),

    # LNS / MQTT / public addresses
    (r'lns-uri:\s*"wss://[^"]+"', f'lns-uri: "wss://{base_host}:{basicstation_tls_port}"'),
    (r'public-address:\s*"[^"]+:1883"', f'public-address: "{base_host}:{mqtt_port}"'),
    (r'public-tls-address:\s*"[^"]+:8883"', f'public-tls-address: "{base_host}:{mqtt_tls_port}"'),
]

for pattern, repl in patterns:
    text = re.sub(pattern, repl, text)

# Ajuste específico para webhook downlink public-address
text = re.sub(
    r'public-address:\s*"http://[^"]+/api/v3"',
    f'public-address: "{api_url}"',
    text
)

p.write_text(text, encoding="utf-8")
PY

echo "[4/11] Bajando stack actual..."
docker compose down || true

if [[ "$RESET_DATA" == "true" ]]; then
  echo "[5/11] Borrando datos persistentes..."
  rm -rf data/postgres data/redis
  mkdir -p data/postgres data/redis
else
  echo "[5/11] Conservando datos persistentes..."
  mkdir -p data/postgres data/redis
fi

echo "[6/11] Levantando PostgreSQL y Redis..."
docker compose up -d postgres redis

echo "[7/11] Esperando PostgreSQL..."
until docker exec tts-postgres pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB" >/dev/null 2>&1; do
  sleep 2
done

echo "[8/11] Ejecutando migraciones..."
docker compose run --rm stack is-db migrate --config "$DOCKER_CONFIG"

if [[ "$RESET_DATA" == "true" ]]; then
  echo "[9/11] Creando usuario administrador..."
  echo "Ingresa la contraseña para el usuario: $ADMIN_ID"
  docker compose run --rm stack is-db create-admin-user \
    --config "$DOCKER_CONFIG" \
    --id "$ADMIN_ID" \
    --email "$ADMIN_EMAIL"

  echo "[10/11] Creando cliente OAuth console..."
  docker compose run --rm stack is-db create-oauth-client \
    --config "$DOCKER_CONFIG" \
    --id console \
    --name "Console" \
    --owner "$ADMIN_ID" \
    --secret "$CONSOLE_SECRET" \
    --redirect-uri "${BASE_URL}/console/oauth/callback" \
    --redirect-uri "/console/oauth/callback" \
    --logout-redirect-uri "${BASE_URL}/console" \
    --logout-redirect-uri "/console"
else
  echo "[9/11] Omitiendo creación de admin (modo deploy)."
  echo "[10/11] Omitiendo creación de OAuth client (modo deploy)."
fi

echo "[11/11] Levantando stack..."
docker compose up -d stack

echo "Esperando respuesta en ${HEALTH_URL} ..."
HEALTH_OK="false"
for _ in {1..20}; do
  if curl -fsS "$HEALTH_URL" >/dev/null 2>&1; then
    echo "Healthcheck OK."
    HEALTH_OK="true"
    break
  fi
  sleep 2
done

echo ""
echo "========================================="
echo " DESPLIEGUE COMPLETADO"
echo "========================================="
echo "Console : ${BASE_URL}/console"
echo "Usuario : ${ADMIN_ID}"
echo "Email   : ${ADMIN_EMAIL}"
echo "Modo    : ${MODE}"
if [[ "$HEALTH_OK" == "true" ]]; then
  echo "Estado  : Saludable"
else
  echo "Estado  : Sin respuesta en healthcheck (revisar logs)"
fi
echo "========================================="
echo "Comandos útiles:"
echo "  docker compose ps"
echo "  docker logs --tail 100 -f tts-stack"