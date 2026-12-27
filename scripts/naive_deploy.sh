#!/usr/bin/env bash
# ==============================================================================
# scripts/naive_deploy.sh <version>
# The "BAD" In-Place Stop-and-Restart Deployment.
#
# Procedure:
# 1. Identifies the currently active running container.
# 2. Stops the container immediately -> INTRODUCING IMMEDIATE DOWNTIME.
# 3. Nginx begins returning HTTP 502 Bad Gateway to incoming requests.
# 4. Rebuilds and starts the new version in-place on the same container.
# 5. Waits for healthcheck and confirms service is restored.
#
# This script is provided specifically to measure and benchmark the downtime
# of traditional deployments against the Zero-Downtime Blue-Green architecture.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# shellcheck source=scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

# Load .env if present
if [[ -f "${ROOT_DIR}/.env" ]]; then
    # shellcheck disable=SC1091
    source "${ROOT_DIR}/.env"
fi

PUBLIC_PORT="${PUBLIC_PORT:-8080}"
NEW_VERSION="${1:-}"

if [[ -z "${NEW_VERSION}" ]]; then
    echo -e "\033[1;31m[ERROR]\033[0m Usage: $0 <version> (e.g. $0 2.5.0)"
    exit 1
fi

UPSTREAM_CONF="${ROOT_DIR}/nginx/conf.d/active_upstream.conf"

START_TOTAL=$(date +%s)
echo "======================================================================"
echo "      NAIVE STOP-AND-RESTART DEPLOYMENT: ${NEW_VERSION}"
echo "    (Simulates traditional deployment with measurable downtime)"
echo "======================================================================"

# Step 1: Detect which container is active
echo -n "[STEP 1/4] Detecting currently active container... "
if grep -q "app_blue:8000" "${UPSTREAM_CONF}"; then
    ACTIVE_COLOR="blue"
elif grep -q "app_green:8000" "${UPSTREAM_CONF}"; then
    ACTIVE_COLOR="green"
else
    echo -e "\033[1;31mFAILED\033[0m: Cannot read active color from ${UPSTREAM_CONF}"
    exit 1
fi
ACTIVE_CONTAINER="bg_app_${ACTIVE_COLOR}"
ACTIVE_SERVICE="app_${ACTIVE_COLOR}"
echo -e "\033[1;31m${ACTIVE_CONTAINER}\033[0m is active."

# Step 2: Stop active container (OUTAGE BEGINS HERE)
STEP2_START=$(date +%s)
echo -e "\033[1;31m[STEP 2/4] [OUTAGE START] Stopping container ${ACTIVE_CONTAINER}...\033[0m"
docker stop "${ACTIVE_CONTAINER}"
STEP2_DURATION=$(( $(date +%s) - STEP2_START ))
echo -e "           Container stopped in ${STEP2_DURATION}s. (Clients now receiving HTTP 502)"

# Step 3: Rebuild and start in-place
STEP3_START=$(date +%s)
echo "[STEP 3/4] Rebuilding and starting ${ACTIVE_SERVICE} with new version ${NEW_VERSION}..."
if [[ "${ACTIVE_COLOR}" == "blue" ]]; then
    export BLUE_VERSION="${NEW_VERSION}"
else
    export GREEN_VERSION="${NEW_VERSION}"
fi

docker compose up -d --build "${ACTIVE_SERVICE}"
save_version "${ACTIVE_COLOR}" "${NEW_VERSION}"
STEP3_DURATION=$(( $(date +%s) - STEP3_START ))
echo -e "           Container restarted in ${STEP3_DURATION}s."

# Step 4: Wait for service restoration (OUTAGE ENDS)
STEP4_START=$(date +%s)
echo -n "[STEP 4/4] Waiting for service to become responsive... "
ELAPSED=0
RESTORED=0
while [[ ${ELAPSED} -lt 30 ]]; do
    RESP=$(curl -s -o /dev/null -w "%{http_code}" -m 2 "http://localhost:${PUBLIC_PORT}/" || echo "000")
    if [[ "${RESP}" == "200" ]]; then
        RESTORED=1
        break
    fi
    sleep 1
    ELAPSED=$(( ELAPSED + 1 ))
    echo -n "."
done

TOTAL_OUTAGE=$(( $(date +%s) - STEP2_START ))
TOTAL_DURATION=$(( $(date +%s) - START_TOTAL ))

echo ""
if [[ ${RESTORED} -eq 1 ]]; then
    echo -e "\033[1;32m[RECOVERY COMPLETE]\033[0m Service restored (HTTP 200)."
    echo "======================================================================"
    echo -e "\033[1;31m[MEASURED OUTAGE]\033[0m Service was down for approx: \033[1;31m~${TOTAL_OUTAGE} seconds\033[0m"
    echo -e "Total Deployment Time: ${TOTAL_DURATION}s"
    echo "======================================================================"
else
    echo -e "\033[1;31m[FAILED]\033[0m Service failed to restore within timeout."
    exit 1
fi
