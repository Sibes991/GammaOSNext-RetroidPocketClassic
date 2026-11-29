#!/vendor/bin/sh
# Retroid Pocket Classic (GammaOS Next v1.0.0 vendor): replacement for
# /vendor/bin/instant_shutdown_service.sh.
#
# The vendor file /vendor/etc/init/init.gammaos_power.rc runs this script from
#     on shutdown
#         exec -- /vendor/bin/instant_shutdown_service.sh
# "exec" is synchronous: init runs no further command, including the queued
# shutdown_done step that unmounts and powers off, until the script exits, and
# init has no timeout for it. The v1.0.0 script looped on "getprop sys.powerctl"
# until it read shutdown* or reboot*. LineageOS 21 init (Android 14) never stores
# sys.powerctl in the property area, so on an Android 14 system the loop never
# ended: dark screen, clocks left up, battery drained, no power-off or reboot.
#
# This version never waits. By default it only flushes and returns, so init
# completes its normal shutdown: services get SIGTERM, vold and the file systems
# are shut down cleanly, and the reboot target (recovery, bootloader, fastboot)
# reaches the kernel. Upstream GammaOS dropped the hook the same way
# (GammaOSCoreVendor rpclassic commit 111dd8d, "Fix shutdown issues").
#
# Opt-in: setprop persist.gammaos.rpc.fast_shutdown 1 restores a SysRq power-off
# for plain power-offs only (reboots always go through init so their target is
# kept). It reads sys.shutdown.requested, which system_server sets before it asks
# init to shut down: "0<reason>" = power off, "1<reason>" = reboot. It is off by
# default because it skips the clean unmount and the SIGTERM that lets emulators
# write their saves.

sync

if [ "$(getprop persist.gammaos.rpc.fast_shutdown)" = "1" ]; then
    case "$(getprop sys.shutdown.requested)" in
        0*)
            echo 1 > /proc/sys/kernel/sysrq 2>/dev/null
            sync
            echo s > /proc/sysrq-trigger 2>/dev/null
            sleep 1
            echo u > /proc/sysrq-trigger 2>/dev/null
            sleep 1
            echo o > /proc/sysrq-trigger 2>/dev/null
            # If SysRq is unavailable, fall through to init's normal power-off.
            ;;
    esac
fi

exit 0
