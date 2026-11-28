#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-debug}"
BIN_NAME="InGameTranslate"
APP_NAME="LOL Translate"
APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "Building ${APP_NAME} (${CONFIG})..."
cd "${ROOT_DIR}"
swift build -c "${CONFIG}"

BIN_PATH="$(swift build -c "${CONFIG}" --show-bin-path)/${BIN_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: built binary not found at ${BIN_PATH}" >&2
    exit 1
fi

rm -rf "${APP_BUNDLE}" "${ROOT_DIR}/build/InGameTranslate.app"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${BIN_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"
if [[ -f "${ROOT_DIR}/Resources/mlx_worker.py" ]]; then
    cp "${ROOT_DIR}/Resources/mlx_worker.py" "${RESOURCES_DIR}/mlx_worker.py"
fi
if [[ -f "${ROOT_DIR}/Resources/AppIcon.icns" ]]; then
    cp "${ROOT_DIR}/Resources/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi
if [[ -f "${ROOT_DIR}/Sources/InGameTranslateCore/Resources/latin_lid_model.bin" ]]; then
    cp "${ROOT_DIR}/Sources/InGameTranslateCore/Resources/latin_lid_model.bin" "${RESOURCES_DIR}/latin_lid_model.bin"
fi

# Sign with Apple Development certificate if available so macOS Screen Recording permissions persist across rebuilds.
SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
if [[ -z "${SIGN_IDENTITY}" ]]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F\" '/Apple Development/ { print $2; exit }' || true)"
fi

if [[ -n "${SIGN_IDENTITY}" ]]; then
    echo "Signing ${APP_BUNDLE} with: ${SIGN_IDENTITY}"
    codesign --force --deep --sign "${SIGN_IDENTITY}" \
        --entitlements "${ROOT_DIR}/Resources/InGameTranslate.entitlements" \
        "${APP_BUNDLE}"
else
    echo "No Apple Development identity found; ad-hoc signing ${APP_BUNDLE}"
    codesign --force --deep --sign - \
        --entitlements "${ROOT_DIR}/Resources/InGameTranslate.entitlements" \
        "${APP_BUNDLE}"
fi

echo "Done: ${APP_BUNDLE}"
echo "Run with: open \"${APP_BUNDLE}\""
