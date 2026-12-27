#!/usr/bin/env bash

# ==============================================================================
# LINUX PORTABLE FULL-SYSTEM USB BACKUP & RESTORE
# Author : deux (https://github.com)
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

SELECTED_ARCHIVE=""

# --- UI & Helper Functions ---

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
    local WHITE='\033[1;37m'
    local SILVER='\033[0;37m'
    local DGREY='\033[1;30m'

    echo -e "${DGREY}  ┌──────────────────┐   ░▒▓██████████████████████████████████████████████████▓▒░"
    echo -e "${DGREY}  │ ${SILVER}╔══════════════╗ ${DGREY}│"
    echo -e "${DGREY}  │ ${SILVER}║ ${WHITE}C:\\>BACKUP_  ${SILVER}║ ${DGREY}│   ${WHITE}█▀▀ █▀█ █▀▄▀█ █▀█ █ █ ▀█▀ █▀▀ █▀█   █▀▄ ▄▀█ █▀▀ █▄▀ █ █ █▀█ █▀"
    echo -e "${DGREY}  │ ${SILVER}║ ${DGREY}[████████░░] ${SILVER}║ ${DGREY}│   ${SILVER}█▄▄ █▄█ █ ▀ █ █▀▀ █▄█  █  ██▄ █▀▄   █▄▀ █▀█ █▄▄ █ █ █▄█ █▀▀ ▄█"
    echo -e "${DGREY}  │ ${SILVER}╚══════════════╝ ${DGREY}│"
    echo -e "${DGREY}  └────────┬─────────┘   ${DGREY}──────────────────────────────────────────────────────────────"
    echo -e "${DGREY}       ┌───┴───┐         ${SILVER}▐▓▒░   PORTABLE ARCHIVER // https://github.com/deuxex   ░▒▓▌"
    echo -e "${DGREY}       │ ${WHITE}[≡] • ${DGREY}│"
    echo -e "${DGREY}       └───────┘         ${DGREY}░▒▓██████████████████████████████████████████████████▓▒░${NC}\n"
}

print_info_box() {
    local mode_label="$1"
    local target_info="$2"
    local line1="Host Machine : ${HOSTNAME}  |  Mode: ${mode_label}"
    local line2="Target Path  : ${target_info}"
    local max_len=$(( ${#line1} > ${#line2} ? ${#line1} : ${#line2} ))
    local border
    border=$(printf '═%.0s' $(seq 1 $((max_len + 2))))

    echo -e "${CYAN}  ╔${border}╗"
    printf "  ║ %-${max_len}s ║\n" "$line1"
    printf "  ║ %-${max_len}s ║\n" "$line2"
    echo -e "  ╚${border}╝${NC}\n"
}

play_heart_bubbles() {
    local duration="${1:-4}"
    local cols lines
    cols=$(tput cols 2>/dev/null || echo 80)
    lines=$(tput lines 2>/dev/null || echo 24)

    local max_hearts=18
    local glyphs=('♥' '♡' '♥' '❤')
    local colors=('\033[1;31m' '\033[1;35m' '\033[0;31m' '\033[1;37m')

    local -a hx hy hglyph hcolor active
    local i=0
    while [[ $i -lt $max_hearts ]]; do
        active[$i]=0
        i=$((i + 1))
    done

    tput civis 2>/dev/null || true
    trap 'tput cnorm 2>/dev/null || true; clear; return 0' INT TERM

    clear
    local end_time=$((SECONDS + duration))

    while [[ $SECONDS -lt $end_time ]]; do
        if [[ $((RANDOM % 2)) -eq 0 ]]; then
            i=0
            while [[ $i -lt $max_hearts ]]; do
                if [[ ${active[$i]} -eq 0 ]]; then
                    active[$i]=1
                    hx[$i]=$(( (RANDOM % (cols - 4)) + 2 ))
                    hy[$i]=$(( lines - 1 ))
                    hglyph[$i]="${glyphs[$((RANDOM % ${#glyphs[@]}))]}"
                    hcolor[$i]="${colors[$((RANDOM % ${#colors[@]}))]}"
                    break
                fi
                i=$((i + 1))
            done
        fi

        i=0
        while [[ $i -lt $max_hearts ]]; do
            if [[ ${active[$i]} -eq 1 ]]; then
                printf "\033[%d;%dH " "${hy[$i]}" "${hx[$i]}"

                hy[$i]=$(( hy[$i] - 1 ))
                local drift=$(( (RANDOM % 3) - 1 ))
                hx[$i]=$(( hx[$i] + drift ))

                if [[ ${hx[$i]} -lt 2 ]]; then
                    hx[$i]=2
                elif [[ ${hx[$i]} -gt $((cols - 2)) ]]; then
                    hx[$i]=$(( cols - 2 ))
                fi

                if [[ ${hy[$i]} -le 1 ]]; then
                    active[$i]=0
                else
                    printf "\033[%d;%dH${hcolor[$i]}%s${NC}" "${hy[$i]}" "${hx[$i]}" "${hglyph[$i]}"
                fi
            fi
            i=$((i + 1))
        done

        sleep 0.08
    done

    tput cnorm 2>/dev/null || true
    clear
}

print_footer() {
    local msg="$1"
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
    echo -e "  ${CYAN}[i]${NC} ${msg}\n"
}

select_archive() {
    SELECTED_ARCHIVE=""
    local archives=()
    while IFS= read -r -d '' file; do
        archives+=("$file")
    done < <(find "$BACKUP_DIR" -maxdepth 1 -name "*_full_*.tar.gz" -print0 | sort -z)

    if [[ ${#archives[@]} -eq 0 ]]; then
        echo -e "  ${RED}[!] No backup archives (*_full_*.tar.gz) found in ${BACKUP_DIR}.${NC}\n"
        read -rp "  Press Enter to return to menu..."
        return 1
    fi

    echo -e "  ${CYAN}[?] Available Backups in ${BACKUP_DIR}:${NC}\n"
    local i=1
    for arch in "${archives[@]}"; do
        local size
        size=$(du -sh "$arch" | awk '{print $1}')
        printf "    ${GREEN}(%d)${NC} %-45s ${YELLOW}(%s)${NC}\n" "$i" "$(basename "$arch")" "$size"
        i=$((i + 1))
    done
    echo -e "    ${RED}(0)${NC} Back to Main Menu\n"

    local choice
    while true; do
        read -rp "  Select archive (0-$((i - 1))): " choice
        if [[ "$choice" == "0" ]]; then
            return 1
        elif [[ "$choice" =~ ^[0-9]+$ ]] && [[ $choice -ge 1 ]] && [[ $choice -lt $i ]]; then
            SELECTED_ARCHIVE="${archives[$((choice - 1))]}"
            return 0
        else
            echo -e "  ${RED}[!] Invalid selection.${NC}"
        fi
    done
}

# --- Backup Functions ---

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
    local spin_transfer=(
        '█░░░░'
        '░█░░░'
        '░░█░░'
        '░░░█░'
        '░░░░█'
        '░░░█░'
        '░░█░░'
        '░█░░░'
    )
    local idx=0
    local cur_mb pct filled empty bar

    while kill -0 "$tar_pid" 2>/dev/null; do
        cur_mb=$(du -sm "$ARCHIVE_PATH" 2>/dev/null | awk '{print $1}' || echo 0)
        pct=$(( (cur_mb * 200) / (est_mb > 0 ? est_mb : 1) ))
        if [[ $pct -gt 99 ]]; then
            pct=99
        fi

        filled=$(( pct / 4 ))
        empty=$(( 25 - filled ))
        bar=$(printf '█%.0s' $(seq 1 $filled 2>/dev/null))$(printf '░%.0s' $(seq 1 $empty 2>/dev/null))

        printf "\r  ${YELLOW}[%s]${NC} [PC] %s [USB]  ▐%s▌ %3d%% (%s MB)" \
            "${spin_status[$((idx % 10))]}" \
            "${spin_transfer[$((idx % 8))]}" \
            "$bar" "$pct" "$cur_mb"

        idx=$((idx + 1))
        sleep 0.15
    done

    wait "$tar_pid"
    local final_mb
    final_mb=$(du -sm "$ARCHIVE_PATH" | awk '{print $1}')
    printf "\r  ${GREEN}[OK]${NC} [PC] █████ [USB]  ▐█████████████████████████▌ 100%% (%s MB)\n\n" "$final_mb"
}


do_backup() {
    print_banner
    print_info_box "BACKUP" "$ARCHIVE_PATH"
    export_packages

    local est_mb
    est_mb=$(estimate_size_mb)
    run_backup_with_progress "$est_mb"

    play_heart_bubbles 4
    print_banner
    print_footer "Backup and package list safely stored in: ${BACKUP_DIR}"
    read -rp "  Press Enter to return to menu..."
}

# --- Browse Function ---

do_browse() {
    print_banner
    print_info_box "BROWSE ARCHIVE" "$BACKUP_DIR"

    select_archive || return 0

    echo -e "\n  ${YELLOW}[▒]${NC} Reading archive index (press 'q' to quit viewer, '/' to search)...\n"
    sleep 1

    if command -v less >/dev/null 2>&1; then
        tar -tvzf "$SELECTED_ARCHIVE" | less
    else
        tar -tvzf "$SELECTED_ARCHIVE" | more
    fi
}

# --- Restore Function ---

do_restore() {
    print_banner
    print_info_box "RESTORE SYSTEM" "$BACKUP_DIR"

    select_archive || return 0

    echo -e "\n  ${CYAN}[?] Restore Options for $(basename "$SELECTED_ARCHIVE"):${NC}\n"
    echo -e "    ${GREEN}(1)${NC} Full System Restore (extracts entire archive to a target root)"
    echo -e "    ${GREEN}(2)${NC} Selective Restore   (extract a specific file or directory)"
    echo -e "    ${RED}(0)${NC} Cancel\n"

    local r_choice
    read -rp "  Select restore mode (0-2): " r_choice

    case "$r_choice" in
        1)
            local target_root
            read -rp "  Enter target root mountpoint [default: /mnt]: " target_root
            target_root="${target_root:-/mnt}"

            if [[ ! -d "$target_root" ]]; then
                echo -e "  ${RED}[!] Target directory '$target_root' does not exist.${NC}\n"
                read -rp "  Press Enter to return to menu..."
                return 0
            fi

            echo -e "\n  ${RED}[!] WARNING: This will overwrite existing files inside '${target_root}'!${NC}"
            read -rp "  Type 'YES' to confirm full restore: " confirm
            if [[ "$confirm" != "YES" ]]; then
                echo -e "  ${YELLOW}[i] Restore aborted.${NC}\n"
                read -rp "  Press Enter to return to menu..."
                return 0
            fi

            echo -e "\n  ${GREEN}[█]${NC} Extracting archive to ${target_root} (preserving permissions)...\n"
            tar -xpzf "$SELECTED_ARCHIVE" -C "$target_root" --numeric-owner &
            local tar_pid=$!
            local spin=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
            local idx=0
            while kill -0 "$tar_pid" 2>/dev/null; do
                printf "\r  ${YELLOW}[%s]${NC} Restoring files to %s..." "${spin[$((idx % 10))]}" "$target_root"
                idx=$((idx + 1))
                sleep 0.15
            done
            wait "$tar_pid"
            printf "\r  ${GREEN}[OK]${NC} Extraction to %s complete!                    \n\n" "$target_root"

            play_heart_bubbles 4
            print_banner
            print_footer "System restored to ${target_root}. Remember to reinstall bootloader/fstab if restoring to new drives."
            read -rp "  Press Enter to return to menu..."
            ;;
        2)
            local item_path target_dir
            echo -e "\n  ${YELLOW}[i] Tip: Paths inside tar omit the leading slash (e.g., etc/rc.conf or home/deux)${NC}"
            read -rp "  Enter archive path to extract: " item_path
            item_path="${item_path#/}"

            read -rp "  Enter destination folder [default: /tmp/restore]: " target_dir
            target_dir="${target_dir:-/tmp/restore}"
            mkdir -p "$target_dir"

            echo -e "\n  ${YELLOW}[▒]${NC} Extracting '${item_path}' to '${target_dir}'..."
            if tar -xpzf "$SELECTED_ARCHIVE" -C "$target_dir" "$item_path"; then
                echo -e "  ${GREEN}[OK]${NC} Extracted successfully to ${target_dir}/${item_path}\n"
            else
                echo -e "  ${RED}[!] Failed to find or extract '${item_path}'. Check exact path via Browse.${NC}\n"
            fi
            read -rp "  Press Enter to return to menu..."
            ;;
        *)
            return 0
            ;;
    esac
}

# --- Main Execution Flow ---

main() {
    check_environment

    while true; do
        print_banner
        print_info_box "MAIN MENU" "$BACKUP_DIR"

        echo -e "  ${CYAN}Select an operation:${NC}\n"
        echo -e "    ${GREEN}(1)${NC} Backup   - Create full system archive & xbps package list"
        echo -e "    ${GREEN}(2)${NC} Browse   - Inspect files inside an existing backup archive"
        echo -e "    ${GREEN}(3)${NC} Restore  - Restore full system or specific files from USB"
        echo -e "    ${RED}(0)${NC} Exit\n"

        local choice
        read -rp "  Enter choice (0-3): " choice

        case "$choice" in
            1) do_backup ;;
            2) do_browse ;;
            3) do_restore ;;
            0)
                play_heart_bubbles 3
                echo -e "\n  ${CYAN}[i] Exiting. Stay safe!${NC}\n"
                exit 0
                ;;
            *)
                echo -e "\n  ${RED}[!] Invalid option.${NC}"
                sleep 1
                ;;
        esac
    done
}

main "$@"
