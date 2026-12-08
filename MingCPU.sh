#!/data/data/com.termux/files/usr/bin/bash

VERSION="4.0"
APP="MING CPU BOOSTER PRO"
UPDATE_URL="https://raw.githubusercontent.com/minh597/Hi/main/MingCPU.sh"
STATE="$HOME/.mingcpu"
CONF="$STATE/config"
LOG="$STATE/log.txt"
RAM_PID="$STATE/ram.pid"
GUARD_PID="$STATE/guard.pid"
MODE_FILE="$STATE/mode"
mkdir -p "$STATE"

R='\033[0;31m'; G='\033[0;32m'; Y='\033[1;33m'
C='\033[0;36m'; W='\033[1;37m'; N='\033[0m'

TAP_INT=60
RAM_INT=300
PKG=""
WD_INT=60
MIN_BAT=15
MAX_TEMP=45
CPU_LIMIT=85
BOOST=2
DIM=1
TAP_X=0
TAP_Y=0
[ -f "$CONF" ] && . "$CONF"

save_conf() {
    cat > "$CONF" <<EOF
TAP_INT=$TAP_INT
RAM_INT=$RAM_INT
PKG="$PKG"
WD_INT=$WD_INT
MIN_BAT=$MIN_BAT
MAX_TEMP=$MAX_TEMP
CPU_LIMIT=$CPU_LIMIT
BOOST=$BOOST
DIM=$DIM
TAP_X=$TAP_X
TAP_Y=$TAP_Y
EOF
}

log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }

if [ ! -d "/data/data/com.termux" ]; then
    echo "This script is designed for Termux."
    exit 1
fi

if [ -f "$0" ] && [ "$(readlink -f "$0")" != "$STATE/ming.sh" ]; then
    cp "$0" "$STATE/ming.sh" 2>/dev/null
    chmod +x "$STATE/ming.sh" 2>/dev/null
fi
SELF="$STATE/ming.sh"
[ -f "$SELF" ] || SELF="$(readlink -f "$0")"

if [ -n "$PREFIX" ] && [ ! -x "$PREFIX/bin/ming" ]; then
    printf '#!%s/bin/sh\nexec bash "%s" "$@"\n' "$PREFIX" "$SELF" > "$PREFIX/bin/ming" 2>/dev/null
    chmod +x "$PREFIX/bin/ming" 2>/dev/null
fi

deps_install() {
    local miss=""
    command -v python3 >/dev/null 2>&1 || miss="$miss python"
    command -v timeout >/dev/null 2>&1 || miss="$miss coreutils"
    command -v awk >/dev/null 2>&1 || miss="$miss gawk"
    command -v curl >/dev/null 2>&1 || miss="$miss curl"
    command -v grep >/dev/null 2>&1 || miss="$miss grep"
    command -v top >/dev/null 2>&1 || miss="$miss procps"
    command -v setsid >/dev/null 2>&1 || miss="$miss util-linux"
    command -v termux-battery-status >/dev/null 2>&1 || miss="$miss termux-api"
    if [ -n "$miss" ]; then
        echo -e "${Y}Installing requirements:${N}$miss"
        yes | pkg update -y >/dev/null 2>&1
        yes | pkg install -y $miss
    fi
    if ! command -v python3 >/dev/null 2>&1; then
        echo "Python installation failed."
        exit 1
    fi
}

case "$1" in
    --*) ;;
    *) deps_install ;;
esac

IS_ROOT=0
if command -v su >/dev/null 2>&1; then
    if [ "$(timeout 10 su -c id -u 2>/dev/null)" = "0" ]; then IS_ROOT=1; fi
fi

rx() {
    if [ "$IS_ROOT" = "1" ]; then su -c "$*" 2>/dev/null
    else sh -c "$*" 2>/dev/null; fi
}

rop() {
    [ "$IS_ROOT" = "1" ] || return 1
    su -c "STATE=$STATE sh $STATE/root_ops.sh $1" >/dev/null 2>&1
}

cat > "$STATE/root_ops.sh" <<'ROOTOPS'
B="$STATE/oc_backup.txt"
SV="$STATE/oc_services.txt"

put() {
    [ -e "$1" ] || return 1
    grep -q "^$1 " "$B" 2>/dev/null || echo "$1 $(cat "$1" 2>/dev/null)" >> "$B"
    chmod 644 "$1" 2>/dev/null
    echo "$2" > "$1" 2>/dev/null
}

hi() {
    echo "$@" | tr ' ' '\n' | grep -E '^[0-9]+$' | sort -n | tail -n 1
}

pols() {
    L="$(ls -d /sys/devices/system/cpu/cpufreq/policy* 2>/dev/null)"
    [ -n "$L" ] || L="$(ls -d /sys/devices/system/cpu/cpu[0-9]*/cpufreq 2>/dev/null)"
    echo "$L"
}

boost_on() {
    touch "$B"
    for p in $(pols); do
        put $p/scaling_governor performance
    done
    for c in /sys/devices/system/cpu/cpu[0-9]*; do
        put $c/online 1
    done
    for f in /sys/devices/system/cpu/cpu[0-9]*/core_ctl/enable; do
        put $f 0
    done
    put /proc/sys/kernel/sched_boost 1
    cmd power set-fixed-performance-mode-enabled true >/dev/null 2>&1
}

oc_on() {
    boost_on
    for p in $(pols); do
        m="$(hi $(cat $p/cpuinfo_max_freq 2>/dev/null) $(cat $p/scaling_available_frequencies 2>/dev/null) $(cat $p/scaling_boost_frequencies 2>/dev/null))"
        [ -n "$m" ] || continue
        put $p/scaling_max_freq $m
        put $p/scaling_min_freq $m
    done
    put /sys/devices/system/cpu/cpufreq/boost 1
    put /sys/devices/system/cpu/cpu0/cpufreq/boost 1
    put /proc/sys/kernel/sched_energy_aware 0
    for d in /sys/class/devfreq/*; do
        case "$d" in
            *gpu*|*mali*|*kgsl*|*ddr*|*llcc*|*cpubw*|*l3*|*bus*|*bw*) ;;
            *) continue ;;
        esac
        m="$(hi $(cat $d/available_frequencies 2>/dev/null))"
        [ -n "$m" ] || continue
        put $d/max_freq $m
        put $d/min_freq $m
    done
    g=/sys/class/kgsl/kgsl-3d0
    for f in force_clk_on force_bus_on force_rail_on force_no_nap; do
        put $g/$f 1
    done
    put $g/max_pwrlevel 0
    put $g/min_pwrlevel 0
    for z in /sys/class/thermal/thermal_zone*/mode; do
        put $z disabled
    done
    touch "$SV"
    for s in thermal-engine thermald mi_thermald vendor.thermal-engine; do
        if [ "$(getprop init.svc.$s)" = running ]; then
            grep -qx "$s" "$SV" 2>/dev/null || echo "$s" >> "$SV"
            stop $s
        fi
    done
    cmd thermalservice override-status 0 >/dev/null 2>&1
}

off() {
    if [ -f "$B" ]; then
        while read p v; do
            case "$p" in
                *min_freq|*min_pwrlevel) [ -n "$v" ] && echo "$v" > "$p" 2>/dev/null ;;
            esac
        done < "$B"
        while read p v; do
            case "$p" in
                *min_freq|*min_pwrlevel) ;;
                *) [ -n "$v" ] && echo "$v" > "$p" 2>/dev/null ;;
            esac
        done < "$B"
        rm -f "$B"
    fi
    if [ -f "$SV" ]; then
        while read s; do
            [ -n "$s" ] && start "$s"
        done < "$SV"
        rm -f "$SV"
    fi
    cmd thermalservice reset >/dev/null 2>&1
    cmd power set-fixed-performance-mode-enabled false >/dev/null 2>&1
}

case "$1" in
    boost_on) boost_on ;;
    oc_on) oc_on ;;
    off) off ;;
esac
ROOTOPS

notify() {
    command -v termux-notification >/dev/null 2>&1 && \
        timeout 5 termux-notification --title "$APP" --content "$1" >/dev/null 2>&1
}

BJ=""
LVL=""; BTMP=""; SOC=""

batt_refresh() { BJ="$(timeout 6 termux-battery-status 2>/dev/null)"; }

batt_level() {
    local v
    v="$(echo "$BJ" | grep -o '"percentage": *[0-9]*' | grep -o '[0-9]*$')"
    [ -z "$v" ] && v="$(rx "cat /sys/class/power_supply/battery/capacity")"
    echo "$v"
}

batt_charging() {
    local s
    s="$(echo "$BJ" | grep -o '"status": *"[A-Z_]*"')"
    [ -z "$s" ] && s="$(rx "cat /sys/class/power_supply/battery/status")"
    case "$s" in
        *DISCHARGING*|*Discharging*|*NOT_CHARGING*|*Not*) return 1 ;;
        *CHARGING*|*Charging*|*FULL*|*Full*) return 0 ;;
    esac
    return 1
}

batt_temp() {
    local v
    v="$(echo "$BJ" | grep -o '"temperature": *[0-9.]*' | grep -o '[0-9.]*$')"
    if [ -z "$v" ]; then
        v="$(rx "cat /sys/class/power_supply/battery/temp")"
        [ -n "$v" ] && v="$(awk -v t="$v" 'BEGIN{printf "%.1f", t/10}')"
    fi
    echo "$v"
}

max_temp() {
    rx 'cat /sys/class/thermal/thermal_zone*/temp' | awk 'BEGIN{m=-1}{v=$1+0; if(v>1000||v<-1000)v/=1000; if(v>m&&v<150)m=v}END{if(m>=0)printf "%.1f",m}'
}

mem_avail() { awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo; }
mem_total() { awk '/MemTotal/{print int($2/1024)}' /proc/meminfo; }

run_test() {
MING_ROOT="$IS_ROOT" python3 - "$1" "$2" <<'PY'
import os, sys, time, glob, shlex, json, shutil, statistics, platform, subprocess
import multiprocessing as mp

mode = sys.argv[1]
duration = int(sys.argv[2]) if len(sys.argv) > 2 else 10
ROOT = os.environ.get("MING_ROOT") == "1"
CPU = "/sys/devices/system/cpu"

def sh(cmd, timeout=20, root=True):
    if ROOT and root:
        cmd = "su -c " + shlex.quote(cmd)
    try:
        return subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=timeout).stdout.strip()
    except Exception:
        return ""

def prop(name):
    return subprocess.getoutput("getprop " + name).strip()

def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except Exception:
        return sh("cat " + shlex.quote(path) + " 2>/dev/null") if ROOT else ""

def table(pattern):
    cmd = 'for f in %s; do [ -r "$f" ] && echo "$f $(cat "$f" 2>/dev/null)"; done' % pattern
    rows = []
    for line in sh(cmd).splitlines():
        parts = line.split(None, 1)
        if len(parts) == 2:
            rows.append((parts[0], parts[1].strip()))
    return rows

def freqs(kind):
    out = {}
    for p, v in table(CPU + "/cpu[0-9]*/cpufreq/" + kind):
        if v.isdigit():
            out[p.split("/")[-3]] = int(v) / 1000
    return out

def temp_rows():
    cmd = 'for z in /sys/class/thermal/thermal_zone*; do echo "$(cat $z/type 2>/dev/null)|$(cat $z/temp 2>/dev/null)"; done'
    out = []
    for line in sh(cmd).splitlines():
        name, _, val = line.partition("|")
        try:
            t = float(val)
        except ValueError:
            continue
        if abs(t) > 1000:
            t /= 1000
        if -20 < t < 150:
            out.append((name or "zone", t))
    return out

def temperatures():
    return [t for _, t in temp_rows()]

def cpu_key(name):
    try:
        return int(name[3:])
    except ValueError:
        return 0

def meminfo():
    mi = {}
    for line in read("/proc/meminfo").splitlines():
        k, _, v = line.partition(":")
        parts = v.split()
        if parts:
            mi[k] = int(parts[0])
    return mi

def battery():
    raw = sh("timeout 6 termux-battery-status", 10, root=False)
    try:
        return json.loads(raw)
    except Exception:
        return None

def cpu_info():
    print("\n========== DEVICE INFORMATION ==========")
    print("Device       :", prop("ro.product.brand"), prop("ro.product.model"))
    print("SoC          :", prop("ro.soc.model") or prop("ro.board.platform") or prop("ro.hardware"))
    print("Android      :", prop("ro.build.version.release"), "(SDK " + prop("ro.build.version.sdk") + ")")
    print("Patch        :", prop("ro.build.version.security_patch"))
    print("Architecture :", platform.machine())
    print("Cores        :", os.cpu_count())
    print("Python       :", platform.python_version())
    print("Kernel       :", platform.release())
    print("Root         :", "YES" if ROOT else "NO")
    up = read("/proc/uptime").split()
    if up:
        print(f"Uptime       : {float(up[0]) / 3600:.1f} h")

    cur = freqs("scaling_cur_freq")
    mn = freqs("scaling_min_freq")
    mx = freqs("scaling_max_freq")
    hw = freqs("cpuinfo_max_freq")
    gov = {p.split("/")[-3]: v for p, v in table(CPU + "/cpu[0-9]*/cpufreq/scaling_governor")}
    print("\n========== CPU FREQUENCY ==========")
    if cur:
        for n in sorted(cur, key=cpu_key):
            print(f"{n:6}: {cur[n]:5.0f} MHz | min {mn.get(n, 0):5.0f} | max {mx.get(n, 0):5.0f} | hw {hw.get(n, 0):5.0f} | {gov.get(n, '?')}")
    else:
        print("Frequency information unavailable (root needed).")

    avail = table(CPU + "/cpufreq/policy*/scaling_available_frequencies")
    if avail:
        print("\n========== FREQUENCY TABLES ==========")
        for p, v in avail:
            f = [int(x) / 1000 for x in v.split() if x.isdigit()]
            if f:
                print(f"{p.split('/')[-2]:8}: {len(f)} steps, {min(f):.0f} - {max(f):.0f} MHz")
    govs = table(CPU + "/cpu0/cpufreq/scaling_available_governors")
    if govs:
        print("Governors    :", govs[0][1])

    print("\n========== THERMAL SENSORS ==========")
    rows = temp_rows()
    for n, t in rows:
        print(f"{n[:24]:24}: {t:.1f} C")
    if not rows:
        print("Thermal information unavailable.")

    print("\n========== MEMORY ==========")
    mi = meminfo()
    for k in ("MemTotal", "MemAvailable", "SwapTotal", "SwapFree"):
        if k in mi:
            print(f"{k:13}: {mi[k] // 1024} MB")

    print("\n========== GPU ==========")
    gpu = table("/sys/class/kgsl/kgsl-3d0/gpu_model /sys/class/kgsl/kgsl-3d0/gpuclk /sys/class/kgsl/kgsl-3d0/max_gpuclk /sys/class/kgsl/kgsl-3d0/gpu_busy_percentage")
    for p, v in gpu:
        print(f"{p.split('/')[-1]:20}: {v}")
    dev = table("/sys/class/devfreq/*/cur_freq")
    for p, v in dev:
        name = p.split("/")[-2]
        if any(x in name for x in ("gpu", "mali", "kgsl")):
            print(f"{name[:30]:30}: {v}")
    if not gpu and not dev:
        print("GPU information unavailable.")
    print("========================================")

def check():
    cpu_info()
    print("\n========== HEALTH CHECK ==========")
    score = 100

    def line(label, text, state):
        nonlocal score
        print(f"{label:15}: {text} [{state}]")
        score -= {"OK": 0, "WARN": 8, "BAD": 20, "N/A": 0}[state]

    t = temperatures()
    if t:
        m = max(t)
        line("Max temp", f"{m:.1f} C", "OK" if m < 60 else "WARN" if m < 75 else "BAD")
    else:
        line("Max temp", "unknown", "N/A")

    mx = freqs("scaling_max_freq")
    hw = freqs("cpuinfo_max_freq")
    if mx and hw:
        capped = [n for n in mx if n in hw and mx[n] < hw[n] * 0.95]
        line("Freq caps", "none" if not capped else "capped: " + ",".join(sorted(capped, key=cpu_key)), "OK" if not capped else "WARN")
    else:
        line("Freq caps", "unreadable", "N/A")

    mi = meminfo()
    tot = mi.get("MemTotal", 1)
    av = mi.get("MemAvailable", 0)
    pct = av * 100 / tot
    line("RAM free", f"{av // 1024}/{tot // 1024} MB ({pct:.0f}%)", "OK" if pct > 25 else "WARN" if pct > 10 else "BAD")

    st = mi.get("SwapTotal", 0)
    sf = mi.get("SwapFree", 0)
    if st:
        used = (st - sf) * 100 / st
        line("Swap/zram", f"{(st - sf) // 1024}/{st // 1024} MB ({used:.0f}%)", "OK" if used < 70 else "WARN")
    else:
        line("Swap/zram", "none", "OK")

    du = shutil.disk_usage(os.path.expanduser("~"))
    fp = du.free * 100 / du.total
    line("Storage free", f"{du.free / 2**30:.1f}/{du.total / 2**30:.1f} GB ({fp:.0f}%)", "OK" if fp > 15 else "WARN" if fp > 7 else "BAD")

    la = os.getloadavg()
    cores = os.cpu_count() or 1
    line("Load avg", f"{la[0]:.2f} {la[1]:.2f} {la[2]:.2f}", "OK" if la[0] < cores else "WARN")

    b = battery()
    if b:
        health = str(b.get("health", "?"))
        line("Battery health", health, "OK" if health == "GOOD" else "BAD")
        bt = b.get("temperature")
        if isinstance(bt, (int, float)):
            line("Battery temp", f"{bt:.1f} C", "OK" if bt < 40 else "WARN" if bt < 45 else "BAD")
        pc = b.get("percentage", 100)
        line("Battery level", f"{pc}% {b.get('status', '')}", "OK" if pc > 20 else "WARN")
    else:
        line("Battery", "Termux:API app not available", "N/A")

    print(f"\nHealth score : {max(score, 0)}/100")

    top = sh("top -b -n 1 -m 6 2>/dev/null | head -n 14")
    if top:
        print("\n========== TOP PROCESSES ==========")
        print(top)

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

def slice_worker(seconds, output):
    series = []
    x = 123456789
    for _ in range(seconds):
        count = 0
        end = time.perf_counter() + 1
        while time.perf_counter() < end:
            x = (x * 1103515245 + 12345) & 0x7fffffff
            count += 1
        series.append(count)
    output.put(series)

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
    procs = [ctx.Process(target=worker, args=(seconds, output)) for _ in range(cores)]
    start = time.perf_counter()
    for p in procs:
        p.start()

    temps = []
    fr = []
    while any(p.is_alive() for p in procs):
        t = temperatures()
        f = freqs("scaling_cur_freq")
        if t:
            temps.append(max(t))
        if f:
            fr.append(sum(f.values()) / len(f))
        time.sleep(1)

    results = []
    for _ in procs:
        try:
            results.append(output.get(timeout=5))
        except Exception:
            pass
    for p in procs:
        p.join()

    elapsed = time.perf_counter() - start
    total = sum(results)
    speed = total / elapsed if elapsed else 0
    print(f"\nWorkers    : {cores}")
    print(f"Iterations : {total:,}")
    print(f"Time       : {elapsed:.2f}s")
    print(f"Speed      : {speed:,.0f} iter/s")
    if temps:
        print(f"Max temp   : {max(temps):.1f} C")
    if fr:
        print(f"Avg freq   : {statistics.mean(fr):.0f} MHz")
    return speed

def stress(seconds):
    cores = os.cpu_count() or 1
    print("\n========== STRESS / THROTTLE TEST ==========")
    print(f"Duration : {seconds} seconds | Workers: {cores}")
    ctx = mp.get_context("fork")
    output = ctx.Queue()
    procs = [ctx.Process(target=slice_worker, args=(seconds, output)) for _ in range(cores)]
    for p in procs:
        p.start()

    temps = []
    fr = []
    while any(p.is_alive() for p in procs):
        t = temperatures()
        f = freqs("scaling_cur_freq")
        temps.append(max(t) if t else None)
        fr.append(sum(f.values()) / len(f) if f else None)
        time.sleep(1)

    series = []
    for _ in procs:
        try:
            series.append(output.get(timeout=5))
        except Exception:
            pass
    for p in procs:
        p.join()

    if not series:
        print("No data collected.")
        return

    total = [sum(s[i] for s in series if i < len(s)) for i in range(seconds)]
    step = max(1, seconds // 10)
    print(f"\n{'Sec':>4} {'iter/s':>14} {'Temp C':>8} {'Avg MHz':>9}")
    for i in range(0, seconds, step):
        j = min(i, len(temps) - 1) if temps else None
        tv = f"{temps[j]:.1f}" if j is not None and temps[j] is not None else "-"
        fv = f"{fr[j]:.0f}" if j is not None and fr[j] is not None else "-"
        print(f"{i + 1:>4} {total[i]:>14,} {tv:>8} {fv:>9}")

    n = max(1, seconds * 15 // 100)
    first = statistics.mean(total[:n])
    last = statistics.mean(total[-n:])
    drop = (first - last) / first * 100 if first else 0
    valid = [x for x in temps if x is not None]
    print(f"\nStart speed : {first:,.0f} iter/s")
    print(f"End speed   : {last:,.0f} iter/s")
    print(f"Perf drop   : {drop:.1f}%")
    if valid:
        print(f"Temp        : {valid[0]:.1f} -> {max(valid):.1f} C")
    if drop < 5:
        print("Throttling  : NONE (stable)")
    elif drop < 15:
        print("Throttling  : MILD")
    else:
        print("Throttling  : HEAVY")

def full_test():
    check()
    print("\nStarting benchmark...")
    single = benchmark("single", duration)
    multi = benchmark("multi", duration)
    print("\n========== FINAL RESULTS ==========")
    print(f"Single-core : {single:,.0f} iter/s")
    print(f"Multi-core  : {multi:,.0f} iter/s")
    if single:
        print(f"Multi/Single: {multi / single:.2f}x")
    temps = temperatures()
    if temps:
        highest = max(temps)
        print(f"Temperature : {highest:.1f} C")
        print("Thermal     :", "HIGH" if highest >= 85 else "WARM" if highest >= 70 else "NORMAL / LOW")
    print("\nResults depend on cooling, power mode and background activity.")

if mode == "info":
    cpu_info()
elif mode == "check":
    check()
elif mode == "single":
    benchmark("single", duration)
elif mode == "multi":
    benchmark("multi", duration)
elif mode == "full":
    full_test()
elif mode == "stress":
    stress(duration)
PY
}

cpu_mode() { cat "$MODE_FILE" 2>/dev/null || echo 0; }

guard_daemon() {
    local t
    while true; do
        sleep 5
        t="$(max_temp)"
        if [ -n "$t" ] && awk -v t="$t" -v m="$CPU_LIMIT" 'BEGIN{exit !(t>=m)}'; then
            rop off
            echo 0 > "$MODE_FILE"
            log "guard: ${t}C >= ${CPU_LIMIT}C, settings restored"
            notify "Overclock disabled: ${t}C"
            rm -f "$GUARD_PID"
            exit 0
        fi
    done
}

guard_start() {
    guard_stop
    if command -v setsid >/dev/null 2>&1; then
        setsid nohup bash "$SELF" --oc-guard >/dev/null 2>&1 &
    else
        nohup bash "$SELF" --oc-guard >/dev/null 2>&1 &
    fi
    echo $! > "$GUARD_PID"
}

guard_stop() {
    if [ -f "$GUARD_PID" ]; then
        kill "$(cat "$GUARD_PID")" 2>/dev/null
        rm -f "$GUARD_PID"
    fi
}

cpu_set() {
    case "$1" in
        0)
            rop off
            echo 0 > "$MODE_FILE"
            guard_stop
            ;;
        1)
            rop off
            command -v termux-wake-lock >/dev/null 2>&1 && termux-wake-lock
            rop boost_on
            echo 1 > "$MODE_FILE"
            guard_stop
            ;;
        2)
            rop off
            command -v termux-wake-lock >/dev/null 2>&1 && termux-wake-lock
            rop oc_on
            echo 2 > "$MODE_FILE"
            guard_start
            ;;
    esac
    log "cpu mode $1 (root=$IS_ROOT)"
}

cpu_status() {
    case "$(cpu_mode)" in
        2) echo -e "Mode: ${R}OVERCLOCK${N}" ;;
        1) echo -e "Mode: ${G}BOOST${N}" ;;
        *) echo -e "Mode: ${Y}STOCK${N}" ;;
    esac
    rx 'for c in /sys/devices/system/cpu/cpu[0-9]*; do echo "${c##*/}|$(cat $c/cpufreq/scaling_governor 2>/dev/null)|$(cat $c/cpufreq/scaling_cur_freq 2>/dev/null)|$(cat $c/cpufreq/scaling_max_freq 2>/dev/null)"; done' | \
        awk -F'|' 'NF>=4 && $3!="" {printf "%-6s %-12s %5d MHz (max %d)\n",$1,$2,$3/1000,$4/1000}'
    local t
    t="$(max_temp)"
    [ -n "$t" ] && echo "SoC temp: ${t} C (auto-restore at ${CPU_LIMIT} C)"
}

ram_clean() {
    local quiet="$1" before after
    before="$(mem_avail)"
    rx "sync"
    if [ "$IS_ROOT" = "1" ]; then
        rx "echo 3 > /proc/sys/vm/drop_caches"
        rx "echo 1 > /proc/sys/vm/compact_memory"
        rx "pm trim-caches 999G"
    fi
    rx "am kill-all"
    sleep 2
    after="$(mem_avail)"
    local msg="RAM free: ${before}MB -> ${after}MB (+$((after-before))MB) / total $(mem_total)MB"
    log "ram clean: $msg"
    [ "$quiet" = "quiet" ] || echo -e "${G}$msg${N}"
}

ram_daemon() {
    while true; do
        ram_clean quiet
        sleep "$1"
    done
}

ram_auto_start() {
    ram_auto_stop quiet
    if command -v setsid >/dev/null 2>&1; then
        setsid nohup bash "$SELF" --ram-daemon "$1" >/dev/null 2>&1 &
    else
        nohup bash "$SELF" --ram-daemon "$1" >/dev/null 2>&1 &
    fi
    echo $! > "$RAM_PID"
    log "ram auto started every ${1}s"
    [ "$2" = "quiet" ] || echo -e "${G}Auto RAM cleaner started: every ${1}s.${N}"
}

ram_auto_stop() {
    if [ -f "$RAM_PID" ]; then
        kill "$(cat "$RAM_PID")" 2>/dev/null
        rm -f "$RAM_PID"
        log "ram auto stopped"
        [ "$1" = "quiet" ] || echo -e "${G}Auto RAM cleaner stopped.${N}"
    else
        [ "$1" = "quiet" ] || echo "Auto RAM cleaner is not running."
    fi
}

ram_status() {
    echo "RAM: $(mem_avail)MB free / $(mem_total)MB"
    if [ -f "$RAM_PID" ] && kill -0 "$(cat "$RAM_PID")" 2>/dev/null; then
        echo -e "Auto cleaner: ${G}RUNNING${N}"
    else
        echo -e "Auto cleaner: ${R}STOPPED${N}"
    fi
}

SW=1080; SH=2400

screen_size_load() {
    local s
    s="$(rx "wm size" | grep -o '[0-9]*x[0-9]*' | tail -1)"
    if [ -n "$s" ]; then SW="${s%x*}"; SH="${s#*x}"; fi
}

anti_idle() {
    local x y x2
    x=$TAP_X; y=$TAP_Y
    [ "$x" -eq 0 ] && x=$((SW/2))
    [ "$y" -eq 0 ] && y=$((SH/2))
    x=$((x + RANDOM % 21 - 10)); y=$((y + RANDOM % 21 - 10))
    if [ $((RANDOM % 2)) -eq 0 ]; then
        rx "input tap $x $y"
    else
        x2=$((x + RANDOM % 41 - 20))
        rx "input swipe $x $y $x2 $y 200"
    fi
    log "anti-idle at $x,$y"
}

app_watchdog() {
    [ -z "$PKG" ] && return
    if [ -z "$(rx "pidof $PKG")" ]; then
        log "watchdog: $PKG not running, restarting"
        notify "$PKG was closed, restarting"
        rx "monkey -p $PKG -c android.intent.category.LAUNCHER 1" >/dev/null
    fi
}

guard_ok() {
    batt_refresh
    LVL="$(batt_level)"; BTMP="$(batt_temp)"; SOC="$(max_temp)"
    if [ -n "$LVL" ] && [ "$LVL" -le "$MIN_BAT" ] 2>/dev/null && ! batt_charging; then
        log "guard: battery ${LVL}%"
        notify "AFK stopped: battery ${LVL}%"
        echo -e "\n${R}Battery low (${LVL}%). Stopping.${N}"
        return 1
    fi
    if [ -n "$BTMP" ] && awk -v t="$BTMP" -v m="$MAX_TEMP" 'BEGIN{exit !(t>=m)}'; then
        log "guard: battery temp ${BTMP}C"
        notify "AFK stopped: battery ${BTMP}C"
        echo -e "\n${R}Battery too hot (${BTMP} C). Stopping.${N}"
        return 1
    fi
    if [ -n "$SOC" ] && awk -v t="$SOC" -v m="$CPU_LIMIT" 'BEGIN{exit !(t>=m)}'; then
        log "guard: soc temp ${SOC}C"
        notify "AFK stopped: SoC ${SOC}C"
        echo -e "\n${R}SoC too hot (${SOC} C). Stopping.${N}"
        return 1
    fi
    return 0
}

OLD_BRIGHT=""; OLD_BMODE=""

afk_setup() {
    command -v termux-wake-lock >/dev/null 2>&1 && termux-wake-lock
    case "$BOOST" in
        1) cpu_set 1 ;;
        2) cpu_set 2 ;;
    esac
    if [ "$IS_ROOT" = "1" ]; then
        screen_size_load
        rx "svc power stayon true"
        if [ "$DIM" = "1" ]; then
            OLD_BRIGHT="$(rx "settings get system screen_brightness")"
            OLD_BMODE="$(rx "settings get system screen_brightness_mode")"
            rx "settings put system screen_brightness_mode 0"
            rx "settings put system screen_brightness 1"
        fi
    fi
    batt_refresh
    LVL="$(batt_level)"; BTMP="$(batt_temp)"; SOC="$(max_temp)"
    [ "$RAM_INT" -gt 0 ] && ram_clean quiet
}

afk_cleanup() {
    trap - INT TERM
    echo -e "\n${Y}Restoring settings...${N}"
    [ "$(cpu_mode)" != "0" ] && cpu_set 0
    if [ "$IS_ROOT" = "1" ]; then
        rx "svc power stayon false"
        [ -n "$OLD_BMODE" ] && rx "settings put system screen_brightness_mode $OLD_BMODE"
        [ -n "$OLD_BRIGHT" ] && rx "settings put system screen_brightness $OLD_BRIGHT"
    fi
    command -v termux-wake-unlock >/dev/null 2>&1 && termux-wake-unlock
    log "AFK stopped"
    echo -e "${G}AFK Farm stopped.${N}"
}

afk_run() {
    clear
    echo -e "${C}=========== AFK FARM MODE ===========${N}"
    echo "CPU mode      : $BOOST (0=stock 1=boost 2=overclock)"
    echo "Anti-idle tap : every ${TAP_INT}s (0=off)"
    echo "RAM cleaner   : every ${RAM_INT}s (0=off)"
    echo "Watchdog      : ${PKG:-off} (every ${WD_INT}s)"
    echo "Stop if       : battery <= ${MIN_BAT}% | battery >= ${MAX_TEMP}C | SoC >= ${CPU_LIMIT}C"
    echo "Dim screen    : $DIM | Root: $IS_ROOT"
    [ "$IS_ROOT" = "1" ] || echo -e "${Y}No root: tap, watchdog, dim and overclock are unavailable.${N}"
    echo -e "${W}Press Ctrl+C to stop.${N}\n"
    log "AFK started"
    afk_setup
    trap 'afk_cleanup; return 0' INT TERM
    local t=0 start=$SECONDS el
    while true; do
        sleep 1; t=$((t+1))
        [ "$TAP_INT" -gt 0 ] && [ $((t % TAP_INT)) -eq 0 ] && anti_idle
        [ "$RAM_INT" -gt 0 ] && [ $((t % RAM_INT)) -eq 0 ] && ram_clean quiet
        [ -n "$PKG" ] && [ "$WD_INT" -gt 0 ] && [ $((t % WD_INT)) -eq 0 ] && app_watchdog
        if [ $((t % 30)) -eq 0 ]; then
            guard_ok || break
        fi
        if [ $((t % 5)) -eq 0 ]; then
            el=$((SECONDS-start))
            printf "\r${G}%02d:%02d:%02d${N} | RAM %sMB | Bat %s%% %sC | SoC %sC   " \
                $((el/3600)) $((el%3600/60)) $((el%60)) "$(mem_avail)" "$LVL" "$BTMP" "$SOC"
        fi
    done
    afk_cleanup
}

ask() {
    local cur="${!1}" val
    read -rp "$2 [$cur]: " val
    [ -n "$val" ] && printf -v "$1" '%s' "$val"
}

num() {
    [[ "${!1}" =~ ^[0-9]+$ ]] || { echo "Invalid, reset to default."; printf -v "$1" '%s' "$2"; }
}

afk_settings() {
    echo -e "${C}--- AFK settings (Enter = keep) ---${N}"
    ask BOOST "CPU mode (0=stock 1=boost 2=overclock)"; num BOOST 2
    ask TAP_INT "Anti-idle tap every X seconds (0=off)"; num TAP_INT 60
    ask RAM_INT "RAM clean every X seconds (0=off)"; num RAM_INT 300
    ask PKG "Game package for watchdog (empty=off)"
    ask WD_INT "Watchdog check every X seconds"; num WD_INT 60
    ask MIN_BAT "Stop at battery %"; num MIN_BAT 15
    ask MAX_TEMP "Stop at battery temp C"; num MAX_TEMP 45
    ask CPU_LIMIT "Stop / restore at SoC temp C"; num CPU_LIMIT 85
    ask DIM "Dim screen (1/0)"; num DIM 1
    ask TAP_X "Tap X (0=center)"; num TAP_X 0
    ask TAP_Y "Tap Y (0=center)"; num TAP_Y 0
    save_conf
    echo -e "${G}Saved.${N}"
}

self_update() {
    echo "Updating..."
    if curl -fsSL "$UPDATE_URL" -o "$STATE/new.sh" && bash -n "$STATE/new.sh"; then
        mv "$STATE/new.sh" "$SELF"
        chmod +x "$SELF"
        exec bash "$SELF"
    else
        echo -e "${R}Update failed.${N}"
    fi
}

case "$1" in
    --ram-daemon) ram_daemon "${2:-300}"; exit 0 ;;
    --oc-guard) guard_daemon; exit 0 ;;
esac

save_report() {
    FILE="$HOME/ming_report_$(date +%Y%m%d_%H%M%S).txt"
    {
        echo "$APP v$VERSION"
        echo "Date: $(date)"
        echo ""
        run_test full 15
    } 2>&1 | tee "$FILE"
    echo -e "\nReport saved: $FILE"
}

pause() { echo ""; read -rp "Press Enter to continue..."; }

duration_ask() {
    read -rp "Duration (seconds, 10-120): " duration
    [[ "$duration" =~ ^[0-9]+$ ]] || duration=15
    (( duration < 10 )) && duration=10
    (( duration > 120 )) && duration=120
}

bench_menu() {
    clear
    echo -e "${W}--- Benchmark ---${N}"
    echo "[1] Single-core  [2] Multi-core  [3] Full check"
    echo "[4] Stress / throttle test  [0] Back"
    read -rp "Select: " b
    case "$b" in
        1) duration_ask; run_test single "$duration" ;;
        2) duration_ask; run_test multi "$duration" ;;
        3) duration_ask; run_test full "$duration" ;;
        4) duration_ask; run_test stress "$duration" ;;
        *) return ;;
    esac
    pause
}

boost_menu() {
    clear
    echo -e "${W}--- CPU Booster / Overclock ---${N}"
    cpu_status
    [ "$IS_ROOT" = "1" ] || echo -e "${Y}No root: only wake-lock is possible.${N}"
    echo ""
    echo "[1] Boost (performance governor, all cores on)"
    echo "[2] Overclock MAX (max freq lock, GPU/bus max, thermal unlock)"
    echo "[3] Restore stock"
    echo "[0] Back"
    read -rp "Select: " b
    case "$b" in
        1) cpu_set 1; echo -e "${G}Boost enabled.${N}"; pause ;;
        2)
            read -rp "Thermal limits are lifted; auto-restore at ${CPU_LIMIT}C. Continue? [y/N] " y
            if [[ "$y" =~ ^[yY]$ ]]; then cpu_set 2; echo -e "${G}Overclock enabled.${N}"; fi
            pause ;;
        3) cpu_set 0; echo -e "${G}Restored.${N}"; pause ;;
    esac
}

ram_menu() {
    clear
    echo -e "${W}--- RAM Cleaner ---${N}"
    ram_status
    echo ""
    echo "[1] Clean now"
    echo "[2] Auto clean every X seconds"
    echo "[3] Stop auto clean"
    echo "[0] Back"
    read -rp "Select: " b
    case "$b" in
        1) ram_clean; pause ;;
        2)
            read -rp "Every how many seconds? [300]: " x
            [[ "$x" =~ ^[0-9]+$ ]] && [ "$x" -ge 5 ] || x=300
            ram_auto_start "$x"; pause ;;
        3) ram_auto_stop; pause ;;
    esac
}

afk_menu() {
    while true; do
        clear
        echo -e "${W}--- AFK Farm ---${N}"
        echo -e "Root: $([ "$IS_ROOT" = 1 ] && echo "${G}YES${N}" || echo "${R}NO${N}")"
        echo ""
        echo "[1] Start AFK Farm Mode"
        echo "[2] Settings"
        echo "[3] Test anti-idle tap"
        echo "[4] Wake-lock ON / OFF"
        echo "[5] View log"
        echo "[0] Back"
        read -rp "Select: " b
        case "$b" in
            1) afk_run; pause ;;
            2) afk_settings; pause ;;
            3) screen_size_load; anti_idle; echo "Tap sent."; pause ;;
            4)
                read -rp "1=ON 2=OFF: " w
                if [ "$w" = "1" ]; then termux-wake-lock && echo "Wake-lock ON"
                else termux-wake-unlock && echo "Wake-lock OFF"; fi
                pause ;;
            5) tail -n 30 "$LOG" 2>/dev/null || echo "No log yet."; pause ;;
            0) return ;;
        esac
    done
}

auto_all() {
    BOOST=2; DIM=1
    [ "$RAM_INT" -gt 0 ] || RAM_INT=300
    [ "$TAP_INT" -gt 0 ] || TAP_INT=60
    afk_run
}

while true; do
    clear
    echo -e "${C}========================================${N}"
    echo -e "${W}      $APP v$VERSION${N}"
    echo -e "${C}========================================${N}"
    echo -e "Root: $([ "$IS_ROOT" = 1 ] && echo "${G}YES${N}" || echo "${R}NO${N}") | RAM: $(mem_avail)/$(mem_total) MB | CPU: $(case "$(cpu_mode)" in 2) echo OC;; 1) echo BOOST;; *) echo STOCK;; esac)"
    echo ""
    echo -e "${G}[1]${N} Device info + health check"
    echo -e "${G}[2]${N} Benchmark / stress / throttle test"
    echo -e "${G}[3]${N} CPU Booster / Overclock"
    echo -e "${G}[4]${N} RAM Cleaner (auto every X s)"
    echo -e "${G}[5]${N} AFK Farm"
    echo -e "${G}[6]${N} Save full report"
    echo -e "${Y}[A]${N} AUTO ALL (OC + RAM + AFK)"
    echo -e "${Y}[U]${N} Update from GitHub"
    echo -e "${G}[0]${N} Exit"
    echo ""
    read -rp "Select: " choice
    case "$choice" in
        1) run_test check 10; pause ;;
        2) bench_menu ;;
        3) boost_menu ;;
        4) ram_menu ;;
        5) afk_menu ;;
        6) save_report; pause ;;
        [aA]) auto_all; pause ;;
        [uU]) self_update; pause ;;
        0) echo "Exiting..."; exit 0 ;;
        *) echo "Invalid option."; sleep 1 ;;
    esac
done
