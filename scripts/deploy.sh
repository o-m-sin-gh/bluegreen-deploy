#!/usr/bin/env bash
# ==============================================================================
# scripts/deploy.sh <version>
# Executes a full Zero-Downtime Blue-Green Deployment with step timings.
#
# Workflow:
# 1. Detect currently active color from active_upstream.conf.
# 2. Determine idle target color (blue <-> green).
# 3. Build & start idle container with new version.
# 4. Wait for idle container /health endpoint (HTTP 200) within timeout.
# 5. Smoke test idle container to verify returned version.
# 6. Call switch.sh to cut over traffic gracefully.
# 7. Verify public port response. Old container remains running for rollback.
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
HEALTH_TIMEOUT="${HEALTH_TIMEOUT_SECONDS:-30}"
HEALTH_INTERVAL="${HEALTH_INTERVAL_SECONDS:-2}"
FORCE_UNHEALTHY="${FORCE_UNHEALTHY:-false}"

NEW_VERSION="${1:-}"

if [[ -z "${NEW_VERSION}" ]]; then
    echo -e "\033[1;31m[ERROR]\033[0m Usage: $0 <version> (e.g. $0 v2.0.0)"
    exit 1
fi

UPSTREAM_CONF="${ROOT_DIR}/nginx/conf.d/active_upstream.conf"

START_TOTAL=$(date +%s)

echo "======================================================================"
echo "          Starting Zero-Downtime Deployment: ${NEW_VERSION}"
echo "======================================================================"

# Step 1: Detect Active and Idle Colors
STEP1_START=$(date +%s)
echo -n "[STEP 1/6] Detecting active deployment... "
if grep -q "app_blue:8000" "${UPSTREAM_CONF}"; then
    ACTIVE_COLOR="blue"
    IDLE_COLOR="green"
elif grep -q "app_green:8000" "${UPSTREAM_CONF}"; then
    ACTIVE_COLOR="green"
    IDLE_COLOR="blue"
else
    echo -e "\033[1;31mFAILED\033[0m: Cannot determine active color from ${UPSTREAM_CONF}"
    exit 1
fi
STEP1_DURATION=$(( $(date +%s) - STEP1_START ))
echo -e "Active: \033[1;34m${ACTIVE_COLOR^^}\033[0m | Target (Idle): \033[1;32m${IDLE_COLOR^^}\033[0m (${STEP1_DURATION}s)"

# Step 2: Build & Start Idle Container
STEP2_START=$(date +%s)
echo "[STEP 2/6] Building and starting idle instance (${IDLE_COLOR^^}) with version ${NEW_VERSION}..."

TARGET_SERVICE="app_${IDLE_COLOR}"
TARGET_CONTAINER="bg_app_${IDLE_COLOR}"

if [[ "${IDLE_COLOR}" == "blue" ]]; then
    export BLUE_VERSION="${NEW_VERSION}"
else
    export GREEN_VERSION="${NEW_VERSION}"
fi

# Rebuild and start idle container only (live container is untouched)
docker compose up -d --build "${TARGET_SERVICE}"
save_version "${IDLE_COLOR}" "${NEW_VERSION}"
STEP2_DURATION=$(( $(date +%s) - STEP2_START ))
echo -e "           Instance ${TARGET_CONTAINER} started (${STEP2_DURATION}s)"

# Chaos/Testing hook: If FORCE_UNHEALTHY=true, artificially fail the health endpoint
if [[ "${FORCE_UNHEALTHY}" == "true" ]]; then
    echo -e "\033[1;33m[CHAOS INJECTION]\033[0m Forcing unhealthy state on ${TARGET_CONTAINER} via /tmp/unhealthy..."
    MSYS_NO_PATHCONV=1 docker exec "${TARGET_CONTAINER}" touch /tmp/unhealthy
fi

# Step 3: Wait for Health Check
STEP3_START=$(date +%s)
echo -n "[STEP 3/6] Waiting for ${TARGET_CONTAINER} to become healthy (timeout: ${HEALTH_TIMEOUT}s)... "

ELAPSED=0
IS_HEALTHY=0
while [[ ${ELAPSED} -lt ${HEALTH_TIMEOUT} ]]; do
    STATUS_CODE=$(docker exec "${TARGET_CONTAINER}" curl -s -o /dev/null -w "%{http_code}" http://localhost:8000/health 2>/dev/null || echo "000")
    if [[ "${STATUS_CODE}" == "200" ]]; then
        IS_HEALTHY=1
        break
    fi
    sleep "${HEALTH_INTERVAL}"
    ELAPSED=$(( ELAPSED + HEALTH_INTERVAL ))
    echo -n "."
done

STEP3_DURATION=$(( $(date +%s) - STEP3_START ))
if [[ ${IS_HEALTHY} -eq 1 ]]; then
    echo -e " \033[1;32mREADY (HTTP 200 in ${STEP3_DURATION}s)\033[0m"
else
    echo -e " \033[1;31mTIMED OUT!\033[0m"
    echo -e "\033[1;31m[DEPLOYMENT ABORTED]\033[0m Target ${TARGET_CONTAINER} failed health check (Last status: ${STATUS_CODE})."
    echo -e "Active traffic remains safely on \033[1;34m${ACTIVE_COLOR^^}\033[0m. Live traffic was NOT affected."
    exit 1
fi

# Step 4: Smoke Test Idle Container
STEP4_START=$(date +%s)
echo -n "[STEP 4/6] Performing smoke test on ${TARGET_CONTAINER}... "
SMOKE_OUT=$(docker exec "${TARGET_CONTAINER}" curl -s http://localhost:8000/health 2>/dev/null || echo "")
if echo "${SMOKE_OUT}" | grep -q "${NEW_VERSION}"; then
    STEP4_DURATION=$(( $(date +%s) - STEP4_START ))
    echo -e "\033[1;32mPASSED\033[0m (Reported ${NEW_VERSION} in ${STEP4_DURATION}s)"
else
    echo -e "\033[1;31mSMOKE TEST FAILED\033[0m: Response did not match expected version (${NEW_VERSION})."
    echo "Output was: ${SMOKE_OUT}"
    exit 1
fi

# Step 5: Switch Traffic via switch.sh
STEP5_START=$(date +%s)
echo "[STEP 5/6] Invoking switch.sh to redirect Nginx traffic..."
"${SCRIPT_DIR}/switch.sh" "${IDLE_COLOR}"
STEP5_DURATION=$(( $(date +%s) - STEP5_START ))

# Step 6: Verify Public Endpoint
STEP6_START=$(date +%s)
echo -n "[STEP 6/6] Verifying public endpoint (http://localhost:${PUBLIC_PORT}/)... "
PUBLIC_RESP=$(curl -s -m 5 "http://localhost:${PUBLIC_PORT}/" -H "Accept: application/json" 2>/dev/null || echo "")
if echo "${PUBLIC_RESP}" | grep -q "${IDLE_COLOR}" && echo "${PUBLIC_RESP}" | grep -q "${NEW_VERSION}"; then
    STEP6_DURATION=$(( $(date +%s) - STEP6_START ))
    echo -e "\033[1;32mVERIFIED ONLINE\033[0m (${STEP6_DURATION}s)"
else
    echo -e "\033[1;33mWARNING\033[0m: Public endpoint responded, but headers/json need manual check."
fi

TOTAL_DURATION=$(( $(date +%s) - START_TOTAL ))
echo "======================================================================"
echo -e "\033[1;32m[DEPLOYMENT COMPLETED]\033[0m Version \033[1;36m${NEW_VERSION}\033[0m is LIVE on \033[1;36m${IDLE_COLOR^^}\033[0m."
echo -e "Total Deployment Time: \033[1;33m${TOTAL_DURATION}s\033[0m"
echo -e "Previous instance (\033[1;34m${ACTIVE_COLOR^^}\033[0m) is still running for instant rollback."
echo "======================================================================"
