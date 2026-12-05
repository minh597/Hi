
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
    echo "===================================="
    echo "          DEVICE INFORMATION"
    echo "===================================="

    echo "Model       : $(getprop ro.product.model)"
    echo "Device      : $(getprop ro.product.device)"
    echo "SoC         : $(getprop ro.board.platform)"
    echo "Architecture: $(uname -m)"
    echo "Android     : $(getprop ro.build.version.release)"
    echo "Kernel      : $(uname -r)"
    echo "Uptime      : $(uptime -p 2>/dev/null)"

    echo
    echo "========== CPU =========="
    echo "Logical CPUs: $(getconf _NPROCESSORS_ONLN 2>/dev/null)"
    grep Cpus_allowed_list /proc/self/status

    for f in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq; do
        [ -r "$f" ] || continue
        cpu=$(echo "$f" | sed -E 's/.*cpu([0-9]+).*/\1/')
        freq=$(cat "$f" 2>/dev/null)
        [ -n "$freq" ] && echo "CPU$cpu: $((freq / 1000)) MHz"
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
        name=$(cat "$(dirname "$f")/type" 2>/dev/null)

        [ -n "$temp" ] || continue

        awk -v n="$name" -v t="$temp" \
            'BEGIN {
                if(t>1000)t/=1000
                printf "%s: %.1f C\n",n,t
            }'

        found=1
    done

    [ "$found" -eq 0 ] && echo "Unavailable"

    echo
    echo "========== NETWORK =========="

    awk '
    NR>2 && $1 !~ /lo:/ {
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

    echo "===================================="
    echo "          CPU BENCHMARK V1"
    echo "===================================="

    if ! command -v python >/dev/null 2>&1; then
        echo "Python not found."
        pause
        return
    fi

    read -rp "Test duration (5-30 seconds): " duration

    if ! [[ "$duration" =~ ^[0-9]+$ ]]; then
        duration=5
    fi

    if [ "$duration" -lt 5 ]; then
        duration=5
    elif [ "$duration" -gt 30 ]; then
        duration=30
    fi

    echo
    echo "Test duration: ${duration}s"
    echo

    DURATION="$duration" python - <<'PY'
import os
import sys
import time
import subprocess
import platform

MASK = (1 << 64) - 1
DURATION = int(os.environ["DURATION"])

try:
    CORES = len(os.sched_getaffinity(0))
except (AttributeError, OSError):
    CORES = os.cpu_count() or 1

CORES = max(1, CORES)

def format_num(n):
    return f"{n:,}"

def workload(seconds):
    x = 123456789
    count = 0
    start = time.perf_counter()
    end = start + seconds

    while time.perf_counter() < end:
        x = (x * 6364136223846793005 + 1442695040888963407) & MASK
        count += 1

    return count, time.perf_counter() - start

def run_single():
    print("[1] SINGLE-CORE TEST")
    print("Running...", flush=True)

    count, elapsed = workload(DURATION)
    score = count / elapsed

    print("Iterations :", format_num(count))
    print("Time       :", f"{elapsed:.2f}s")
    print("Speed      :", format_num(int(score)), "iter/s")

    return score

def run_multi():
    print("\n[2] MULTI-CORE TEST")
    print("Workers    :", CORES)
    print("Running...", flush=True)

    worker_code = r'''
import time
MASK = (1 << 64) - 1
seconds = int(__import__("sys").argv[1])
x = 123456789
count = 0
end = time.perf_counter() + seconds

while time.perf_counter() < end:
    x = (x * 6364136223846793005 + 1442695040888963407) & MASK
    count += 1

print(count)
'''

    processes = []
    start = time.perf_counter()

    try:
        for _ in range(CORES):
            p = subprocess.Popen(
                [sys.executable, "-c", worker_code, str(DURATION)],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True
            )
            processes.append(p)

        total = 0

        for p in processes:
            output, _ = p.communicate()

            if p.returncode != 0 or not output.strip().isdigit():
                raise RuntimeError("A benchmark worker failed")

            total += int(output.strip())

    except Exception as e:
        for p in processes:
            if p.poll() is None:
                p.kill()
                p.wait()
        print("Benchmark error:", e)
        return None

    elapsed = time.perf_counter() - start
    score = total / elapsed

    print("Iterations :", format_num(total))
    print("Time       :", f"{elapsed:.2f}s")
    print("Speed      :", format_num(int(score)), "iter/s")

    return score

print("====================================")
print("       CPU BENCHMARK V1")
print("====================================")
print("Device       :", platform.machine())
print("Python       :", platform.python_version())
print("Available CPU:", CORES)
print("Duration     :", DURATION, "seconds")
print()

single_score = run_single()
multi_score = run_multi()

if multi_score is not None:
    print("\n====================================")
    print("           RESULTS")
    print("====================================")
    print("Single-Core :", f"{single_score:,.0f} iter/s")
    print("Multi-Core  :", f"{multi_score:,.0f} iter/s")
    print("Multi/Single:", f"{multi_score/single_score:.2f}x")
    print("====================================")

print("\nBenchmark completed.")
print("Note: Python benchmark, not Geekbench score.")
PY

    pause
}

expand_cpu() {
    clear

    echo "===================================="
    echo "           CPU EXPANSION"
    echo "===================================="

    echo "Current CPUSET:"
    cat /dev/cpuset/top-app/cpuset.cpus 2>/dev/null

    echo
    echo "Online CPUs:"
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
        echo '$cpus' > /dev/cpuset/top-app/cpuset.cpus &&
        echo 'CPUSET:'
        cat /dev/cpuset/top-app/cpuset.cpus
        echo 'EFFECTIVE:'
        cat /dev/cpuset/top-app/cpuset.effective_cpus
    "

    echo
    echo "Current process affinity:"
    grep Cpus_allowed_list /proc/self/status

    pause
}

while true; do
    clear

    echo "===================================="
    echo "              MINGDZ"
    echo "===================================="
    echo "1. Xem thong so"
    echo "2. Test CPU"
    echo "3. Mo rong CPU"
    echo "0. Thoat"
    echo "===================================="

    read -rp "Lua chon: " choice

    case "$choice" in
        1) show_specs ;;
        2) benchmark ;;
        3) expand_cpu ;;
        0) exit 0 ;;
        *) echo "Lua chon khong hop le"; sleep 1 ;;
    esac
done
