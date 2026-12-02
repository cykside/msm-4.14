#!/system/bin/sh
# FSociety UCLAMP Performance profile for FK Kernel Manager Scripts Manager.

find_cpu_cgroup() {
    if [ -d /dev/cpuctl ]; then
        printf '%s
' /dev/cpuctl
        return
    fi
    awk '$3 == "cgroup" && $4 ~ /(^|,)cpu(,|$)/ { print $2; exit }' /proc/mounts
}

write_knob() {
    path="$1"
    value="$2"
    if [ -e "$path" ] && [ -w "$path" ]; then
        printf '%s
' "$value" > "$path"
        return 0
    fi
    return 1
}

set_group() {
    group="$1"
    min="$2"
    max="$3"
    latency="$4"
    boosted="$5"
    dir="$CPU_CGROUP/$group"

    [ -d "$dir" ] || return 0

    write_knob "$dir/uclamp.min" "$min" || write_knob "$dir/cpu.uclamp.min" "$min" || true
    write_knob "$dir/uclamp.max" "$max" || write_knob "$dir/cpu.uclamp.max" "$max" || true
    write_knob "$dir/uclamp.latency_sensitive" "$latency" ||         write_knob "$dir/cpu.uclamp.latency_sensitive" "$latency" || true
    write_knob "$dir/uclamp.boosted" "$boosted" ||         write_knob "$dir/cpu.uclamp.boosted" "$boosted" || true
}

CPU_CGROUP="${CPU_CGROUP:-$(find_cpu_cgroup)}"
if [ -z "$CPU_CGROUP" ] || [ ! -d "$CPU_CGROUP" ]; then
    echo "FSociety UCLAMP: CPU cgroup mount not found" >&2
    exit 1
fi

set_group "audio-app" "10" "100" "1" "1"
set_group "background" "0" "70" "0" "0"
set_group "camera-daemon" "20" "100" "1" "1"
set_group "dex2oat" "0" "80" "0" "0"
set_group "foreground" "10" "100" "1" "1"
set_group "foreground_window" "10" "100" "1" "1"
set_group "nnapi-hal" "10" "100" "1" "1"
set_group "restricted" "0" "70" "0" "0"
set_group "rt" "10" "100" "1" "1"
set_group "system-background" "0" "70" "0" "0"
set_group "top-app" "20" "100" "1" "1"

if command -v log >/dev/null 2>&1; then
    log -t FSociety-FKM "UCLAMP Performance profile applied"
fi
echo "FSociety UCLAMP Performance profile applied"
