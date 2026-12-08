#!/data/data/com.termux/files/usr/bin/bash

VERSION="5.0"
APP="MING CPU BOOSTER"
UPDATE_URL="https://raw.githubusercontent.com/minh597/Hi/main/MingCPU.sh"
STATE="$HOME/.mingcpu"
CONF="$STATE/config.v5"
MODE_FILE="$STATE/mode"
mkdir -p "$STATE"

R='\033[0;31m'; G='\033[0;32m'; Y='\033[1;33m'
C='\033[0;36m'; W='\033[1;37m'; N='\033[0m'

RAM_INT=30
CPU_LIMIT=85
OC=1
KEEP_ON=1
[ -f "$CONF" ] && . "$CONF"

save_conf() {
    cat > "$CONF" <<EOF
RAM_INT=$RAM_INT
CPU_LIMIT=$CPU_LIMIT
OC=$OC
KEEP_ON=$KEEP_ON
EOF
}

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
deps_install

STTY_SAVE="$(stty -g 2>/dev/null)"

tty_fix() {
    if [ -n "$STTY_SAVE" ]; then stty "$STTY_SAVE" 2>/dev/null
    else stty sane 2>/dev/null; fi
}

IS_ROOT=0
SU=""
SU_ENV="export PATH=\$PATH:/data/data/com.termux/files/usr/bin && export TERM=xterm-256color"
for c in su /system/bin/su /system/xbin/su /sbin/su /debug_ramdisk/su /data/adb/ksu/bin/su /data/adb/ap/bin/su; do
    if command -v "$c" >/dev/null 2>&1; then
        if "$c" -c id </dev/null 2>/dev/null | grep -q 'uid=0(root)'; then
            SU="$c"
            IS_ROOT=1
            break
        fi
    fi
done
tty_fix

rx() {
    if [ "$IS_ROOT" = "1" ]; then "$SU" -c "$SU_ENV && $*" </dev/null 2>/dev/null
    else sh -c "$*" 2>/dev/null; fi
}

rop() {
    [ "$IS_ROOT" = "1" ] || return 1
    "$SU" -c "$SU_ENV && STATE=$STATE sh $STATE/root_ops.sh $1" </dev/null >/dev/null 2>&1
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

base_on() {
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
    put /sys/module/cpu_boost/parameters/input_boost_ms 500
    cmd power set-fixed-performance-mode-enabled true >/dev/null 2>&1
}

extras() {
    put /proc/sys/vm/vfs_cache_pressure 50
    put /sys/module/workqueue/parameters/power_efficient N
    for q in /sys/block/*/queue/read_ahead_kb; do
        put $q 2048
    done
    for q in /sys/block/*/queue/iostats; do
        put $q 0
    done
    for q in /sys/block/*/queue/add_random; do
        put $q 0
    done
}

oc_on() {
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
    on)
        base_on
        extras
        [ "$2" = "2" ] && oc_on
        ;;
    off) off ;;
esac
ROOTOPS

max_temp() {
    rx 'cat /sys/class/thermal/thermal_zone*/temp' | awk 'BEGIN{m=-1}{v=$1+0; if(v>1000||v<-1000)v/=1000; if(v>m&&v<150)m=v}END{if(m>=0)printf "%.1f",m}'
}

cur_mhz() {
    rx 'cat /sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq' | awk '{s+=$1;n++}END{if(n)printf "%d",s/n/1000}'
}

ram_info() {
    awk '/MemTotal/{t=$2}/MemAvailable/{a=$2}END{if(t>0)printf "%d %d %d",(t-a)*100/t,(t-a)/1024,t/1024}' /proc/meminfo
}

PREV_T=""; PREV_I=""; CPU_PCT="-"

cpu_sample() {
    local line total idle
    line="$(rx "head -n 1 /proc/stat")"
    read -r total idle <<< "$(echo "$line" | awk '{t=0;for(i=2;i<=9;i++)t+=$i;print t,$5+$6}')"
    CPU_PCT="-"
    if [ -n "$PREV_T" ] && [ "${total:-0}" -gt 0 ] 2>/dev/null; then
        CPU_PCT="$(awk -v t="$total" -v i="$idle" -v pt="$PREV_T" -v pi="$PREV_I" 'BEGIN{d=t-pt; if(d>0)printf "%d",(1-(i-pi)/d)*100; else printf "-"}')"
    fi
    PREV_T="$total"; PREV_I="$idle"
}

mem_avail() { awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo; }
mem_total() { awk '/MemTotal/{print int($2/1024)}' /proc/meminfo; }

run_test() {
MING_ROOT="$IS_ROOT" MING_SU="${SU:-su}" python3 - "$1" "$2" <<'PY'
import os, sys, time, glob, shlex, json, shutil, statistics, platform, subprocess
import multiprocessing as mp

mode = sys.argv[1]
duration = int(sys.argv[2]) if len(sys.argv) > 2 else 10
ROOT = os.environ.get("MING_ROOT") == "1"
SU = os.environ.get("MING_SU", "su")
CPU = "/sys/devices/system/cpu"

def sh(cmd, timeout=20, root=True):
    if ROOT and root:
        cmd = SU + " -c " + shlex.quote("export PATH=$PATH:/data/data/com.termux/files/usr/bin; export TERM=xterm-256color; " + cmd)
    try:
        return subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL).stdout.strip()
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
    def rd(name):
        return sh("cat /sys/class/power_supply/battery/" + name + " 2>/dev/null")
    cap = rd("capacity")
    if not cap.isdigit():
        return None
    out = {"percentage": int(cap), "status": rd("status"), "health": rd("health").upper() or "?"}
    t = rd("temp")
    if t.lstrip("-").isdigit():
        out["temperature"] = int(t) / 10
    return out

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
        line("Battery health", health, "OK" if health in ("GOOD", "UNKNOWN", "?") else "BAD")
        bt = b.get("temperature")
        if isinstance(bt, (int, float)):
            line("Battery temp", f"{bt:.1f} C", "OK" if bt < 40 else "WARN" if bt < 45 else "BAD")
        pc = b.get("percentage", 100)
        line("Battery level", f"{pc}% {b.get('status', '')}", "OK" if pc > 20 else "WARN")
    else:
        line("Battery", "unreadable (need root)", "N/A")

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


if mode == "info":
    cpu_info()
elif mode == "check":
    check()
elif mode == "test":
    benchmark("single", 8)
    benchmark("multi", 8)
    stress(20)
PY
}

cpu_mode() { cat "$MODE_FILE" 2>/dev/null || echo 0; }

ram_clean() {
    local before after
    before="$(mem_avail)"
    rx "sync"
    if [ "$IS_ROOT" = "1" ]; then
        rx "echo 3 > /proc/sys/vm/drop_caches"
        rx "echo 1 > /proc/sys/vm/compact_memory"
    fi
    after="$(mem_avail)"
    LAST_FREED=$((after-before))
    CLEANS=$((CLEANS+1))
}

boost_apply() {
    local lv=1
    [ "$OC" = "1" ] && lv=2
    command -v termux-wake-lock >/dev/null 2>&1 && termux-wake-lock
    rop off
    rop "on $lv"
    echo "$lv" > "$MODE_FILE"
    if [ "$IS_ROOT" = "1" ] && [ "$KEEP_ON" = "1" ]; then
        rx "svc power stayon true"
    fi
}

boost_stop() {
    rop off
    echo 0 > "$MODE_FILE"
    [ "$IS_ROOT" = "1" ] && rx "svc power stayon false"
    command -v termux-wake-unlock >/dev/null 2>&1 && termux-wake-unlock
}

boost_run() {
    clear
    echo -e "${C}============ BOOST RUNNING ============${N}"
    if [ "$IS_ROOT" = "1" ]; then
        if [ "$OC" = "1" ]; then echo -e "CPU/GPU     : ${G}OVERCLOCK MAX${N}"
        else echo -e "CPU/GPU     : ${G}PERFORMANCE${N}"; fi
        echo -e "Extras      : ${G}all cores on, thermal unlock, I/O boost${N}"
        [ "$KEEP_ON" = "1" ] && echo -e "Screen      : ${G}stay on${N}"
    else
        echo -e "${Y}No root: only wake-lock. Boost needs root.${N}"
    fi
    echo -e "RAM clean   : ${G}every ${RAM_INT}s (apps are never closed)${N}"
    echo -e "Status       : every 15s | restore at ${CPU_LIMIT} C"
    echo -e "${W}Press Ctrl+C to stop and restore.${N}\n"

    CLEANS=0; LAST_FREED=0; STOP=0
    boost_apply
    ram_clean
    trap 'STOP=1' INT TERM
    local t=0 start=$SECONDS el soc rp ru rt
    PREV_T=""
    cpu_sample
    while [ "$STOP" = "0" ]; do
        sleep 1
        t=$((t+1))
        [ $((t % RAM_INT)) -eq 0 ] && ram_clean
        if [ $((t % 5)) -eq 0 ]; then
            soc="$(max_temp)"
            if [ -n "$soc" ] && awk -v t="$soc" -v m="$CPU_LIMIT" 'BEGIN{exit !(t>=m)}'; then
                echo -e "\n${R}Too hot (${soc} C). Restoring.${N}"
                break
            fi
        fi
        if [ $((t % 15)) -eq 0 ]; then
            cpu_sample
            read -r rp ru rt <<< "$(ram_info)"
            el=$((SECONDS-start))
            printf "${G}%02d:%02d:%02d${N} CPU %s%% %sMHz | %sC | RAM %s%% (%s/%sMB) | clean x%s\n" \
                $((el/3600)) $((el%3600/60)) $((el%60)) "$CPU_PCT" "$(cur_mhz)" "${soc:--}" "$rp" "$ru" "$rt" "$CLEANS"
        fi
    done
    trap - INT TERM
    echo -e "\n${Y}Restoring...${N}"
    boost_stop
    tty_fix
    echo -e "${G}Stopped. Everything back to stock.${N}"
}

ask() {
    local cur="${!1}" val
    read -rp "$2 [$cur]: " val
    [ -n "$val" ] && printf -v "$1" '%s' "$val"
}

num() {
    [[ "${!1}" =~ ^[0-9]+$ ]] || { echo "Invalid, reset to default."; printf -v "$1" '%s' "$2"; }
}

onoff() { [ "$1" = "1" ] && echo -e "${G}ON${N}" || echo -e "${R}OFF${N}"; }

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

pause() { echo ""; read -rp "Press Enter to continue..."; }

config_menu() {
    while true; do
        tty_fix
        clear
        echo -e "${W}--- Configuration ---${N}"
        echo -e "[1] RAM clean every      : ${W}${RAM_INT}s${N}"
        echo -e "[2] Restore at temp      : ${W}${CPU_LIMIT} C${N}"
        echo -e "[3] Overclock max        : $(onoff $OC)"
        echo -e "[4] Keep screen on       : $(onoff $KEEP_ON)"
        echo "[5] Restore stock now"
        echo "[6] Update from GitHub"
        echo "[0] Back"
        read -rp "Select: " c
        case "$c" in
            1) ask RAM_INT "Seconds (min 5)"; num RAM_INT 30; [ "$RAM_INT" -lt 5 ] && RAM_INT=5; save_conf ;;
            2) ask CPU_LIMIT "Temp C"; num CPU_LIMIT 85; save_conf ;;
            3) [ "$OC" = "1" ] && OC=0 || OC=1; save_conf ;;
            4) [ "$KEEP_ON" = "1" ] && KEEP_ON=0 || KEEP_ON=1; save_conf ;;
            5) boost_stop; echo -e "${G}Restored.${N}"; pause ;;
            6) self_update; pause ;;
            0) return ;;
        esac
    done
}

while true; do
    tty_fix
    clear
    echo -e "${C}========================================${N}"
    echo -e "${W}        $APP v$VERSION${N}"
    echo -e "${C}========================================${N}"
    echo -e "Root: $([ "$IS_ROOT" = 1 ] && echo "${G}YES${N}" || echo "${R}NO${N}") | RAM: $(mem_avail)/$(mem_total) MB"
    echo ""
    echo -e "${G}[1]${N} Start boost"
    echo -e "${G}[2]${N} Info check"
    echo -e "${G}[3]${N} CPU test"
    echo -e "${G}[4]${N} Configuration"
    echo -e "${G}[0]${N} Exit"
    echo ""
    read -rp "Select: " choice
    case "$choice" in
        1) boost_run; pause ;;
        2) run_test check 10; pause ;;
        3) run_test test 10; pause ;;
        4) config_menu ;;
        0) echo "Exiting..."; exit 0 ;;
        *) echo "Invalid option."; sleep 1 ;;
    esac
done
