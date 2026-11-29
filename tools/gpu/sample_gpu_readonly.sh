#!/usr/bin/env bash
# sample_gpu_readonly.sh - READ-ONLY 1 Hz sampler of GPU clock / busy / temps while you play.
# Run from the PC (Git Bash) while a game runs on the device. Writes only a local CSV.
#   ./sample_gpu_readonly.sh <seconds> [out.csv]
# Note (measured on the RG 55G1, same SoC): with the GPU pinned via the 'performance'
# devfreq governor, gpu_busy_percentage/gpubusy read 0 - use a DVFS governor (Normal mode,
# msm-adreno-tz) when you want utilisation numbers. GPU-bound = ~1010 MHz and >90% busy.
set -u
N="${1:-60}"; OUT="${2:-gpu_samples_$(date +%Y%m%d_%H%M%S).csv}"
adb get-state >/dev/null 2>&1 || { echo "no adb device"; exit 1; }
echo "t,gpuclk_hz,devfreq_cur_hz,gpu_busy_pct,governor,max_pwrlevel,min_pwrlevel,throttling,gpu_temp_mC" >"$OUT"
for i in $(seq 1 "$N"); do
  line=$(adb shell 'K=/sys/class/kgsl/kgsl-3d0; t=""; for z in /sys/class/thermal/thermal_zone*; do case "$(cat $z/type 2>/dev/null)" in *gpu*) t=$(cat $z/temp 2>/dev/null); break;; esac; done; echo "$(cat $K/gpuclk 2>/dev/null),$(cat $K/devfreq/cur_freq 2>/dev/null),$(cat $K/gpu_busy_percentage 2>/dev/null | tr -d " %"),$(cat $K/devfreq/governor 2>/dev/null),$(cat $K/max_pwrlevel 2>/dev/null),$(cat $K/min_pwrlevel 2>/dev/null),$(cat $K/throttling 2>/dev/null),$t"' | tr -d '\r')
  echo "$i,$line" >>"$OUT"
  sleep 1
done
echo "saved $OUT"
