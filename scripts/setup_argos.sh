#!/usr/bin/env bash
set -euo pipefail

VENV_DIR="${HOME}/Library/Application Support/InGameTranslate/argos-venv"
PYTHON_BIN=""
for candidate in /opt/homebrew/bin/python3.12 /opt/homebrew/bin/python3.11 /usr/local/bin/python3.12 python3.12 python3.11 python3; do
    if command -v "${candidate}" >/dev/null 2>&1; then
        PYTHON_BIN="$(command -v "${candidate}")"
        break
    fi
done

if [[ -z "${PYTHON_BIN}" ]]; then
    echo "Error: Python 3.11 or 3.12 is required for Argos Translate." >&2
    exit 1
fi

echo "Creating Argos Translate venv at: ${VENV_DIR} (using ${PYTHON_BIN})"
mkdir -p "$(dirname "${VENV_DIR}")"
"${PYTHON_BIN}" -m venv "${VENV_DIR}"
"${VENV_DIR}/bin/pip" install --upgrade pip --quiet
"${VENV_DIR}/bin/pip" install argostranslate --quiet

echo "Downloading Tagalog (tl -> en) and Malay (ms -> en) offline models..."
"${VENV_DIR}/bin/python" -c '
import argostranslate.package
argostranslate.package.update_package_index()
avail = argostranslate.package.get_available_packages()
for code in ["tl", "ms"]:
    pkg = next((p for p in avail if p.from_code == code and p.to_code == "en"), None)
    if pkg:
        print(f"Installing {pkg.from_code}->{pkg.to_code} ({pkg.package_version})...")
        argostranslate.package.install_from_path(pkg.download())
    else:
        print(f"Package {code}->en not listed in Argos index.")
print("Installed:", [(p.from_code, p.to_code) for p in argostranslate.package.get_installed_packages()])
'
echo "Argos Translate setup complete!"
