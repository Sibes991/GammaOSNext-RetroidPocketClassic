"""Pack one verified Android arm64 Mesa HAL in AdrenoTools format."""
import json
from pathlib import Path
import sys
from zipfile import ZipFile, ZIP_DEFLATED


def package(profile, work):
    if profile not in ("control", "profiled"):
        raise ValueError("Unknown profile")
    binary = (work / "vulkan.turnip.so").read_bytes()
    if binary[:6] != b"\x7fELF\x02\x01" or binary[16:20] != b"\x03\0\xb7\0":
        raise ValueError("Expected little-endian AArch64 ELF shared object")
    if (b"RPC-A613-P1" in binary) != (profile == "profiled"):
        raise ValueError("Wrong driver variant")
    meta = {
        "schemaVersion": 1, "name": f"Classic A613 {profile} 26.3.1",
        "description": f"Experimental Android 14 Turnip, KGSL, {profile}",
        "author": "Mesa contributors / Sibes991", "packageVersion": "1",
        "vendor": "Mesa", "driverVersion": "26.3.1", "minApi": 34,
        "libraryName": "vulkan.turnip.so",
    }
    mesa = work / "mesa-26.3.1"
    with ZipFile(work / "out" / f"Classic-A613-{profile}.zip", "w", ZIP_DEFLATED) as z:
        z.writestr("meta.json", json.dumps(meta, indent=2))
        z.writestr(meta["libraryName"], binary)
        z.write(mesa / "licenses/MIT", "LICENSE")
        z.write(mesa / "docs/license.rst", "mesa-license.txt")


if __name__ == "__main__":
    package(sys.argv[1], Path(sys.argv[2]))
