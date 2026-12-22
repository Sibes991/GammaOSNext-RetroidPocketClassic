#!/usr/bin/env bash
# bench.sh - one fixed benchmark run on the Retroid Pocket Classic. Read-only on the device.
#
#   bash tools/perf/bench.sh <app> <game-or-scene> [minutes]      (default 10 minutes)
#   bash tools/perf/bench.sh --compare <before.csv> <after.csv>
#
#   app: dolphin | melonds | azahar | armsx2 | vita3k | retroarch | gamenative | gamehub
#   add -lite to emulator names to label a Classic test build; use retroarch-lite for PCSX
#
# What it does:
#   1. Records the current state (build, performance mode, governor, fan) next to the run.
#   2. Logs clocks, GPU busy, temperatures, RAM and battery every 2 s for the given time,
#      plus any Android process kills, into measurements/.
#   3. Prints a summary (time at max clock, busiest core, GPU busy, peak temperatures,
#      min free RAM, kills).
#
# FPS is not readable from outside the app on Android 14, so note the emulator's own FPS
# or speed at the start, middle and end of the run. It is written into the run's notes file.
#
# Keep this file with LF line endings.
set -euo pipefail
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Windows Python needs Windows paths; MSYS_NO_PATHCONV (needed for adb) turns off the automatic
# translation, so convert explicitly.
winpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi; }
ROOT="$(cd "$HERE/../.." && pwd)"
OUT="$ROOT/measurements"

if [ "${1:-}" = "--compare" ]; then
    [ $# -eq 3 ] || { echo "usage: $0 --compare BEFORE.csv AFTER.csv" >&2; exit 2; }
    exec python -I "$(winpath "$HERE/summarize_perf_csv.py")" --compare "$(winpath "$2")" "$(winpath "$3")"
fi

[ $# -ge 2 ] || { sed -n '2,10p' "$0"; exit 2; }
APP="$1"; SCENE="$2"; MIN="${3:-10}"
case "${APP%-lite}" in dolphin|melonds|azahar|armsx2|vita3k|retroarch|gamenative|gamehub) ;; *) echo "unknown app: $APP" >&2; exit 2 ;; esac
case "$MIN" in ''|*[!0-9]*) echo "minutes must be a whole number" >&2; exit 2 ;; esac

[ "$(adb get-state 2>/dev/null | tr -d '\r')" = device ] || { echo "Classic not connected (USB debugging on, File transfer mode)." >&2; exit 1; }

build=$(adb shell getprop ro.lineage.version | tr -d '\r')
mode=$(adb shell getprop persist.gammaos.performance_mode | tr -d '\r')
fan=$(adb shell getprop persist.gammaos.fan_mode | tr -d '\r')
charging=$(adb shell cat /sys/class/power_supply/battery/status 2>/dev/null | tr -d '\r')
slug=$(printf '%s' "$SCENE" | tr -cs 'A-Za-z0-9' '-' | sed 's/^-//; s/-$//' | cut -c1-40)
LABEL="${build:-unknown}_${APP}_${slug}_${mode:-nomode}"

mkdir -p "$OUT"
echo "Run: $APP / $SCENE, $MIN min. Build $build, performance mode '$mode', fan '$fan', battery $charging."
echo
echo "Before you press Enter:"
echo "  - The game is loaded at the test spot (same savestate every time), FPS overlay on."
echo "  - Shader cache warm: you already played this scene once since installing the app."
echo "  - Device has been idle a few minutes (not hot). Same brightness and volume each run."
echo "  - For battery numbers, unplug after starting (power is only counted while discharging)."
read -r -p "Optional renderer, driver, resolution and version. Press Enter to start logging and play. " renderer

start_ts=$(date +%Y%m%d-%H%M%S)
bash "$HERE/rpc-perf-log.sh" -i 2 -d $((MIN * 60)) -l "$LABEL" -o "$OUT"

csv=$(ls -t "$OUT"/*"_${LABEL}.csv" 2>/dev/null | head -1)
[ -n "$csv" ] || { echo "no CSV written" >&2; exit 1; }
notes="${csv%.csv}.notes.txt"
echo
read -r -p "FPS or speed % at the START of the run: " f1
read -r -p "FPS or speed % in the MIDDLE: " f2
read -r -p "FPS or speed % at the END: " f3
read -r -p "Any stutter, crash or audio crackle? (short note, Enter for none): " n
{
    echo "app=$APP"; echo "scene=$SCENE"; echo "minutes=$MIN"; echo "started=$start_ts"
    echo "build=$build"; echo "performance_mode=$mode"; echo "fan_mode=$fan"; echo "battery_at_start=$charging"
    echo "renderer=$renderer"
    echo "fps_start=$f1"; echo "fps_middle=$f2"; echo "fps_end=$f3"; echo "notes=$n"
} > "$notes"
echo
python -I "$(winpath "$HERE/summarize_perf_csv.py")" "$(winpath "$csv")"
echo
echo "Saved: $csv"
echo "       $notes"
