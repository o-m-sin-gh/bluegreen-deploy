#!/usr/bin/env bash
# ==============================================================================
# scripts/common.sh
# Helpers shared by the deployment scripts. Sourced, not executed.
# ==============================================================================

# save_version <blue|green> <version>
# Records the version running on a color in .env, so that a later
# 'docker compose up -d' keeps it instead of resetting to the default.
save_version() {
    local key="${1^^}_VERSION" version="$2" env_file="${ROOT_DIR}/.env" tmp
    tmp="${env_file}.tmp"
    touch "${env_file}"
    awk -v key="${key}" -v val="${version}" '
        { sub(/\r$/, "") }
        index($0, key "=") == 1 { if (!done) print key "=" val; done = 1; next }
        { print }
        END { if (!done) print key "=" val }
    ' "${env_file}" > "${tmp}"
    mv "${tmp}" "${env_file}"
}
