#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

EXPERIMENT="${1:-}"
VERSION="${2:-}"

if [[ -z "${VERSION}" || ( "${EXPERIMENT}" != "naive" && "${EXPERIMENT}" != "bluegreen" ) ]]; then
    echo "Usage: $0 <naive|bluegreen> <version>"
    exit 1
fi

# Load .env if present
if [[ -f "${ROOT_DIR}/.env" ]]; then
    # shellcheck disable=SC1091
    source "${ROOT_DIR}/.env"
fi
URL="http://localhost:${PUBLIC_PORT:-8080}/"

# Use the first Python that has 'requests' installed
PYTHON=""
for CANDIDATE in python3 python py; do
    if "${CANDIDATE}" -c "import requests" > /dev/null 2>&1; then
        PYTHON="${CANDIDATE}"
        break
    fi
done
if [[ -z "${PYTHON}" ]]; then
    echo "[ERROR] No Python with 'requests' found. Run: pip install requests matplotlib"
    exit 1
fi

if [[ "${EXPERIMENT}" == "naive" ]]; then
    echo "Running Naive Experiment..."
    "${PYTHON}" "${ROOT_DIR}/tools/monitor.py" --url "${URL}" --output "${ROOT_DIR}/tools/data/naive.csv" --duration 22 &
    MON_PID=$!
    sleep 3
    "${ROOT_DIR}/scripts/naive_deploy.sh" "${VERSION}"
    wait ${MON_PID} || true
else
    echo "Running Blue-Green Experiment..."
    "${PYTHON}" "${ROOT_DIR}/tools/monitor.py" --url "${URL}" --output "${ROOT_DIR}/tools/data/bluegreen.csv" --duration 25 &
    MON_PID=$!
    sleep 3
    "${ROOT_DIR}/scripts/deploy.sh" "${VERSION}"
    wait ${MON_PID} || true
fi
