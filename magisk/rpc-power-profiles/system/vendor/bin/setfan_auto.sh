#!/system/bin/sh
# Overlay of the v1.0.0 vendor setfan_auto.sh (started by init.gammaos_fan.rc while
# persist.gammaos.fan_mode=auto and the screen is on). Same contract as the original:
# it only sets persist.gammaos.fan_mode_auto to off|cool|max and the vendor rc runs
# setfan_off/cool/max.sh. Changes, following the RG 55G1 version GammaOS shipped later
# on the same SoC family:
#  - thermal zones are found by type, not by the hard-coded indices 22/23/28;
#  - hysteresis, so the fan does not flap at a threshold;
#  - exits when the fan mode is no longer auto.
# Thresholds are the hottest CPU/GPU sensor in deg C. They are well below every
# throttle trip in the RPC device tree (GPU 95 C, CPU core pause 110 C, PMIC 95 C).
LOW=50
HIGH=65
HYST=4
GPU_COOL=45      # same GPU thresholds as the v1.0.0 script, so the fan never starts later
GPU_MAX=55       # than before under GPU load

read_temps() {
  cpu=0; gpu=0
  for z in /sys/class/thermal/thermal_zone*; do
    case "$(cat $z/type 2>/dev/null)" in
      cpu-*-*|cpuss-*) t=$(cat $z/temp 2>/dev/null); [ -n "$t" ] && [ "$t" -gt "$cpu" ] && cpu=$t ;;
      gpuss*)          t=$(cat $z/temp 2>/dev/null); [ -n "$t" ] && [ "$t" -gt "$gpu" ] && gpu=$t ;;
    esac
  done
  t=$(cat /sys/class/kgsl/kgsl-3d0/temp 2>/dev/null)
  [ -n "$t" ] && [ "$t" -gt "$gpu" ] && gpu=$t
  found=1
  [ "$cpu" -eq 0 ] && [ "$gpu" -eq 0 ] && found=0
  cpu=$((cpu / 1000)); gpu=$((gpu / 1000))
}

state=""
while [ "$(getprop persist.gammaos.fan_mode)" = "auto" ]; do
  read_temps
  # band from CPU with hysteresis
  case "$state" in
    max)  hi=$((HIGH - HYST)); lo=$((LOW - HYST));;
    cool) hi=$HIGH;            lo=$((LOW - HYST));;
    *)    hi=$HIGH;            lo=$LOW;;
  esac
  if [ "$found" = 0 ]; then
    new=max      # failsafe: no temperature sensor matched, so run the fan at full
  elif [ "$cpu" -ge "$hi" ] || [ "$gpu" -ge "$GPU_MAX" ]; then
    new=max
  elif [ "$cpu" -ge "$lo" ] || [ "$gpu" -ge "$GPU_COOL" ]; then
    new=cool
  else
    new=off
  fi
  if [ "$new" != "$state" ]; then
    state=$new
    setprop persist.gammaos.fan_mode_auto "$new"
  fi
  sleep 3
done
