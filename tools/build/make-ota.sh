#!/usr/bin/env bash
# make-ota.sh - wrap gen_ota_package.sh to turn a built GammaOS system image into a
# system-only package for GammaOS Update > "Install from storage".
#
#   bash make-ota.sh <lineage-21.0-...-arm64_bvN.img> <device> [out.zip]
#     <device>  exactly what the console reports for `adb shell getprop ro.gammaos.device`.
#               gammaos-ota refuses a package whose manifest "device" list does not contain
#               it. Pass `any` to write an empty list (OtaManifest::isDeviceCompatible treats
#               an empty list as "no restriction"); use that only for your own console.
#   TREE=~/src/gammaos  the tree holding gen_ota_package.sh
#
# Only usable on a console that already runs a GammaOS Next 1.3.x+ Android 14 system (it has
# gammaos-ota). From v1.0.0 (Android 13) the first move is a fastbootd `fastboot flash system`.
set -euo pipefail

IMG=$(realpath "${1:?usage: make-ota.sh <image> <device> [out.zip]}")
DEV="${2:?usage: make-ota.sh <image> <device> [out.zip]}"
TREE="${TREE:-$HOME/src/gammaos}"

# Read the image's own build.prop (system-as-root ext4: /system/build.prop), not out/.
PROPS=$(debugfs -R 'cat /system/build.prop' "$IMG" 2>/dev/null)
getp() { printf '%s\n' "$PROPS" | sed -n "s/^$1=//p" | head -1; }
VER=$(getp ro.gammaos.build.version)
DATE=$(getp ro.build.date.utc)
VARIANT=$(getp ro.gammaos.variant)
[ -n "$VER" ] && [ -n "$DATE" ] || { echo "could not read ro.gammaos.build.version / ro.build.date.utc from $IMG" >&2; exit 1; }
IFS=. read -r MA MI PA <<<"$VER"
CODE=$(( ${MA:-0} * 10000 + ${MI:-0} * 1000 + ${PA:-0} * 100 ))   # 1.3.0 -> 13000, as in the script's example
OUT="${3:-$(dirname "$IMG")/gammaos-${VARIANT:-x}-${VER}-${DEV}-ota.zip}"
OUT=$(realpath -m "$OUT")

# gen_ota_package.sh names the partition after the file (system.img -> system) and takes
# the size with `stat` (which does not follow symlinks), so give it a hard link or a copy.
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ln "$IMG" "$STAGE/system.img" 2>/dev/null || cp "$IMG" "$STAGE/system.img"

rm -f "$OUT"
bash "$TREE/gen_ota_package.sh" -v "$VER" -c "$CODE" -d "$DEV" -T "$DATE" -b 25 -o "$OUT" "$STAGE/system.img"

if [ "$DEV" = "any" ]; then
    ( cd "$STAGE"
      unzip -q -o "$OUT" manifest.json
      python3 -I -c 'import json; m = json.load(open("manifest.json")); m["device"] = []; json.dump(m, open("manifest.json", "w"), indent=4)'
      zip -0 -q "$OUT" manifest.json )
    echo "manifest device list emptied (no device restriction)"
fi
unzip -p "$OUT" manifest.json
echo "Package: $OUT"
echo "Install: adb push \"$OUT\" /sdcard/Download/  then GammaOS Update > Install from storage"
