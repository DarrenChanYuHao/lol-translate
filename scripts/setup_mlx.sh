#!/usr/bin/env bash
set -euo pipefail

MODEL_ID="${1:-mlx-community/HY-MT1.5-1.8B-4bit}"
VENV_DIR="${HOME}/Library/Application Support/InGameTranslate/mlx-venv"
PYTHON_BIN=""
for candidate in /opt/homebrew/bin/python3.12 /opt/homebrew/bin/python3.11 /usr/local/bin/python3.12 python3.12 python3.11 python3; do
    if command -v "${candidate}" >/dev/null 2>&1; then
        PYTHON_BIN="$(command -v "${candidate}")"
        break
    fi
done

if [[ -z "${PYTHON_BIN}" ]]; then
    echo "Error: Python 3.11+ is required for Apple MLX." >&2
    exit 1
fi

echo "Creating MLX venv at: ${VENV_DIR} (using ${PYTHON_BIN})"
mkdir -p "$(dirname "${VENV_DIR}")"
"${PYTHON_BIN}" -m venv "${VENV_DIR}"
"${VENV_DIR}/bin/pip" install --upgrade pip --quiet
"${VENV_DIR}/bin/pip" install mlx-lm --quiet

echo "Downloading MLX translation model: ${MODEL_ID}..."
"${VENV_DIR}/bin/python" -c "from mlx_lm import load; load('${MODEL_ID}')"
echo "MLX setup complete! Model ready: ${MODEL_ID}"
