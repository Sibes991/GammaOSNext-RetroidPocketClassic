#!/usr/bin/env bash
# Run from the root of a GammaOSNextDistribution-14 checkout at commit 592b6f2a (GammaOS 1.4.4).
# Makes gammaos-nano treat the Retroid Pocket Classic (ro.board.platform=parrot) as a board that
# must use the SurfaceFlinger home, not DRM-direct: no early DRM-master grab on the Qualcomm SDE
# display, which the upstream code notes "disrupts the backlight controller".
# Written as a script because the exact upstream lines are only known from the research; it
# refuses to continue if a pattern is not found, so check both files by hand in that case.
set -euo pipefail
M=frameworks/base/cmds/gammaos-nano/main.cpp
N=frameworks/base/cmds/gammaos-nano/NanoMenu.cpp
[ -f "$M" ] && [ -f "$N" ] || { echo "run this from the tree root at 1.4.4" >&2; exit 1; }

if ! grep -q 'strcmp(platform, "parrot")' "$M"; then
    grep -q 'bool forceSf = property_get_bool("persist.gammaos.nano.force_sf", false) ||' "$M" \
        || { echo "pattern not found in $M: edit by hand" >&2; exit 1; }
    sed -i 's/bool forceSf = property_get_bool("persist.gammaos.nano.force_sf", false) ||/bool forceSf = property_get_bool("persist.gammaos.nano.force_sf", false) || strcmp(platform, "parrot") == 0 ||/' "$M"
fi
if ! grep -q 'strcmp(platform, "parrot")' "$N"; then
    grep -q '^    return strstr(platform, "ums") != nullptr ||$' "$N" \
        || { echo "pattern not found in $N: edit by hand" >&2; exit 1; }
    sed -i 's/^    return strstr(platform, "ums") != nullptr ||$/    return strcmp(platform, "parrot") == 0 || strstr(platform, "ums") != nullptr ||/' "$N"
fi
grep -n 'parrot' "$M" "$N"
echo "done: both files now force the SurfaceFlinger home on parrot"
