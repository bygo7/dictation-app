#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Wren"
EXEC_TARGET="DictationApp"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ICON_SRC="${ROOT_DIR}/assets/AppIcon.icns"

UNIVERSAL=false
if [[ "${1:-}" == "--universal" ]]; then
  UNIVERSAL=true
fi

cd "${ROOT_DIR}"

if [[ "${UNIVERSAL}" == "true" ]]; then
  echo "Building universal release binary (arm64 + x86_64)..."
  swift build -c release --arch arm64
  swift build -c release --arch x86_64
  ARM64_BIN="$(swift build -c release --arch arm64 --show-bin-path)/${EXEC_TARGET}"
  X86_64_BIN="$(swift build -c release --arch x86_64 --show-bin-path)/${EXEC_TARGET}"
  if [[ ! -f "${ARM64_BIN}" || ! -f "${X86_64_BIN}" ]]; then
    echo "Error: compiled universal slices not found (${ARM64_BIN}, ${X86_64_BIN})" >&2
    exit 1
  fi
  echo "Bundling ${APP_BUNDLE}..."
  rm -rf "${APP_BUNDLE}"
  mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
  lipo -create "${ARM64_BIN}" "${X86_64_BIN}" -output "${MACOS_DIR}/${APP_NAME}"
  chmod +x "${MACOS_DIR}/${APP_NAME}"
else
  echo "Building release binary for current architecture ($(uname -m))..."
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
  BINARY_PATH="${BIN_DIR}/${EXEC_TARGET}"
  if [[ ! -f "${BINARY_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BINARY_PATH}" >&2
    exit 1
  fi
  echo "Bundling ${APP_BUNDLE}..."
  rm -rf "${APP_BUNDLE}"
  mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
  cp "${BINARY_PATH}" "${MACOS_DIR}/${APP_NAME}"
  chmod +x "${MACOS_DIR}/${APP_NAME}"
fi

if [[ ! -f "${ICON_SRC}" && -f "${ROOT_DIR}/scripts/generate_assets.swift" ]]; then
  echo "Generating brand assets (AppIcon.icns)..."
  swift "${ROOT_DIR}/scripts/generate_assets.swift"
fi

if [[ -f "${ICON_SRC}" ]]; then
  cp "${ICON_SRC}" "${RESOURCES_DIR}/AppIcon.icns"
fi

cat > "${CONTENTS_DIR}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Wren</string>
    <key>CFBundleExecutable</key>
    <string>Wren</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.bygo7.wren</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Wren</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.2.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Wren needs microphone access to record your voice while dictating.</string>
</dict>
</plist>
PLIST

if command -v codesign >/dev/null 2>&1; then
  # An ad-hoc signature normally ties macOS privacy grants (Input Monitoring, Accessibility)
  # to this exact build, so every rebuild silently loses them. Pinning the designated
  # requirement to the bundle ID keeps the grants working across rebuilds.
  echo "Applying ad-hoc code signature..."
  codesign --force --deep --sign - -r='designated => identifier "com.bygo7.wren"' "${APP_BUNDLE}"
fi

echo "Built: ${APP_BUNDLE}"
echo "Launch with: open \"${APP_BUNDLE}\""
