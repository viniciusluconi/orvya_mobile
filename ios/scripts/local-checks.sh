#!/usr/bin/env bash
# Verificações do app iOS que não dependem de macOS, rodadas no servidor de desenvolvimento:
#   ios/scripts/local-checks.sh kit                  testes de unidade do OrvyaKit (Swift no Linux, Docker)
#   ios/scripts/local-checks.sh backend [filtro]     Pint, PHPStan e PHPUnit (filtrado) no executor isolado review-checks
#   ios/scripts/local-checks.sh integration [filtro] testes de integração contra a pilha local (e2e-stack.sh up)
#   ios/scripts/local-checks.sh all                  as três
# O macOS (compilação, simulador, Release) roda no GitHub Actions: `gh workflow run iOS --ref <branch> -f backend_url=<túnel>`.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
CHECKS_DIR=/var/lib/docker/volumes/orvya_review-checks/_data

kit() {
  docker run --rm -v "$ROOT/ios/OrvyaKit:/pkg" -w /pkg swift:6.2-noble swift test --skip OrvyaIntegrationTests 2>&1 | grep -E "error:|failed|Executed .* tests" | tail -20
  test "${PIPESTATUS[0]}" -eq 0
}

backend() {
  local filter="${1:-AccountDeletionTest|SuperadminTest|SuperadminAccessTest|PushTest}" tar ids=() id code=0
  [ -d "$CHECKS_DIR" ] || { echo "Executor review-checks indisponível ($CHECKS_DIR)." >&2; return 3; }
  tar=$(mktemp)
  git ls-files -z --cached --others --exclude-standard | tar --null -T - -cf "$tar"
  for spec in "backend-style|" "backend-static|" "backend-tests|$filter"; do
    id=$(tr -dc 'a-z0-9' < /dev/urandom | head -c 26)
    cp "$tar" "$CHECKS_DIR/$id.tar"
    printf '{"check":"%s","filter":"%s"}' "${spec%%|*}" "${spec#*|}" > "$CHECKS_DIR/$id.req"
    ids+=("$id:${spec%%|*}")
  done
  rm -f "$tar"
  for entry in "${ids[@]}"; do
    id=${entry%%:*}
    until [ -f "$CHECKS_DIR/$id.status" ]; do sleep 5; done
    st=$(cat "$CHECKS_DIR/$id.status")
    echo "== ${entry#*:}: status $st"
    tail -6 "$CHECKS_DIR/$id.out"
    [ "$st" = 0 ] || code=1
    rm -f "$CHECKS_DIR/$id".*
  done
  return $code
}

integration() { "$ROOT/ios/scripts/e2e-stack.sh" test "${1:-OrvyaIntegrationTests}"; }

case "${1:-all}" in
  kit) kit ;;
  backend) shift; backend "$@" ;;
  integration) shift; integration "$@" ;;
  all) kit && backend && integration ;;
  *) echo "Uso: $0 kit | backend [filtro] | integration [filtro] | all" >&2; exit 2 ;;
esac
