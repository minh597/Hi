
#!/data/data/com.termux/files/usr/bin/bash

export PATH="$PATH:/data/data/com.termux/files/usr/bin"
export TERM=xterm-256color
export TMPDIR=/data/data/com.termux/files/usr/tmp
export LD_LIBRARY_PATH=/data/data/com.termux/files/usr/lib

pause() {
    echo
    read -rp "Nhan Enter de tiep tuc..."
}

cpu_count() {
    nproc 2>/dev/null || echo 1
}

show_specs() {
    clear
    echo "========== DEVICE INFO =========="
    echo "Model       : $(getprop ro.product.model)"
    echo "Device      : $(getprop ro.product.device)"
    echo "SoC         : $(getprop ro.board.platform)"
    echo "Architecture: $(uname -m)"
    echo "Android     : $(getprop ro.build.version.release)"
    echo "Kernel      : $(uname -r)"
    echo "Uptime      : $(uptime -p 2>/dev/null)"
    echo

    echo "========== CPU =========="
    echo "Logical CPUs: $(cpu_count)"
    grep -m1 "Hardware" /proc/cpuinfo 2>/dev/null
    grep Cpus_allowed_list /proc/self/status

    for f in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq; do
        [ -r "$f" ] || continue
        cpu=$(echo "$f" | sed -E 's/.*cpu([0-9]+).*/\1/')
        freq=$(cat "$f")
        echo "CPU$cpu: $((freq / 1000)) MHz"
    done

    echo
    echo "========== RAM =========="
    awk '
    /^MemTotal:/ {t=$2}
    /^MemAvailable:/ {a=$2}
    END {
        u=t-a
        printf "Total    : %.0f MB\n",t/1024
        printf "Used     : %.0f MB\n",u/1024
        printf "Available: %.0f MB\n",a/1024
        if(t>0) printf "Usage    : %.1f%%\n",u/t*100
    }' /proc/meminfo

    echo
    echo "========== STORAGE =========="
    df -h /data 2>/dev/null | awk 'NR==2 {
        print "Total    : "$2
        print "Used     : "$3
        print "Available: "$4
        print "Usage    : "$5
    }'

    echo
    echo "========== BATTERY =========="
    if command -v termux-battery-status >/dev/null 2>&1; then
        termux-battery-status 2>/dev/null
    else
        echo "Termux:API unavailable"
    fi

    echo
    echo "========== TEMPERATURE =========="
    found=0
    for f in /sys/class/thermal/thermal_zone*/temp; do
        [ -r "$f" ] || continue
        temp=$(cat "$f" 2>/dev/null)
        [ -n "$temp" ] || continue
        name=$(cat "$(dirname "$f")/type" 2>/dev/null)
        awk -v n="$name" -v t="$temp" \
            'BEGIN {if(t>1000)t/=1000; printf "%s: %.1f C\n",n,t}'
        found=1
    done
    [ "$found" -eq 0 ] && echo "Unavailable"

    echo
    echo "========== NETWORK =========="
    awk '
    NR>2 && $1 !~ /lo:/ {
        gsub(":", "", $1)
        rx += $2
        tx += $10
    }
    END {
        printf "Received   : %.2f MB\n",rx/1048576
        printf "Transmitted: %.2f MB\n",tx/1048576
    }' /proc/net/dev

    pause
}

benchmark() {
    clear
    echo "========== CPU BENCHMARK =========="
    echo "1. Single-core"
    echo "2. Multi-core"
    echo "3. Both"
    echo "0. Back"
    read -rp "Select: " mode
    [ "$mode" = "0" ] && return

    read -rp "Duration (seconds, default 15): " duration
    duration=${duration:-15}

    max=$(cpu_count)
    read -rp "Workers (1-$max, default $max): " workers
    workers=${workers:-$max}

    if ! [[ "$duration" =~ ^[0-9]+$ ]] || [ "$duration" -lt 1 ] || [ "$duration" -gt 300 ]; then
        echo "Invalid duration"
        pause
        return
    fi

    if ! [[ "$workers" =~ ^[0-9]+$ ]] || [ "$workers" -lt 1 ] || [ "$workers" -gt "$max" ]; then
        echo "Invalid workers"
        pause
        return
    fi

    if ! command -v python >/dev/null 2>&1; then
        echo "Python not found. Install with: pkg install python"
        pause
        return
    fi

    DURATION="$duration" WORKERS="$workers" MODE="$mode" python - <<'PY'
import os
import time
import multiprocessing as mp

duration = int(os.environ["DURATION"])
workers = int(os.environ["WORKERS"])
mode = os.environ["MODE"]

def work(seconds, queue):
    end = time.perf_counter() + seconds
    x = 123456789
    count = 0
    while time.perf_counter() < end:
        x = (x * 1103515245 + 12345) & 0x7fffffff
        count += 1
    queue.put(count)

def run_test(n, label):
    queue = mp.Queue()
    processes = []
    start = time.perf_counter()

    for _ in range(n):
        p = mp.Process(target=work, args=(duration, queue))
        p.start()
        processes.append(p)

    total = 0
    for p in processes:
        p.join()

    elapsed = time.perf_counter() - start

    while not queue.empty():
        total += queue.get()

    speed = total / elapsed if elapsed else 0

    print("\n" + label)
    print("Workers    :", n)
    print("Iterations :", f"{total:,}")
    print("Time       :", f"{elapsed:.2f}s")
    print("Speed      :", f"{speed:,.0f} iter/s")
    return speed

single = None
multi = None

print("Running benchmark...")

if mode in ("1", "3"):
    single = run_test(1, "SINGLE-CORE TEST")

if mode in ("2", "3"):
    multi = run_test(workers, "MULTI-CORE TEST")

if single and multi:
    print("\n========== RESULTS ==========")
    print("Single-Core :", f"{single:,.0f} iter/s")
    print("Multi-Core  :", f"{multi:,.0f} iter/s")
    print("Multi/Single:", f"{multi/single:.2f}x")

print("\nBenchmark completed.")
print("Python benchmark, not Geekbench.")
PY

    pause
}

expand_cpu() {
    clear
    echo "========== CPU EXPANSION =========="
    echo "Current top-app CPUSET:"
    cat /dev/cpuset/top-app/cpuset.cpus 2>/dev/null
    echo
    echo "Available CPUs:"
    cat /sys/devices/system/cpu/online 2>/dev/null
    echo

    read -rp "Expand top-app to all online CPUs? (y/n): " confirm
    [ "$confirm" != "y" ] && return

    cpus=$(cat /sys/devices/system/cpu/online 2>/dev/null)

    if [ -z "$cpus" ]; then
        echo "Cannot detect online CPUs"
        pause
        return
    fi

    su -c "
        echo '$cpus' > /dev/cpuset/top-app/cpuset.cpus
        echo 'CPUSET:'
        cat /dev/cpuset/top-app/cpuset.cpus
        echo 'EFFECTIVE:'
        cat /dev/cpuset/top-app/cpuset.effective_cpus
    "

    echo
    echo "Process affinity:"
    grep Cpus_allowed_list /proc/self/status

    pause
}

while true; do
    clear
    echo "================================"
    echo "          MINGDZ TOOL"
    echo "================================"
    echo "1. Xem thong so"
    echo "2. Test CPU"
    echo "3. Mo rong CPU"
    echo "0. Thoat"
    echo "================================"
    read -rp "Lua chon: " choice

    case "$choice" in
        1) show_specs ;;
        2) benchmark ;;
        3) expand_cpu ;;
        0) exit 0 ;;
        *) echo "Lua chon khong hop le"; sleep 1 ;;
    esac
done
