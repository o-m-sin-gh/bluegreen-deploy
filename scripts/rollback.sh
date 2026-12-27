#!/usr/bin/env bash
# ==============================================================================
# scripts/rollback.sh
# Performs an immediate rollback by switching Nginx upstream back to the
# previously running idle color.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Load .env if present
if [[ -f "${ROOT_DIR}/.env" ]]; then
    # shellcheck disable=SC1091
    source "${ROOT_DIR}/.env"
fi

PUBLIC_PORT="${PUBLIC_PORT:-8080}"
UPSTREAM_CONF="${ROOT_DIR}/nginx/conf.d/active_upstream.conf"

echo "======================================================================"
echo "          Zero-Downtime Rollback Initiated"
echo "======================================================================"

# 1. Determine current live color and target previous color
if grep -q "app_blue:8000" "${UPSTREAM_CONF}"; then
    CURRENT_LIVE="blue"
    ROLLBACK_TARGET="green"
elif grep -q "app_green:8000" "${UPSTREAM_CONF}"; then
    CURRENT_LIVE="green"
    ROLLBACK_TARGET="blue"
else
    echo -e "\033[1;31m[ERROR]\033[0m Cannot determine current active color from ${UPSTREAM_CONF}"
    exit 1
fi

echo -e "Currently Live : \033[1;31m${CURRENT_LIVE^^}\033[0m"
echo -e "Rolling back to: \033[1;32m${ROLLBACK_TARGET^^}\033[0m"

# 2. Invoke switch.sh to cut back traffic
"${SCRIPT_DIR}/switch.sh" "${ROLLBACK_TARGET}"

# 3. Verify public endpoint
echo -n "Verifying public endpoint (http://localhost:${PUBLIC_PORT}/)... "
PUBLIC_RESP=$(curl -s -m 5 "http://localhost:${PUBLIC_PORT}/" -H "Accept: application/json" 2>/dev/null || echo "")
if echo "${PUBLIC_RESP}" | grep -q "${ROLLBACK_TARGET}"; then
    echo -e "\033[1;32mSUCCESSFULLY ROLLED BACK\033[0m"
else
    echo -e "\033[1;33mCOMPLETED\033[0m (Check 'scripts/status.sh' to verify state)"
fi

echo "======================================================================"
