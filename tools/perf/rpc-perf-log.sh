#!/usr/bin/env bash
# rpc-perf-log.sh - READ-ONLY performance logger for the Retroid Pocket Classic (or any
# Qualcomm Android handheld) over adb. Runs from Git Bash on Windows, or any bash.
#
# It never changes the device: no push, no install, no setprop, no "settings put",
# no "logcat -c", no "dumpsys batterystats --reset", no reboot. Device-side commands are
# cat/read/getprop/settings get/device_config get/dumpsys (read-only).
#
# Modes:
#   (default)        timed log: CPU freq per policy, per-CPU busy jiffies, KGSL GPU freq/busy/
#                    temp, all thermal zones, battery current/voltage/temp, meminfo, fan RPM,
#                    -> CSV, plus a filtered kill/thermal log (FPS: use the app overlay or --frames)
#   --snapshot       one-shot static info (build, governors, cpusets/uclamp, zram, LMK,
#                    phantom-process killer, Vulkan driver json, packages, storage, boot props)
#   --layers         list SurfaceFlinger layer names (to pick one for --frames)
#   --frames LAYER   frame-time capture for one layer via "dumpsys SurfaceFlinger --latency"
#   --boot           YOU reboot the device by hand; this waits and records boot timing
#
# Examples (Git Bash on Windows):
#   ./rpc-perf-log.sh --snapshot -l baseline-v100
#   ./rpc-perf-log.sh -l v100-dolphin-fzero -i 2 -d 600
#   ./rpc-perf-log.sh --layers
#   ./rpc-perf-log.sh --frames 'SurfaceView[org.dolphinemu.dolphinemu' -l v100-fzero-frames -d 120
#   ./rpc-perf-log.sh --boot -l v100-boot1
#   ./rpc-perf-log.sh --su -l gn-hollowknight      # only if some sysfs nodes read empty as shell
#
# Output: ./perf-logs/<timestamp>_<label>.csv (+ .kills.log, .meta.txt, .vkjson.txt, .frames.txt)
# Summarise: python -I summarize_perf_csv.py perf-logs/<file>.csv [perf-logs/<file>.frames.txt]
#
# Keep this file with LF line endings (a CRLF copy breaks the device-side shell).

set -u
export MSYS_NO_PATHCONV=1          # stop Git Bash rewriting /sys/... into C:/Program Files/Git/sys/...
export MSYS2_ARG_CONV_EXCL='*'

INTERVAL=2
DURATION=600
LABEL=run
OUTDIR=./perf-logs
SERIAL=""
USE_SU=0
MODE=log
LAYER=""
ZONE_FILTER='.'                    # grep -E regex on thermal zone *type*; '.' = all zones

usage() {
  sed -n '2,31p' "$0"
  cat <<EOF
Options:
  -i SEC      sample interval in seconds (default $INTERVAL; 1-2 for runs, 10-30 for battery soak)
  -d SEC      duration in seconds (default $DURATION)
  -l LABEL    label used in the output file name (default $LABEL)
  -o DIR      output directory (default $OUTDIR)
  -s SERIAL   adb serial if more than one device is attached
  -z REGEX    only log thermal zones whose type matches REGEX (default: all)
  --su        read nodes through 'su -c' (Magisk prompts on the device; still read-only)
  --snapshot  one-shot static snapshot instead of a timed log
  --layers    list SurfaceFlinger layers
  --frames L  frame-time capture for the first layer whose name contains L
  --boot      wait for a reboot you trigger yourself and record boot timing
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    -i) INTERVAL="$2"; shift 2 ;;
    -d) DURATION="$2"; shift 2 ;;
    -l) LABEL="$2"; shift 2 ;;
    -o) OUTDIR="$2"; shift 2 ;;
    -s) SERIAL="$2"; shift 2 ;;
    -z) ZONE_FILTER="$2"; shift 2 ;;
    --su) USE_SU=1; shift ;;
    --snapshot) MODE=snapshot; shift ;;
    --layers) MODE=layers; shift ;;
    --frames) MODE=frames; LAYER="$2"; shift 2 ;;
    --boot) MODE=boot; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

case "$INTERVAL" in ''|*[!0-9.]*) echo "-i must be a number" >&2; exit 2 ;; esac
case "$DURATION" in ''|*[!0-9]*) echo "-d must be whole seconds" >&2; exit 2 ;; esac
case "$ZONE_FILTER" in *\'*) echo "-z must not contain a single quote" >&2; exit 2 ;; esac
LABEL=$(printf '%s' "$LABEL" | tr -c 'A-Za-z0-9._-' '_')

command -v adb >/dev/null 2>&1 || { echo "adb not found on PATH" >&2; exit 1; }
ADB=(adb)
[ -n "$SERIAL" ] && ADB=(adb -s "$SERIAL")

mkdir -p "$OUTDIR"
STAMP=$(date +%Y%m%d-%H%M%S)
BASE="$OUTDIR/${STAMP}_${LABEL}"

need_device() {
  local st
  st=$("${ADB[@]}" get-state 2>/dev/null | tr -d '\r')
  if [ "$st" != "device" ]; then
    echo "no adb device in 'device' state (got: '${st:-none}'). Check USB debugging / authorisation." >&2
    exit 1
  fi
}

# Single-quote a string for the device shell (mksh/toybox sh).
squote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# Run a device-side script fed on stdin. Arguments must already be shell-safe.
# Each device-side script body is one { ... } </dev/null block: the shell parses the whole
# block from stdin first, then runs it with stdin = /dev/null, so no command can swallow
# the rest of the script.
dev_sh() {
  if [ "$USE_SU" = 1 ]; then
    "${ADB[@]}" shell "su -c \"sh -s $*\""
  else
    "${ADB[@]}" shell "sh -s $*"
  fi
}

# --------------------------------------------------------------------------- snapshot
do_snapshot() {
  need_device
  echo "snapshot -> $BASE.meta.txt"
  dev_sh <<'DEVEOF' | tr -d '\r' > "$BASE.meta.txt"
{
sec() { echo; echo "===== $1"; }
sec "date/uptime"; date; cat /proc/uptime
sec "build"; getprop | grep -E '^\[(ro\.build\.(fingerprint|version\.(release|sdk|security_patch)|id|type)|ro\.vendor\.build\.(fingerprint|id)|ro\.vndk\.version|ro\.board\.platform|ro\.hardware|ro\.product\.(model|device|board)|ro\.gammaos[^]]*|ro\.lineage\.version)\]'
sec "gammaos/perf props"; getprop | grep -i -E 'gammaos|perf|fan|thermal|turnip|vulkan|egl|hwui|gpu' | grep -v -i 'fingerprint' | head -150
sec "memory props"; getprop | grep -E '^\[(ro\.lmk\.[^]]*|ro\.config\.low_ram|dalvik\.vm\.heap[^]]*|ro\.zram[^]]*|persist\.sys\.zram[^]]*|persist\.device_config\.lmkd[^]]*|sys\.lmk[^]]*|ro\.sys\.fw\.[^]]*)\]'
sec "phantom process killer (read only)"
echo "settings global settings_enable_monitor_phantom_procs = $(settings get global settings_enable_monitor_phantom_procs)"
echo "persist.sys.fflag.override.settings_enable_monitor_phantom_procs = $(getprop persist.sys.fflag.override.settings_enable_monitor_phantom_procs)"
echo "device_config activity_manager max_phantom_processes = $(device_config get activity_manager max_phantom_processes)"
echo "development_settings_enabled = $(settings get global development_settings_enabled)"
sec "background limits"; echo "always_finish_activities=$(settings get global always_finish_activities)"; dumpsys activity settings | grep -i -E 'max_cached|max_phantom|background' | head -20
sec "kernel"; uname -a; tr ' ' '\n' < /proc/cmdline | grep -E 'governor|cpufreq|kgsl|androidboot\.(hardware|baseband)|isolcpus|nohz|transparent|lpm|sched'
sec "cpufreq policies"
for p in /sys/devices/system/cpu/cpufreq/policy*; do
  echo "$p cpus=$(cat $p/related_cpus) gov=$(cat $p/scaling_governor) min=$(cat $p/scaling_min_freq) max=$(cat $p/scaling_max_freq) hwmax=$(cat $p/cpuinfo_max_freq)"
  echo "  avail: $(cat $p/scaling_available_frequencies)"
  echo "  govs:  $(cat $p/scaling_available_governors)"
  [ -r $p/stats/time_in_state ] && echo "  time_in_state(10ms): $(tr '\n' ' ' < $p/stats/time_in_state)"
done
sec "cpuset / uclamp"
for g in top-app foreground background system-background restricted; do
  [ -r /dev/cpuset/$g/cpus ] && echo "cpuset $g = $(cat /dev/cpuset/$g/cpus)"
done
for g in top-app foreground background; do
  [ -r /dev/cpuctl/$g/cpu.uclamp.min ] && echo "uclamp $g min=$(cat /dev/cpuctl/$g/cpu.uclamp.min) max=$(cat /dev/cpuctl/$g/cpu.uclamp.max) latency_sensitive=$(cat /dev/cpuctl/$g/cpu.uclamp.latency_sensitive)"
done
sec "kgsl gpu"
K=/sys/class/kgsl/kgsl-3d0
for f in gpu_model gpuclk max_gpuclk min_clock_mhz max_clock_mhz gpu_available_frequencies default_pwrlevel min_pwrlevel max_pwrlevel thermal_pwrlevel num_pwrlevels force_clk_on force_bus_on force_rail_on idle_timer gpu_busy_percentage temp devfreq/governor devfreq/available_governors devfreq/available_frequencies devfreq/min_freq devfreq/max_freq devfreq/cur_freq; do
  [ -r $K/$f ] && echo "$f = $(cat $K/$f)"
done
sec "GLES / Vulkan driver (SurfaceFlinger)"; dumpsys SurfaceFlinger | grep -i -E 'GLES:|vulkan' | head -5
ls -l /vendor/lib64/hw/ | grep -i -E 'vulkan|egl'
sec "display"; dumpsys display | grep -E -m8 'mActiveSfDisplayMode|renderFrameRate|supportedModes|DisplayDeviceInfo'
sec "zram / vm"
for z in /sys/block/zram*; do
  [ -d $z ] && echo "$z disksize=$(cat $z/disksize) algo=$(cat $z/comp_algorithm) mm_stat=$(cat $z/mm_stat)"
done
echo "swappiness=$(cat /proc/sys/vm/swappiness) watermark_scale=$(cat /proc/sys/vm/watermark_scale_factor) extra_free_kbytes=$(cat /proc/sys/vm/extra_free_kbytes)"
cat /proc/swaps
[ -r /proc/pressure/memory ] && { echo "psi memory:"; cat /proc/pressure/memory; }
[ -r /proc/pressure/cpu ] && { echo "psi cpu:"; cat /proc/pressure/cpu; }
sec "meminfo"; cat /proc/meminfo
sec "dumpsys meminfo (summary)"; dumpsys meminfo | grep -E 'Total RAM|Free RAM|Used RAM|Lost RAM|ZRAM'
sec "storage"
df -h /data /sdcard /storage/* 2>/dev/null
grep -E ' /data | /mnt/media_rw/| /storage/' /proc/mounts
for b in /sys/block/mmcblk*; do
  [ -d $b/queue ] && echo "$b sched=$(cat $b/queue/scheduler) ra_kb=$(cat $b/queue/read_ahead_kb) nr_req=$(cat $b/queue/nr_requests)"
done
sec "thermal zones (type temp mode)"
for z in /sys/class/thermal/thermal_zone*; do echo "$(basename $z) $(cat $z/type) $(cat $z/temp) mode=$(cat $z/mode)"; done
sec "cooling devices (type cur/max)"
for c in /sys/class/thermal/cooling_device*; do echo "$(basename $c) $(cat $c/type) $(cat $c/cur_state)/$(cat $c/max_state)"; done
sec "thermal / perf / fan services"; getprop | grep -E 'init\.svc\.[^]]*(thermal|perf|fan|gamma|shutdown)[^]]*'
sec "hwmon / fan candidates"
for h in /sys/class/hwmon/hwmon*; do echo "$h name=$(cat $h/name) $(ls $h | grep -E 'fan|pwm' | tr '\n' ' ')"; done
for f in /sys/class/gpio_pwm/speed /sys/class/gpio_pwm/duty; do [ -r $f ] && echo "$f = $(cat $f)"; done
ls -d /sys/class/*fan* /sys/devices/platform/*fan* /sys/class/gpio_pwm 2>/dev/null
sec "battery"
for f in status capacity current_now voltage_now temp charge_full charge_full_design charge_counter cycle_count; do
  [ -r /sys/class/power_supply/battery/$f ] && echo "$f = $(cat /sys/class/power_supply/battery/$f)"
done
sec "third-party packages (versionCode)"; pm list packages -3 --show-versioncode | sort
sec "boot timing props"; getprop | grep -E '^\[(ro\.boottime\.[^]]*|sys\.boot_completed|dev\.bootcomplete)\]' | head -60
sec "boot_progress events"; logcat -b events -d | grep -E 'boot_progress_(start|preload_start|system_run|pms_ready|ams_ready|enable_screen)' | tail -10
sec "recent kills in log buffer (read only)"; logcat -b events,main -d | grep -i -E 'am_kill|lowmemorykiller|PhantomProcess|excessive cpu' | tail -30
} </dev/null 2>&1
DEVEOF
  echo "vulkan json -> $BASE.vkjson.txt"
  "${ADB[@]}" shell "cmd gpu vkjson </dev/null" 2>/dev/null | tr -d '\r' > "$BASE.vkjson.txt" || true
  grep -o -E '"(apiVersion|driverVersion|deviceName|driverName|driverInfo)" *: *("[^"]*"|[0-9]+)' "$BASE.vkjson.txt" 2>/dev/null | head -8
  echo "done."
}

# --------------------------------------------------------------------------- layers
do_layers() {
  need_device
  "${ADB[@]}" shell "dumpsys SurfaceFlinger --list </dev/null" | tr -d '\r'
}

# --------------------------------------------------------------------------- frames
# dumpsys SurfaceFlinger --latency <layer> prints the refresh period (ns), then up to 127
# rows "desiredPresent actualPresent frameReady" (ns). One window is ~2 s at 60 fps, so we
# re-read every 1 s and the summariser de-duplicates rows by actualPresent.
do_frames() {
  need_device
  [ -n "$LAYER" ] || { echo "--frames needs part of a layer name (see --layers)" >&2; exit 2; }
  local full
  full=$("${ADB[@]}" shell "dumpsys SurfaceFlinger --list </dev/null" | tr -d '\r' | grep -F -- "$LAYER" | head -1)
  [ -n "$full" ] || { echo "no layer contains: $LAYER" >&2; exit 1; }
  echo "layer: $full"
  echo "frames -> $BASE.frames.txt for ${DURATION}s"
  { echo "# layer: $full"
    dev_sh "$DURATION" "$(squote "$full")" <<'DEVEOF'
{
D=$1; L=$2
START=$(cut -d. -f1 /proc/uptime)
while :; do
  echo "== $(cat /proc/uptime)"
  dumpsys SurfaceFlinger --latency "$L"
  NOW=$(cut -d. -f1 /proc/uptime)
  [ $((NOW - START)) -ge $D ] && break
  sleep 1
done
} </dev/null
DEVEOF
  } | tr -d '\r' > "$BASE.frames.txt"
  echo "done: $BASE.frames.txt"
}

# --------------------------------------------------------------------------- boot timing
do_boot() {
  echo "Reboot the device yourself now (power menu, or type 'adb reboot' yourself)."
  echo "WARNING: on an Android 14 system without the rpc-shutdown-fix Magisk module, reboot HANGS"
  echo "(dark screen, full clocks). Install the fix first, or force it off with a 10-15 s Power hold."
  echo "Waiting for adb to drop and come back..."
  local t0 t1
  for _ in $(seq 1 180); do
    [ "$("${ADB[@]}" get-state 2>/dev/null | tr -d '\r')" != "device" ] && break
    sleep 1
  done
  t0=$(date +%s)
  "${ADB[@]}" wait-for-device
  until [ "$("${ADB[@]}" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do sleep 1; done
  t1=$(date +%s)
  {
    echo "host_seconds_from_adb_drop_to_boot_completed=$((t1 - t0))"
    echo "device_uptime_at_detect=$("${ADB[@]}" shell cat /proc/uptime | tr -d '\r')"
    "${ADB[@]}" shell "logcat -b events -d </dev/null | grep -E 'boot_progress_(start|preload_start|system_run|pms_ready|ams_ready|enable_screen)'" | tr -d '\r'
    "${ADB[@]}" shell "getprop | grep -E 'ro\.boottime\.(init|init\.first_stage|init\.selinux|zygote[0-9]*|bootanim|surfaceflinger)\]'" | tr -d '\r'
  } | tee "$BASE.boot.txt"
  echo "boot_progress_enable_screen (ms since kernel start) is the best single 'boot time' number."
  echo "For idle RAM: wait 120 s untouched on the home screen, then run --snapshot."
}

# --------------------------------------------------------------------------- timed log
do_log() {
  need_device
  echo "logging every ${INTERVAL}s for ${DURATION}s -> $BASE.csv"
  echo "kill/thermal events -> $BASE.kills.log"

  # Background: only NEW log lines (-T 1). Read-only (never 'logcat -c').
  "${ADB[@]}" logcat -v threadtime -b main,system,events -T 1 > "$BASE.logcat.raw" 2>/dev/null &
  LOGCAT_PID=$!
  finish_logcat() {
    kill "$LOGCAT_PID" 2>/dev/null; wait "$LOGCAT_PID" 2>/dev/null
    if [ -f "$BASE.logcat.raw" ]; then
      tr -d '\r' < "$BASE.logcat.raw" \
        | grep -i -E 'lowmemorykiller|lmkd|am_kill|PhantomProcess|Killing [0-9]+:|excessive cpu|thermal|throttl|ANR in|signal 9|SIGKILL|Fatal signal|kgsl.*(fault|hang|reset)|DEVICE_LOST' \
        > "$BASE.kills.log"
      rm -f "$BASE.logcat.raw"
    fi
  }
  trap finish_logcat EXIT INT TERM

  "${ADB[@]}" shell "dumpsys activity activities </dev/null | grep -m1 -E 'mResumedActivity|topResumedActivity'" \
    | tr -d '\r' | sed 's/^/# foreground_at_start: /' > "$BASE.csv"

  dev_sh "$INTERVAL" "$DURATION" "'$ZONE_FILTER'" <<'DEVEOF' | tr -d '\r' >> "$BASE.csv"
{
INTERVAL=$1; DURATION=$2; ZF=$3
K=/sys/class/kgsl/kgsl-3d0
B=/sys/class/power_supply/battery
rd() { V=; [ -r "$1" ] && read -r V < "$1" 2>/dev/null; }

# ---- discovery (runs once)
NCPU=$(cat /sys/devices/system/cpu/possible); NCPU=${NCPU##*-}; NCPU=$((NCPU + 1))
POLS=$(ls -d /sys/devices/system/cpu/cpufreq/policy* 2>/dev/null)
ZONES=""
for z in /sys/class/thermal/thermal_zone*; do
  t=$(cat $z/type 2>/dev/null)
  echo "$t" | grep -q -E "$ZF" && ZONES="$ZONES $z"
done
GPUF=$K/devfreq/cur_freq; [ -r $GPUF ] || GPUF=$K/gpuclk
FAN=""
for f in /sys/class/gpio_pwm/speed /sys/class/hwmon/hwmon*/fan1_input /sys/devices/platform/*fan*/speed /sys/devices/platform/*fan*/fan_speed; do
  [ -r "$f" ] && { FAN=$f; break; }
done
FLIP_OK=0
# The SurfaceFlinger page-flip backdoor (service call 1013) was removed: Android 14 no longer
# implements it, and numbered SurfaceFlinger debug calls can change display state on a modified
# SurfaceFlinger. Read frame rate from the emulator/app overlay or --frames instead.
PCPUS=""
for p in $POLS; do PCPUS="$PCPUS ${p##*/}=$(cat $p/related_cpus | tr ' ' '+')"; done

# ---- header
H="uptime_s"
for p in $POLS; do n=${p##*/}; H="$H,${n}_cur_khz,${n}_max_khz"; done
H="$H,gpu_cur_hz,gpu_max_hz,gpu_busy_pct,gpu_busy_raw,gpu_temp"
i=0; while [ $i -lt $NCPU ]; do H="$H,cpu${i}_busy_j,cpu${i}_total_j"; i=$((i + 1)); done
H="$H,bat_cap_pct,bat_current_now,bat_voltage_now,bat_temp_dC,bat_status"
H="$H,mem_avail_kb,mem_free_kb,cached_kb,swap_total_kb,swap_free_kb"
H="$H,fan,sf_flip_hex"
for z in $ZONES; do t=$(cat $z/type 2>/dev/null | tr ' ,' '__'); H="$H,tz_${z##*thermal_zone}_$t"; done
echo "# fan_node=$FAN flip_counter=$FLIP_OK ncpu=$NCPU interval=$INTERVAL duration=$DURATION policies:$PCPUS gpu_freq_node=$GPUF gov=$(cat $K/devfreq/governor 2>/dev/null)"
echo "$H"

# ---- sampling loop (shell builtins only)
START=$(cut -d. -f1 /proc/uptime)
while :; do
  read -r UP _ < /proc/uptime
  L="$UP"
  for p in $POLS; do rd $p/scaling_cur_freq; c=$V; rd $p/scaling_max_freq; L="$L,$c,$V"; done
  rd $GPUF; L="$L,$V"
  rd $K/devfreq/max_freq; [ -z "$V" ] && rd $K/max_gpuclk; L="$L,$V"
  rd $K/gpu_busy_percentage; V=${V%%[!0-9]*}; L="$L,$V"
  rd $K/gpubusy; set -- $V; L="$L,${1:-}:${2:-}"
  rd $K/temp; L="$L,$V"
  i=0; while [ $i -lt $NCPU ]; do eval "CB$i=; CT$i="; i=$((i + 1)); done
  while read -r nm u n s idl w q sq st rest; do
    case "$nm" in
      cpu[0-9]*) idx=${nm#cpu}; bz=$((u + n + s + q + sq + st)); eval "CB$idx=$bz; CT$idx=$((bz + idl + w))" ;;
    esac
  done < /proc/stat
  i=0; while [ $i -lt $NCPU ]; do eval "L=\"\$L,\$CB$i,\$CT$i\""; i=$((i + 1)); done
  rd $B/capacity; L="$L,$V"; rd $B/current_now; L="$L,$V"; rd $B/voltage_now; L="$L,$V"
  rd $B/temp; L="$L,$V"; rd $B/status; L="$L,$V"
  MA=; MF=; CA=; ST=; SF=
  while read -r k v _; do
    case "$k" in
      MemAvailable:) MA=$v ;; MemFree:) MF=$v ;; Cached:) CA=$v ;; SwapTotal:) ST=$v ;; SwapFree:) SF=$v ;;
    esac
  done < /proc/meminfo
  L="$L,$MA,$MF,$CA,$ST,$SF"
  V=; [ -n "$FAN" ] && rd "$FAN"; L="$L,$V"
  FH=
  L="$L,$FH"
  for z in $ZONES; do rd $z/temp; L="$L,$V"; done
  echo "$L"
  NOW=${UP%%.*}
  [ $((NOW - START)) -ge $DURATION ] && break
  sleep $INTERVAL
done
} </dev/null
DEVEOF

  "${ADB[@]}" shell "dumpsys activity activities </dev/null | grep -m1 -E 'mResumedActivity|topResumedActivity'" \
    | tr -d '\r' | sed 's/^/# foreground_at_end: /' >> "$BASE.csv"
  echo "done: $BASE.csv"
  echo "summary:  python -I \"$(dirname "$0")/summarize_perf_csv.py\" \"$BASE.csv\""
}

case "$MODE" in
  snapshot) do_snapshot ;;
  layers)   do_layers ;;
  frames)   do_frames ;;
  boot)     do_boot ;;
  log)      do_log ;;
esac
