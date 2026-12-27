#!/usr/bin/env bash
# ==============================================================================
# scripts/status.sh
# Inspects current active color, container health, and reported versions.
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
ACTIVE_UPSTREAM_FILE="${ROOT_DIR}/nginx/conf.d/active_upstream.conf"

echo "======================================================================"
echo "          Blue-Green Deployment System Status"
echo "======================================================================"

# 1. Determine active upstream color from config file
if grep -q "app_blue:8000" "${ACTIVE_UPSTREAM_FILE}"; then
    ACTIVE_COLOR="blue"
elif grep -q "app_green:8000" "${ACTIVE_UPSTREAM_FILE}"; then
    ACTIVE_COLOR="green"
else
    ACTIVE_COLOR="unknown"
fi

echo -e "Active Upstream Color (in Nginx config) : \033[1;36m${ACTIVE_COLOR^^}\033[0m"
echo "Public Port                              : ${PUBLIC_PORT}"
echo "----------------------------------------------------------------------"

# 2. Check Public Endpoint response
echo -n "Checking Public Endpoint (http://localhost:${PUBLIC_PORT}/)... "
if PUBLIC_HEADERS=$(curl -sI -m 3 "http://localhost:${PUBLIC_PORT}/" 2>/dev/null); then
    PUB_COLOR=$(echo "${PUBLIC_HEADERS}" | grep -i "X-App-Color:" | tr -d '\r' | awk '{print $2}' || echo "N/A")
    PUB_VER=$(echo "${PUBLIC_HEADERS}" | grep -i "X-App-Version:" | tr -d '\r' | awk '{print $2}' || echo "N/A")
    echo -e "\033[1;32mONLINE\033[0m (Color: ${PUB_COLOR}, Version: ${PUB_VER})"
else
    echo -e "\033[1;31mOFFLINE or UNREACHABLE\033[0m"
fi

echo "----------------------------------------------------------------------"
echo "Docker Containers Status:"
docker compose ps --format "table {{.Name}}\t{{.Status}}\t{{.Ports}}" 2>/dev/null || echo "Docker compose containers not yet running."

echo "----------------------------------------------------------------------"
# 3. Query internal container health via docker exec
for COLOR in blue green; do
    CONTAINER_NAME="bg_app_${COLOR}"
    echo -n "Direct Probe -> ${COLOR^^} (${CONTAINER_NAME}): "
    if docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        # Last line of the output is the HTTP status code, the rest is the body
        HEALTH_RES=$(docker exec "${CONTAINER_NAME}" curl -s -m 2 -w '\n%{http_code}' http://localhost:8000/health 2>/dev/null || true)
        HEALTH_CODE="${HEALTH_RES##*$'\n'}"
        HEALTH_BODY="${HEALTH_RES%$'\n'*}"
        if [[ "${HEALTH_CODE}" == "200" ]]; then
            echo -e "\033[1;32mHEALTHY\033[0m -> ${HEALTH_BODY}"
        elif [[ -z "${HEALTH_CODE}" || "${HEALTH_CODE}" == "000" ]]; then
            echo -e "\033[1;31mUNHEALTHY\033[0m (No response or timeout)"
        else
            echo -e "\033[1;31mUNHEALTHY (HTTP ${HEALTH_CODE})\033[0m -> ${HEALTH_BODY}"
        fi
    else
        echo -e "\033[1;33mNOT RUNNING\033[0m"
    fi
done

echo "======================================================================"
