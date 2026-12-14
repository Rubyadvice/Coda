#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Coda"
INSTALL_DIR="${HOME}/Applications"
INSTALLED_APP="${INSTALL_DIR}/${APP_NAME}.app"
DERIVED_DATA="${ROOT_DIR}/build/DerivedData"
BUILT_APP="${DERIVED_DATA}/Build/Products/Release/${APP_NAME}.app"

cd "${ROOT_DIR}"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "Error: XcodeGen is required. Install it with: brew install xcodegen" >&2
  exit 1
fi
echo "==> Generating Coda.xcodeproj from project.yml..."
xcodegen generate >/dev/null

echo "==> Building ${APP_NAME} (macOS + embedded WidgetKit extension)..."
xcodebuild \
  -project Coda.xcodeproj \
  -scheme CodaMac \
  -destination 'platform=macOS' \
  -configuration Release \
  -derivedDataPath "${DERIVED_DATA}" \
  build >/dev/null

if [[ ! -d "${BUILT_APP}" ]]; then
  echo "Error: built app not found at ${BUILT_APP}" >&2
  exit 1
fi

if [[ "${SKIP_INSTALL:-0}" != "1" ]]; then
  echo "==> Installing to ${INSTALLED_APP}..."
  mkdir -p "${INSTALL_DIR}"
  rm -rf "${INSTALLED_APP}"
  /usr/bin/ditto "${BUILT_APP}" "${INSTALLED_APP}"
  echo "==> Registering macOS WidgetKit extension with PlugInKit..."
  /usr/bin/pluginkit -a "${INSTALLED_APP}/Contents/PlugIns/CodaMacWidget.appex" 2>/dev/null || true
  if [[ -d "/Applications/${APP_NAME}.app" ]]; then
    echo "==> Syncing /Applications/${APP_NAME}.app..."
    rm -rf "/Applications/${APP_NAME}.app"
    /usr/bin/ditto "${BUILT_APP}" "/Applications/${APP_NAME}.app"
    /usr/bin/pluginkit -a "/Applications/${APP_NAME}.app/Contents/PlugIns/CodaMacWidget.appex" 2>/dev/null || true
  fi
  echo "==> Installed: ${INSTALLED_APP}"
fi
