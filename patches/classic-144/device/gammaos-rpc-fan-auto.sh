#!/system/bin/sh
# gammaos-rpc-fan-auto.sh: fan curve for the Retroid Pocket Classic. Bind-mounted over the
# v1.0.0 /vendor/bin/setfan_auto.sh by init.gammaos-rpclassic.rc, so the vendor
# init.gammaos_fan.rc starts it as before (screen on and persist.gammaos.fan_mode=auto)
# and stops it on screen off. Same contract as the original: it only sets
# persist.gammaos.fan_mode_auto to off|cool|max and the vendor rc runs
# setfan_off/cool/max.sh. System-image version of the rpc-power-profiles Magisk module's
# setfan_auto.sh. Changes from v1.0.0, following the RG 55G1 version GammaOS shipped
# later on the same SoC family:
#  - thermal zones are found by type, not by the hard-coded indices 22/23/28, and the
#    lookup runs once (the RPC has about 60 zones), so each poll reads only the matched
#    temperatures with the shell's read builtin instead of forking cat for every zone;
#  - hysteresis on the CPU bands, so the fan does not flap at a threshold;
#  - failsafe: no readable CPU/GPU sensor -> fan at full;
#  - exits when the fan mode is no longer auto.
# Thresholds are the hottest CPU/GPU sensor in deg C, well below every throttle trip in
# the RPC device tree (GPU 95 C, CPU core pause 110 C, PMIC 95 C).
LOW=50           # CPU: cool from 50 C (v1.0.0: above 55)
HIGH=65          # CPU: max from 65 C (v1.0.0: above 65)
HYST=4
GPU_COOL=45      # GPU: cool from 45 C, max from 55 C (v1.0.0: above 45 / above 55), so the
GPU_MAX=55       # fan never starts later than before under GPU load
TICK=3

scan() { # CPU_Z / GPU_Z = temperature files of the matching thermal zones
  CPU_Z=; GPU_Z=
  for z in /sys/class/thermal/thermal_zone*; do
    t=; { read -r t < $z/type; } 2>/dev/null
    case "$t" in
      cpu-*-*|cpuss-*) CPU_Z="$CPU_Z $z/temp" ;;
      gpuss*)          GPU_Z="$GPU_Z $z/temp" ;;
    esac
  done
  [ -r /sys/class/kgsl/kgsl-3d0/temp ] && GPU_Z="$GPU_Z /sys/class/kgsl/kgsl-3d0/temp"
}

hottest() { # hottest <file>...: H = highest reading in milli-deg C, 0 if none readable
  H=0
  for f in "$@"; do
    v=; { read -r v < $f; } 2>/dev/null
    case "$v" in ''|*[!0-9]*) continue ;; esac
    [ "$v" -gt "$H" ] && H=$v
  done
}

scan
state=""
while [ "$(getprop persist.gammaos.fan_mode)" = "auto" ]; do
  [ -n "$CPU_Z$GPU_Z" ] || scan        # nothing matched yet: look again (failsafe meanwhile)
  hottest $CPU_Z; cpu=$H
  hottest $GPU_Z; gpu=$H
  found=1
  [ "$cpu" -eq 0 ] && [ "$gpu" -eq 0 ] && found=0
  cpu=$((cpu / 1000)); gpu=$((gpu / 1000))
  # band from CPU with hysteresis
  case "$state" in
    max)  hi=$((HIGH - HYST)); lo=$((LOW - HYST)) ;;
    cool) hi=$HIGH;            lo=$((LOW - HYST)) ;;
    *)    hi=$HIGH;            lo=$LOW ;;
  esac
  if [ "$found" = 0 ]; then
    new=max      # failsafe: no temperature sensor could be read, so run the fan at full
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
  sleep $TICK
done
