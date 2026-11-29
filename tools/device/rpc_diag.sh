#!/system/bin/sh
# Read-only state dump for the Retroid Pocket Classic fixes. Changes nothing.
#   adb push tools/rpc_diag.sh /data/local/tmp/ && adb shell su -c sh /data/local/tmp/rpc_diag.sh
p() { printf '%-44s %s\n' "$1" "$2"; }
hdr() { echo; echo "== $1"; }

hdr "Build"
p ro.build.version.release "$(getprop ro.build.version.release)"
p ro.gammaos.build.version "$(getprop ro.gammaos.build.version)"
p ro.vndk.version "$(getprop ro.vndk.version)"
p ro.vendor.build.fingerprint "$(getprop ro.vendor.build.fingerprint)"
p ro.gammaos.device "$(getprop ro.gammaos.device)"
p selinux "$(getenforce 2>/dev/null)"

hdr "Shutdown hook"
grep -n 'instant_shutdown' /vendor/etc/init/init.gammaos_power.rc 2>/dev/null
p "sys.powerctl (empty on LineageOS 21)" "'$(getprop sys.powerctl)'"
p sys.shutdown.requested "'$(getprop sys.shutdown.requested)'"
p persist.gammaos.rpc.fast_shutdown "$(getprop persist.gammaos.rpc.fast_shutdown)"
head -3 /vendor/bin/instant_shutdown_service.sh 2>/dev/null
grep -E ' /vendor/bin/(instant_shutdown_service|setclock_|setfan_auto)' /proc/mounts
tail -3 /data/powerctl.log 2>/dev/null

hdr "Performance mode"
p persist.gammaos.performance_mode "$(getprop persist.gammaos.performance_mode)"
p sys.screen.state "$(getprop sys.screen.state)"
p sys.gammaos.rpclassic "$(getprop sys.gammaos.rpclassic) clocks=$(getprop sys.gammaos.rpclassic.clocks)"
for c in policy0 policy6; do
    d=/sys/devices/system/cpu/cpufreq/$c
    p "$c" "$(cat $d/scaling_governor) $(cat $d/scaling_min_freq)-$(cat $d/scaling_max_freq) cur=$(cat $d/scaling_cur_freq)"
    p "$c available" "$(cat $d/scaling_available_frequencies 2>/dev/null)"
done
g="/sys/devices/platform/soc/3d00000.qcom,kgsl-3d0/devfreq/3d00000.qcom,kgsl-3d0"
p gpu "$(cat "$g/governor") $(cat "$g/min_freq")-$(cat "$g/max_freq") cur=$(cat "$g/cur_freq") poll=$(cat "$g/polling_interval")"
p "gpu available" "$(cat "$g/available_frequencies" 2>/dev/null)"

hdr "Fan"
p persist.gammaos.fan_mode "$(getprop persist.gammaos.fan_mode) auto=$(getprop persist.gammaos.fan_mode_auto)"
for z in 22 23 28; do p "thermal_zone$z" "$(cat /sys/class/thermal/thermal_zone$z/type) $(cat /sys/class/thermal/thermal_zone$z/temp)"; done
p pwm "state=$(cat /sys/class/gpio5_pwm2/state 2>/dev/null) duty=$(cat /sys/class/gpio5_pwm2/duty 2>/dev/null)/$(cat /sys/class/gpio5_pwm2/period 2>/dev/null)"

hdr "Controller"
p "vendor gammapad" "$(pidof gammapad) init.svc=$(getprop init.svc.gammapad)"
p persist.gammaos.gamepad.enable "$(getprop persist.gammaos.gamepad.enable)"
for k in abxy_swap analog_to_dpad invert_left invert_right global_sensitivity; do p "gamepad.$k" "$(getprop persist.gammaos.gamepad.$k)"; done
for k in abxyswap dpadanalogswap leftstickinvert rightstickinvert analogsensitivity analogdeadzone; do p "legacy.$k" "$(getprop persist.gammaos.$k)"; done
for f in ABXY_LAYOUT DPAD_ANALOG_SWAP LEFTSTICKINVERT RIGHTSTICKINVERT ANALOGSENSITIVITY DEADZONE; do p "/data/GammaPad/$f" "$(cat /data/GammaPad/$f 2>/dev/null)"; done

hdr "Audio"
p persist.sys.gammaeq.enable "$(getprop persist.sys.gammaeq.enable)"
p vendor.audio_hal.period_size "$(getprop vendor.audio_hal.period_size)"
dumpsys media.audio_flinger 2>/dev/null | grep -iE 'underrun|Frames written' | head -8
