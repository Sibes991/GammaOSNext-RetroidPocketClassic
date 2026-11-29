#!/usr/bin/env bash
# inspect_gpu_readonly.sh - READ-ONLY GPU / Vulkan inventory of a Retroid Pocket Classic
# (Snapdragon G1 Gen 2, Adreno 613 / "A12") over adb. Run from the PC (Git Bash).
# It only runs getprop/dumpsys/cmd gpu vkjson/settings get/pm list/ls/cat/md5sum/grep.
# It writes NOTHING on the device and changes no setting. Output is saved locally.
#   ./inspect_gpu_readonly.sh [outdir]
#   USE_SU=1 ./inspect_gpu_readonly.sh   # also read root-only nodes via su -c (still read-only)
set -u
OUTDIR="${1:-rpc_gpu_inspect_$(date +%Y%m%d_%H%M%S)}"
mkdir -p "$OUTDIR"
LOG="$OUTDIR/inspect.txt"
adb get-state >/dev/null 2>&1 || { echo "no adb device"; exit 1; }

run()   { echo "### $1" >>"$LOG"; adb shell "$1" >>"$LOG" 2>&1; echo >>"$LOG"; }
runsu() { [ "${USE_SU:-0}" = 1 ] || return 0; echo "### (su) $1" >>"$LOG"; adb shell "su -c '$1'" >>"$LOG" 2>&1; echo >>"$LOG"; }

# 1. identity / which driver the loader will pick
run "getprop | grep -E 'ro.product.(model|device)|ro.board.platform|ro.soc.(model|manufacturer)|ro.hardware(.vulkan|.egl)?\]|ro.vndk.version|ro.build.version.(sdk|release)|ro.vendor.build.(fingerprint|date)|ro.gfx.driver|ro.hwui.use_vulkan|debug.hwui.renderer|debug.renderengine|ro.surface_flinger|gammaos|vulkan'"
run "uname -a"
# 2. GLES + Vulkan driver versions (GLES string carries V@06xx.yy)
run "dumpsys SurfaceFlinger | grep -i -E 'GLES|RenderEngine|vulkan|backend' | head -20"
adb shell "cmd gpu vkjson" >"$OUTDIR/vkjson.json" 2>&1
run "cmd gpu vkjson | grep -o -E '\"(apiVersion|driverVersion|deviceName|vendorID|deviceID)\": *[^,]*' | head -10"
run "cmd gpu vkjson | grep -o '\"extensionName\"' | wc -l"
run "dumpsys gpu | head -60"
run "pm list features | grep -i -E 'vulkan|opengles'"
run "getprop ro.gfx.driver.0; getprop ro.gfx.driver.1; getprop ro.hardware.vulkan; getprop ro.hardware.egl"
# 3. updatable-driver / game-driver state (system-side driver override hooks)
for k in updatable_driver_all_apps updatable_driver_production_opt_in_apps updatable_driver_production_opt_out_apps updatable_driver_prerelease_opt_in_apps game_driver_all_apps angle_gl_driver_selection_pkgs; do
  run "settings get global $k"
done
# 4. driver files on disk
run "ls -la /vendor/lib64/hw/ | grep -i -E 'vulkan|gralloc|mapper'"
run "ls -la /system/lib64/hw/ 2>/dev/null | grep -i vulkan; ls -la /odm/lib64/hw/ 2>/dev/null | grep -i vulkan"
run "ls -la /vendor/lib64/egl/"
run "md5sum /vendor/lib64/hw/vulkan.adreno.so /vendor/lib64/egl/libGLESv2_adreno.so /vendor/lib64/libgsl.so 2>&1"
run "grep -a -o -m 3 'V@[0-9][0-9.]*' /vendor/lib64/hw/vulkan.adreno.so 2>&1 | head -3"
run "grep -a -o -m 3 'V@[0-9][0-9.]*' /vendor/lib64/egl/libGLESv2_adreno.so 2>&1 | head -3"
run "ls -la /vendor/firmware/ 2>/dev/null | grep -i -E 'a6|a66|gen6|gmu|sqe|zap'"
run "mount | grep -E ' /vendor | /system | /vendor_dlkm ' ; mount | grep -i vulkan"
# 5. KGSL / devfreq state (plain reads)
K=/sys/class/kgsl/kgsl-3d0
for n in gpu_model gpu_available_frequencies max_gpuclk gpuclk num_pwrlevels default_pwrlevel min_pwrlevel max_pwrlevel thermal_pwrlevel idle_timer force_clk_on force_bus_on force_rail_on force_no_nap bus_split gpu_busy_percentage gpubusy throttling acd ifpc preemption reset_count gpu_llc_slice_enable devfreq/governor devfreq/available_governors devfreq/available_frequencies devfreq/min_freq devfreq/max_freq devfreq/cur_freq devfreq/target_freq devfreq/polling_interval; do
  run "echo -n '$n = '; cat $K/$n 2>&1"
done
run "for d in /sys/class/devfreq/*; do echo \"\$d gov=\$(cat \$d/governor 2>/dev/null) cur=\$(cat \$d/cur_freq 2>/dev/null) min=\$(cat \$d/min_freq 2>/dev/null) max=\$(cat \$d/max_freq 2>/dev/null)\"; done"
run "for z in /sys/class/thermal/thermal_zone*; do echo \"\$(cat \$z/type 2>/dev/null) \$(cat \$z/temp 2>/dev/null)\"; done | grep -i -E 'gpu|cpu|skin|batt|soc|xo' | head -40"
run "getprop persist.gammaos.performance_mode; getprop | grep -i -E 'fan|perf_mode'"
run "cat /sys/devices/system/cpu/cpufreq/policy*/scaling_governor /sys/devices/system/cpu/cpufreq/policy*/scaling_max_freq 2>&1"
# 6. kernel side (KGSL module + gpucc clock module that holds the 1010 MHz table)
run "ls -la /vendor_dlkm/lib/modules/ 2>/dev/null | grep -i -E 'kgsl|gpucc|gpu'; ls -la /vendor/lib/modules/ 2>/dev/null | grep -i -E 'kgsl|gpucc|gpu'"
run "lsmod 2>/dev/null | grep -i -E 'kgsl|gpucc|msm_drm'"
runsu "cat /proc/cmdline"
runsu "ls /sys/module/ | grep -i -E 'kgsl|gpucc'"
# 7. which apps here can bring their own driver (AdrenoTools-capable)
run "pm list packages | grep -i -E 'gamehub|gamenative|winlator|eden|citron|sudachi|dolphin|azahar|ppsspp|nethersx2|armsx2|aethersx2|vita3k|retroarch|flycast|drastic|3dmark'"
echo "saved: $LOG and $OUTDIR/vkjson.json"
