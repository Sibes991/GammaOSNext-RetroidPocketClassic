#!/bin/sh
# inspect-memory.sh - READ-ONLY memory / process / storage / boot baseline for GammaOS on the
# Retroid Pocket Classic (or any Android 12-14 device). Runs on the PC and talks to the device
# over adb. It changes nothing on the device, with ONE opt-in exception: with ROOT=1 and a
# TESTFILE set, it drops the clean page cache (echo 3 > drop_caches) right before the read test
# so the test measures the storage and not RAM. Dropping clean cache loses no data.
#
#   sh inspect-memory.sh                       # non-root capture
#   ROOT=1 sh inspect-memory.sh                # plus root-only reads via Magisk su
#   ROOT=1 TESTFILE=/sdcard/ROMs/ps2/game.iso sh inspect-memory.sh   # plus a 256 MB read test
#   TESTFILE=/storage/XXXX-XXXX/ROMs/game.iso ...                    # same test on the SD card
#
# Run it three times: (1) idle 3 minutes after boot, (2) with GameNative/GameHub in a game,
# (3) right after that game is closed. Diff the files.
set -u
# Git Bash on Windows rewrites arguments that start with "/" into Windows paths; stop that.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

ADB="${ADB:-adb}"
ROOT="${ROOT:-0}"
TESTFILE="${TESTFILE:-}"
OUT="${1:-rpc-memory-$(date +%Y%m%d-%H%M%S).txt}"

sec() { printf '\n===== %s =====\n' "$1"; }
d()   { printf -- '$ %s\n' "$1"; "$ADB" shell "$1" 2>&1 | tr -d '\r'; }
# Root commands: passed to "su -c" inside single quotes, so they must not contain single quotes.
r()   {
    if [ "$ROOT" = 1 ]; then
        printf -- '# %s\n' "$1"; "$ADB" shell "su -c '$1'" 2>&1 | tr -d '\r'
    else
        printf -- '# (skipped, needs ROOT=1) %s\n' "$1"
    fi
}

"$ADB" get-state >/dev/null 2>&1 || { echo "no device: connect it and enable USB debugging"; exit 1; }

{
sec "identity"
d 'getprop ro.product.model; getprop ro.build.version.release; getprop ro.build.type; getprop ro.debuggable'
d 'getprop ro.gammaos.build.version; getprop ro.gammaos.variant; getprop ro.vndk.version; getprop ro.zygote'
d 'uname -r; getenforce; cat /proc/uptime'
d 'grep -o "cpufreq.default_governor=[a-z]*" /proc/cmdline'

sec "boot timing"
d 'getprop sys.boot_completed; getprop | grep -E "ro.boottime.(init|zygote|zygote_secondary|surfaceflinger|system_server|bootanim)]"'
d 'logcat -b events -d | grep -E "boot_progress_|sf_stop_bootanim|wm_boot_animation_done" | head -40'

sec "ART boot image / GC (PRODUCT_ENABLE_UFFD_GC check)"
d 'getprop ro.dalvik.vm.enable_uffd_gc; getprop persist.device_config.runtime_native_boot.enable_uffd_gc_2; getprop persist.device_config.runtime_native_boot.force_disable_uffd_gc'
d 'getprop | grep -E "dalvik.vm.(madvise|usejit|systemuicompilerfilter|dex2oat-threads|boot-dex2oat-threads|heapsize|heapgrowthlimit)|pm.dexopt.(install|bg-dexopt|first-boot)"'
d 'logcat -d | grep -iE "Userfaultfd GC check failed|odrefresh|ImageSpace|Rejecting|boot image|dex2oat.*boot" | head -40'
r 'for p in system_server zygote64; do pid=$(pidof $p); echo $p pid=$pid; grep -E boot.*art /proc/$pid/maps | awk {print\$NF} | sort -u | head -8; echo userfaultfd_fds=$(ls -l /proc/$pid/fd 2>/dev/null | grep -c userfaultfd); done'
r 'ls -la /data/misc/apexdata/com.android.art/dalvik-cache/arm64/ 2>&1 | head -20; ls -la /data/misc/odrefresh/ 2>&1 | head'

sec "memory totals"
d 'cat /proc/meminfo'
d 'for f in memory cpu io; do echo "-- $f"; cat /proc/pressure/$f; done'
d 'grep -E "^(pswpin|pswpout|pgmajfault|workingset_refault|allocstall|pgscan_kswapd|pgscan_direct|pgsteal_kswapd|pgsteal_direct|compact_stall|oom_kill)" /proc/vmstat'
d 'dumpsys meminfo | sed -n "/by OOM adjustment/,/by category/p" | head -80'
d 'dumpsys meminfo | tail -12'

sec "zram / swap / vm sysctls"
d 'cat /proc/swaps; getprop persist.gammaos.swap.size_mb'
d 'for f in disksize comp_algorithm mm_stat io_stat max_comp_streams backing_dev; do echo "-- zram0/$f"; cat /sys/block/zram0/$f 2>&1; done'
d 'for f in swappiness page-cluster watermark_scale_factor watermark_boost_factor min_free_kbytes extra_free_kbytes vfs_cache_pressure dirty_ratio dirty_background_ratio; do printf "%s=" $f; cat /proc/sys/vm/$f 2>&1; done'

sec "lmkd"
d 'getprop | grep -E "lmk|lmkd|ro.config.low_ram|ro.config.per_app_memcg"'
d 'logcat -d -s lowmemorykiller | tail -30'
d 'dumpsys activity exit-info | grep -oE "reason=[0-9]+ \([A-Z_ ]+\)" | sort | uniq -c | sort -rn | head -20'

sec "phantom process killer / cached apps / freezer"
d 'settings get global settings_enable_monitor_phantom_procs; getprop persist.sys.fflag.override.settings_enable_monitor_phantom_procs; device_config get activity_manager max_phantom_processes'
d 'dumpsys activity settings | grep -iE "phantom|max_cached|cached_processes|empty|freez|compact|use_tiered" | head -40'
d 'device_config list activity_manager_native_boot 2>&1 | head; getprop persist.gammaos.bg_process_limit; getprop persist.gammaos.lazy32; getprop ro.zygote.disable_secondary'
d 'dumpsys activity processes | grep -iE -A25 "phantom" | head -40'
d 'logcat -d | grep -iE "phantom|excessive cpu" | tail -20'

sec "processes"
d 'ps -A | wc -l; ps -A | grep -cE "^u0_a"'
d 'ps -A -o RSS,PID,PPID,USER,NAME | sort -rn | head -35'
d 'ps -A -o USER | sort | uniq -c | sort -rn | head -15'
d 'ps -A -o PID,PPID,USER,NAME | grep -E "zygote|wine|box64|box86|Xserver|pulse|proot"'
d 'pm list packages | grep -iE "gamenative|gamehub|egggame|xiaoji|winlator|daijish|retroarch|ppsspp|dolphin|sx2|eden|citron|azahar"'

sec "storage: mounts, FUSE, block queues"
d 'mount | grep -E " /data | /storage|/mnt/media_rw|/mnt/user/0| fuse " | head -30'
d 'df -h /data /storage/* 2>/dev/null'
d 'getprop persist.sys.fuse.passthrough.enable; getprop | grep -iE "fuse|sdcardfs|vold_app_data_isolation"'
d 'logcat -d | grep -i "FuseDaemon" | head -10'
d 'for b in /sys/block/mmcblk*; do echo "-- $b"; for f in scheduler read_ahead_kb nr_requests rotational; do printf "%s=" $f; cat $b/queue/$f 2>&1; done; done'
d 'for b in /sys/class/bdi/*; do printf "%s read_ahead_kb=" $b; cat $b/read_ahead_kb 2>&1; done | head -20'
r 'du -sh /data/data/app.gamenative/files 2>/dev/null; du -sh /data/data/com.xiaoji.egggame 2>/dev/null; ls /data/data | grep -i -e gamenative -e egggame -e winlator'

if [ -n "$TESTFILE" ]; then
    sec "sequential read test of $TESTFILE (256 MB, output to /dev/null)"
    d "ls -l '$TESTFILE'"
    r 'sync; echo 3 > /proc/sys/vm/drop_caches'
    # if= is the existing file, of= is /dev/null: this only READS. Never edit these two operands.
    d "dd if='$TESTFILE' of=/dev/null bs=1048576 count=256 2>&1 | tail -1"
    d "dd if='$TESTFILE' of=/dev/null bs=1048576 count=256 2>&1 | tail -1"
    echo "(first dd = storage if ROOT=1 dropped caches, second dd = page cache)"
fi

sec "logging / debug cost"
d 'getprop | grep -E "logd|persist.log.tag|log.tag]"; logcat -g 2>&1 | head -8'
d 'logcat -b all -d | grep -c "avc:"; logcat -b all -d | wc -l'

sec "packages"
d 'pm list packages -s | wc -l; pm list packages -3 | wc -l; pm list packages -d'
d 'pm list packages -s -f | grep -iE "jelly|eleven|etar|recorder|seedvault|aperture|calculator|glimpse|updater|wallet|nfc|backgrounds|profiles|gammabrowser|latin"'
} > "$OUT"
echo "wrote $OUT"
