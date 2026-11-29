# Sourced by the Magisk module installer after the files are extracted.
# Magisk mounts system/vendor/... over /vendor/... even though /vendor is its own
# (logical) partition on the Retroid Pocket Classic.

PLATFORM="$(getprop ro.board.platform)"
MAKER="$(getprop ro.product.vendor.manufacturer)"
MODEL="$(getprop ro.product.vendor.model)"

if [ "$PLATFORM" != "parrot" ] || [ "$MAKER" != "Moorechip" ]; then
    abort "! Not a Retroid Pocket Classic (platform=$PLATFORM, vendor=$MAKER, model=$MODEL)"
fi

if [ ! -f /vendor/bin/instant_shutdown_service.sh ]; then
    ui_print "- This vendor has no instant_shutdown_service.sh: nothing to replace."
    ui_print "- Installing anyway is harmless; you can also remove the module."
fi

if grep -q '^[[:space:]]*exec[[:space:]].*instant_shutdown_service' /vendor/etc/init/init.gammaos_power.rc 2>/dev/null; then
    ui_print "- Vendor on-shutdown hook is active: the replacement is needed on Android 14."
else
    ui_print "- Vendor on-shutdown hook is commented out or absent (newer vendor)."
fi

# Same owner, mode and SELinux label as the file it replaces (vendor/bin: root:shell 0755).
set_perm "$MODPATH/system/vendor/bin/instant_shutdown_service.sh" 0 2000 0755 u:object_r:vendor_file:s0
ui_print "- Done. Power off and reboot now finish through init (about 6 s)."
