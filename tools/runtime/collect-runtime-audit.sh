#!/system/bin/sh
# Synchronized runtime collector for Surya/SDMMAGPIE kernel, perf and thermal audits.
# Run as root: sh collect-runtime-audit.sh [duration_seconds]

DURATION="${1:-600}"
case "$DURATION" in
    ''|*[!0-9]*) echo "Duration must be an integer number of seconds" >&2; exit 2 ;;
esac
[ "$DURATION" -ge 30 ] 2>/dev/null || {
    echo "Duration must be at least 30 seconds" >&2
    exit 2
}

if [ "$(id -u)" != "0" ]; then
    echo "This collector must run through su/root" >&2
    exit 1
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
BASE="/sdcard/Download"
[ -d "$BASE" ] || BASE="/data/local/tmp"
OUT="$BASE/FSociety-Audit-$STAMP"
mkdir -p "$OUT" || exit 1

P0=/sys/devices/system/cpu/cpufreq/policy0
P6=/sys/devices/system/cpu/cpufreq/policy6
MSM=/sys/module/msm_performance/parameters/cpu_min_freq
GPU=/sys/class/kgsl/kgsl-3d0
DEVFREQ=$GPU/devfreq
BAT=/sys/class/power_supply/battery
STOP="$OUT/.stop"
PIDS=""

read_node() {
    if [ -r "$1" ]; then
        cat "$1" 2>/dev/null | tr '\n, ' '___'
    else
        printf 'NA'
    fi
}

request_for_cpu() {
    cpu="$1"
    raw="$2"
    printf '%s\n' "$raw" | awk -v cpu="$cpu" '{
        for (i = 1; i <= NF; i++) {
            split($i, a, ":")
            if (a[1] == cpu) { print a[2]; exit }
        }
    }'
}

snapshot() {
    name="$1"
    shift
    {
        echo "# epoch=$(date +%s)"
        "$@" 2>&1
    } > "$OUT/$name"
}

cleanup() {
    touch "$STOP" 2>/dev/null
    for pid in $PIDS; do
        kill "$pid" 2>/dev/null
    done
    wait 2>/dev/null
}
trap cleanup HUP INT TERM EXIT

cat > "$OUT/README.txt" <<EOF
FSociety synchronized kernel runtime audit
Start: $(date)
Duration requested: $DURATION seconds
Device: $(getprop ro.product.device 2>/dev/null)
Build: $(getprop ro.build.fingerprint 2>/dev/null)
Kernel: $(uname -a)

telemetry.csv is sampled four times per second. It records both cpufreq policy
limits and the raw msm_performance request, so a request above a thermal ceiling
can be distinguished from an effective policy floor.
EOF

# Static state before the workload.
getprop > "$OUT/getprop.txt" 2>&1
uname -a > "$OUT/uname.txt" 2>&1
cat /proc/cmdline > "$OUT/cmdline.txt" 2>&1
cat /proc/meminfo > "$OUT/meminfo-start.txt" 2>&1
cat /proc/interrupts > "$OUT/interrupts-start.txt" 2>&1
cat /proc/stat > "$OUT/proc-stat-start.txt" 2>&1
cat /sys/devices/system/cpu/online > "$OUT/cpu-online-start.txt" 2>&1
cat /proc/config.gz > "$OUT/config.gz" 2>/dev/null
find /sys/class/thermal -maxdepth 2 -type f \( -name type -o -name temp -o -name cur_state -o -name max_state \) \
    -print -exec cat {} \; > "$OUT/thermal-sysfs-start.txt" 2>&1
find /sys/devices/system/cpu/cpufreq -maxdepth 2 -type f \
    -print -exec cat {} \; > "$OUT/cpufreq-sysfs-start.txt" 2>&1
find "$GPU" -maxdepth 3 -type f 2>/dev/null \
    -print -exec cat {} \; > "$OUT/kgsl-sysfs-start.txt" 2>&1
find /dev/cpuctl -maxdepth 3 -type f 2>/dev/null \
    -print -exec cat {} \; > "$OUT/cpuctl-start.txt" 2>&1
ps -A -o USER,PID,PPID,NAME,ARGS > "$OUT/processes-start.txt" 2>&1 || ps -A > "$OUT/processes-start.txt" 2>&1
cp /vendor/etc/perf/perfboostsconfig.xml "$OUT/perfboostsconfig.xml" 2>/dev/null
cp /vendor/etc/powerhint.xml "$OUT/powerhint.xml" 2>/dev/null

snapshot dumpsys-battery-start.txt dumpsys battery
snapshot dumpsys-thermal-start.txt dumpsys thermalservice
snapshot dumpsys-power-start.txt dumpsys power
snapshot dumpsys-cpuinfo-start.txt dumpsys cpuinfo
snapshot dumpsys-activity-processes-start.txt dumpsys activity processes
snapshot dumpsys-game-start.txt dumpsys activity services com.miui.securitycenter

dmesg > "$OUT/dmesg-start.txt" 2>&1
logcat -b all -v epoch > "$OUT/logcat-all.txt" 2>&1 &
PIDS="$PIDS $!"

# High-rate synchronized CPU/perf/GPU/power telemetry.
(
    echo 'epoch,uptime,p0_min,p0_max,p0_cur,p0_hwmin,p0_hwmax,p6_min,p6_max,p6_cur,p6_hwmin,p6_hwmax,req_cpu0,req_cpu6,gpu_cur,gpu_min,gpu_max,gpu_busy,gpu_total,batt_temp,batt_current,batt_voltage,batt_capacity,batt_status,cpu_online,load1,mem_available_kb,topapp_min,topapp_max,topapp_ls,topapp_boosted' > "$OUT/telemetry.csv"
    start="$(date +%s)"
    old_req='__initial__'
    while [ ! -e "$STOP" ]; do
        now="$(date +%s)"
        [ $((now - start)) -ge "$DURATION" ] && break
        up="$(awk '{print $1}' /proc/uptime 2>/dev/null)"
        req="$(cat "$MSM" 2>/dev/null)"
        req0="$(request_for_cpu 0 "$req")"; [ -n "$req0" ] || req0=NA
        req6="$(request_for_cpu 6 "$req")"; [ -n "$req6" ] || req6=NA
        if [ "$req" != "$old_req" ]; then
            printf '%s\t%s\t%s\n' "$now" "$up" "$req" >> "$OUT/msm-request-events.txt"
            old_req="$req"
        fi
        set -- $(cat "$GPU/gpubusy" 2>/dev/null)
        busy="${1:-NA}"; total="${2:-NA}"
        load1="$(awk '{print $1}' /proc/loadavg 2>/dev/null)"
        memavail="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null)"
        printf '%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n' \
            "$now" "$up" \
            "$(read_node "$P0/scaling_min_freq")" "$(read_node "$P0/scaling_max_freq")" "$(read_node "$P0/scaling_cur_freq")" "$(read_node "$P0/cpuinfo_min_freq")" "$(read_node "$P0/cpuinfo_max_freq")" \
            "$(read_node "$P6/scaling_min_freq")" "$(read_node "$P6/scaling_max_freq")" "$(read_node "$P6/scaling_cur_freq")" "$(read_node "$P6/cpuinfo_min_freq")" "$(read_node "$P6/cpuinfo_max_freq")" \
            "$req0" "$req6" "$(read_node "$DEVFREQ/cur_freq")" "$(read_node "$DEVFREQ/min_freq")" "$(read_node "$DEVFREQ/max_freq")" "$busy" "$total" \
            "$(read_node "$BAT/temp")" "$(read_node "$BAT/current_now")" "$(read_node "$BAT/voltage_now")" "$(read_node "$BAT/capacity")" "$(read_node "$BAT/status")" \
            "$(read_node /sys/devices/system/cpu/online)" "${load1:-NA}" "${memavail:-NA}" \
            "$(read_node /dev/cpuctl/top-app/cpu.uclamp.min)" "$(read_node /dev/cpuctl/top-app/cpu.uclamp.max)" \
            "$(read_node /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive)" "$(read_node /dev/cpuctl/top-app/cpu.uclamp.boosted)" \
            >> "$OUT/telemetry.csv"
        sleep 0.25
    done
) &
SAMPLE_PID=$!
PIDS="$PIDS $SAMPLE_PID"

# Lower-rate full thermal-zone capture and periodic userspace snapshots.
(
    echo 'epoch,uptime,zone,type,temp' > "$OUT/thermal-zones.csv"
    start="$(date +%s)"
    last_dump=0
    while [ ! -e "$STOP" ]; do
        now="$(date +%s)"
        [ $((now - start)) -ge "$DURATION" ] && break
        up="$(awk '{print $1}' /proc/uptime 2>/dev/null)"
        for zone in /sys/class/thermal/thermal_zone*; do
            [ -d "$zone" ] || continue
            printf '%s,%s,%s,%s,%s\n' "$now" "$up" "${zone##*thermal_zone}" \
                "$(read_node "$zone/type")" "$(read_node "$zone/temp")" >> "$OUT/thermal-zones.csv"
        done
        if [ $((now - last_dump)) -ge 15 ]; then
            {
                echo "===== epoch=$now uptime=$up ====="
                dumpsys cpuinfo 2>&1
            } >> "$OUT/dumpsys-cpuinfo-periodic.txt"
            last_dump="$now"
        fi
        sleep 1
    done
) &
PIDS="$PIDS $!"

echo "Collector running for $DURATION seconds. Open and use the game now."
echo "Output directory: $OUT"
wait "$SAMPLE_PID"
touch "$STOP"
sleep 1
cleanup
trap - HUP INT TERM EXIT

# Final state and automatic invariant summary.
dmesg > "$OUT/dmesg-end.txt" 2>&1
cat /proc/meminfo > "$OUT/meminfo-end.txt" 2>&1
cat /proc/interrupts > "$OUT/interrupts-end.txt" 2>&1
cat /proc/stat > "$OUT/proc-stat-end.txt" 2>&1
ps -A -o USER,PID,PPID,NAME,ARGS > "$OUT/processes-end.txt" 2>&1 || ps -A > "$OUT/processes-end.txt" 2>&1
snapshot dumpsys-battery-end.txt dumpsys battery
snapshot dumpsys-thermal-end.txt dumpsys thermalservice
snapshot dumpsys-power-end.txt dumpsys power
snapshot dumpsys-cpuinfo-end.txt dumpsys cpuinfo
snapshot dumpsys-activity-processes-end.txt dumpsys activity processes
snapshot dumpsys-game-end.txt dumpsys activity services com.miui.securitycenter

awk -F, '
NR == 1 { next }
{
    n++
    if ($3 ~ /^[0-9]+$/ && $4 ~ /^[0-9]+$/ && $3 > $4) bad0++
    if ($8 ~ /^[0-9]+$/ && $9 ~ /^[0-9]+$/ && $8 > $9) bad6++
    if ($13 ~ /^[0-9]+$/ && $4 ~ /^[0-9]+$/ && $13 > $4) clamp0++
    if ($14 ~ /^[0-9]+$/ && $9 ~ /^[0-9]+$/ && $14 > $9) clamp6++
    if ($13 == $7 && $13 != "NA") reqmax0++
    if ($14 == $12 && $14 != "NA") reqmax6++
    if ($20 ~ /^-?[0-9]+$/) {
        if (!bt || $20 < btmin) btmin=$20
        if (!bt || $20 > btmax) btmax=$20
        bt=1
    }
}
END {
    print "samples=" n
    print "policy0_min_above_max=" (bad0+0)
    print "policy6_min_above_max=" (bad6+0)
    print "request0_above_effective_ceiling=" (clamp0+0)
    print "request6_above_effective_ceiling=" (clamp6+0)
    print "request0_at_hardware_max=" (reqmax0+0)
    print "request6_at_hardware_max=" (reqmax6+0)
    if (bt) print "battery_temp_tenths_c=" btmin ".." btmax
}' "$OUT/telemetry.csv" > "$OUT/SUMMARY.txt"

PARENT="${OUT%/*}"
NAME="${OUT##*/}"
ARCHIVE="$OUT.tar.gz"
if tar -czf "$ARCHIVE" -C "$PARENT" "$NAME" 2>/dev/null; then
    :
else
    ARCHIVE="$OUT.tar"
    tar -cf "$ARCHIVE" -C "$PARENT" "$NAME" || ARCHIVE="$OUT"
fi

cat "$OUT/SUMMARY.txt"
echo "Finished: $ARCHIVE"
echo "Upload that single archive for analysis."
