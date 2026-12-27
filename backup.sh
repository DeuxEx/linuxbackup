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
TAR_PID=""

readonly BANNER_PLAIN=(
    "  ┌──────────────────┐   ░▒▓██████████████████████████████████████████████████▓▒░"
    "  │ ╔══════════════╗ │"
    "  │ ║ C:\>BACKUP_  ║ │   █▀▀ █▀█ █▀▄▀█ █▀█ █ █ ▀█▀ █▀▀ █▀█   █▀▄ ▄▀█ █▀▀ █▄▀ █ █ █▀█ █▀"
    "  │ ║ [████████░░] ║ │   █▄▄ █▄█ █ ▀ █ █▀▀ █▄█  █  ██▄ █▀▄   █▄▀ █▀█ █▄▄ █ █ █▄█ █▀▀ ▄█"
    "  │ ╚══════════════╝ │"
    "  └────────┬─────────┘   ──────────────────────────────────────────────────────────────"
    "       ┌───┴───┐         ▐▓▒░   PORTABLE ARCHIVER // https://github.com/deuxex   ░▒▓▌"
    "       │ [≡] • │"
    "       └───────┘         ░▒▓██████████████████████████████████████████████████▓▒░"
)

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

confirm_quit_menu() {
    echo -ne "\n  ${YELLOW}[?] Are you sure you want to quit? Press 'q' again to exit (any other key to cancel): ${NC}"
    local confirm_key=""
    read -rsn1 confirm_key || true
    echo ""
    if [[ "$confirm_key" == "q" ]] || [[ "$confirm_key" == "Q" ]]; then
        tput cnorm 2>/dev/null || true
        echo -e "\n  ${CYAN}[i] Exiting. Stay safe!${NC}\n"
        exit 0
    fi
}

redraw_banner_top() {
    local WHITE='\033[1;37m'
    local SILVER='\033[0;37m'
    local DGREY='\033[1;30m'

    printf "\033[1;1H"
    echo -e "${DGREY}  ┌──────────────────┐   ░▒▓██████████████████████████████████████████████████▓▒░\033[K"
    echo -e "${DGREY}  │ ${SILVER}╔══════════════╗ ${DGREY}│\033[K"
    echo -e "${DGREY}  │ ${SILVER}║ ${WHITE}C:\\>BACKUP_  ${SILVER}║ ${DGREY}│   ${WHITE}█▀▀ █▀█ █▀▄▀█ █▀█ █ █ ▀█▀ █▀▀ █▀█   █▀▄ ▄▀█ █▀▀ █▄▀ █ █ █▀█ █▀\033[K"
    echo -e "${DGREY}  │ ${SILVER}║ ${DGREY}[████████░░] ${SILVER}║ ${DGREY}│   ${SILVER}█▄▄ █▄█ █ ▀ █ █▀▀ █▄█  █  ██▄ █▀▄   █▄▀ █▀█ █▄▄ █ █ █▄█ █▀▀ ▄█\033[K"
    echo -e "${DGREY}  │ ${SILVER}╚══════════════╝ ${DGREY}│\033[K"
    echo -e "${DGREY}  └────────┬─────────┘   ${DGREY}──────────────────────────────────────────────────────────────\033[K"
    echo -e "${DGREY}       ┌───┴───┐         ${SILVER}▐▓▒░   PORTABLE ARCHIVER // https://github.com/deuxex   ░▒▓▌\033[K"
    echo -e "${DGREY}       │ ${WHITE}[≡] • ${DGREY}│\033[K"
    echo -e "${DGREY}       └───────┘         ${DGREY}░▒▓██████████████████████████████████████████████████▓▒░${NC}\033[K"
}

print_banner() {
    clear
    redraw_banner_top
    echo ""
}

restore_banner_cell() {
    local row="$1"
    local col="$2"
    local line_idx=$((row - 1))
    local char_idx=$((col - 1))
    local ch=" "

    if [[ $line_idx -ge 0 ]] && [[ $line_idx -lt ${#BANNER_PLAIN[@]} ]]; then
        local line="${BANNER_PLAIN[$line_idx]}"
        if [[ $char_idx -ge 0 ]] && [[ $char_idx -lt ${#line} ]]; then
            ch="${line:$char_idx:1}"
        fi
    fi

    local color='\033[1;30m'
    if [[ $col -le 21 ]]; then
        if [[ $row -eq 3 ]] && [[ $col -ge 7 ]] && [[ $col -le 17 ]]; then
            color='\033[1;37m'
        elif [[ $row -eq 8 ]] && [[ $col -ge 10 ]] && [[ $col -le 14 ]]; then
            color='\033[1;37m'
        elif [[ $row -ge 2 ]] && [[ $row -le 5 ]] && [[ $col -ge 5 ]] && [[ $col -le 20 ]]; then
            color='\033[0;37m'
        fi
    else
        if [[ $row -eq 3 ]]; then
            color='\033[1;37m'
        elif [[ $row -eq 4 ]] || [[ $row -eq 7 ]]; then
            color='\033[0;37m'
        fi
    fi

    printf "\033[%d;%dH${color}%s${NC}" "$row" "$col" "$ch"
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
    echo -e "  ${GREEN}[█]${NC} Archiving ~${est_mb} MB uncompressed to USB drive...\n\n"

    local progress_row=20
    local prompt_row=22

    tar -cpzf "$ARCHIVE_PATH" "${EXCLUDES[@]}" / 2>/dev/null &
    TAR_PID=$!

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

    local max_hearts=10
    local glyphs=('♥' '♡' '♥' '♡')
    local colors=('\033[1;31m' '\033[1;35m' '\033[0;31m' '\033[1;37m')
    local -a hx hy hglyph hcolor active
    local i=0
    while [[ $i -lt $max_hearts ]]; do
        active[$i]=0
        i=$((i + 1))
    done

    tput civis 2>/dev/null || true
    trap '[[ -n "${TAR_PID:-}" ]] && kill "$TAR_PID" 2>/dev/null || true; tput cnorm 2>/dev/null || true' EXIT INT TERM

    printf "\033[%d;1H  ${CYAN}[i]${NC} Press ${YELLOW}'q'${NC} to abort & quit.\033[K" "$prompt_row"

    local idx=0
    local cur_mb=0
    local pct filled empty bar
    local quit_armed=0
    local quit_expire=0
    local key=""

    while kill -0 "$TAR_PID" 2>/dev/null; do
        if [[ $((RANDOM % 3)) -eq 0 ]]; then
            i=0
            while [[ $i -lt $max_hearts ]]; do
                if [[ ${active[$i]} -eq 0 ]]; then
                    active[$i]=1
                    hx[$i]=$(( (RANDOM % 78) + 3 ))
                    hy[$i]=9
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
                restore_banner_cell "${hy[$i]}" "${hx[$i]}"

                hy[$i]=$(( hy[$i] - 1 ))
                local drift=$(( (RANDOM % 3) - 1 ))
                hx[$i]=$(( hx[$i] + drift ))

                if [[ ${hx[$i]} -lt 3 ]]; then
                    hx[$i]=3
                elif [[ ${hx[$i]} -gt 80 ]]; then
                    hx[$i]=80
                fi

                if [[ ${hy[$i]} -lt 1 ]]; then
                    active[$i]=0
                else
                    printf "\033[%d;%dH${hcolor[$i]}%s${NC}" "${hy[$i]}" "${hx[$i]}" "${hglyph[$i]}"
                fi
            fi
            i=$((i + 1))
        done

        if [[ $((idx % 4)) -eq 0 ]]; then
            cur_mb=$(du -sm "$ARCHIVE_PATH" 2>/dev/null | awk '{print $1}' || echo 0)
        fi

        pct=$(( (cur_mb * 200) / (est_mb > 0 ? est_mb : 1) ))
        if [[ $pct -gt 99 ]]; then
            pct=99
        fi

        filled=$(( pct / 4 ))
        empty=$(( 25 - filled ))
        bar=$(printf '█%.0s' $(seq 1 $filled 2>/dev/null))$(printf '░%.0s' $(seq 1 $empty 2>/dev/null))

        printf "\033[%d;1H  ${YELLOW}[%s]${NC} [PC] %s [USB]  ▐%s▌ %3d%% (%s MB)\033[K" \
            "$progress_row" \
            "${spin_status[$((idx % 10))]}" \
            "${spin_transfer[$((idx % 8))]}" \
            "$bar" "$pct" "$cur_mb"

        if [[ $quit_armed -eq 1 ]] && [[ $SECONDS -ge $quit_expire ]]; then
            quit_armed=0
            printf "\033[%d;1H  ${CYAN}[i]${NC} Press ${YELLOW}'q'${NC} to abort & quit.\033[K" "$prompt_row"
        fi

        key=""
        read -rsn1 -t 0.12 key || true
        if [[ "$key" == "q" ]] || [[ "$key" == "Q" ]]; then
            if [[ $quit_armed -eq 1 ]]; then
                kill "$TAR_PID" 2>/dev/null || true
                wait "$TAR_PID" 2>/dev/null || true
                TAR_PID=""
                trap - EXIT INT TERM
                rm -f "$ARCHIVE_PATH" "$PKG_LIST_PATH"
                redraw_banner_top
                tput cnorm 2>/dev/null || true
                printf "\033[%d;1H  ${RED}[!] Backup aborted by user. Incomplete files removed.${NC}\033[K\n\n" "$prompt_row"
                exit 0
            else
                quit_armed=1
                quit_expire=$((SECONDS + 4))
                printf "\033[%d;1H  ${RED}[?] Quit backup & exit? Press 'q' again to confirm (any other key to continue)...${NC}\033[K" "$prompt_row"
            fi
        elif [[ -n "$key" ]] && [[ $quit_armed -eq 1 ]]; then
            quit_armed=0
            printf "\033[%d;1H  ${CYAN}[i]${NC} Press ${YELLOW}'q'${NC} to abort & quit.\033[K" "$prompt_row"
        fi

        idx=$((idx + 1))
    done

    wait "$TAR_PID" || true
    TAR_PID=""
    trap - EXIT INT TERM

    redraw_banner_top
    tput cnorm 2>/dev/null || true

    printf "\033[%d;1H\033[K" "$prompt_row"
    local final_mb
    final_mb=$(du -sm "$ARCHIVE_PATH" | awk '{print $1}')
    printf "\033[%d;1H  ${GREEN}[OK]${NC} [PC] █████ [USB]  ▐█████████████████████████▌ 100%% (%s MB)\n\n" \
        "$progress_row" "$final_mb"
}



do_backup() {
    print_banner
    print_info_box "BACKUP" "$ARCHIVE_PATH"
    export_packages

    local est_mb
    est_mb=$(estimate_size_mb)
    run_backup_with_progress "$est_mb"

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
            TAR_PID=$!
            trap '[[ -n "${TAR_PID:-}" ]] && kill "$TAR_PID" 2>/dev/null || true; tput cnorm 2>/dev/null || true' EXIT INT TERM

            local spin=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
            local idx=0
            while kill -0 "$TAR_PID" 2>/dev/null; do
                printf "\r  ${YELLOW}[%s]${NC} Restoring files to %s..." "${spin[$((idx % 10))]}" "$target_root"
                idx=$((idx + 1))
                sleep 0.15
            done
            wait "$TAR_PID" || true
            TAR_PID=""
            trap - EXIT INT TERM
            printf "\r  ${GREEN}[OK]${NC} Extraction to %s complete!                    \n\n" "$target_root"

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
        echo -e "    ${RED}(q)${NC} Quit\n"

        local choice
        read -rp "  Enter choice (1-3, q): " choice

        case "$choice" in
            1) do_backup ;;
            2) do_browse ;;
            3) do_restore ;;
            0|q|Q) confirm_quit_menu ;;
            *)
                echo -e "\n  ${RED}[!] Invalid option.${NC}"
                sleep 1
                ;;
        esac
    done
}

main "$@"
