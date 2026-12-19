#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="CapsFlow"
VOLUME_NAME="CapsFlow"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
DMG_PATH="${DIST_DIR}/${APP_NAME}.dmg"

if [[ $# -eq 0 ]]; then
  if ! "${ROOT_DIR}/scripts/build_app.sh" --universal; then
    echo "Warning: universal build failed; falling back to host architecture ($(uname -m))..." >&2
    "${ROOT_DIR}/scripts/build_app.sh"
  fi
else
  "${ROOT_DIR}/scripts/build_app.sh" "$@"
fi

if [[ ! -d "${APP_BUNDLE}" ]]; then
  echo "Error: app bundle not found at ${APP_BUNDLE}" >&2
  exit 1
fi

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/capsflow-dmg.XXXXXX")"
cleanup() {
  rm -rf "${STAGING_DIR}"
}
trap cleanup EXIT

echo "Staging DMG contents..."
cp -R "${APP_BUNDLE}" "${STAGING_DIR}/${APP_NAME}.app"
ln -s /Applications "${STAGING_DIR}/Applications"

ICON_SRC="${ROOT_DIR}/assets/AppIcon.icns"
if [[ -f "${ICON_SRC}" ]]; then
  cp "${ICON_SRC}" "${STAGING_DIR}/.VolumeIcon.icns"
  if command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "${STAGING_DIR}" || true
  fi
fi

echo "Creating ${DMG_PATH}..."
rm -f "${DMG_PATH}"
hdiutil create \
  -volname "${VOLUME_NAME}" \
  -srcfolder "${STAGING_DIR}" \
  -ov \
  -format UDZO \
  "${DMG_PATH}"

SHA256="$(shasum -a 256 "${DMG_PATH}" | awk '{print $1}')"
echo ""
echo "Packaged: ${DMG_PATH}"
echo "SHA256:   ${SHA256}"
