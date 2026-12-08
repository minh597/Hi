
#!/data/data/com.termux/files/usr/bin/bash
# ==========================================
# CPU HEALTH CHECK PRO
# Android / Termux | Root optional
# ==========================================

VERSION="2.0"
APP="CPU HEALTH CHECK PRO"

# Colors
R='\033[0;31m'
G='\033[0;32m'
Y='\033[1;33m'
C='\033[0;36m'
W='\033[1;37m'
N='\033[0m'

clear

# Check Termux
if [ ! -d "/data/data/com.termux" ]; then
    echo "This script is designed for Termux."
    exit 1
fi

# Auto install Python
if ! command -v python3 >/dev/null 2>&1; then
    echo "Installing Python..."
    pkg update -y
    pkg install python -y
fi

if ! command -v python3 >/dev/null 2>&1; then
    echo "Python installation failed."
    exit 1
fi

# Python benchmark engine
run_test() {
python3 - "$1" "$2" <<'PY'
import os
import sys
import time
import glob
import multiprocessing as mp
import statistics
import platform
import subprocess

mode = sys.argv[1]
duration = int(sys.argv[2]) if len(sys.argv) > 2 else 10

def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except:
        return ""

def cpu_info():
    print("\n========== DEVICE INFORMATION ==========")
    print("Device       :", read("/sys/devices/soc0/machine") or
          subprocess.getoutput("getprop ro.product.model"))
    print("SoC          :", subprocess.getoutput("getprop ro.soc.model") or
          subprocess.getoutput("getprop ro.hardware"))
    print("Architecture :", platform.machine())
    print("Processor    :", os.cpu_count())
    print("Python       :", platform.python_version())
    print("Kernel       :", platform.release())
    print("Root         :", "YES" if os.geteuid() == 0 else "NO")

    print("\n========== CPU FREQUENCY ==========")
    for path in sorted(glob.glob(
        "/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq"
    )):
        name = path.split("/")[-2]
        freq = read(path)
        if freq.isdigit():
            print(f"{name:8}: {int(freq)/1000:.0f} MHz")

    print("\n========== CPU LIMITS ==========")
    for path in sorted(glob.glob(
        "/sys/devices/system/cpu/cpu[0-9]*/cpufreq/cpuinfo_max_freq"
    )):
        name = path.split("/")[-2]
        value = read(path)
        if value.isdigit():
            print(f"{name:8}: Max {int(value)/1000:.0f} MHz")

    print("\n========== THERMAL SENSORS ==========")
    found = False
    for path in glob.glob("/sys/class/thermal/thermal_zone*"):
        temp = read(path + "/temp")
        typ = read(path + "/type")
        if temp.lstrip("-").isdigit():
            value = int(temp)
            if abs(value) > 1000:
                value /= 1000
            print(f"{typ or path.split('/')[-1]:20}: {value:.1f} C")
            found = True
    if not found:
        print("Thermal information unavailable.")

    print("\n========== MEMORY ==========")
    for line in read("/proc/meminfo").splitlines():
        if line.startswith(("MemTotal:", "MemAvailable:")):
            print(line)

    print("\n========== CPU GOVERNOR ==========")
    for path in sorted(glob.glob(
        "/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_governor"
    )):
        print(path.split("/")[-3], ":", read(path))
    
    print("========================================")

def workload(seconds):
    count = 0
    end = time.perf_counter() + seconds
    x = 123456789
    while time.perf_counter() < end:
        x = (x * 1103515245 + 12345) & 0x7fffffff
        count += 1
    return count

def worker(seconds, output):
    output.put(workload(seconds))

def temperatures():
    values = []
    for path in glob.glob("/sys/class/thermal/thermal_zone*/temp"):
        value = read(path)
        if value.lstrip("-").isdigit():
            value = int(value)
            if abs(value) > 1000:
                value /= 1000
            if -20 < value < 150:
                values.append(value)
    return values

def frequencies():
    values = []
    for path in glob.glob(
        "/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq"
    ):
        value = read(path)
        if value.isdigit():
            values.append(int(value)/1000)
    return values

def monitor(seconds):
    samples = []
    start = time.time()
    while time.time() - start < seconds:
        t = temperatures()
        f = frequencies()
        if t:
            samples.append(("TEMP", max(t)))
        if f:
            samples.append(("FREQ", sum(f)/len(f)))
        time.sleep(1)
    return samples

def benchmark(kind, seconds):
    cores = os.cpu_count() or 1
    print(f"\n========== {kind.upper()} BENCHMARK ==========")
    print(f"Duration : {seconds} seconds")
    print(f"CPU cores: {cores}")

    if kind == "single":
        start = time.perf_counter()
        count = workload(seconds)
        elapsed = time.perf_counter() - start
        speed = count / elapsed
        print(f"\nIterations : {count:,}")
        print(f"Time       : {elapsed:.2f}s")
        print(f"Speed      : {speed:,.0f} iter/s")
        return speed

    ctx = mp.get_context("fork")
    output = ctx.Queue()
    processes = [
        ctx.Process(target=worker, args=(seconds, output))
        for _ in range(cores)
    ]

    start = time.perf_counter()
    for p in processes:
        p.start()

    samples = []
    while any(p.is_alive() for p in processes):
        t = temperatures()
        f = frequencies()
        if t:
            samples.append(("TEMP", max(t)))
        if f:
            samples.append(("FREQ", sum(f)/len(f)))
        time.sleep(1)

    for p in processes:
        p.join()

    elapsed = time.perf_counter() - start
    results = []
    while not output.empty():
        results.append(output.get())

    total = sum(results)
    speed = total / elapsed if elapsed else 0

    print(f"\nWorkers    : {cores}")
    print(f"Iterations : {total:,}")
    print(f"Time       : {elapsed:.2f}s")
    print(f"Speed      : {speed:,.0f} iter/s")

    if samples:
        temps = [v for k, v in samples if k == "TEMP"]
        freqs = [v for k, v in samples if k == "FREQ"]
        if temps:
            print(f"Max temp   : {max(temps):.1f} C")
        if freqs:
            print(f"Avg freq   : {statistics.mean(freqs):.0f} MHz")

    return speed

def full_test():
    cpu_info()
    print("\nStarting benchmark...")
    single = benchmark("single", duration)
    multi = benchmark("multi", duration)

    print("\n========== FINAL RESULTS ==========")
    print(f"Single-core : {single:,.0f} iter/s")
    print(f"Multi-core  : {multi:,.0f} iter/s")
    if single:
        ratio = multi / single
        print(f"Multi/Single: {ratio:.2f}x")

    temps = temperatures()
    if temps:
        highest = max(temps)
        print(f"Temperature : {highest:.1f} C")
        if highest >= 85:
            print("Thermal     : HIGH")
        elif highest >= 70:
            print("Thermal     : WARM")
        else:
            print("Thermal     : NORMAL / LOW")
    else:
        print("Thermal     : UNKNOWN")

    print("\nNote: Results depend on cooling, power mode,")
    print("Android restrictions and background activity.")
    print("This is not a hardware lifespan test.")

if mode == "info":
    cpu_info()
elif mode == "single":
    benchmark("single", duration)
elif mode == "multi":
    benchmark("multi", duration)
elif mode == "full":
    full_test()
elif mode == "stress":
    print("Stress test running...")
    benchmark("multi", duration)
    print("Stress test finished.")
PY
}

save_report() {
    FILE="$HOME/cpu_report_$(date +%Y%m%d_%H%M%S).txt"
    {
        echo "$APP v$VERSION"
        echo "Date: $(date)"
        echo "Device: $(getprop ro.product.model)"
        echo "SoC: $(getprop ro.soc.model)"
        echo "CPU: $(nproc)"
        echo "Architecture: $(uname -m)"
        echo ""
        run_test full 15
    } 2>&1 | tee "$FILE"

    echo ""
    echo "Report saved: $FILE"
}

while true; do
    clear
    echo -e "${C}========================================${N}"
    echo -e "${W}          $APP v$VERSION${N}"
    echo -e "${C}========================================${N}"
    echo ""
    echo -e "${G}[1]${N} Device information"
    echo -e "${G}[2]${N} Single-core benchmark"
    echo -e "${G}[3]${N} Multi-core benchmark"
    echo -e "${G}[4]${N} Full CPU health check"
    echo -e "${G}[5]${N} Stress test"
    echo -e "${G}[6]${N} Save full report"
    echo -e "${G}[0]${N} Exit"
    echo ""
    read -rp "Select: " choice

    case "$choice" in
        1)
            run_test info 10
            ;;
        2|3|4|5)
            read -rp "Duration (seconds, 10-120): " duration
            [[ "$duration" =~ ^[0-9]+$ ]] || duration=15
            (( duration < 10 )) && duration=10
            (( duration > 120 )) && duration=120

            case "$choice" in
                2) run_test single "$duration" ;;
                3) run_test multi "$duration" ;;
                4) run_test full "$duration" ;;
                5) run_test stress "$duration" ;;
            esac
            ;;
        6)
            save_report
            ;;
        0)
            echo "Exiting..."
            exit 0
            ;;
        *)
            echo "Invalid option."
            ;;
    esac

    echo ""
    read -rp "Press Enter to continue..."
done
