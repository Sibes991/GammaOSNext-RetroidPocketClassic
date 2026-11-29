#!/usr/bin/env bash
# rpc_identify.sh - read-only identification dump for a Retroid Pocket Classic (RPC)
# Run from Git Bash (Windows), Linux or macOS with adb in PATH and USB debugging on.
# It only READS from the device: no pushes, no writes, no reboots.
# Root (Magisk) is used only if available, for files the shell user cannot read;
# approve the Magisk prompt on the device when it appears, or deny it and the
# script falls back to non-root reads.
#
# Decision key (from the original-board vs Rev Q device trees):
#   qcom,board-id 00 00 00 22 ...  -> original board (pre-March-2026), DTB "Ravelin IDP"
#   qcom,board-id 00 01 00 0b ...  -> Rev Q board (March-2026+), needs RPClassicQ firmware
#   /proc/cmdline msm_drm.dsi_display0=qcom,mdss_dsi_g1392_... -> original panel (g1392)
set -u
# Stop Git Bash (MSYS) from rewriting /proc/... arguments into Windows paths.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

OUT="rpc_identify_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$OUT"
LOG="$OUT/summary.txt"

say() { printf '%s\n' "$*" | tee -a "$LOG"; }
sh_() { adb shell "$1" 2>&1 | tr -d '\r'; }
# root read with fallback to plain shell
rsh() { local r; r=$(adb shell "su -c '$1'" 2>/dev/null | tr -d '\r'); if [ -n "$r" ]; then printf '%s\n' "$r"; else sh_ "$1"; fi; }

say "== adb devices =="; adb devices -l 2>&1 | tr -d '\r' | tee -a "$LOG"
if ! adb get-state >/dev/null 2>&1; then say "No device in adb 'device' state. Enable USB debugging and accept the prompt."; exit 1; fi

say ""; say "== Root available? =="
if adb shell "su -c id" 2>/dev/null | grep -q "uid=0"; then say "yes (Magisk su)"; else say "no (non-root reads only)"; fi

say ""; say "== Key properties =="
for p in ro.product.manufacturer ro.product.brand ro.product.model ro.product.device ro.product.name \
         ro.product.vendor.model ro.product.vendor.device ro.board.platform ro.boot.hardware \
         ro.soc.manufacturer ro.soc.model ro.hardware ro.boot.hwversion ro.boot.hw_version \
         ro.build.display.id ro.build.version.release ro.build.version.incremental ro.build.fingerprint \
         ro.vendor.build.fingerprint ro.vendor.build.date ro.vendor.build.version.incremental \
         ro.vndk.version ro.board.api_level ro.board.first_api_level ro.product.first_api_level \
         ro.vendor.api_level ro.build.version.sdk ro.boot.slot_suffix ro.boot.verifiedbootstate \
         ro.boot.flash.locked ro.boot.vbmeta.device_state ro.treble.enabled ro.bootimage.build.date \
         ro.serialno ro.boot.serialno persist.sys.gammaos.version ro.gammaos.version; do
  v=$(sh_ "getprop $p"); [ -n "$v" ] && say "$p=$v"
done
sh_ "getprop" > "$OUT/getprop_full.txt"

say ""; say "== Kernel =="
say "$(sh_ 'uname -a')"
say "cmdline: $(rsh 'cat /proc/cmdline')"

say ""; say "== Device tree identity (bootloader-selected DTB) =="
say "model: $(rsh 'cat /proc/device-tree/model' | tr -d '\000')"
say "compatible: $(rsh 'cat /proc/device-tree/compatible' | tr '\000' ' ')"
say "qcom,board-id (hex bytes): $(rsh 'od -An -tx1 /proc/device-tree/qcom,board-id' | tr -s ' \n' ' ')"
say "qcom,msm-id   (hex bytes): $(rsh 'od -An -tx1 /proc/device-tree/qcom,msm-id' | tr -s ' \n' ' ')"

say ""; say "== Qualcomm socinfo =="
for f in machine family soc_id revision hw_platform platform_subtype platform_subtype_id platform_version \
         raw_id raw_version foundry_id pmic_model pmic_die_revision; do
  v=$(sh_ "cat /sys/devices/soc0/$f 2>/dev/null"); [ -n "$v" ] && say "soc0/$f=$v"
done

say ""; say "== Panel / display hints =="
rsh 'dmesg 2>/dev/null | grep -i -E "dsi_panel|mdss_dsi|panel name|dsi_display|g1392|ch13726|ft8726" | head -40' | tee -a "$LOG"
say "$(sh_ 'dumpsys display 2>/dev/null | grep -m3 -E "mBaseDisplayInfo|PhysicalDisplayInfo|renderFrameRate"')"

say ""; say "== Input / controller MCU =="
sh_ 'cat /proc/bus/input/devices' > "$OUT/input_devices.txt"
grep -E '^N: ' "$OUT/input_devices.txt" | tee -a "$LOG"
say "UART nodes: $(sh_ 'ls /dev/ttyHS* 2>/dev/null' | tr '\n' ' ')"
say "gamepad daemons: $(sh_ 'ps -A -o NAME 2>/dev/null' | grep -i -E 'pad|gamepad|retroid|rsinput|gammapad' | tr '\n' ' ')"

say ""; say "== Memory / storage =="
say "$(sh_ 'grep MemTotal /proc/meminfo')"
say "$(sh_ 'cat /sys/block/mmcblk0/size 2>/dev/null') sectors on mmcblk0 (512 B each)"
say "eMMC name: $(sh_ 'cat /sys/block/mmcblk0/device/name 2>/dev/null')  manfid: $(sh_ 'cat /sys/block/mmcblk0/device/manfid 2>/dev/null')"
sh_ 'df -h /data /sdcard 2>/dev/null' | tee -a "$LOG"
rsh 'ls -l /dev/block/by-name/' > "$OUT/by-name.txt"
rsh 'lpdump 2>/dev/null' > "$OUT/lpdump.txt"
say "partitions listed: $(grep -c -- '->' "$OUT/by-name.txt" 2>/dev/null)  (see by-name.txt, lpdump.txt)"

say ""; say "== Battery =="
for f in capacity status health charge_full charge_full_design cycle_count temp; do
  v=$(sh_ "cat /sys/class/power_supply/battery/$f 2>/dev/null"); [ -n "$v" ] && say "battery/$f=$v"
done

say ""; say "== Shutdown script present (GammaOS A14 power-off hang, issue #420) =="
say "$(sh_ 'ls -l /vendor/bin/instant_shutdown_service.sh /vendor/etc/init/init.gammaos_power.rc 2>&1')"

say ""; say "== Verdict =="
BID=$(rsh 'od -An -tx1 /proc/device-tree/qcom,board-id' | tr -s ' \n' ' ')
case "$BID" in
  *"00 00 00 22"*) say "board-id 0x22: ORIGINAL board (pre-March-2026). System-only A14 GSI path (issue #420) applies." ;;
  *"00 01 00 0b"*) say "board-id 0x1000b: REV Q board (March-2026+). Do NOT flash GammaOS v1.0.0 boot/dtbo/vendor_boot." ;;
  *) say "board-id not recognised ('$BID'); compare against ROCKNIX sm4450-retroid-pocket-classic*.dts before flashing anything." ;;
esac
say "Full output in: $OUT/"
