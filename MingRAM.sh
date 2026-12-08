
#!/data/data/com.termux/files/usr/bin/bash

# ==========================================
# MING RAM CLEANER + FAST REBOOT AUTO
# Version 3.0
# Android / Termux / Root
# ==========================================

VERSION="3.0"

R='\033[0;31m'
G='\033[0;32m'
Y='\033[1;33m'
C='\033[0;36m'
W='\033[1;37m'
N='\033[0m'

# Check root
check_root() {
    if ! su -c id 2>/dev/null | grep -q 'uid=0'; then
        echo -e "${R}Root permission unavailable!${N}"
        exit 1
    fi
}

# RAM information
ram_info() {
    su -c 'awk "
    /^MemTotal:/ {total=\$2}
    /^MemAvailable:/ {avail=\$2}
    /^Cached:/ {cache=\$2}
    END {
        printf \"Total      : %.2f GB\n\",total/1048576
        printf \"Available  : %.2f GB\n\",avail/1048576
        printf \"Cached     : %.2f GB\n\",cache/1048576
    }" /proc/meminfo'
}

# Clear RAM cache
clear_ram() {
    echo -e "${C}--- RAM BEFORE ---${N}"
    ram_info

    su -c '
        sync

        if [ -w /proc/sys/vm/drop_caches ]; then
            echo 3 > /proc/sys/vm/drop_caches
            echo "Drop caches: OK"
        else
            echo "Drop caches: DENIED"
        fi

        if [ -w /proc/sys/vm/compact_memory ]; then
            echo 1 > /proc/sys/vm/compact_memory
            echo "Memory compact: OK"
        else
            echo "Memory compact: unavailable"
        fi
    '

    sleep 1

    echo -e "${G}--- RAM AFTER ---${N}"
    ram_info
}

# Auto clear RAM
auto_clear() {
    echo ""
    echo -e "${W}===== AUTO RAM CLEANER =====${N}"
    read -rp "Enter interval in seconds: " interval

    if ! [[ "$interval" =~ ^[0-9]+$ ]]; then
        echo -e "${R}Invalid interval!${N}"
        return
    fi

    if (( interval < 10 || interval > 86400 )); then
        echo -e "${R}Enter between 10 and 86400 seconds.${N}"
        return
    fi

    count=0
    start=$(date +%s)

    echo ""
    echo -e "${G}AUTO CLEAN STARTED${N}"
    echo "Interval: $interval seconds"
    echo "Press CTRL+C to stop."

    while true; do
        count=$((count + 1))
        now=$(date +%s)
        elapsed=$((now - start))

        echo ""
        echo -e "${C}================================${N}"
        echo -e "${W}RAM CLEAN #$count${N}"
        echo "Runtime: ${elapsed}s"
        echo "Time: $(date '+%H:%M:%S')"
        echo -e "${C}================================${N}"

        clear_ram

        echo ""
        echo -e "${Y}Next clean in ${interval}s${N}"

        sleep "$interval"
    done
}

# Fast reboot
fast_reboot() {
    echo ""
    echo -e "${Y}WARNING: Device will restart!${N}"
    read -rp "Confirm? (y/N): " confirm

    if [[ "$confirm" == "y" || "$confirm" == "Y" ]]; then
        su -c reboot
    else
        echo "Cancelled."
    fi
}

# Main menu
check_root

while true; do
    clear

    echo -e "${C}======================================${N}"
    echo -e "${W}       MING RAM CLEANER v$VERSION${N}"
    echo -e "${C}======================================${N}"
    echo ""
    echo -e "${G}[1]${N} Clear RAM once"
    echo -e "${G}[2]${N} Auto Clear RAM (X seconds)"
    echo -e "${G}[3]${N} RAM Information"
    echo -e "${G}[4]${N} Fast Reboot"
    echo -e "${G}[0]${N} Exit"
    echo ""

    read -rp "Select: " choice

    case "$choice" in
        1) clear_ram ;;
        2) auto_clear ;;
        3) ram_info ;;
        4) fast_reboot ;;
        0) exit 0 ;;
        *) echo "Invalid option!" ;;
    esac

    echo ""
    read -rp "Press Enter to continue..."
done
