#!/usr/bin/env bash

# ==============================================================================
# LINUX PORTABLE FULL-SYSTEM USB BACKUP
# Author : deux (://github.com)
# ==============================================================================

set -euo pipefail

# --- Configuration & Constants ---
readonly BACKUP_DIR="${1:-/mnt/backup}"
readonly HOSTNAME=$(hostname)
readonly TIMESTAMP=$(date +"%Y-%m-%d_%H-%M")
readonly ARCHIVE_PATH="${BACKUP_DIR}/${HOSTNAME}_full_${TIMESTAMP}.tar.gz"
readonly PKG_LIST_PATH="${BACKUP_DIR}/${HOSTNAME}_packages_${TIMESTAMP}.txt"

readonly GREEN='\033[1;32m'
readonly CYAN='\033[1;36m'
readonly YELLOW='\033[1;33m'
readonly RED='\033[1;31m'
readonly NC='\033[0m'

readonly EXCLUDES=(
    "--exclude=/dev/*"
    "--exclude=/proc/*"
    "--exclude=/sys/*"
    "--exclude=/tmp/*"
    "--exclude=/run/*"
    "--exclude=/mnt/*"
    "--exclude=/media/*"
    "--exclude=/lost+found"
    "--exclude=/var/cache/xbps/*"
    "--exclude=${BACKUP_DIR}/*"
    "--exclude=${ARCHIVE_PATH}"
)

# --- Functions ---

check_environment() {
    if [[ $EUID -ne 0 ]]; then
        echo -e "${RED}[!] This script must be run as root (use sudo).${NC}" >&2
        exit 1
    fi

    if [[ ! -d "$BACKUP_DIR" ]]; then
        echo -e "${RED}[!] Backup directory '$BACKUP_DIR' does not exist or is not mounted.${NC}" >&2
        exit 1
    fi
}

print_banner() {
    clear
    echo -e "${GREEN}"
    cat << "EOF"
       ░▒▓█████████▓▒░       ██╗     ██╗███╗   ██╗██╗   ██╗██╗  ██╗
     ░▒▓███▓▒░░░▒▓███▓▒░     ██║     ██║████╗  ██║██║   ██║╚██╗██╔╝
    ▒▓██▒░  ░▒▓▒░  ░▒██▓▒    ██║     ██║██╔██╗ ██║██║   ██║ ╚███╔╝
   ▓███▒░  ░▓███▓░  ░▒███▓   ██║     ██║██║╚██╗██║██║   ██║ ██╔██╗
   ▓███▒░  ░▓███▓░  ░▒███▓   ███████╗██║██║ ╚████║╚██████╔╝██╔╝ ██╗
    ▒▓██▒░  ░▒▓▒░  ░▒██▓▒    ╚══════╝╚═╝╚═╝  ╚═══╝ ╚═════╝ ╚═╝  ╚═╝
     ░▒▓███▓▒░░░▒▓███▓▒░     ──────────────────────────────────────
       ░▒▓█████████▓▒░       ▐▓▒░ deux :: : github.com/deuxex ░▒▓▌
EOF
    echo -e "${NC}"
}

print_info_box() {
    local line1="Target Machine : ${HOSTNAME}"
    local line2="Output Archive : ${ARCHIVE_PATH}"
    local max_len=$(( ${#line1} > ${#line2} ? ${#line1} : ${#line2} ))
    local border
    border=$(printf '═%.0s' $(seq 1 $((max_len + 2))))

    echo -e "${CYAN}  ╔${border}╗"
    printf "  ║ %-${max_len}s ║\n" "$line1"
    printf "  ║ %-${max_len}s ║\n" "$line2"
    echo -e "  ╚${border}╝${NC}\n"
}

export_packages() {
    echo -e "  ${YELLOW}[▒]${NC} Exporting installed xbps package list..."
    xbps-query -m > "$PKG_LIST_PATH"
}

estimate_size_mb() {
    echo -e "  ${YELLOW}[▒]${NC} Scanning exact filesystem size (matching exclusions)..." >&2
    local est_kb
    est_kb=$(du -sk "${EXCLUDES[@]}" / 2>/dev/null | awk '{print $1}')
    echo $((est_kb / 1024))
}

run_backup_with_progress() {
    local est_mb="$1"
    echo -e "  ${GREEN}[█]${NC} Archiving ~${est_mb} MB uncompressed to USB drive...\n"

    tar -cpzf "$ARCHIVE_PATH" "${EXCLUDES[@]}" / 2>/dev/null &
    local tar_pid=$!

    local spin_status=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
    local spin_transfer=('█░░░░' '░█░░░' '░░█░░' '░░░█░' '░░░░█')
    local idx=0
    local cur_mb pct filled empty bar

    while kill -0 "$tar_pid" 2>/dev/null; do
        cur_mb=$(du -sm "$ARCHIVE_PATH" 2>/dev/null | awk '{print $1}' || echo 0)
        pct=$(( (cur_mb * 200) / (est_mb > 0 ? est_mb : 1) ))
        [[ $pct -gt 99 ]] && pct=99

        filled=$(( pct / 4 ))
        empty=$(( 25 - filled ))
        bar=$(printf '█%.0s' $(seq 1 $filled 2>/dev/null))$(printf '░%.0s' $(seq 1 $empty 2>/dev/null))

        printf "\r  ${YELLOW}[%s]${NC} [PC] %s [USB]  ▐%s▌ %3d%% (%s MB)" \
            "${spin_status[$((idx % 10))]}" \
            "${spin_transfer[$((idx % 5))]}" \
            "$bar" "$pct" "$cur_mb"

        idx=$((idx + 1))
        sleep 0.15
    done

    wait "$tar_pid"
    local final_mb
    final_mb=$(du -sm "$ARCHIVE_PATH" | awk '{print $1}')
    printf "\r  ${GREEN}[OK]${NC} [PC] █████ [USB]  ▐█████████████████████████▌ 100%% (%s MB)\n\n" "$final_mb"
}

print_footer() {
    echo -e "${GREEN}"
    cat << "EOF"
  ██████╗  ██████╗ ███╗   ██╗███████╗██╗
  ██╔══██╗██╔═══██╗████╗  ██║██╔════╝██║
  ██║  ██║██║   ██║██╔██╗ ██║█████╗  ██║
  ██║  ██║██║   ██║██║╚██╗██║██╔══╝  ╚═╝
  ██████╔╝╚██████╔╝██║ ╚████║███████╗██╗
  ╚═════╝  ╚═════╝ ╚═╝  ╚═══╝╚══════╝╚═╝
EOF
    echo -e "${NC}"
    echo -e "  ${CYAN}[i]${NC} Backup and package list safely stored in: ${BACKUP_DIR}\n"
}

# --- Main Execution Flow ---

main() {
    check_environment
    print_banner
    print_info_box
    export_packages

    local est_mb
    est_mb=$(estimate_size_mb)
    run_backup_with_progress "$est_mb"

    print_footer
}

main "$@"
