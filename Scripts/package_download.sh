#!/usr/bin/env bash
# Builds a ready-to-open Coda.app without an Apple Developer certificate (ad-hoc signed),
# zipped as build/Coda-mac.zip. Used by CI to produce the downloadable build.
#
# Ad-hoc signing can't carry Apple-provisioned entitlements, so this build drops iCloud
# key-value sync (no iPhone sync). The menu bar app works fully; the Mac widget may not load.
# For widgets + iPhone sync, build from Xcode with your team (see README).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED_DATA="${ROOT_DIR}/build/DownloadDerivedData"
APP="${DERIVED_DATA}/Build/Products/Release/Coda.app"
OUT="${ROOT_DIR}/build/Coda-mac.zip"

cd "${ROOT_DIR}"
xcodegen generate >/dev/null

xcodebuild \
  -project Coda.xcodeproj \
  -scheme CodaMac \
  -destination 'generic/platform=macOS' \
  -configuration Release \
  -derivedDataPath "${DERIVED_DATA}" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  build | tail -n 5

WIDGET="${APP}/Contents/PlugIns/CodaMacWidget.appex"
codesign --force --options runtime --sign - \
  --entitlements Entitlements/Download/CodaMacWidget.entitlements "${WIDGET}"
codesign --force --options runtime --sign - \
  --entitlements Entitlements/Download/CodaMac.entitlements "${APP}"
codesign --verify --deep --strict "${APP}"
lipo -archs "${APP}/Contents/MacOS/Coda"

rm -f "${OUT}"
/usr/bin/ditto -c -k --keepParent "${APP}" "${OUT}"
echo "==> ${OUT}"
