#!/system/bin/sh
# rpc_profile.sh [max|stock|powersave|screenoff|auto|late] [hold_seconds]   (default: auto = read the GammaOS properties)
#
# CPU/GPU frequency profiles for the Retroid Pocket Classic (Qualcomm ravelin,
# 6x A55 policy0 + 2x A78 policy6, Adreno 613) running a GammaOS system over the
# GammaOS v1.0.0 vendor. Frequency limits and governors only. No voltage, no
# overclock, no thermal trip changes: every value is an OPP the kernel already
# exposes in scaling_available_frequencies / devfreq available_frequencies.
#
# Differences from the v1.0.0 vendor setclock_*.sh:
#  - max:       A78 pair pinned at the top OPP (as before); the six A55 stay on walt
#               with a raised floor instead of being pinned at 1958 MHz.
#  - powersave: walt with ceilings instead of min=max pinned at 499/691 MHz (the
#               pinned floor is the likely cause of the audio crackle, issue #115).
#  - screenoff: new; caps clocks while the screen is off (v1.0.0 has no such trigger).
#  - every mode: safe write order (governor, min low, max, min target) and a hold
#               loop that re-applies for HOLD seconds, because post_boot/PowerHAL
#               rewrite governors after boot (the same fix GammaOS shipped for the
#               RG 55G1 on the same SoC family).
#
# Tunables (edit here):
PIN_LITTLE_IN_MAX=1          # 1 = v1.0.0 behaviour (A55 pinned at 1958.4 MHz in max).
                             # 0 = leaner max (A55 on walt): A/B it per game first; PS2, GameCube
                             # and Wine often keep a third busy thread on an A55.
MAX_LITTLE_MIN=1094400       # A55 floor in max when not pinned (walt hispeed_freq is 1094 MHz)
STOCK_LITTLE_MIN=672000      # vendor post_boot defaults
STOCK_BIG_MIN=691200
PS_LITTLE_MAX=1286400        # power-save ceilings
PS_BIG_MAX=1344000
PS_GPU_MAX=500000000
OFF_LITTLE_MAX=1094400       # screen-off ceilings
OFF_BIG_MAX=1190400
HOLD=${2:-30}

P0=/sys/devices/system/cpu/cpufreq/policy0
P6=/sys/devices/system/cpu/cpufreq/policy6
GPU=/sys/class/kgsl/kgsl-3d0/devfreq
GPU_POLL_DEFAULT_FILE=/data/adb/modules/gammaos-rpc-perf/gpu_poll_default
LOG=/data/local/tmp/rpc_profile.log

[ -d $P0 ] && [ -d $P6 ] || exit 0

w() { [ -w "$1" ] && echo "$2" > "$1" 2>/dev/null; }

# nearest available frequency <= target (or the lowest one)
pick() { # pick <list-file> <target>
  best=""; low=""
  for f in $(cat "$1" 2>/dev/null); do
    [ -z "$low" ] || [ "$f" -lt "$low" ] && low=$f
    [ "$f" -le "$2" ] && { [ -z "$best" ] || [ "$f" -gt "$best" ]; } && best=$f
  done
  [ -n "$best" ] && echo "$best" || echo "$low"
}

cpu_set() { # cpu_set <policy> <governor> <min> <max>
  p=$1; lo=$(cat $p/cpuinfo_min_freq); hi=$(cat $p/cpuinfo_max_freq)
  mn=$(pick $p/scaling_available_frequencies $3); mx=$(pick $p/scaling_available_frequencies $4)
  [ -z "$mn" ] && mn=$lo; [ -z "$mx" ] && mx=$hi
  [ "$mn" -gt "$mx" ] && mn=$mx
  grep -qw "$2" $p/scaling_available_governors 2>/dev/null || return 1
  [ "$(cat $p/scaling_governor)" = "$2" ] || w $p/scaling_governor "$2"
  w $p/scaling_min_freq "$lo"
  w $p/scaling_max_freq "$mx"
  w $p/scaling_min_freq "$mn"
  echo "$2 $mn $mx"
}

gpu_set() { # gpu_set <min_hz> <max_hz> ; governor stays msm-adreno-tz like the vendor scripts
  [ -d $GPU ] || return 0
  mn=$(pick $GPU/available_frequencies $1); mx=$(pick $GPU/available_frequencies $2)
  [ -n "$mn" ] && [ -n "$mx" ] || return 0
  grep -qw msm-adreno-tz $GPU/available_governors 2>/dev/null && \
    { [ "$(cat $GPU/governor)" = msm-adreno-tz ] || w $GPU/governor msm-adreno-tz; }
  w $GPU/min_freq "$(pick $GPU/available_frequencies 0)"
  w $GPU/max_freq "$mx"
  w $GPU/min_freq "$mn"
  if [ "$mn" = "$mx" ]; then
    w $GPU/polling_interval 0                  # what the vendor max/powersave scripts do
  else
    poll=$(cat $GPU_POLL_DEFAULT_FILE 2>/dev/null)
    case "$poll" in ''|0|*[!0-9]*) poll=200;; esac   # 200 = vendor setclock_stock.sh value
    w $GPU/polling_interval "$poll"
  fi
}

apply() {
  case "$1" in
    max)
      if [ "$PIN_LITTLE_IN_MAX" = 1 ]; then
        L=$(cpu_set $P0 performance 9999999 9999999)
      else
        L=$(cpu_set $P0 walt $MAX_LITTLE_MIN 9999999)
      fi
      B=$(cpu_set $P6 performance 9999999 9999999)
      gpu_set 2000000000 2000000000 ;;
    powersave)
      L=$(cpu_set $P0 walt 0 $PS_LITTLE_MAX)
      B=$(cpu_set $P6 walt 0 $PS_BIG_MAX)
      gpu_set 0 $PS_GPU_MAX ;;
    screenoff)
      L=$(cpu_set $P0 walt 0 $OFF_LITTLE_MAX)
      B=$(cpu_set $P6 walt 0 $OFF_BIG_MAX)
      gpu_set 0 $PS_GPU_MAX ;;
    *) # stock / unknown / unset
      L=$(cpu_set $P0 walt $STOCK_LITTLE_MIN 9999999)
      B=$(cpu_set $P6 walt $STOCK_BIG_MIN 9999999)
      gpu_set 0 2000000000 ;;
  esac
}

state() { echo "$(cat $P0/scaling_governor) $(cat $P0/scaling_min_freq) $(cat $P0/scaling_max_freq) $(cat $P6/scaling_governor) $(cat $P6/scaling_min_freq) $(cat $P6/scaling_max_freq)"; }

# Only on the Retroid Pocket Classic vendor (same check as customize.sh).
[ "$(getprop ro.board.platform)" = parrot ] && [ "$(getprop ro.product.vendor.manufacturer)" = Moorechip ] || exit 0

MODE=${1:-auto}
if [ "$MODE" = late ]; then   # after boot: let post_boot.sh and PowerHAL finish first
  i=0; until [ "$(getprop vendor.post_boot.parsed)" = 1 ] || [ $i -ge 60 ]; do sleep 1; i=$((i+1)); done
  sleep 30; MODE=auto
fi
resolve() { # the mode the GammaOS properties ask for right now
  r=$(getprop persist.gammaos.performance_mode); [ -z "$r" ] && r=stock
  [ "$(getprop sys.screen.state)" = off ] && r=screenoff
  echo "$r"
}
if [ "$MODE" = auto ]; then
  sleep 3                     # let the vendor rc's own setclock (sleep 1) finish first
  MODE=$(resolve)
fi
# keep the log small
[ -f $LOG ] && [ "$(wc -c < $LOG 2>/dev/null)" -gt 65536 ] 2>/dev/null && : > $LOG
apply "$MODE"
want=$(state)
echo "$(date '+%F %T') mode=$MODE little=[$L] big=[$B] state=[$want]" >> $LOG 2>/dev/null
# hold: re-apply if something (post_boot, PowerHAL, perf-hal) rewrote the policy
end=$(( $(date +%s) + HOLD ))
while [ "$(date +%s)" -lt "$end" ]; do
  sleep 2
  # another trigger asked for a different mode: stop holding this one
  [ "$(resolve)" != "$MODE" ] && [ -n "$(getprop persist.gammaos.performance_mode)" ] && break
  now=$(state)
  if [ "$now" != "$want" ]; then
    echo "$(date '+%F %T') mode=$MODE drift [$now] -> re-apply" >> $LOG 2>/dev/null
    apply "$MODE"; want=$(state)
  fi
done
exit 0
