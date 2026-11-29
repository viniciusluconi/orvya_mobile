#!/bin/sh
# Xcode Cloud, antes do xcodebuild: no archive, o número do build é o do Xcode Cloud (CI_BUILD_NUMBER, sempre crescente);
# a versão (MARKETING_VERSION) continua a de ios/Config/Base.xcconfig.
set -eu
if [ "${CI_XCODEBUILD_ACTION:-}" = "archive" ] && [ -n "${CI_BUILD_NUMBER:-}" ]; then
  config="${CI_PRIMARY_REPOSITORY_PATH}/ios/Config/Base.xcconfig"
  sed -i '' "s/^CURRENT_PROJECT_VERSION = .*/CURRENT_PROJECT_VERSION = ${CI_BUILD_NUMBER}/" "$config"
  grep -E "^(MARKETING_VERSION|CURRENT_PROJECT_VERSION)" "$config"
fi
