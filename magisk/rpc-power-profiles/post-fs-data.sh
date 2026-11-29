#!/system/bin/sh
# Record the kgsl devfreq polling interval before any vendor setclock script runs
# (they start ~1 s after persist props load and the max/powersave ones write 0).
MODDIR=${0%/*}
G=/sys/class/kgsl/kgsl-3d0/devfreq/polling_interval
if [ ! -s $MODDIR/gpu_poll_default ] && [ -r $G ]; then
  v=$(cat $G 2>/dev/null)
  case "$v" in ''|0|*[!0-9]*) ;; *) echo "$v" > $MODDIR/gpu_poll_default ;; esac
fi
