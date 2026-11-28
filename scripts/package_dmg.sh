#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="LOL Translate"
APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${ROOT_DIR}/Resources/Info.plist")"
ARCH="$(uname -m)"
DIST_DIR="${ROOT_DIR}/build/dist"
DMG_STAGING="${ROOT_DIR}/build/dmg-staging"
DMG_PATH="${DIST_DIR}/LOL-Translate-${VERSION}-macOS-${ARCH}.dmg"
ZIP_PATH="${DIST_DIR}/LOL-Translate-${VERSION}-macOS-${ARCH}.zip"

echo "=== 1/3 Building optimized release bundle ==="
"${ROOT_DIR}/scripts/build_app.sh" release

echo "=== 2/3 Creating compressed DMG installer ==="
rm -rf "${DIST_DIR}" "${DMG_STAGING}"
mkdir -p "${DIST_DIR}" "${DMG_STAGING}"

cp -R "${APP_BUNDLE}" "${DMG_STAGING}/${APP_NAME}.app"
ln -s /Applications "${DMG_STAGING}/Applications"

hdiutil create \
    -volname "${APP_NAME} ${VERSION}" \
    -srcfolder "${DMG_STAGING}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"

rm -rf "${DMG_STAGING}"

echo "=== 3/3 Creating ZIP archive ==="
ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"

echo ""
echo "Packaging complete!"
ls -lh "${DMG_PATH}" "${ZIP_PATH}"
echo ""
echo "Install locally: open \"${DMG_PATH}\""
