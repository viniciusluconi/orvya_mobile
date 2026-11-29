#!/bin/sh
# Xcode Cloud, depois do clone: regenera ios/Orvya.xcodeproj pelo project.yml com o XcodeGen fixado em
# ios/.xcodegen-version, para o build nunca usar um projeto desatualizado. Sem rede, segue com o projeto versionado.
set -eu
cd "${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/../.." && pwd)}/ios"
version="$(cat .xcodegen-version)"
tmp="$(mktemp -d)"
if curl -fsSL -o "$tmp/xcodegen.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/${version}/xcodegen.zip"; then
  unzip -q "$tmp/xcodegen.zip" -d "$tmp"
  "$tmp/xcodegen/bin/xcodegen" generate
else
  echo "XcodeGen indisponível: usando o Orvya.xcodeproj versionado."
fi
