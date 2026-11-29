# GammaOS fork: Retroid Pocket Classic fixes carried in the generic system image.
# Include from device/phh/treble/base.mk (next to the other GammaOS PRODUCT_COPY_FILES):
#     $(call inherit-product, device/gammaos/rpclassic/rpclassic.mk)
# The rc gates itself on the RPC's vendor properties, so the image stays generic.
# The shutdown hook is the same file the rpc-shutdown-fix Magisk module ships
# (magisk/ at the top of the tree); /system/bin gets mode 0755 from the default fs_config.
# Performance modes and the fan curve are not in the system image yet: use the
# rpc-power-profiles Magisk module.

PRODUCT_COPY_FILES += \
    device/gammaos/rpclassic/gammaos-rpclassic.rc:$(TARGET_COPY_OUT_SYSTEM)/etc/init/gammaos-rpclassic.rc \
    magisk/rpc-shutdown-fix/system/vendor/bin/instant_shutdown_service.sh:$(TARGET_COPY_OUT_SYSTEM)/bin/gammaos-rpc-shutdown-hook.sh
