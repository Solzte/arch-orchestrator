#!/usr/bin/env bash
# =============================================================================
#  Arch-Orchestrator :: setup.sh
# -----------------------------------------------------------------------------
#  Bootstraps a host for running the stack:
#    1. Verifies prerequisites (docker, compose, openssl, etc.)
#    2. Materialises deploy/.env from the example, generating strong secrets
#       on the fly when the operator hasn't already provided them.
#    3. Pulls remote images and builds the local core image.
#    4. (Optional) starts the stack via --start.
# =============================================================================

# Resolve to the script's directory and source the shared lib.
__archo_self="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
# shellcheck source=_lib.sh
source "${__archo_self}/_lib.sh"

usage() {
    cat <<USAGE
Usage: $(basename "$0") [options]

Options:
  -s, --start              Bring the stack up after setup.
  -f, --force              Overwrite an existing deploy/.env (DANGER).
      --no-build           Skip 'compose build'.
      --no-pull            Skip 'compose pull'.
  -h, --help               Show this message.

Environment variables:
  ARCHO_DEBUG=1            Enable verbose debug logging.
USAGE
}

# --- CLI parsing -------------------------------------------------------------
START=0
FORCE=0
DO_BUILD=1
DO_PULL=1
while [[ $# -gt 0 ]]; do
    case "$1" in
        -s|--start)    START=1 ;;
        -f|--force)    FORCE=1 ;;
        --no-build)    DO_BUILD=0 ;;
        --no-pull)     DO_PULL=0 ;;
        -h|--help)     usage; exit 0 ;;
        *) log_error "unknown argument: $1"; usage; exit 64 ;;
    esac
    shift
done

# --- Step 1: Prerequisites ---------------------------------------------------
log_step "Checking prerequisites"
require_cmd docker awk sed grep tr cut

COMPOSE_CLI="$(detect_compose)"
log "docker:  $(docker --version)"
log "compose: ${COMPOSE_CLI} ($(${COMPOSE_CLI} version --short 2>/dev/null || echo 'unknown'))"

if ! docker info >/dev/null 2>&1; then
    log_error "the Docker daemon is not reachable — start it and re-run setup."
    exit 75 # EX_TEMPFAIL
fi

# --- Step 2: .env materialisation -------------------------------------------
log_step "Materialising deploy/.env"

if [[ ! -f "${ARCHO_ENV_EXAMPLE}" ]]; then
    log_error "missing template: ${ARCHO_ENV_EXAMPLE}"
    exit 66 # EX_NOINPUT
fi

if [[ -f "${ARCHO_ENV_FILE}" && "${FORCE}" -eq 0 ]]; then
    log "deploy/.env already exists — leaving it untouched (use --force to overwrite)"
else
    cp "${ARCHO_ENV_EXAMPLE}" "${ARCHO_ENV_FILE}"
    chmod 600 "${ARCHO_ENV_FILE}"

    # Replace any 'change_me_*' placeholders with freshly generated secrets.
    while IFS= read -r key; do
        secret="$(gen_secret)"
        # Use a sentinel separator that won't appear in base64 output.
        sed -i.bak -E "s|^${key}=.*|${key}=${secret}|" "${ARCHO_ENV_FILE}"
        log "generated secret for ${key}"
    done < <(grep -E '^[A-Z_]+=change_me_' "${ARCHO_ENV_EXAMPLE}" | cut -d= -f1)
    rm -f "${ARCHO_ENV_FILE}.bak"

    log "deploy/.env written with generated secrets (chmod 600)"
fi

# --- Step 3: Required directories -------------------------------------------
log_step "Ensuring runtime directories"
mkdir -p "${ARCHO_ROOT}/backups" "${ARCHO_ROOT}/logs"
log "created ./backups, ./logs"

# --- Step 4: Pull / Build ----------------------------------------------------
if [[ "${DO_PULL}" -eq 1 ]]; then
    log_step "Pulling images (mariadb, redis, build base layers)"
    compose pull --quiet --ignore-buildable || compose pull
fi

if [[ "${DO_BUILD}" -eq 1 ]]; then
    log_step "Building local images"
    compose build --pull
fi

# --- Step 5: Optional start --------------------------------------------------
if [[ "${START}" -eq 1 ]]; then
    log_step "Starting the stack (detached)"
    compose up -d
    log "stack started — use 'scripts/monitor.sh' to inspect resource usage"
else
    log_step "Setup complete"
    cat <<NEXT

Next steps:

  1. Review deploy/.env and rotate any secrets you don't trust.
  2. Start the stack:
       ./scripts/setup.sh --start
       — or —
       (cd deploy && ${COMPOSE_CLI} --env-file .env up -d)
  3. Monitor:
       ./scripts/monitor.sh
  4. Backup the database:
       ./scripts/backup.sh

NEXT
fi
