#!/usr/bin/env bash
# =============================================================================
#  Arch-Orchestrator :: shared shell helpers
# -----------------------------------------------------------------------------
#  Sourced by every script under /scripts. Provides:
#    - strict-mode entry point
#    - structured logging (INFO / WARN / ERROR / DEBUG)
#    - .env loader
#    - docker / docker-compose detection
#    - common path resolution
# =============================================================================

# --- Strict mode -------------------------------------------------------------
set -Eeuo pipefail
IFS=$'\n\t'

# --- Path resolution (works regardless of caller's CWD) ----------------------
__archo_lib_path="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
ARCHO_ROOT="$(cd -- "${__archo_lib_path}/.." >/dev/null 2>&1 && pwd)"
ARCHO_DEPLOY_DIR="${ARCHO_ROOT}/deploy"
ARCHO_CONFIGS_DIR="${ARCHO_ROOT}/configs"
ARCHO_SCRIPTS_DIR="${ARCHO_ROOT}/scripts"
ARCHO_ENV_FILE="${ARCHO_DEPLOY_DIR}/.env"
ARCHO_ENV_EXAMPLE="${ARCHO_DEPLOY_DIR}/.env.example"
ARCHO_COMPOSE_FILE="${ARCHO_DEPLOY_DIR}/docker-compose.yml"

# --- ANSI colours (auto-disabled when stdout isn't a TTY) --------------------
if [[ -t 1 ]]; then
    C_RESET=$'\e[0m'; C_BOLD=$'\e[1m'; C_DIM=$'\e[2m'
    C_RED=$'\e[31m'; C_GREEN=$'\e[32m'; C_YELLOW=$'\e[33m'; C_BLUE=$'\e[34m'; C_CYAN=$'\e[36m'
else
    C_RESET=""; C_BOLD=""; C_DIM=""; C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""; C_CYAN=""
fi

# --- Logging primitives ------------------------------------------------------
__archo_ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

log()       { printf "%s %s[INFO ]%s %s\n"  "$(__archo_ts)" "${C_GREEN}"  "${C_RESET}" "$*"; }
log_warn()  { printf "%s %s[WARN ]%s %s\n"  "$(__archo_ts)" "${C_YELLOW}" "${C_RESET}" "$*" >&2; }
log_error() { printf "%s %s[ERROR]%s %s\n"  "$(__archo_ts)" "${C_RED}"    "${C_RESET}" "$*" >&2; }
log_debug() { [[ "${ARCHO_DEBUG:-0}" == "1" ]] && printf "%s %s[DEBUG]%s %s\n" "$(__archo_ts)" "${C_DIM}" "${C_RESET}" "$*" >&2 || true; }
log_step()  { printf "\n%s%s==> %s%s\n" "${C_BOLD}" "${C_CYAN}" "$*" "${C_RESET}"; }

# --- Error trap --------------------------------------------------------------
__archo_on_err() {
    local exit_code=$? line=$1 cmd=$2
    log_error "command failed (exit=${exit_code}) at line ${line}: ${cmd}"
    exit "${exit_code}"
}
trap '__archo_on_err "${LINENO}" "${BASH_COMMAND}"' ERR

# --- Helpers -----------------------------------------------------------------
require_cmd() {
    local missing=0
    for c in "$@"; do
        if ! command -v "$c" >/dev/null 2>&1; then
            log_error "required command not found in PATH: $c"
            missing=1
        fi
    done
    [[ "${missing}" -eq 0 ]] || return 1
}

# Detect the correct docker-compose invocation (v2 plugin vs legacy).
detect_compose() {
    if docker compose version >/dev/null 2>&1; then
        echo "docker compose"
    elif command -v docker-compose >/dev/null 2>&1; then
        echo "docker-compose"
    else
        log_error "neither 'docker compose' nor 'docker-compose' is available"
        return 1
    fi
}

# Load deploy/.env into the current shell (export every key).
load_env() {
    if [[ ! -f "${ARCHO_ENV_FILE}" ]]; then
        log_warn ".env not found at ${ARCHO_ENV_FILE} — falling back to process env only"
        return 0
    fi
    set -a
    # shellcheck disable=SC1090
    source "${ARCHO_ENV_FILE}"
    set +a
    log_debug "loaded environment from ${ARCHO_ENV_FILE}"
}

# Run a docker-compose command in the deploy/ directory using the project env.
compose() {
    local cli; cli="$(detect_compose)"
    (
        cd "${ARCHO_DEPLOY_DIR}"
        # shellcheck disable=SC2086
        ${cli} --env-file "${ARCHO_ENV_FILE}" -f "${ARCHO_COMPOSE_FILE}" "$@"
    )
}

# Generate a 32-char URL-safe random secret.
gen_secret() {
    if command -v openssl >/dev/null 2>&1; then
        openssl rand -base64 32 | tr -d '=+/\n' | cut -c1-32
    else
        head -c 48 /dev/urandom | base64 | tr -d '=+/\n' | cut -c1-32
    fi
}
