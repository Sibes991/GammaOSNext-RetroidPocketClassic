#!/system/bin/sh
# Magisk late_start service. Drives rpc_profile.sh from the GammaOS properties, so the
# profiles work even if the vendor init triggers do not fire under the new system, and
# adds two things v1.0.0 lacks: a re-apply 30 s after boot (post_boot.sh at
# sys.boot_completed resets governors and min freqs), and screen-off capping.
MODDIR=${0%/*}
PROFILE=/vendor/bin/rpc_profile.sh
[ -f $PROFILE ] || PROFILE=$MODDIR/system/vendor/bin/rpc_profile.sh

until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
# wait for the vendor post_boot script, then let PowerHAL/perf-hal settle
i=0; until [ "$(getprop vendor.post_boot.parsed)" = 1 ] || [ $i -ge 60 ]; do sleep 1; i=$((i+1)); done
sleep 30

holder=""
last=""
while true; do
  mode=$(getprop persist.gammaos.performance_mode); [ -z "$mode" ] && mode=stock
  scr=$(getprop sys.screen.state); [ -z "$scr" ] && scr=on
  [ "$scr" = off ] && want=screenoff || want=$mode
  if [ "$want" != "$last" ]; then
    [ -n "$holder" ] && kill "$holder" 2>/dev/null
    /system/bin/sh $PROFILE "$want" 30 &
    holder=$!
    last=$want
  fi
  sleep 3   # no wakeups while suspended; a few cheap getprops per 3 s while awake
done
