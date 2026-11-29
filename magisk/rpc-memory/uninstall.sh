#!/system/bin/sh
# Reverts what service.sh set. Magisk runs this early in the boot after the module is removed,
# before the settings provider exists, so the work waits for boot_completed in the background.
# Manual equivalent over adb (root not needed for the first three):
#   adb shell settings delete global settings_enable_monitor_phantom_procs
#   adb shell device_config delete activity_manager max_phantom_processes
#   adb shell device_config delete lmkd_native kill_heaviest_task
#   adb shell su -c "setprop persist.gammaos.bg_process_limit -1"
# zram, page-cluster and read-ahead are not persistent: they return to vendor values on reboot.
(
    until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 2; done
    sleep 10
    settings delete global settings_enable_monitor_phantom_procs
    device_config delete activity_manager max_phantom_processes
    device_config delete lmkd_native kill_heaviest_task
    setprop persist.device_config.lmkd_native.kill_heaviest_task ""
    [ -n "$(getprop persist.gammaos.bg_process_limit)" ] && setprop persist.gammaos.bg_process_limit -1
    echo "$(date '+%F %T') uninstalled, settings reverted" >> /data/local/tmp/rpc-memory.log
) </dev/null >/dev/null 2>&1 &
