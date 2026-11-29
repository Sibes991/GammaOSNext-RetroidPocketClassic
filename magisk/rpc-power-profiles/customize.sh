#!/system/bin/sh
# Magisk install script. Refuses to install anywhere but a Retroid Pocket Classic with the
# expected CPU layout, and gives each vendor overlay the SELinux label of the file it
# replaces, so the vendor init services that start them behave exactly as before.
SKIPUNZIP=0

PLATFORM=$(getprop ro.board.platform)
MAKER=$(getprop ro.product.vendor.manufacturer)
if [ "$PLATFORM" != "parrot" ] || [ "$MAKER" != "Moorechip" ]; then
  abort "! Not a Retroid Pocket Classic vendor (platform=$PLATFORM, vendor=$MAKER). Aborting."
fi
P0=/sys/devices/system/cpu/cpufreq/policy0
P6=/sys/devices/system/cpu/cpufreq/policy6
[ -d $P0 ] && [ -d $P6 ] || abort "! policy0/policy6 not found. Aborting."
grep -qw 2400000 $P6/scaling_available_frequencies || abort "! A78 policy does not list 2400000 kHz. Aborting."
grep -qw 1958400 $P0/scaling_available_frequencies || abort "! A55 policy does not list 1958400 kHz. Aborting."

for f in setclock_max.sh setclock_stock.sh setclock_powersave.sh setfan_auto.sh; do
  [ -f /vendor/bin/$f ] || { ui_print "- /vendor/bin/$f absent, not overlaying it"; rm -f $MODPATH/system/vendor/bin/$f; }
done

set_perm_recursive $MODPATH 0 0 0755 0644
for f in $MODPATH/system/vendor/bin/*; do
  n=${f##*/}
  ctx=$(ls -Z /vendor/bin/$n 2>/dev/null | awk '{print $1}')
  case "$ctx" in u:object_r:*) ;; *) ctx=$(ls -Z /vendor/bin/setclock_max.sh 2>/dev/null | awk '{print $1}');; esac
  case "$ctx" in u:object_r:*) ;; *) ctx=u:object_r:vendor_file:s0;; esac
  set_perm $f 0 0 0755 $ctx
done
set_perm $MODPATH/service.sh 0 0 0755
set_perm $MODPATH/post-fs-data.sh 0 0 0755
ui_print "- Installed. Reboot. Log: /data/local/tmp/rpc_profile.log"
