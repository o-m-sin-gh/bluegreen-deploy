#!/usr/bin/env bash
# ==============================================================================
# scripts/switch.sh <blue|green>
# Atomically redirects Nginx traffic to the target color.
#
# Process:
# 1. Verifies target color container is healthy before doing anything.
# 2. Backs up active_upstream.conf.
# 3. Rewrites active_upstream.conf to point to app_<color>:8000.
# 4. Executes 'nginx -t' inside bg_nginx container.
# 5. If test succeeds: reloads Nginx gracefully via 'nginx -s reload'.
# 6. If test fails: restores backup, aborts, and exits non-zero.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

TARGET_COLOR="${1:-}"

if [[ -z "${TARGET_COLOR}" || ( "${TARGET_COLOR}" != "blue" && "${TARGET_COLOR}" != "green" ) ]]; then
    echo -e "\033[1;31m[ERROR]\033[0m Usage: $0 <blue|green>"
    exit 1
fi

UPSTREAM_CONF="${ROOT_DIR}/nginx/conf.d/active_upstream.conf"
UPSTREAM_BAK="${UPSTREAM_CONF}.bak"
TARGET_CONTAINER="bg_app_${TARGET_COLOR}"

echo "======================================================================"
echo "[SWITCH] Initiating traffic switch to: ${TARGET_COLOR^^}"
echo "======================================================================"

# Step 1: Pre-switch Target Health Check
echo -n "[1/4] Verifying health of target container (${TARGET_CONTAINER})... "
if ! docker ps --format '{{.Names}}' | grep -q "^${TARGET_CONTAINER}$"; then
    echo -e "\033[1;31mFAILED\033[0m: Container ${TARGET_CONTAINER} is not running!"
    exit 1
fi

TARGET_HEALTH=$(docker exec "${TARGET_CONTAINER}" curl -s -o /dev/null -w "%{http_code}" http://localhost:8000/health 2>/dev/null || echo "000")
if [[ "${TARGET_HEALTH}" != "200" ]]; then
    echo -e "\033[1;31mFAILED\033[0m: Target health check returned HTTP ${TARGET_HEALTH} (expected 200). Switch aborted."
    exit 1
fi
echo -e "\033[1;32mPASSED (HTTP 200)\033[0m"

# Step 2: Backup existing upstream file
echo -n "[2/4] Backing up active_upstream.conf... "
cp "${UPSTREAM_CONF}" "${UPSTREAM_BAK}"
echo -e "\033[1;32mDONE\033[0m"

# Step 3: Rewrite active_upstream.conf
echo -n "[3/4] Updating upstream configuration to 'app_${TARGET_COLOR}:8000'... "
cat <<EOF > "${UPSTREAM_CONF}"
# Updated atomically by switch.sh
upstream live {
    server app_${TARGET_COLOR}:8000 max_fails=3 fail_timeout=10s;
}
EOF
echo -e "\033[1;32mDONE\033[0m"

# Step 4: Validate Nginx syntax and perform graceful reload
echo -n "[4/4] Validating Nginx configuration (nginx -t)... "
if docker exec bg_nginx nginx -t > /dev/null 2>&1; then
    echo -e "\033[1;32mSYNTAX OK\033[0m"
    echo -n "      Reloading Nginx gracefully (nginx -s reload)... "
    docker exec bg_nginx nginx -s reload > /dev/null 2>&1
    echo -e "\033[1;32mRELOAD SUCCESSFUL\033[0m"
    rm -f "${UPSTREAM_BAK}"
    echo "======================================================================"
    echo -e "\033[1;32m[SUCCESS]\033[0m Active traffic is now routed to \033[1;36m${TARGET_COLOR^^}\033[0m without downtime."
    echo "======================================================================"
else
    echo -e "\033[1;31mSYNTAX CHECK FAILED!\033[0m"
    echo "      Restoring backup configuration..."
    cp "${UPSTREAM_BAK}" "${UPSTREAM_CONF}"
    rm -f "${UPSTREAM_BAK}"
    echo -e "\033[1;31m[ABORTED]\033[0m Reverted to previous upstream configuration."
    exit 1
fi
