#!/usr/bin/env bash
# Pilha descartável do backend para os testes de integração do app iOS, isolada de qualquer outra instalação:
# projeto compose `orvya-ios-e2e`, imagens com a versão `ios-e2e`, portas próprias e seed sintético (DEMO_SEED).
#   ios/scripts/e2e-stack.sh up        sobe (constrói as imagens do checkout atual)
#   ios/scripts/e2e-stack.sh test      roda os testes de integração do OrvyaKit contra ela
#   ios/scripts/e2e-stack.sh tunnel    abre um túnel temporário (cloudflared) e imprime a URL para o job do macOS
#   ios/scripts/e2e-stack.sh down      derruba e apaga os volumes
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
ENVF="$ROOT/ios/scripts/.e2e.env"
PROJECT=orvya-ios-e2e
SERVICES="postgres redis minio mailpit setup app nginx engine horizon scheduler"
compose() { docker compose -p "$PROJECT" --env-file "$ENVF" -f "$ROOT/docker-compose.yml" "$@"; }

ensure_env() {
  [ -f "$ENVF" ] && return 0
  cp "$ROOT/.env.example" "$ENVF"
  for key in SESSION_SECRET ENCRYPTION_KEY; do sed -i "s|^$key=\$|$key=$(openssl rand -base64 32 | tr -d '\n' | sed 's/[&|/]/\\&/g')|" "$ENVF"; done
  sed -i "s|^APP_KEY=\$|APP_KEY=base64:$(openssl rand -base64 32 | tr -d '\n' | sed 's/[&|/]/\\&/g')|" "$ENVF"
  for key in POSTGRES_PASSWORD APP_DB_PASSWORD ADMIN_DB_PASSWORD REDIS_PASSWORD S3_SECRET_KEY; do sed -i "s|^$key=\$|$key=$(openssl rand -hex 16)|" "$ENVF"; done
  for key in ENGINE_TOKEN REALTIME_TOKEN; do sed -i "s|^$key=\$|$key=$(openssl rand -hex 32)|" "$ENVF"; done
  sed -i "s|^DEMO_PASSWORD=\$|DEMO_PASSWORD=Demo-$(openssl rand -hex 8)|" "$ENVF"
  sed -i -E '/^(COMPOSE_FILE|COMPOSE_PROJECT_NAME|APP_VERSION|APP_PORT|MAILPIT_PORT|MINIO_CONSOLE_PORT|APP_URL|DEMO_SEED|TRUSTED_PROXIES|HORIZON_[A-Z_]*PROCESSES|PHP_FPM_MAX_CHILDREN)=/d' "$ENVF"
  cat >> "$ENVF" <<'EOV'
APP_VERSION=ios-e2e
APP_PORT=18088
MAILPIT_PORT=18026
MINIO_CONSOLE_PORT=19002
APP_URL=http://localhost:18088
DEMO_SEED=true
TRUSTED_PROXIES=127.0.0.2/32
HORIZON_PROCESSES=1
HORIZON_SUPPORT_PROCESSES=1
HORIZON_LONG_PROCESSES=1
HORIZON_AI_PROCESSES=1
PHP_FPM_MAX_CHILDREN=6
EOV
}

exempt_gateway() {
  local net gws
  net=$(docker inspect "${PROJECT}-nginx-1" -f '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}')
  gws=$(docker network inspect $net -f '{{range .IPAM.Config}}{{.Gateway}},{{end}}' | tr -d '\n')
  sed -i '/^RATE_LIMIT_EXEMPT_IPS=/d' "$ENVF"
  echo "RATE_LIMIT_EXEMPT_IPS=127.0.0.1,::1,${gws%,}" >> "$ENVF"
  compose up -d --wait app horizon >/dev/null
}

case "${1:-}" in
  up)
    ensure_env
    compose build app nginx engine
    compose up -d --wait --wait-timeout 900 $SERVICES
    exempt_gateway
    echo "Backend em http://localhost:18088 (senha das contas de demonstração em $ENVF)" ;;
  test)
    pw=$(sed -n 's/^DEMO_PASSWORD=//p' "$ENVF")
    docker run --rm --network host -v "$ROOT/ios/OrvyaKit:/pkg" -w /pkg \
      -e ORVYA_IT_BASE_URL=http://localhost:18088 -e ORVYA_IT_PASSWORD="$pw" \
      swift:6.2-noble swift test --scratch-path /pkg/.build-it --filter "${2:-OrvyaIntegrationTests}" ;;
  tunnel)
    bin="$ROOT/ios/scripts/.cloudflared"
    [ -x "$bin" ] || { curl -fsSL -o "$bin" https://github.com/cloudflare/cloudflared/releases/download/2026.11.2/cloudflared-linux-amd64; chmod +x "$bin"; }
    pkill -f "$bin tunnel" 2>/dev/null || true
    nohup "$bin" tunnel --no-autoupdate --url http://localhost:18088 > "$ROOT/ios/scripts/.tunnel.log" 2>&1 &
    for _ in $(seq 1 60); do url=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$ROOT/ios/scripts/.tunnel.log" | head -1 || true); [ -n "$url" ] && break; sleep 2; done
    [ -n "${url:-}" ] || { echo "Túnel não abriu." >&2; exit 1; }
    for _ in $(seq 1 60); do curl -fsS "$url/api/v1/auth/csrf" >/dev/null 2>&1 && break; sleep 3; done
    echo "$url" ;;
  untunnel) pkill -f "ios/scripts/.cloudflared tunnel" || true ;;
  password) sed -n 's/^DEMO_PASSWORD=//p' "$ENVF" ;;
  logs) shift; compose logs --tail=200 "$@" ;;
  down) compose down -v --remove-orphans ;;
  *) echo "Uso: $0 up | test [filtro] | tunnel | untunnel | password | logs [serviço] | down" >&2; exit 2 ;;
esac
