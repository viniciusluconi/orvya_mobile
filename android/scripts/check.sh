#!/usr/bin/env bash
# Compila (e opcionalmente testa) um módulo, uma compilação por vez na máquina (lock compartilhado entre sessões).
# Uso: scripts/check.sh <módulo> [test]
#   scripts/check.sh activities        → compila :feature:activities
#   scripts/check.sh activities test   → compila e roda os testes de unidade do módulo
#   scripts/check.sh core | kit | app
set -uo pipefail
cd "$(dirname "$0")/.."
m="${1:?módulo}"
case "$m" in
  kit) task=":kit:compileKotlin"; t=":kit:test" ;;
  core) task=":core:compileDebugKotlin"; t=":core:testDebugUnitTest" ;;
  app) task=":app:compileDebugKotlin"; t=":app:testDebugUnitTest" ;;
  *) task=":feature:$m:compileDebugKotlin"; t=":feature:$m:testDebugUnitTest" ;;
esac
tasks="$task"
[ "${2:-}" = "test" ] && tasks="$task $t"
exec 9>/tmp/orvya-android-gradle.lock
flock 9
./gradlew $tasks --console=plain -q 2>&1 | grep -vE "^w: |^warning:|Deprecated Gradle|deprecat|^$|You can use '--warning-mode'|See https://docs.gradle" | head -150
code=${PIPESTATUS[0]}
[ $code -eq 0 ] && echo "OK: $tasks" || echo "FALHOU: $tasks (código $code)"
exit $code
