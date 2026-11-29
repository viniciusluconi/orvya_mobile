#!/usr/bin/env bash
# Regenera ios/Orvya.xcodeproj pelo project.yml neste servidor Linux (XcodeGen compilado no Docker, versão de
# ios/.xcodegen-version). Rode depois de criar, mover ou apagar arquivos do app e versione o resultado: o Xcode Cloud
# precisa do projeto no repositório para validar o workflow (o ci_post_clone.sh ainda o regenera no build).
set -euo pipefail
ios="$(cd "$(dirname "$0")/.." && pwd)"
version="$(cat "$ios/.xcodegen-version")"
cache="${XCODEGEN_CACHE:-$HOME/.cache/orvya-xcodegen}"
src="$cache/XcodeGen-$version"
if [ ! -x "$src/.build/release/xcodegen" ]; then
  mkdir -p "$cache"
  [ -d "$src" ] || git clone -q --depth 1 --branch "$version" https://github.com/yonaskolb/XcodeGen.git "$src"
  # Montado em /src: o XcodeGen procura os SettingPresets pelo caminho em que foi compilado.
  docker run --rm -v "$src:/src" -w /src swift:6.2-noble swift build -c release --product xcodegen
fi
docker run --rm -e USER=orvya -v "$src:/src" -v "$ios:/w" -w /w swift:6.2-noble /src/.build/release/xcodegen generate
