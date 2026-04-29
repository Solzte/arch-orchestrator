#!/usr/bin/env bash
# =============================================================================
#  Arch-Orchestrator :: monitor.sh
# -----------------------------------------------------------------------------
#  Single-screen operational snapshot of the running stack:
#
#    - Container health & uptime
#    - Live `docker stats` (CPU / RAM / IO / NET)
#    - Application readiness probe
#    - Tail of recent log lines per service
#
#  Run with --watch for a continuously refreshing dashboard.
# =============================================================================

__archo_self="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
# shellcheck source=_lib.sh
source "${__archo_self}/_lib.sh"

usage() {
    cat <<USAGE
Usage: $(basename "$0") [options]

Options:
  -w, --watch [seconds]    Refresh every N seconds (default: 5).
  -t, --tail <lines>       Log lines to print per container (default: 15).
  -s, --service <name>     Limit to a single service (mariadb|redis|core).
  -h, --help               Show this message.
USAGE
}

load_env

WATCH=0
INTERVAL=5
TAIL=15
SERVICE_FILTER=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -w|--watch)
            WATCH=1
            if [[ $# -ge 2 && "$2" =~ ^[0-9]+$ ]]; then
                INTERVAL="$2"; shift
            fi
            shift ;;
        -t|--tail)    TAIL="${2:?--tail requires a value}"; shift 2 ;;
        -s|--service) SERVICE_FILTER="${2:?--service requires a value}"; shift 2 ;;
        -h|--help)    usage; exit 0 ;;
        *) log_error "unknown argument: $1"; usage; exit 64 ;;
    esac
done

require_cmd docker

# Resolve the list of containers we care about.
ALL_CONTAINERS=(archo-mariadb archo-redis archo-core)
TARGETS=()
if [[ -n "${SERVICE_FILTER}" ]]; then
    case "${SERVICE_FILTER}" in
        mariadb|db)   TARGETS=(archo-mariadb) ;;
        redis|cache)  TARGETS=(archo-redis) ;;
        core|app)     TARGETS=(archo-core) ;;
        *)
            log_error "unknown service '${SERVICE_FILTER}' (valid: mariadb, redis, core)"
            exit 64 ;;
    esac
else
    TARGETS=("${ALL_CONTAINERS[@]}")
fi

print_header() {
    printf "\n%s%sArch-Orchestrator :: Stack Monitor%s    %s\n" \
        "${C_BOLD}" "${C_BLUE}" "${C_RESET}" "$(date -u +"%Y-%m-%d %H:%M:%SZ")"
    printf "%s\n" "$(printf '─%.0s' {1..78})"
}

print_status() {
    printf "%s%-22s %-10s %-22s %s%s\n" "${C_BOLD}" "CONTAINER" "STATUS" "HEALTH" "UPTIME" "${C_RESET}"
    for c in "${TARGETS[@]}"; do
        if ! docker inspect "${c}" >/dev/null 2>&1; then
            printf "%-22s %s%-10s%s %-22s %s\n" "$c" "${C_DIM}" "missing" "${C_RESET}" "-" "-"
            continue
        fi
        state=$(docker inspect -f '{{.State.Status}}'          "$c")
        health=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}n/a{{end}}' "$c")
        started=$(docker inspect -f '{{.State.StartedAt}}'     "$c")
        uptime=$(printf "%s" "$(date -u -d "${started}" +%s 2>/dev/null || echo 0)")
        if [[ "${uptime}" -gt 0 ]]; then
            now=$(date -u +%s)
            secs=$(( now - uptime ))
            d=$(( secs / 86400 )); h=$(( (secs % 86400) / 3600 )); m=$(( (secs % 3600) / 60 ))
            uptime_str="${d}d ${h}h ${m}m"
        else
            uptime_str="-"
        fi
        case "${health}" in
            healthy)    h_color="${C_GREEN}" ;;
            unhealthy)  h_color="${C_RED}" ;;
            starting)   h_color="${C_YELLOW}" ;;
            *)          h_color="${C_DIM}" ;;
        esac
        case "${state}" in
            running)    s_color="${C_GREEN}" ;;
            *)          s_color="${C_RED}" ;;
        esac
        printf "%-22s %s%-10s%s %s%-22s%s %s\n" \
            "$c" "${s_color}" "${state}" "${C_RESET}" \
            "${h_color}" "${health}" "${C_RESET}" \
            "${uptime_str}"
    done
}

print_stats() {
    printf "\n%s%sResource usage%s\n" "${C_BOLD}" "${C_CYAN}" "${C_RESET}"
    docker stats --no-stream --no-trunc \
        --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.NetIO}}\t{{.BlockIO}}\t{{.PIDs}}" \
        "${TARGETS[@]}" 2>/dev/null || log_warn "docker stats unavailable"
}

print_readiness() {
    printf "\n%s%sApplication readiness%s\n" "${C_BOLD}" "${C_CYAN}" "${C_RESET}"
    local port="${APP_HTTP_PORT:-8080}"
    if command -v curl >/dev/null 2>&1; then
        local body status
        body=$(curl -sS -o /tmp/.archo_ready -w "%{http_code}" "http://127.0.0.1:${port}/readyz" --max-time 3 || echo "000")
        status="${body}"
        printf "  endpoint: http://127.0.0.1:%s/readyz  →  HTTP %s\n" "${port}" "${status}"
        if [[ -s /tmp/.archo_ready ]]; then
            sed 's/^/    /' /tmp/.archo_ready
            rm -f /tmp/.archo_ready
        fi
    else
        log_warn "curl not installed — skipping readiness probe"
    fi
}

print_logs() {
    printf "\n%s%sRecent logs (tail=%s)%s\n" "${C_BOLD}" "${C_CYAN}" "${TAIL}" "${C_RESET}"
    for c in "${TARGETS[@]}"; do
        if ! docker inspect "${c}" >/dev/null 2>&1; then
            continue
        fi
        printf "\n%s── %s ──%s\n" "${C_BOLD}" "${c}" "${C_RESET}"
        docker logs --tail "${TAIL}" --timestamps "${c}" 2>&1 | sed 's/^/  /'
    done
}

render_once() {
    print_header
    print_status
    print_stats
    print_readiness
    print_logs
    printf "\n"
}

if [[ "${WATCH}" -eq 1 ]]; then
    log "watching every ${INTERVAL}s — Ctrl-C to exit"
    trap 'echo; log "monitor stopped"; exit 0' INT TERM
    while true; do
        clear || true
        render_once
        sleep "${INTERVAL}"
    done
else
    render_once
fi
