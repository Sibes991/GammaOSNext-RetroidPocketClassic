#!/system/bin/sh
# rpc-power-sample.sh [seconds] [interval] - READ-ONLY sampler, CSV to stdout.
# Columns: t, battery power (mW, from current_now*voltage_now), battery temp,
# CPU freq requested/actual per cluster, GPU freq + busy, hottest CPU/GPU zone, fan duty/state.
#
# USB charging makes current_now meaningless: connect with Wireless debugging
# (Developer options) and unplug the cable, then from the PC:
#   adb shell sh -s 120 1 < rpc-power-sample.sh > run-max-gameX.csv
# Do the same scene in each mode / profile and compare mean mW and fps.
DUR=${1:-60}; IV=${2:-1}
B=/sys/class/power_supply/battery
P0=/sys/devices/system/cpu/cpufreq/policy0; P6=/sys/devices/system/cpu/cpufreq/policy6
G=/sys/class/kgsl/kgsl-3d0
FAN=/sys/class/gpio5_pwm2
zones_cpu=""; zones_gpu=""
for z in /sys/class/thermal/thermal_zone*; do
  case "$(cat $z/type 2>/dev/null)" in cpu-*-*|cpuss-*) zones_cpu="$zones_cpu $z/temp";; gpuss*) zones_gpu="$zones_gpu $z/temp";; esac
done
hot() { m=0; for f in "$@"; do v=$(cat $f 2>/dev/null); [ -n "$v" ] && [ "$v" -gt "$m" ] && m=$v; done; echo $((m/1000)); }
echo "t_s,mode,batt_mW,batt_temp_dC,l_req_kHz,l_act_kHz,b_req_kHz,b_act_kHz,gpu_Hz,gpu_busy,cpu_hot_C,gpu_hot_C,fan_state,fan_duty"
t=0
while [ $t -lt $DUR ]; do
  i=$(cat $B/current_now 2>/dev/null); v=$(cat $B/voltage_now 2>/dev/null)
  # current_now is in uA, voltage_now in uV; sign convention varies, report magnitude
  [ -n "$i" ] && [ -n "$v" ] && { [ "$i" -lt 0 ] && i=$((0 - i)); mw=$(( i / 1000 * (v / 1000) / 1000 )); } || mw=""
  echo "$t,$(getprop persist.gammaos.performance_mode),$mw,$(cat $B/temp 2>/dev/null),$(cat $P0/scaling_cur_freq),$(cat $P0/cpuinfo_cur_freq 2>/dev/null),$(cat $P6/scaling_cur_freq),$(cat $P6/cpuinfo_cur_freq 2>/dev/null),$(cat $G/devfreq/cur_freq 2>/dev/null),$(cat $G/gpu_busy_percentage 2>/dev/null | tr -d ' %'),$(hot $zones_cpu),$(hot $zones_gpu),$(cat $FAN/state 2>/dev/null),$(cat $FAN/duty 2>/dev/null)"
  sleep $IV; t=$((t + IV))
done
