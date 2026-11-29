#!/usr/bin/env bash
set -euo pipefail
fork=$(cd "$(dirname "$0")/../.." && pwd)
cd "${1:-$HOME/src/rpc-lite-144}"
[[ $(git rev-parse HEAD) == 592b6f2a1c675cc9a22454a7422a9cd2aa7d0c83 ]]
apply_once() {
    if git apply --check "$@" 2>/dev/null; then
        git apply "$@"
    else
        git apply --reverse --check "$@"
    fi
}
apply_once "$fork/patches/0001-SystemUI-PerformanceTile-default-to-stock.patch"
apply_once --include=frameworks/base/core/java/android/util/FeatureFlagUtils.java "$fork/patches/0002-memory-phantom-off-and-6gb-tuning.patch"
bash "$fork/patches/0003-nano-treat-parrot-as-qualcomm.sh"

# The v1 vendor calls this hook synchronously. Return control to Android init.
dst=device/gammaos/rpclassic144
mkdir -p "$dst"
cat > "$dst/shutdown.sh" <<'EOF'
#!/vendor/bin/sh
sync
exit 0
EOF
cat > "$dst/rpc.rc" <<'EOF'
on post-fs && property:ro.board.platform=parrot && property:ro.product.vendor.manufacturer=Moorechip
    mount none /system/bin/gammaos-rpc-shutdown.sh /vendor/bin/instant_shutdown_service.sh bind
EOF
cat > "$dst/product.mk" <<'EOF'
PRODUCT_COPY_FILES += \
    device/gammaos/rpclassic144/rpc.rc:$(TARGET_COPY_OUT_SYSTEM)/etc/init/gammaos-rpc144.rc \
    device/gammaos/rpclassic144/shutdown.sh:$(TARGET_COPY_OUT_SYSTEM)/bin/gammaos-rpc-shutdown.sh
EOF
product=device/phh/treble/lineage_arm64_bvN.mk
line='$(call inherit-product, device/gammaos/rpclassic144/product.mk)'
test -f "$product"
grep -Fxq "$line" "$product" || printf '\n%s\n' "$line" >> "$product"
git diff --check
