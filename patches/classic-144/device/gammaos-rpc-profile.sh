#!/system/bin/sh
# gammaos-rpc-profile.sh: CPU/GPU frequency profiles for the Retroid Pocket Classic
# (Qualcomm parrot: 6x A55 policy0 + 2x A78 policy6, Adreno kgsl-3d0) running the
# GammaOS 1.4.4 system image over the GammaOS v1.0.0 vendor. System-image version of
# the rpc-power-profiles Magisk module (its rpc_profile.sh and service.sh in one file).
#
# Frequency limits and governors only. No voltage, no overclock, no thermal trip
# changes: every value written is an OPP the kernel lists in
# scaling_available_frequencies / devfreq available_frequencies (pick() never goes
# above the list; the "top" sentinels stay <= 2000000000 for mksh's 32-bit arithmetic).
#
# One writer. Only the init service gammaos_rpc_power (init.gammaos-rpclassic.rc) writes
# clock limits, and init never runs two instances of a service. Every other way in only
# asks that service to run, by setting sys.gammaos.rpc.kick:
#  - invoked as /vendor/bin/setclock_{max,stock,powersave}.sh (bind mounts of this file):
#    the vendor init.gammaos_power.rc runs them on persist.gammaos.performance_mode,
#    gammaos-nano runs them on screen off/on and once after boot, drastic-nano starts
#    the setclock_<mode> services before a game;
#  - run by hand (parent is not init), e.g. adb shell su -c gammaos-rpc-profile.sh.
# A start while the service runs is a no-op in init; the running instance re-reads the
# properties every TICK seconds, so it picks the change up itself.
#
# The service follows the properties: persist.gammaos.performance_mode (max, stock,
# powersave; unset or unknown = stock) and sys.screen.state (off = screen-off caps).
# It applies on start and whenever the wanted mode changes, re-applies when something
# (vendor post_boot, PowerHAL, perf-hal) rewrites the CPU policy, and exits HOLD s after
# the last change. After boot (sys.gammaos.rpc.late=1, set by the rc at
# sys.boot_completed) it stays passive until the vendor post_boot script is done
# (vendor.post_boot.parsed=1, at most POSTBOOT_WAIT s) plus SETTLE s, then re-applies:
# post_boot resets governors and min freqs at boot_completed, which is why Max used
# to revert to stock after a reboot.
#
# Differences from the v1.0.0 vendor setclock_*.sh:
#  - max:       both clusters pinned at the top OPP and the GPU at its top OPP, as v1.0.0
#               (PIN_LITTLE_IN_MAX=0 leaves the A55s on walt with a raised floor);
#  - powersave: walt with ceilings instead of min=max pinned at 499/691 MHz (the pinned
#               floor is the likely cause of the audio crackle, issue #115);
#  - screenoff: clock caps while the screen is off (v1.0.0 has no such profile);
#  - every mode: safe write order (governor, min low, max, min target), re-applied
#               after post_boot and on drift.
#
# Tunables (kHz for CPU, Hz for GPU):
PIN_LITTLE_IN_MAX=1          # 1 = v1.0.0 behaviour (A55 pinned at 1958.4 MHz in max).
                             # 0 = leaner max (A55 on walt): A/B it per game first; PS2,
                             # GameCube and Wine often keep a third busy thread on an A55.
MAX_LITTLE_MIN=1094400       # A55 floor in max when not pinned (walt hispeed_freq)
STOCK_LITTLE_MIN=672000      # vendor post_boot defaults
STOCK_BIG_MIN=691200
PS_LITTLE_MAX=1286400        # power-save ceilings
PS_BIG_MAX=1344000
PS_GPU_MAX=500000000
OFF_LITTLE_MAX=1094400       # screen-off ceilings
OFF_BIG_MAX=1190400
CPU_TOP=9999999              # "highest OPP" sentinels; pick() clamps them to the table
GPU_TOP=2000000000
HOLD=30                      # seconds to keep re-applying after the last change
SETTLE=30                    # seconds after post_boot before the boot re-apply
POSTBOOT_WAIT=60             # longest wait for vendor.post_boot.parsed after boot
TICK=2

kick() { setprop sys.gammaos.rpc.kick 1; }

case ${0##*/} in
  setclock_max.sh|setclock_stock.sh|setclock_powersave.sh) kick; exit 0 ;;
esac
[ "$PPID" = 1 ] || { kick; exit 0; }

# From here on: the gammaos_rpc_power service. Only on the Retroid Pocket Classic vendor.
[ "$(getprop ro.board.platform)" = parrot ] && \
  [ "$(getprop ro.product.vendor.manufacturer)" = Moorechip ] || exit 0
# The old Magisk module, if someone reinstalls it, brings its own writer; let it be the only one.
M=/data/adb/modules/rpc-power-profiles
[ -d $M ] && [ ! -e $M/disable ] && [ ! -e $M/remove ] && exit 0

P0=/sys/devices/system/cpu/cpufreq/policy0
P6=/sys/devices/system/cpu/cpufreq/policy6
GPU=/sys/devices/platform/soc/3d00000.qcom,kgsl-3d0/devfreq/3d00000.qcom,kgsl-3d0
[ -d $GPU ] || GPU=/sys/class/kgsl/kgsl-3d0/devfreq
LOG=/data/local/tmp/rpc_profile.log
[ -d $P0 ] && [ -d $P6 ] || exit 0

rd() { RD=; { read -r RD < "$1"; } 2>/dev/null; }        # shell builtin, no fork
w() { [ -w "$1" ] && echo "$2" > "$1" 2>/dev/null; }
log() { [ -d ${LOG%/*} ] && echo "$(date '+%F %T') $*" >> $LOG 2>/dev/null; }

pick() { # pick <list-file> <target>: PK = highest listed value <= target, else the lowest
  PK=; lo=; rd "$1"
  for f in $RD; do
    case $f in *[!0-9]*) continue ;; esac
    if [ -z "$lo" ] || [ "$f" -lt "$lo" ]; then lo=$f; fi
    if [ "$f" -le "$2" ] && { [ -z "$PK" ] || [ "$f" -gt "$PK" ]; }; then PK=$f; fi
  done
  [ -n "$PK" ] || PK=$lo
}

cpu_set() { # cpu_set <policy> <governor> <min> <max>; CS = what was set, for the log
  CS=skip
  rd $1/scaling_available_governors
  case " $RD " in *" $2 "*) ;; *) return 1 ;; esac
  rd $1/cpuinfo_min_freq; floor=$RD
  pick $1/scaling_available_frequencies $3; mn=$PK
  pick $1/scaling_available_frequencies $4; mx=$PK
  [ -n "$mn" ] || mn=$floor
  [ -n "$mx" ] || { rd $1/cpuinfo_max_freq; mx=$RD; }
  [ -n "$mn" ] && [ -n "$mx" ] || return 1
  [ "$mn" -gt "$mx" ] && mn=$mx
  rd $1/scaling_governor; [ "$RD" = "$2" ] || w $1/scaling_governor "$2"
  w $1/scaling_min_freq "${floor:-$mn}"
  w $1/scaling_max_freq "$mx"
  w $1/scaling_min_freq "$mn"
  CS="$2 $mn $mx"
}

gpu_set() { # gpu_set <min_hz> <max_hz>; governor stays msm-adreno-tz like the vendor scripts
  GS=skip
  [ -d $GPU ] || return 0
  pick $GPU/available_frequencies 0; bottom=$PK
  pick $GPU/available_frequencies $1; mn=$PK
  pick $GPU/available_frequencies $2; mx=$PK
  [ -n "$mn" ] && [ -n "$mx" ] || return 0
  rd $GPU/available_governors
  case " $RD " in
    *" msm-adreno-tz "*) rd $GPU/governor; [ "$RD" = msm-adreno-tz ] || w $GPU/governor msm-adreno-tz ;;
  esac
  w $GPU/min_freq "$bottom"
  w $GPU/max_freq "$mx"
  w $GPU/min_freq "$mn"
  if [ "$mn" = "$mx" ]; then
    w $GPU/polling_interval 0                  # what the vendor max/powersave scripts do
  else
    poll=$(getprop sys.gammaos.rpc.gpu_poll)   # boot value, recorded before the first write
    case "$poll" in ''|0|*[!0-9]*) poll=200 ;; esac   # 200 = vendor setclock_stock.sh value
    w $GPU/polling_interval "$poll"
  fi
  GS="$mn $mx"
}

snap() { # ST = CPU policy state used for drift detection
  rd $P0/scaling_governor; ST=$RD
  rd $P0/scaling_min_freq; ST="$ST $RD"
  rd $P0/scaling_max_freq; ST="$ST $RD"
  rd $P6/scaling_governor; ST="$ST $RD"
  rd $P6/scaling_min_freq; ST="$ST $RD"
  rd $P6/scaling_max_freq; ST="$ST $RD"
}

apply() { # apply <mode>; WANT = the state it left
  case "$1" in
    max)
      if [ "$PIN_LITTLE_IN_MAX" = 1 ]; then
        cpu_set $P0 performance $CPU_TOP $CPU_TOP
      else
        cpu_set $P0 walt $MAX_LITTLE_MIN $CPU_TOP
      fi
      L=$CS; cpu_set $P6 performance $CPU_TOP $CPU_TOP; B=$CS
      gpu_set $GPU_TOP $GPU_TOP ;;
    powersave)
      cpu_set $P0 walt 0 $PS_LITTLE_MAX; L=$CS
      cpu_set $P6 walt 0 $PS_BIG_MAX; B=$CS
      gpu_set 0 $PS_GPU_MAX ;;
    screenoff)
      cpu_set $P0 walt 0 $OFF_LITTLE_MAX; L=$CS
      cpu_set $P6 walt 0 $OFF_BIG_MAX; B=$CS
      gpu_set 0 $PS_GPU_MAX ;;
    *) # stock
      cpu_set $P0 walt $STOCK_LITTLE_MIN $CPU_TOP; L=$CS
      cpu_set $P6 walt $STOCK_BIG_MIN $CPU_TOP; B=$CS
      gpu_set 0 $GPU_TOP ;;
  esac
  snap; WANT=$ST
  log "mode=$1 little=[$L] big=[$B] gpu=[$GS] state=[$WANT]"
}

resolve() { # RES = the mode the GammaOS properties ask for right now
  RES=$(getprop persist.gammaos.performance_mode)
  case "$RES" in max|powersave|stock) ;; *) RES=stock ;; esac
  [ "$(getprop sys.screen.state)" = off ] && RES=screenoff
}

# keep the log small
[ -f $LOG ] && [ "$(wc -c < $LOG 2>/dev/null)" -gt 65536 ] 2>/dev/null && : > $LOG
# GPU polling interval before anything pins the GPU (max writes 0), restored on unpin.
if [ -z "$(getprop sys.gammaos.rpc.gpu_poll)" ]; then
  rd $GPU/polling_interval
  case "$RD" in ''|0|*[!0-9]*) ;; *) setprop sys.gammaos.rpc.gpu_poll "$RD" ;; esac
fi
# If the bind mounts did not take, the vendor setclock scripts (sleep 1, then pinned
# writes) still run on every mode change: let them finish first, the hold then corrects.
if [ ! /vendor/bin/setclock_max.sh -ef $0 ] && [ -f /vendor/bin/setclock_max.sh ]; then
  log "warning: /vendor/bin/setclock_max.sh is not bind-mounted to $0"
  sleep 3
fi

cur=""; until=0; late=0; late_done=0
while :; do
  rd /proc/uptime; now=${RD%%.*}
  if [ "$late_done" = 0 ] && [ "$(getprop sys.gammaos.rpc.late)" = 1 ]; then
    if [ "$late" = 0 ]; then
      late=1; late_end=$((now + POSTBOOT_WAIT)); log "boot completed: waiting for post_boot"
    fi
    if [ "$late" = 1 ]; then
      if [ "$(getprop vendor.post_boot.parsed)" = 1 ] || [ "$now" -ge "$late_end" ]; then
        late=2; late_end=$((now + SETTLE))
      fi
    elif [ "$now" -ge "$late_end" ]; then
      setprop sys.gammaos.rpc.late 0; late=0; late_done=1; cur=""   # forces the re-apply
    fi
    # passive while post_boot, PowerHAL and perf-hal set themselves up
    [ "$late" = 0 ] || { sleep $TICK; continue; }
  fi
  resolve
  if [ "$RES" != "$cur" ]; then
    apply "$RES"; cur=$RES; until=$((now + HOLD))
  elif [ "$now" -ge "$until" ]; then
    exit 0
  else
    snap
    if [ "$ST" != "$WANT" ]; then
      log "mode=$cur drift [$ST] -> re-apply"
      apply "$cur"
    fi
  fi
  sleep $TICK
done
