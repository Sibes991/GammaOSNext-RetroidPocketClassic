#!/system/bin/sh
# rpc-memory - conservative memory/process defaults for Wine (GameNative/GameHub) and
# emulators on GammaOS (Android 13 v1.0.0 or Android 14 1.4/1.5) on the Retroid Pocket Classic.
#
# Default ON (low risk, fully reverted by uninstall.sh):
#   - phantom process killer off: Settings.Global settings_enable_monitor_phantom_procs=false
#     (Android 12L/13/14; wins over the Developer-options toggle, which only writes the
#     persist.sys.fflag.override prop) and activity_manager max_phantom_processes raised (12/13).
# Everything else is OPT-IN via config.sh next to this file. Nothing here touches PSI stall
# thresholds: values above 1000 ms make lmkd exit and stall system_server (crDroid #1187).
MODDIR=${0%/*}
LOG=/data/local/tmp/rpc-memory.log

PHANTOM_OFF=1          # 1 = stop Android killing app CHILD processes (the 32-child cap and their
                       # excessive-CPU kills). Does NOT stop the cached-app freezer or the
                       # excessive-CPU kill of the app's own main process while it is cached.
BG_PROCESS_LIMIT=      # e.g. 4 : GammaOS A14 persist.gammaos.bg_process_limit (max cached apps); -1 = system default
LMK_KILL_HEAVIEST=     # 1 = lmkd kills the largest eligible process first (fewer kills)
PAGE_CLUSTER=          # 0 = swap-in one page at a time from zram (vendor scripts often intend 0)
SD_READ_AHEAD_KB=      # e.g. 512 : read-ahead of the microSD card block device (found by type)
ZRAM_ALGO=             # e.g. lz4 : only if listed in /sys/block/zram0/comp_algorithm
ZRAM_SIZE_MB=          # e.g. 3072 : clamped to 512..4096; empty keeps the current size
[ -f "$MODDIR/config.sh" ] && . "$MODDIR/config.sh"

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 2; done
# Let GammaOS's own post-boot jobs (phh-on-boot.sh sleeps 40 s, then compacts for 60 s) settle.
sleep 30
log "start (sdk $(getprop ro.build.version.sdk), $(getprop ro.gammaos.build.version))"

if [ "$PHANTOM_OFF" = "1" ]; then
    settings put global settings_enable_monitor_phantom_procs false && log "phantom monitor off"
    device_config put activity_manager max_phantom_processes 2147483647 && log "max_phantom_processes raised"
fi

if [ -n "$BG_PROCESS_LIMIT" ]; then
    case "$BG_PROCESS_LIMIT" in -1|[0-9]|[0-9][0-9]) setprop persist.gammaos.bg_process_limit "$BG_PROCESS_LIMIT" && log "bg_process_limit=$BG_PROCESS_LIMIT" ;; *) log "bad BG_PROCESS_LIMIT ignored" ;; esac
fi

if [ "$LMK_KILL_HEAVIEST" = "1" ]; then
    # Mapped by SettingsToPropertiesMapper to persist.device_config.lmkd_native.kill_heaviest_task,
    # which lmkd.rc turns into "lmkd --reinit".
    device_config put lmkd_native kill_heaviest_task true && log "lmkd kill_heaviest_task=true"
fi

if [ -n "$PAGE_CLUSTER" ]; then
    case "$PAGE_CLUSTER" in [0-3]) echo "$PAGE_CLUSTER" > /proc/sys/vm/page-cluster && log "page-cluster=$PAGE_CLUSTER" ;; esac
fi

if [ -n "$SD_READ_AHEAD_KB" ]; then
    SDDEV=""
    for b in /sys/block/mmcblk*; do
        [ "$(cat $b/device/type 2>/dev/null)" = SD ] && { SDDEV=$b; break; }
    done
    if [ -z "$SDDEV" ]; then
        log "no microSD block device found, read-ahead unchanged"
    else
        case "$SD_READ_AHEAD_KB" in 128|256|512|1024|2048) echo "$SD_READ_AHEAD_KB" > $SDDEV/queue/read_ahead_kb && log "${SDDEV##*/} read_ahead_kb=$SD_READ_AHEAD_KB" ;; *) log "bad SD_READ_AHEAD_KB ignored" ;; esac
    fi
fi

if [ -n "$ZRAM_ALGO" ] && [ -b /dev/block/zram0 ]; then
    Z=/sys/block/zram0
    if ! grep -qw "$ZRAM_ALGO" $Z/comp_algorithm; then
        log "zram: $ZRAM_ALGO not supported ($(cat $Z/comp_algorithm)), unchanged"
    elif grep -q "\[$ZRAM_ALGO\]" $Z/comp_algorithm && [ -z "$ZRAM_SIZE_MB" ]; then
        log "zram: already $ZRAM_ALGO"
    else
        size=$(cat $Z/disksize)
        if [ -n "$ZRAM_SIZE_MB" ]; then
            mb=$ZRAM_SIZE_MB; [ "$mb" -lt 512 ] && mb=512; [ "$mb" -gt 4096 ] && mb=4096
            size=$((mb * 1024 * 1024))
        fi
        # swapoff pulls everything back into RAM; only do it while zram holds little.
        used_kb=$(awk '/zram0/ {print $4}' /proc/swaps)
        avail_kb=$(awk '/MemAvailable/ {print $2}' /proc/meminfo)
        if [ -n "$used_kb" ] && [ "$used_kb" -gt 0 ] && [ $((used_kb * 2)) -gt "$avail_kb" ]; then
            log "zram: $used_kb kB in use vs $avail_kb kB available, not resetting now"
        elif swapoff /dev/block/zram0; then
            echo 1 > $Z/reset
            echo "$ZRAM_ALGO" > $Z/comp_algorithm
            echo "$size" > $Z/disksize
            mkswap /dev/block/zram0 >/dev/null && swapon /dev/block/zram0 -p 32767 \
                && log "zram: $(cat $Z/comp_algorithm) disksize=$size" \
                || log "zram: mkswap/swapon FAILED, zram is off until reboot"
        else
            log "zram: swapoff failed, unchanged"
        fi
    fi
fi
log "done"
