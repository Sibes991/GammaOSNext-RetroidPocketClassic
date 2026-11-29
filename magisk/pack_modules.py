#!/usr/bin/env python3
"""Pack the Magisk modules in this folder into installable zips (works on Windows).

    python magisk/pack_modules.py            -> magisk/dist/<module>.zip

Each module folder holds module.prop, customize.sh and system/...; the standard Magisk
META-INF installer stub is added here so it does not need to be kept in every folder.
Line endings are checked: Magisk requires LF, and a CRLF shell script fails on the device.
"""
import os
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
MODULES = ["rpc-shutdown-fix", "rpc-power-profiles", "rpc-memory"]

UPDATE_BINARY = """#!/sbin/sh

#################
# Initialization
#################

umask 022

# echo before loading util_functions
ui_print() { echo "$1"; }

require_new_magisk() {
  ui_print "*******************************"
  ui_print " Please install Magisk v20.4+! "
  ui_print "*******************************"
  exit 1
}

#########################
# Load util_functions.sh
#########################

OUTFD=$2
ZIPFILE=$3

mount /data 2>/dev/null

[ -f /data/adb/magisk/util_functions.sh ] || require_new_magisk
. /data/adb/magisk/util_functions.sh
[ $MAGISK_VER_CODE -lt 20400 ] && require_new_magisk

install_module
exit 0
"""


def add(zf, arcname, data, mode=0o644):
    info = zipfile.ZipInfo(arcname)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = (0o100000 | mode) << 16
    zf.writestr(info, data)


def main():
    out_dir = os.path.join(HERE, "dist")
    os.makedirs(out_dir, exist_ok=True)
    for name in MODULES:
        src = os.path.join(HERE, name)
        if not os.path.isfile(os.path.join(src, "module.prop")):
            sys.exit(f"{name}: module.prop missing")
        target = os.path.join(out_dir, name + ".zip")
        with zipfile.ZipFile(target, "w") as zf:
            add(zf, "META-INF/com/google/android/update-binary", UPDATE_BINARY, 0o755)
            add(zf, "META-INF/com/google/android/updater-script", "#MAGISK\n")
            for root, _dirs, files in os.walk(src):
                for fn in sorted(files):
                    path = os.path.join(root, fn)
                    rel = os.path.relpath(path, src).replace(os.sep, "/")
                    with open(path, "rb") as fh:
                        data = fh.read()
                    if b"\r\n" in data:
                        sys.exit(f"{name}/{rel}: CRLF line endings, convert to LF first")
                    mode = 0o755 if rel.endswith(".sh") else 0o644
                    add(zf, rel, data, mode)
        print("wrote", target)


if __name__ == "__main__":
    main()
