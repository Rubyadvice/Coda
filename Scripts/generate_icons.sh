#!/usr/bin/env bash
# Regenerates the Mac and iPhone app icons from the vector Coda mark (CodaGlyph.swift).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build/IconGen"
mkdir -p "${BUILD_DIR}"

xcrun swiftc -O \
  "${ROOT_DIR}/Sources/Coda/Views/CodaGlyph.swift" \
  "${ROOT_DIR}/Scripts/IconGen/main.swift" \
  -o "${BUILD_DIR}/IconGen"

"${BUILD_DIR}/IconGen" "${ROOT_DIR}/Resources/Assets.xcassets/AppIcon.appiconset"
