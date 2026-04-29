#!/usr/bin/env bash
# =============================================================================
#  Arch-Orchestrator :: backup.sh
# -----------------------------------------------------------------------------
#  Hot-backup of the running MariaDB instance.
#
#  Strategy: `mariadb-dump --single-transaction` gives an InnoDB-consistent
#  snapshot WITHOUT taking write locks. The dump is streamed straight out of
#  the container, gzipped, written to a host-side directory, and old backups
#  are pruned by retention age.
#
#  Cron example (daily 02:30):
#     30 2 * * *  /opt/arch-orchestrator/scripts/backup.sh >> /var/log/archo-backup.log 2>&1
# =============================================================================

__archo_self="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
# shellcheck source=_lib.sh
source "${__archo_self}/_lib.sh"

usage() {
    cat <<USAGE
Usage: $(basename "$0") [options]

Options:
  -d, --dir <path>         Override backup destination (default: \$BACKUP_DIRECTORY).
  -r, --retention <days>   Override retention in days (default: \$BACKUP_RETENTION_DAYS).
  -n, --name <prefix>      Override the dump filename prefix (default: archo).
      --no-rotate          Keep old backups regardless of retention.
  -h, --help               Show this message.
USAGE
}

load_env

BACKUP_DIR="${BACKUP_DIRECTORY:-${ARCHO_ROOT}/backups}"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-14}"
NAME_PREFIX="archo"
DO_ROTATE=1

while [[ $# -gt 0 ]]; do
    case "$1" in
        -d|--dir)        BACKUP_DIR="${2:?--dir requires a value}"; shift 2 ;;
        -r|--retention)  RETENTION_DAYS="${2:?--retention requires a value}"; shift 2 ;;
        -n|--name)       NAME_PREFIX="${2:?--name requires a value}"; shift 2 ;;
        --no-rotate)     DO_ROTATE=0; shift ;;
        -h|--help)       usage; exit 0 ;;
        *) log_error "unknown argument: $1"; usage; exit 64 ;;
    esac
done

# --- Sanity checks -----------------------------------------------------------
require_cmd docker gzip find

: "${MARIADB_ROOT_PASSWORD:?MARIADB_ROOT_PASSWORD must be set in deploy/.env}"
: "${MARIADB_DATABASE:?MARIADB_DATABASE must be set in deploy/.env}"

mkdir -p "${BACKUP_DIR}"

CONTAINER="archo-mariadb"
if ! docker inspect -f '{{.State.Running}}' "${CONTAINER}" 2>/dev/null | grep -q true; then
    log_error "container '${CONTAINER}' is not running — start the stack first"
    exit 69 # EX_UNAVAILABLE
fi

TIMESTAMP="$(date -u +"%Y%m%dT%H%M%SZ")"
OUT_FILE="${BACKUP_DIR}/${NAME_PREFIX}-${MARIADB_DATABASE}-${TIMESTAMP}.sql.gz"
TMP_FILE="${OUT_FILE}.partial"

cleanup() {
    if [[ -f "${TMP_FILE}" ]]; then
        log_warn "cleaning up incomplete backup ${TMP_FILE}"
        rm -f "${TMP_FILE}"
    fi
}
trap cleanup EXIT

# --- Dump --------------------------------------------------------------------
log_step "Dumping ${MARIADB_DATABASE} to ${OUT_FILE}"

START_NS=$(date +%s%N)

# `--single-transaction` => consistent InnoDB snapshot without locking writes.
# `--quick` => stream rows row-by-row (low RAM).
# `--routines --events --triggers` => fully restorable artefact.
docker exec -i \
    -e MYSQL_PWD="${MARIADB_ROOT_PASSWORD}" \
    "${CONTAINER}" \
    mariadb-dump \
        --user=root \
        --single-transaction \
        --quick \
        --routines \
        --events \
        --triggers \
        --hex-blob \
        --default-character-set=utf8mb4 \
        --databases "${MARIADB_DATABASE}" \
    | gzip -9 > "${TMP_FILE}"

mv "${TMP_FILE}" "${OUT_FILE}"
trap - EXIT

END_NS=$(date +%s%N)
ELAPSED_MS=$(( (END_NS - START_NS) / 1000000 ))
SIZE_BYTES=$(stat -c '%s' "${OUT_FILE}" 2>/dev/null || stat -f '%z' "${OUT_FILE}")
SIZE_HUMAN=$(numfmt --to=iec --suffix=B "${SIZE_BYTES}" 2>/dev/null || echo "${SIZE_BYTES} bytes")

log "backup OK — ${OUT_FILE} (${SIZE_HUMAN}, ${ELAPSED_MS} ms)"

# --- Retention ---------------------------------------------------------------
if [[ "${DO_ROTATE}" -eq 1 ]]; then
    log_step "Pruning backups older than ${RETENTION_DAYS} days"
    DELETED=$(find "${BACKUP_DIR}" -maxdepth 1 -type f \
        -name "${NAME_PREFIX}-${MARIADB_DATABASE}-*.sql.gz" \
        -mtime "+${RETENTION_DAYS}" -print -delete | wc -l | tr -d ' ')
    log "rotated ${DELETED} stale backup(s)"
fi

# --- Inventory summary -------------------------------------------------------
log_step "Current backup inventory"
ls -lh "${BACKUP_DIR}"/${NAME_PREFIX}-${MARIADB_DATABASE}-*.sql.gz 2>/dev/null \
    | awk '{printf "  %s  %s  %s\n", $5, $6" "$7" "$8, $9}' \
    || log "no backups found"
