# GammaOS fork: Retroid Pocket Classic fixes carried in the generic system image.
# Inherited from device/phh/treble/base.mk (patches/0007-base-mk-inherit-rpclassic.patch):
#     $(call inherit-product, device/gammaos/rpclassic/rpclassic.mk)
# The call must come after base.mk's "PRODUCT_COPY_FILES :=" (line 3 at 1.4.4): that
# assignment would drop the inherit marker, and with it these copy files.
# The rc gates itself on the RPC's vendor properties, so the image stays generic.
#
# Sources are relative to the tree root, so the apply step copies the fork's
# device/gammaos/rpclassic/ (with sepolicy/) and magisk/rpc-shutdown-fix/ into the tree.
# The rc is installed as init.gammaos-rpclassic.rc: PRODUCT_COPY_FILES runs
# host_init_verifier only on destination names matching init%rc (build/make/core/Makefile),
# as LineageOS's own init.lineage-*.rc copies get, so a bad rc line fails the build.
# The shutdown hook is the same file the rpc-shutdown-fix Magisk module ships. The power
# profile and fan scripts replace the rpc-power-profiles Magisk module (a userdata wipe
# removes Magisk modules; these live in /system). /system/bin gets mode 0755 root:shell
# from the default fs_config, and scripts there pass the non-ELF copy check.
# sepolicy/file_contexts labels all three /system/bin scripts phhsu_exec (the type and
# domain_auto_trans(init, phhsu_exec, phhsu_daemon) are in device/phh/treble/sepolicy,
# which base.mk already adds), so the vendor services that exec them through the bind
# mounts transition to phhsu_daemon instead of running in init's domain.

PRODUCT_COPY_FILES += \
    device/gammaos/rpclassic/gammaos-rpclassic.rc:$(TARGET_COPY_OUT_SYSTEM)/etc/init/init.gammaos-rpclassic.rc \
    magisk/rpc-shutdown-fix/system/vendor/bin/instant_shutdown_service.sh:$(TARGET_COPY_OUT_SYSTEM)/bin/gammaos-rpc-shutdown-hook.sh \
    device/gammaos/rpclassic/gammaos-rpc-profile.sh:$(TARGET_COPY_OUT_SYSTEM)/bin/gammaos-rpc-profile.sh \
    device/gammaos/rpclassic/gammaos-rpc-fan-auto.sh:$(TARGET_COPY_OUT_SYSTEM)/bin/gammaos-rpc-fan-auto.sh

SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += device/gammaos/rpclassic/sepolicy
