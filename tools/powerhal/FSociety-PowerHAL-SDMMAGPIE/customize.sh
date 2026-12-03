#!/system/bin/sh

ui_print "- FSociety PowerHAL SDMMAGPIE"

SOC_ID="$(cat /sys/devices/soc0/soc_id 2>/dev/null)"
MACHINE="$(cat /sys/devices/soc0/machine 2>/dev/null)"

if [ "$SOC_ID" != "365" ] || [ "$MACHINE" != "SDMMAGPIE" ]; then
    abort "! Unsupported target: soc_id=$SOC_ID machine=$MACHINE"
fi

if [ ! -f /vendor/etc/perf/perfboostsconfig.xml ]; then
    abort "! /vendor/etc/perf/perfboostsconfig.xml not found"
fi

ui_print "- Target verified: SDMMAGPIE (SoC 365)"
ui_print "- Installing systemless Perf HAL configuration"
ui_print "- Reboot is required"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/customize.sh" 0 0 0755
