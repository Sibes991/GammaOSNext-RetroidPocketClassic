#!/system/bin/sh
# rpc-perf-inspect.sh - READ-ONLY CPU / scheduler / thermal / fan / power-mode dump
# for the Retroid Pocket Classic (Qualcomm "ravelin", SM4450-class) on GammaOS.
#
# It only reads files and properties. It writes nothing on the device.
#
# Run from the PC (no push needed; the script is streamed over stdin):
#   adb shell sh -s < rpc-perf-inspect.sh > rpc-inspect-$(date +%Y%m%d-%H%M).txt
# Root view (adds debugfs/protected nodes, avc denials, other apps' tasks):
#   adb shell "su -c 'sh -s'" < rpc-perf-inspect.sh > rpc-inspect-root.txt
#
# Suggested captures (each one a separate file):
#   1. idle on the home screen, 2 minutes after boot, in each performance mode
#   2. right after a reboot with persist.gammaos.performance_mode=max (boot clobber check)
#   3. while a GameNative/GameHub game or emulator is running (run it from a second shell)

sec() { echo; echo "===== $* ====="; }
show() { # show <file>...  prints "path: value" for readable files
  for f in "$@"; do [ -r "$f" ] && printf '%s: %s\n' "$f" "$(cat "$f" 2>/dev/null | tr '\n' ' ')"; done
}

sec "identity"
echo "uid: $(id)"
for p in ro.product.model ro.product.vendor.device ro.vendor.build.fingerprint ro.vndk.version \
         ro.build.version.release ro.build.version.sdk ro.gammaos.build.version ro.gammaos.variant \
         ro.board.platform ro.soc.model ro.hardware ro.boot.hardware.sku; do
  printf '%s=%s\n' "$p" "$(getprop $p)"
done
echo "kernel: $(uname -a)"
show /sys/devices/soc0/machine /sys/devices/soc0/soc_id /sys/devices/soc0/chip_family /sys/devices/soc0/revision
echo "cmdline:"; cat /proc/cmdline 2>/dev/null | tr ' ' '\n' | grep -iE 'governor|selinux|cpufreq|isolcpus|nohz|rcu_nocbs|mem='
echo "selinux: $(getenforce 2>/dev/null)"
echo "uptime: $(cat /proc/uptime)"

sec "GammaOS mode / fan / sleep properties"
getprop | grep -iE 'gammaos\.(performance|fan|deep|sleep|swap)|sys\.screen\.state|gamma_tweak|vendor\.post_boot|sys\.boot_completed|init\.svc\.(setclock|setfan|kernel-post-boot|vendor\.power|perf-hal|poweropt|android\.thermal|vendor\.limits|retroidpad|gammapad|vendor\.msm_irqbalance|chre|vendor\.cnss_diag)'

sec "CPU topology"
for c in /sys/devices/system/cpu/cpu[0-9]*; do
  printf '%s online=%s capacity=%s\n' "${c##*/}" "$(cat $c/online 2>/dev/null || echo 1)" "$(cat $c/cpu_capacity 2>/dev/null)"
done
grep -E '^processor|CPU part' /proc/cpuinfo | paste - - 2>/dev/null || grep -E '^processor|CPU part' /proc/cpuinfo
echo "(0xd05 = Cortex-A55, 0xd41 = Cortex-A78)"

sec "cpufreq policies"
for p in /sys/devices/system/cpu/cpufreq/policy*; do
  echo "--- $p"
  show $p/related_cpus $p/affected_cpus $p/scaling_driver $p/scaling_governor $p/scaling_available_governors \
       $p/cpuinfo_min_freq $p/cpuinfo_max_freq $p/scaling_min_freq $p/scaling_max_freq \
       $p/scaling_cur_freq $p/cpuinfo_cur_freq $p/scaling_available_frequencies $p/dcvsh_freq_limit
  for t in $p/walt/* $p/schedutil/*; do [ -f "$t" ] && show "$t"; done
  [ -r $p/stats/time_in_state ] && { echo "time_in_state (10ms units):"; cat $p/stats/time_in_state; }
  show $p/stats/total_trans
done
echo "(cpuinfo_cur_freq below scaling_cur_freq under load = hardware LMh/DCVSH throttling)"

sec "WALT / scheduler sysctls"
for f in /proc/sys/walt/* /proc/sys/walt/input_boost/*; do [ -f "$f" ] && show "$f"; done
show /proc/sys/kernel/sched_boost /proc/sys/kernel/sched_util_clamp_min /proc/sys/kernel/sched_util_clamp_max \
     /proc/sys/kernel/sched_util_clamp_min_rt_default /proc/sys/kernel/sched_energy_aware \
     /proc/sys/kernel/sched_child_runs_first /proc/sys/kernel/sched_latency_ns

sec "core_ctl (silver/gold)"
for c in /sys/devices/system/cpu/cpu0/core_ctl /sys/devices/system/cpu/cpu6/core_ctl; do
  [ -d $c ] || continue
  echo "--- $c"; for f in $c/*; do [ -f "$f" ] && show "$f"; done
done
show /sys/devices/system/cpu/hyp_core_ctl/enable

sec "cpusets"
for g in /dev/cpuset /dev/cpuset/*; do
  [ -f "$g/cpus" ] || continue
  printf '%-40s cpus=%-6s tasks=%s\n' "$g" "$(cat $g/cpus)" "$(wc -l < $g/tasks 2>/dev/null)"
done

sec "cpuctl / uclamp"
for g in /dev/cpuctl /dev/cpuctl/*; do
  [ -d "$g" ] || continue
  [ -f "$g/cpu.uclamp.min" ] || [ -f "$g/cpu.shares" ] || continue
  printf '%-36s min=%s max=%s latency_sensitive=%s colocate=%s boost_no_override=%s shares=%s\n' "$g" \
   "$(cat $g/cpu.uclamp.min 2>/dev/null)" "$(cat $g/cpu.uclamp.max 2>/dev/null)" \
   "$(cat $g/cpu.uclamp.latency_sensitive 2>/dev/null)" "$(cat $g/cpu.uclamp.colocate 2>/dev/null)" \
   "$(cat $g/cpu.uclamp.sched_boost_no_override 2>/dev/null)" "$(cat $g/cpu.shares 2>/dev/null)"
done

sec "cgroup freezer (Deep Sleep)"
ls -d /sys/fs/cgroup/uid_*/pid_* 2>/dev/null | head -n 1 >/dev/null && echo "cgroup v2 app hierarchy present"
echo "frozen app cgroups (cgroup v2 cgroup.freeze=1):"
grep -l '^1' /sys/fs/cgroup/uid_*/cgroup.freeze /sys/fs/cgroup/uid_*/pid_*/cgroup.freeze /sys/fs/cgroup/apps/uid_*/pid_*/cgroup.freeze 2>/dev/null | head -n 40
dumpsys activity 2>/dev/null | grep -iE 'freezer|use_freezer|mFreezerEnabled' | head -n 5
grep -rl FROZEN /sys/fs/cgroup/freezer/*/freezer.state 2>/dev/null | head -n 40
show /sys/fs/cgroup/freezer/frozen/freezer.state

sec "cpuidle / LPM"
show /sys/devices/system/cpu/cpuidle/current_driver /sys/devices/system/cpu/cpuidle/current_governor_ro \
     /sys/devices/system/cpu/cpuidle/current_governor /sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled \
     /sys/power/mem_sleep /sys/power/state
for c in 0 6; do
  for s in /sys/devices/system/cpu/cpu$c/cpuidle/state*; do
    [ -d $s ] && printf 'cpu%s %s name=%s disable=%s latency=%sus usage=%s time=%sus\n' $c ${s##*/} \
      "$(cat $s/name)" "$(cat $s/disable)" "$(cat $s/latency)" "$(cat $s/usage)" "$(cat $s/time)"
  done
done

sec "GPU (kgsl)"
G=/sys/class/kgsl/kgsl-3d0
show $G/gpu_model $G/gpuclk $G/max_gpuclk $G/min_clock_mhz $G/max_clock_mhz $G/gpu_available_frequencies \
     $G/devfreq/governor $G/devfreq/available_governors $G/devfreq/min_freq $G/devfreq/max_freq \
     $G/devfreq/cur_freq $G/devfreq/polling_interval $G/thermal_pwrlevel $G/throttling $G/temp \
     $G/gpu_busy_percentage $G/idle_timer $G/force_clk_on $G/force_rail_on $G/bus_split

sec "bus DCVS (DDR / L3)"
for d in /sys/devices/system/cpu/bus_dcvs/*; do
  [ -d $d ] || continue
  printf '%s hw_min=%s hw_max=%s boost=%s cur=%s\n' "$d" "$(cat $d/hw_min_freq 2>/dev/null)" \
    "$(cat $d/hw_max_freq 2>/dev/null)" "$(cat $d/boost_freq 2>/dev/null)" "$(cat $d/cur_freq 2>/dev/null)"
done

sec "thermal zones (index type temp mode policy + trips)"
for z in /sys/class/thermal/thermal_zone*; do
  [ -d $z ] || continue
  line="${z##*/} type=$(cat $z/type 2>/dev/null) temp=$(cat $z/temp 2>/dev/null) mode=$(cat $z/mode 2>/dev/null) policy=$(cat $z/policy 2>/dev/null)"
  trips=""
  for t in $z/trip_point_*_temp; do
    [ -f $t ] || continue
    i=${t#*trip_point_}; i=${i%_temp}
    trips="$trips [$i:$(cat $t 2>/dev/null)/$(cat $z/trip_point_${i}_type 2>/dev/null)/hyst=$(cat $z/trip_point_${i}_hyst 2>/dev/null)]"
    [ -w $t ] && trips="$trips(w)"
  done
  echo "$line$trips"
done
echo "(GammaOS v1.0.0 setfan_auto.sh hard-codes zone22=CPU little, zone23=CPU big, zone28=GPU; check the types above)"

sec "cooling devices"
for c in /sys/class/thermal/cooling_device*; do
  [ -d $c ] && printf '%s type=%s cur=%s max=%s\n' "${c##*/}" "$(cat $c/type)" "$(cat $c/cur_state 2>/dev/null)" "$(cat $c/max_state 2>/dev/null)"
done

sec "fan"
for d in /sys/class/gpio5_pwm2 /sys/class/gpio_pwm /sys/devices/platform/soc/soc:pwm-fan /sys/devices/platform/soc/soc:pwm-fan/hwmon/hwmon0; do
  [ -d $d ] || continue
  echo "--- $d"; for f in $d/*; do [ -f "$f" ] && [ -r "$f" ] && show "$f"; done
done
for h in /sys/class/hwmon/hwmon*; do
  [ -d $h ] && printf '%s name=%s\n' "$h" "$(cat $h/name 2>/dev/null)" && for f in $h/fan* $h/pwm*; do [ -f "$f" ] && show "$f"; done
done
ls -l /vendor/bin/setfan_*.sh /vendor/bin/setclock_*.sh /vendor/bin/instant_shutdown_service.sh 2>/dev/null
ls -Z /vendor/bin/setclock_max.sh /vendor/bin/setfan_auto.sh /vendor/bin/instant_shutdown_service.sh 2>/dev/null

sec "vendor power/fan rc as installed"
for f in /vendor/etc/init/init.gammaos_power.rc /vendor/etc/init/init.gammaos_fan.rc; do
  echo "--- $f"; cat $f 2>/dev/null
done
echo "--- powerctl log written by instant_shutdown_service.sh (proves it ran at a past shutdown)"
tail -n 5 /data/powerctl.log 2>/dev/null; tail -n 5 /sdcard/powerctl.log 2>/dev/null

sec "battery / power supply"
B=/sys/class/power_supply/battery
show $B/status $B/capacity $B/current_now $B/voltage_now $B/temp $B/charge_counter $B/cycle_count $B/health
show /sys/class/power_supply/usb/online /sys/class/power_supply/usb/present
echo "(current_now/voltage_now are only meaningful with USB unplugged: use Wireless debugging)"

sec "wakeup sources (top by active time)"
if [ -r /sys/kernel/debug/wakeup_sources ]; then
  sort -k7 -n -r /sys/kernel/debug/wakeup_sources 2>/dev/null | head -n 25
else
  for w in /sys/class/wakeup/wakeup*; do
    [ -d $w ] && printf '%s %s active_ms=%s count=%s\n' "$(cat $w/total_time_ms 2>/dev/null)" "$(cat $w/name 2>/dev/null)" "$(cat $w/active_time_ms 2>/dev/null)" "$(cat $w/active_count 2>/dev/null)"
  done | sort -n -r | head -n 25
fi
show /sys/power/wake_lock /sys/power/suspend_stats/success /sys/power/suspend_stats/fail /sys/power/suspend_stats/last_failed_dev

sec "power HAL / hints"
dumpsys android.hardware.power.IPower/default 2>/dev/null | head -n 40
dumpsys performance_hint 2>/dev/null | head -n 20
dumpsys thermalservice 2>/dev/null | head -n 60
dumpsys power 2>/dev/null | grep -iE 'mWakefulness|Wake Locks|PARTIAL_WAKE_LOCK|mIsPowered|mLowPower' | head -n 30

sec "top CPU threads (one 3s sample)"
top -H -b -n 1 -d 3 -o PID,TID,USER,PR,NI,PCY,S,%CPU,CPU,NAME,CMD 2>/dev/null | head -n 40

sec "audio underruns (for the power-save crackle check)"
dumpsys media.audio_flinger 2>/dev/null | grep -iE 'underrun|overrun|FastMixer|normal frame count|Total underruns|mix cycles' | head -n 40

sec "recent init/selinux lines about GammaOS services"
logcat -b all -d 2>/dev/null | grep -iE 'setclock|setfan|instant_shutdown|incorrect label|gammaos_power|avc: denied.*(cpufreq|kgsl|thermal|gpio5)' | tail -n 60
dmesg 2>/dev/null | grep -iE 'setclock|setfan|lmh|dcvsh|thermal|throttl|limits' | tail -n 40
echo; echo "===== done ====="
