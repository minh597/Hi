
#!/data/data/com.termux/files/usr/bin/bash

VERSION="3.1"
SCRIPT="$0"

# ---------- ROOT ----------
check_root() {
    if ! su -c id 2>/dev/null | grep -q 'uid=0'; then
        echo "ERROR: ROOT NOT AVAILABLE"
        exit 1
    fi
}

# ---------- RAM INFO ----------
ram_info() {
    su -c 'awk "
    /^MemTotal:/ {t=\$2}
    /^MemAvailable:/ {a=\$2}
    /^Cached:/ {c=\$2}
    END {
        printf \"Total      : %.2f GB\n\",t/1048576
        printf \"Available  : %.2f GB\n\",a/1048576
        printf \"Cached     : %.2f GB\n\",c/1048576
    }" /proc/meminfo'
}

# ---------- CLEAR RAM ----------
clear_ram() {
    echo ""
    echo "========== BEFORE =========="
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
            echo "Compaction: OK"
        else
            echo "Compaction: unavailable"
        fi
    '

    sleep 1

    echo ""
    echo "========== AFTER ==========="
    ram_info
    echo "============================"
}

# ---------- AUTO CLEAR ----------
auto_clear() {
    echo ""
    read -rp "Interval (seconds): " interval

    if ! [[ "$interval" =~ ^[0-9]+$ ]] ||
       (( interval < 10 || interval > 86400 )); then
        echo "Invalid interval! Use 10-86400."
        return
    fi

    count=0
    start=$(date +%s)

    echo ""
    echo "AUTO CLEAR STARTED"
    echo "Interval: ${interval}s"
    echo "Press CTRL+C to stop."

    while true; do
        count=$((count+1))

        echo ""
        echo "--------------------------------"
        echo "CLEAN #$count | $(date '+%H:%M:%S')"
        echo "Runtime: $(($(date +%s)-start)) seconds"
        echo "--------------------------------"

        clear_ram
        sleep "$interval"
    done
}

# ---------- REBOOT ----------
fast_reboot() {
    echo ""
    echo "WARNING: Android will reboot."
    read -rp "Confirm (y/N): " answer

    case "$answer" in
        y|Y) su -c reboot ;;
        *) echo "Cancelled." ;;
    esac
}

# ---------- MENU ----------
menu() {
    while true; do
        clear

        echo "================================"
        echo "       MING RAM CLEANER"
        echo "             v$VERSION"
        echo "================================"
        echo ""
        echo "  [1] Clear RAM once"
        echo ""
        echo "  [2] Auto Clear RAM"
        echo ""
        echo "  [3] RAM Information"
        echo ""
        echo "  [4] Fast Reboot"
        echo ""
        echo "  [0] Exit"
        echo ""
        echo "================================"

        read -rp "Select option: " choice

        case "$choice" in
            1)
                clear_ram
                ;;
            2)
                auto_clear
                ;;
            3)
                echo ""
                ram_info
                ;;
            4)
                fast_reboot
                ;;
            0)
                echo "Goodbye!"
                exit 0
                ;;
            *)
                echo "Invalid option!"
                ;;
        esac

        echo ""
        read -rp "Press ENTER to return to menu..."
    done
}

check_root
menu
