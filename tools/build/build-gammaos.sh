#!/usr/bin/env bash
# build-gammaos.sh - build the GammaOS Next GSI system image(s) for the Retroid Pocket Classic
# (vendor ro.vndk.version=32) and copy them to Windows.
#
#   bash build-gammaos.sh [lite|full|both] [TREE]
#     lite  lineage_arm64_bvN, no Google apps (build.sh)
#     full  lineage_arm64_bgN, with Google apps (buildfull.sh)
#     TREE  default ~/src/gammaos
#   OUTWIN=/mnt/g/GammaOS/images  where the images are copied (default shown)
#
# Never builds two images at once (they share out/). Never pass `sync`: in the current
# lineage_build_unified/buildbot_unified.sh it does not sync (NOSYNC is always true) and the
# word is then treated as a build target, so the run ends with "Invalid target" and
# build-image.sh reports a failure after the image was made.
set -euo pipefail

WHAT="${1:-lite}"
TREE="${2:-$HOME/src/gammaos}"
OUTWIN="${OUTWIN:-/mnt/g/GammaOS/images}"
PRODDIR=out/target/product/tdgsi_arm64_ab

cd "$TREE"
case "$(pwd -P)" in
    /mnt/*) echo "refusing: the tree is on a Windows drive; build on the Linux filesystem" >&2; exit 1 ;;
esac
avail_gb=$(df -BG --output=avail . | tail -1 | tr -dc 0-9)
[ "${avail_gb:-0}" -ge 120 ] || { echo "error: only ${avail_gb} GB free here; out/ grows past 200 GB" >&2; exit 1; }
echo "Free: ${avail_gb} GB, RAM: $(free -g | awk '/^Mem:/{print $2}') GB, swap: $(free -g | awk '/^Swap:/{print $2}') GB"

build_one() {
    local kind="$1" product flavour script log img prop
    case "$kind" in
        lite) product=arm64_bvN; flavour=64VN; script=build.sh ;;
        full) product=arm64_bgN; flavour=64GN; script=buildfull.sh ;;
        *) echo "unknown image $kind (lite or full)" >&2; return 1 ;;
    esac
    log="build-${kind}-$(date +%Y%m%d-%H%M).log"
    echo "=== building $kind ($product), log: $TREE/$log"
    if [ -f "$script" ]; then
        bash "$script" 2>&1 | tee "$log"
    else
        # Trees from before 2026-11-26 (1.4.x) have no buildfull.sh; do what their build.sh
        # did (uncompressed APEXes, HOME=out/home, nosync), with this image's flavour.
        export OVERRIDE_PRODUCT_COMPRESSED_APEX=false
        mkdir -p out/home/build-output
        HOME="$PWD/out/home" bash lineage_build_unified/buildbot_unified.sh treble "$flavour" nosync 2>&1 | tee "$log"
    fi

    img=$(ls -t out/home/build-output/lineage-21.0-*-UNOFFICIAL-"$product".img 2>/dev/null | head -1 || true)
    [ -n "$img" ] || { echo "error: no $product image in out/home/build-output" >&2; return 1; }
    if grep -qE "FAILED:|ninja: build stopped" "$log"; then
        echo "error: the log has FAILED: lines although an image exists; look before flashing" >&2
        return 1
    fi

    prop="$PRODDIR/system/build.prop"
    echo "--- $img"
    file -b "$img"
    du -h "$img" | cut -f1
    grep -E '^ro\.gammaos\.(build\.version|variant|nano\.available)=|^ro\.build\.date\.utc=|^ro\.lineage\.display\.version=' "$prop" || true
    # The RPC vendor is Android 12 (VNDK 32): the image must carry the v32 VNDK APEX.
    local vndk
    vndk=$(find "$PRODDIR/system" -maxdepth 3 -name 'com.android.vndk.v32*' 2>/dev/null | head -1)
    if [ -n "$vndk" ]; then
        echo "VNDK v32 APEX: present ($vndk)"
    else
        echo "error: no com.android.vndk.v32 APEX under $PRODDIR/system; do not flash this to the RPC" >&2
        return 1
    fi

    mkdir -p "$OUTWIN"
    cp -v "$img" "$OUTWIN/"
    cp "$prop" "$OUTWIN/$(basename "$img").build.prop"
    (cd "$OUTWIN" && sha256sum "$(basename "$img")" > "$(basename "$img").sha256")
    echo "Copied to $OUTWIN (Windows: $(wslpath -w "$OUTWIN" 2>/dev/null || echo "$OUTWIN"))"
}

case "$WHAT" in
    lite|full) build_one "$WHAT" ;;
    both) build_one lite; build_one full ;;
    *) echo "usage: $0 [lite|full|both] [TREE]" >&2; exit 2 ;;
esac
