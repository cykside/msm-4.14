#!/system/bin/sh
# Synchronized runtime collector for Surya/SDMMAGPIE kernel, perf and thermal audits.
# Run as root: sh collect-runtime-audit.sh [duration_seconds]

DURATION="${1:-900}"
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
OUT="$BASE/FSociety-System-Audit-$STAMP"
mkdir -p "$OUT" || exit 1

P0=/sys/devices/system/cpu/cpufreq/policy0
P6=/sys/devices/system/cpu/cpufreq/policy6
MSM=/sys/module/msm_performance/parameters/cpu_min_freq
MSM_OWNER=/sys/module/msm_performance/parameters/cpu_min_freq_requester
GPU=/sys/class/kgsl/kgsl-3d0
DEVFREQ=$GPU/devfreq
BAT=/sys/class/power_supply/battery
STOP="$OUT/.stop"
PIDS=""

# rn PATH: set RN to the single-line scalar at PATH, CSV-safe (commas and
# spaces become underscores), or NA. rc CPU RAW: set RC to the CPU's entry in
# the raw "cpu:khz ..." msm_performance request, or NA. Both are builtin-only so
# the sampler does not fork per field.
rn() {
    RN=NA
    if [ -r "$1" ]; then
        # read returns nonzero on a final line without newline but still sets RN.
        IFS= read -r RN < "$1" 2>/dev/null
        RN="${RN//,/_}"
        RN="${RN// /_}"
        [ -n "$RN" ] || RN=NA
    fi
}

rc() {
    RC=NA
    for _tok in $2; do
        case $_tok in
            "$1":*) RC=${_tok#*:}; return 0 ;;
        esac
    done
}

# read_node PATH: command-substitution form for low-rate call sites.
read_node() {
    rn "$1"
    printf '%s' "$RN"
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
FSociety comprehensive synchronized system/kernel audit
Start: $(date)
Duration requested: $DURATION seconds
Scope: kernel, scheduler, cpufreq, devfreq, thermal, power, memory, I/O, IRQ, suspend and Android services
Device: $(getprop ro.product.device 2>/dev/null)
Build: $(getprop ro.build.fingerprint 2>/dev/null)
Kernel: $(uname -a)

telemetry.csv targets four samples per second and records its actual monotonic
uptime on every row. It records cpufreq policy limits, the raw msm_performance
request, and (when supported by the kernel) the last writer identity. Note that
vendor thermal limits may use a control path not reflected by scaling_max_freq.
No game or application is required; use the device normally during the capture.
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
{
    echo "# Embedded config identity and independently observable runtime features"
    sha256sum "$OUT/config.gz" 2>&1
    echo "# Selected embedded symbols"
    gzip -cd "$OUT/config.gz" 2>/dev/null | grep -E '^(CONFIG_(KSU|UCLAMP_TASK|UCLAMP_TASK_GROUP|SCHED_WALT|LOCALVERSION)=|# CONFIG_(KSU|UCLAMP_TASK|UCLAMP_TASK_GROUP|SCHED_WALT) is not set)'
    echo "# Runtime UCLAMP interface"
    ls -l /dev/cpuctl/top-app/cpu.uclamp.* 2>&1
    echo "# Runtime KernelSU evidence"
    grep -i KernelSU /proc/version /sys/kernel/ksu/version 2>&1
} > "$OUT/config-provenance.txt"
find /sys/class/thermal -maxdepth 2 -type f \( -name type -o -name temp -o -name cur_state -o -name max_state \) \
    -print -exec cat {} \; > "$OUT/thermal-sysfs-start.txt" 2>&1
find /sys/devices/system/cpu/cpufreq -maxdepth 2 -type f \
    -print -exec cat {} \; > "$OUT/cpufreq-sysfs-start.txt" 2>&1
{
    for node in "$GPU/gpuclk" "$GPU/gpubusy" "$GPU/max_gpuclk" \
        "$GPU/min_pwrlevel" "$GPU/max_pwrlevel" "$GPU/num_pwrlevels" \
        "$DEVFREQ/cur_freq" "$DEVFREQ/min_freq" "$DEVFREQ/max_freq" \
        "$DEVFREQ/governor" "$DEVFREQ/available_frequencies" \
        "$DEVFREQ/trans_stat"; do
        [ -r "$node" ] || continue
        echo "$node"
        cat "$node"
    done
} > "$OUT/kgsl-sysfs-start.txt" 2>&1
find /dev/cpuctl -maxdepth 3 -type f 2>/dev/null \
    -print -exec cat {} \; > "$OUT/cpuctl-start.txt" 2>&1
ps -A -o USER,PID,PPID,NAME,ARGS > "$OUT/processes-start.txt" 2>&1 || ps -A > "$OUT/processes-start.txt" 2>&1
cp /vendor/etc/perf/perfboostsconfig.xml "$OUT/perfboostsconfig.xml" 2>/dev/null
cp /vendor/etc/powerhint.xml "$OUT/powerhint.xml" 2>/dev/null
cp -a /sys/fs/pstore "$OUT/pstore" 2>/dev/null
cat /proc/modules > "$OUT/modules.txt" 2>&1
cat /proc/vmstat > "$OUT/vmstat-start.txt" 2>&1
cat /proc/softirqs > "$OUT/softirqs-start.txt" 2>&1
cat /proc/diskstats > "$OUT/diskstats-start.txt" 2>&1
cat /proc/net/dev > "$OUT/net-dev-start.txt" 2>&1
cat /proc/net/softnet_stat > "$OUT/softnet-start.txt" 2>&1
cat /proc/buddyinfo > "$OUT/buddyinfo-start.txt" 2>&1
cat /proc/zoneinfo > "$OUT/zoneinfo-start.txt" 2>&1
cat /proc/slabinfo > "$OUT/slabinfo-start.txt" 2>&1
cat /proc/pressure/cpu > "$OUT/pressure-cpu-start.txt" 2>&1
cat /proc/pressure/io > "$OUT/pressure-io-start.txt" 2>&1
cat /proc/pressure/memory > "$OUT/pressure-memory-start.txt" 2>&1
cat /sys/kernel/debug/wakeup_sources > "$OUT/wakeup-sources-start.txt" 2>&1
cat /sys/kernel/debug/suspend_stats > "$OUT/suspend-stats-start.txt" 2>&1
cat /sys/kernel/debug/clk/clk_summary > "$OUT/clk-summary-start.txt" 2>&1
cat /sys/kernel/debug/regulator/regulator_summary > "$OUT/regulator-summary-start.txt" 2>&1
cat /sys/kernel/debug/sched/debug > "$OUT/sched-debug-start.txt" 2>&1
cat /sys/kernel/debug/sched_features > "$OUT/sched-features.txt" 2>&1
cat /sys/power/wakeup_count > "$OUT/wakeup-count-start.txt" 2>&1
cat /sys/power/mem_sleep > "$OUT/mem-sleep.txt" 2>&1
cat /sys/power/state > "$OUT/power-states.txt" 2>&1
{
    for node in /sys/module/lpm_levels/parameters/sleep_disabled \
        /sys/module/msm_pm/parameters/sleep_disabled \
        /sys/power/sleep_disabled; do
        [ -e "$node" ] || continue
        echo "$node"
        cat "$node"
    done
} > "$OUT/sleep-disabled-runtime.txt" 2>&1
{
    for dir in /sys/module/msm_thermal/parameters \
        /sys/class/thermal/thermal_message \
        /sys/devices/virtual/thermal/thermal_message; do
        [ -d "$dir" ] || continue
        find "$dir" -maxdepth 1 -type f -print -exec cat {} \;
    done
} > "$OUT/vendor-thermal-controls-start.txt" 2>&1
mount > "$OUT/mounts.txt" 2>&1
df -k > "$OUT/df.txt" 2>&1
service list > "$OUT/services.txt" 2>&1
dumpsys -l > "$OUT/dumpsys-services.txt" 2>&1
cmd package list packages -3 > "$OUT/user-packages.txt" 2>&1
find /sys/devices/system/cpu/cpu[0-9]*/cpuidle -maxdepth 2 -type f 2>/dev/null \
    -print -exec cat {} \; > "$OUT/cpuidle-start.txt" 2>&1
find /sys/class/devfreq -maxdepth 3 -type f \( -name cur_freq -o -name min_freq -o -name max_freq -o -name governor \) 2>/dev/null \
    -print -exec cat {} \; > "$OUT/devfreq-start.txt" 2>&1

snapshot dumpsys-battery-start.txt dumpsys battery
snapshot dumpsys-batterystats-start.txt dumpsys batterystats
snapshot dumpsys-thermal-start.txt dumpsys thermalservice
snapshot dumpsys-power-start.txt dumpsys power
snapshot dumpsys-deviceidle-start.txt dumpsys deviceidle
snapshot dumpsys-alarm-start.txt dumpsys alarm
snapshot dumpsys-jobscheduler-start.txt dumpsys jobscheduler
snapshot dumpsys-cpuinfo-start.txt dumpsys cpuinfo
snapshot dumpsys-meminfo-start.txt dumpsys meminfo
snapshot dumpsys-sensorservice-start.txt dumpsys sensorservice
snapshot dumpsys-display-start.txt dumpsys display
snapshot dumpsys-activity-processes-start.txt dumpsys activity processes

dmesg > "$OUT/dmesg-start.txt" 2>&1
logcat -b all -v epoch > "$OUT/logcat-all.txt" 2>&1 &
PIDS="$PIDS $!"

# High-rate synchronized CPU/perf/GPU/power telemetry. Every field is read with
# shell builtins (rn/rc/read) so the loop forks almost nothing per sample; the
# column layout is fixed because SUMMARY.txt indexes it by position.
(
    echo 'epoch,uptime,p0_min,p0_max,p0_cur,p0_hwmin,p0_hwmax,p6_min,p6_max,p6_cur,p6_hwmin,p6_hwmax,req_cpu0,req_cpu6,gpu_cur,gpu_min,gpu_max,gpu_busy,gpu_total,batt_temp,batt_current,batt_voltage,batt_capacity,batt_status,cpu_online,load1,mem_available_kb,topapp_min,topapp_max,topapp_ls,topapp_boosted' > "$OUT/telemetry.csv"
    start="$(date +%s)"
    old_req='__initial__'
    while [ ! -e "$STOP" ]; do
        now="$(date +%s)"
        [ $((now - start)) -ge "$DURATION" ] && break
        up=NA
        read -r up _ < /proc/uptime 2>/dev/null
        [ -n "$up" ] || up=NA
        req=NA
        IFS= read -r req < "$MSM" 2>/dev/null
        [ -n "$req" ] || req=NA
        rc 0 "$req"; req0=$RC
        rc 6 "$req"; req6=$RC
        if [ "$req" != "$old_req" ]; then
            owner=NA
            IFS= read -r owner < "$MSM_OWNER" 2>/dev/null
            [ -n "$owner" ] || owner=NA
            printf '%s\t%s\t%s\t%s\n' "$now" "$up" "$owner" "$req" >> "$OUT/msm-request-events.txt"
            old_req=$req
        fi
        busy=NA; total=NA
        if [ -r "$GPU/gpubusy" ]; then
            read -r busy total < "$GPU/gpubusy" 2>/dev/null
            [ -n "$busy" ] || busy=NA
            [ -n "$total" ] || total=NA
        fi
        load1=NA
        read -r load1 _ < /proc/loadavg 2>/dev/null
        [ -n "$load1" ] || load1=NA
        memavail=NA
        while IFS=': ' read -r k v _; do
            if [ "$k" = MemAvailable ]; then memavail=$v; break; fi
        done < /proc/meminfo
        rn "$P0/scaling_min_freq";  p0min=$RN
        rn "$P0/scaling_max_freq";  p0max=$RN
        rn "$P0/scaling_cur_freq";  p0cur=$RN
        rn "$P0/cpuinfo_min_freq";  p0hwmin=$RN
        rn "$P0/cpuinfo_max_freq";  p0hwmax=$RN
        rn "$P6/scaling_min_freq";  p6min=$RN
        rn "$P6/scaling_max_freq";  p6max=$RN
        rn "$P6/scaling_cur_freq";  p6cur=$RN
        rn "$P6/cpuinfo_min_freq";  p6hwmin=$RN
        rn "$P6/cpuinfo_max_freq";  p6hwmax=$RN
        rn "$DEVFREQ/cur_freq";     gpucur=$RN
        rn "$DEVFREQ/min_freq";     gpumin=$RN
        rn "$DEVFREQ/max_freq";     gpumax=$RN
        rn "$BAT/temp";             btemp=$RN
        rn "$BAT/current_now";      bcur=$RN
        rn "$BAT/voltage_now";      bvolt=$RN
        rn "$BAT/capacity";         bcap=$RN
        rn "$BAT/status";           bstat=$RN
        rn /sys/devices/system/cpu/online; online=$RN
        rn /dev/cpuctl/top-app/cpu.uclamp.min;              tamin=$RN
        rn /dev/cpuctl/top-app/cpu.uclamp.max;              tamax=$RN
        rn /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive; tals=$RN
        rn /dev/cpuctl/top-app/cpu.uclamp.boosted;          tab=$RN
        printf '%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n' \
            "$now" "$up" \
            "$p0min" "$p0max" "$p0cur" "$p0hwmin" "$p0hwmax" \
            "$p6min" "$p6max" "$p6cur" "$p6hwmin" "$p6hwmax" \
            "$req0" "$req6" "$gpucur" "$gpumin" "$gpumax" "$busy" "$total" \
            "$btemp" "$bcur" "$bvolt" "$bcap" "$bstat" \
            "$online" "${load1:-NA}" "${memavail:-NA}" \
            "$tamin" "$tamax" "$tals" "$tab" \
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
        up=NA
        read -r up _ < /proc/uptime 2>/dev/null
        [ -n "$up" ] || up=NA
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

echo "System-wide collector running for $DURATION seconds. Use the device normally; no game is required."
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
cat /proc/vmstat > "$OUT/vmstat-end.txt" 2>&1
cat /proc/softirqs > "$OUT/softirqs-end.txt" 2>&1
cat /proc/diskstats > "$OUT/diskstats-end.txt" 2>&1
cat /proc/net/dev > "$OUT/net-dev-end.txt" 2>&1
cat /proc/net/softnet_stat > "$OUT/softnet-end.txt" 2>&1
cat /proc/buddyinfo > "$OUT/buddyinfo-end.txt" 2>&1
cat /proc/zoneinfo > "$OUT/zoneinfo-end.txt" 2>&1
cat /proc/slabinfo > "$OUT/slabinfo-end.txt" 2>&1
cat /proc/pressure/cpu > "$OUT/pressure-cpu-end.txt" 2>&1
cat /proc/pressure/io > "$OUT/pressure-io-end.txt" 2>&1
cat /proc/pressure/memory > "$OUT/pressure-memory-end.txt" 2>&1
cat /sys/kernel/debug/wakeup_sources > "$OUT/wakeup-sources-end.txt" 2>&1
cat /sys/kernel/debug/suspend_stats > "$OUT/suspend-stats-end.txt" 2>&1
cat /sys/kernel/debug/clk/clk_summary > "$OUT/clk-summary-end.txt" 2>&1
cat /sys/kernel/debug/regulator/regulator_summary > "$OUT/regulator-summary-end.txt" 2>&1
cat /sys/kernel/debug/sched/debug > "$OUT/sched-debug-end.txt" 2>&1
cat /sys/power/wakeup_count > "$OUT/wakeup-count-end.txt" 2>&1
{
    for dir in /sys/module/msm_thermal/parameters \
        /sys/class/thermal/thermal_message \
        /sys/devices/virtual/thermal/thermal_message; do
        [ -d "$dir" ] || continue
        find "$dir" -maxdepth 1 -type f -print -exec cat {} \;
    done
} > "$OUT/vendor-thermal-controls-end.txt" 2>&1
find /sys/devices/system/cpu/cpu[0-9]*/cpuidle -maxdepth 2 -type f 2>/dev/null \
    -print -exec cat {} \; > "$OUT/cpuidle-end.txt" 2>&1
find /sys/class/devfreq -maxdepth 3 -type f \( -name cur_freq -o -name min_freq -o -name max_freq -o -name governor \) 2>/dev/null \
    -print -exec cat {} \; > "$OUT/devfreq-end.txt" 2>&1
ps -A -o USER,PID,PPID,NAME,ARGS > "$OUT/processes-end.txt" 2>&1 || ps -A > "$OUT/processes-end.txt" 2>&1
snapshot dumpsys-battery-end.txt dumpsys battery
snapshot dumpsys-batterystats-end.txt dumpsys batterystats
snapshot dumpsys-thermal-end.txt dumpsys thermalservice
snapshot dumpsys-power-end.txt dumpsys power
snapshot dumpsys-deviceidle-end.txt dumpsys deviceidle
snapshot dumpsys-alarm-end.txt dumpsys alarm
snapshot dumpsys-jobscheduler-end.txt dumpsys jobscheduler
snapshot dumpsys-cpuinfo-end.txt dumpsys cpuinfo
snapshot dumpsys-meminfo-end.txt dumpsys meminfo
snapshot dumpsys-sensorservice-end.txt dumpsys sensorservice
snapshot dumpsys-display-end.txt dumpsys display
snapshot dumpsys-activity-processes-end.txt dumpsys activity processes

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
