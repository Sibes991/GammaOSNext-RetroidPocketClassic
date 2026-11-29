#!/usr/bin/env bash
# Complete the incremental tree prepared by prepare-classic-144.sh.
set -euo pipefail
fork=$(cd "$(dirname "$0")/../.." && pwd)
ports="$fork/patches/classic-144"
cd "${1:-$HOME/src/rpc-lite-144}"
[[ $(git rev-parse HEAD) == 592b6f2a1c675cc9a22454a7422a9cd2aa7d0c83 ]]
apply_once() {
    if git apply --check "$@"; then
        git apply "$@"
    else
        git apply --reverse --check "$@"
    fi
}
apply_once --include=device/phh/treble/phh-on-boot.sh "$ports"/0002-*.patch
for patch in "$ports"/000{3,4,5,7,8}-*.patch; do
    apply_once "$patch"
done
product=device/phh/treble/lineage_arm64_bvN.mk
sed -i '/^$(call inherit-product, device\/gammaos\/rpclassic144\/product.mk)$/d' "$product"
sed -i '${/^$/d;}' "$product"
mkdir -p device/gammaos/rpclassic magisk/rpc-shutdown-fix/system/vendor/bin
cp -r "$ports/device/." device/gammaos/rpclassic/
cp "$fork/magisk/rpc-shutdown-fix/system/vendor/bin/instant_shutdown_service.sh" magisk/rpc-shutdown-fix/system/vendor/bin/
git diff --check
