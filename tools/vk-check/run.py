"""Run the locally verified probe + two drivers without installing any of them."""
from pathlib import Path
import hashlib
import secrets
import subprocess
import sys
import tempfile
import zipfile


def adb(*args, check=True):
    result = subprocess.run(["adb", *args], stdout=subprocess.PIPE,
                            text=True, timeout=35, check=check)
    return result.stdout.strip()


def check_hash(path, expected):
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected.lower():
        raise SystemExit(f"Checksum mismatch: {path.name}")


def main(folder, probe_sha, compare_memory=False, blend=False, tiles=False):
    check_hash(folder / "Classic-probe.zip", probe_sha)
    check_hash(folder / "Classic-Turnip/Classic-A613-control.zip",
               "0f474d31603cd0e1fc2495a73dafa741d077b28f963ff74d8d5dab68455fa3e1")
    check_hash(folder / "Classic-Turnip/Classic-A613-profiled.zip",
               "b3ff6d0b6e9cefd8659a00fe89a4f0796feb35f1af85e32f458130707278dbee")
    if adb("shell", "cat /sys/class/kgsl/kgsl-3d0/gpu_model") != "AdrenoA12v1":
        raise SystemExit("Expected a single Classic with AdrenoA12v1")
    if adb("shell", "getprop ro.lineage.version") != "GammaOS_Next_Lite_v1.4.4":
        raise SystemExit("Unexpected firmware")
    remote = "/data/local/tmp/rpc-vk-" + secrets.token_hex(8)
    with tempfile.TemporaryDirectory() as tmp:
        files = {"rpc-check": (folder / "Classic-probe.zip", "rpc-check")}
        for variant in ("control", "profiled"):
            files[variant + ".so"] = (folder / "Classic-Turnip" / f"Classic-A613-{variant}.zip",
                                      "vulkan.turnip.so")
        for name, (archive, entry) in files.items():
            with zipfile.ZipFile(archive) as z:
                data = z.read(entry)
            if data[:6] != b"\x7fELF\x02\x01" or data[18:20] != b"\xb7\0":
                raise ValueError("Expected an arm64 binary")
            (Path(tmp) / name).write_bytes(data)
        adb("shell", "mkdir", remote)
        try:
            for name in files:
                adb("push", str(Path(tmp) / name), remote + "/" + name)
            adb("shell", "chmod", "700", remote + "/rpc-check")
            modes = ("stock", "./control.so", "./profiled.so")
            if compare_memory:
                modes = ("stock", "prefer_sysmem", "prefer_gmem")
            for i in range(len(modes)**2):
                mode = modes[(i // len(modes) + i) % len(modes)]
                print(mode, flush=True)
                override = mode.startswith("prefer_")
                env = f"TU_AUTOTUNE_ALGO={mode}" if override else ""
                if blend:
                    env += " RPC_BLEND=1"
                if tiles:
                    env += " RPC_TILES=1"
                driver = "./control.so" if override else mode
                result = adb("shell", f"cd {remote} && MESA_SHADER_CACHE_DISABLE=true {env} "
                             f"HOME={remote} timeout 20 ./rpc-check {driver}")
                print(result, flush=True)
                if "Pixels tested: 307200, mismatches: 0" not in result:
                    raise RuntimeError("Missing pixel verification")
                expected = "small draws" if tiles else "additive" if blend else "opaque"
                if f"Scene: {expected}" not in result.splitlines():
                    raise RuntimeError("Unexpected probe version or scene")
                if ("RPC-A613-P1" in result) != (mode == "./profiled.so"):
                    raise RuntimeError("Unexpected driver")
        finally:
            adb("shell", "rm", "-f", *(remote + "/" + name for name in files))
            adb("shell", "rmdir", remote)
            adb("shell", "test", "!", "-e", remote)
            print("Temporary files removed.")


if __name__ == "__main__":
    flags = set(sys.argv[3:])
    if (len(sys.argv) < 3 or flags - {"--memory", "--blend", "--tiles"}
            or {"--blend", "--tiles"} <= flags):
        raise SystemExit("Usage: run.py FOLDER EXPECTED_PROBE_ARCHIVE_SHA256 [--memory] [--blend | --tiles]")
    main(Path(sys.argv[1]), sys.argv[2], "--memory" in flags, "--blend" in flags, "--tiles" in flags)
