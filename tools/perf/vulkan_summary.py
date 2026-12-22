"""Summarize completed Classic Vulkan probes without mixing test scenes."""
from pathlib import Path
import re
from statistics import median
import sys


def summarize(log):
    if not log.rstrip().endswith("Temporary files removed."):
        raise ValueError("Incomplete probe or missing cleanup")
    chunks = re.split(r"(?m)^(stock|\./control\.so|\./profiled\.so|prefer_sysmem|prefer_gmem)$", log)
    modes = (["stock", "prefer_sysmem", "prefer_gmem"] if "prefer_sysmem" in chunks
             else ["stock", "./control.so", "./profiled.so"])
    if chunks[1::2] != [modes[(i // 3 + i) % 3] for i in range(9)]:
        raise ValueError("Expected three rotated trials of each driver")
    scenes = set()
    times = {mode: [] for mode in modes}
    clocks = {mode: [] for mode in modes}
    for mode, trial in zip(chunks[1::2], chunks[2::2]):
        if (trial.count("id=06010300") != 1
                or trial.strip().splitlines().count("Pixels tested: 307200, mismatches: 0") != 1
                or trial.count("Pixels tested:") != 1
                or ("turnip Mesa driver" in trial) != (mode != "stock")
                or ("RPC-A613-P1" in trial) != (mode == "./profiled.so")):
            raise ValueError(f"Device, driver or pixel check failed for {mode}")
        scene = re.findall(r"(?m)^Scene: (.+)$", trial)
        scenes.add(scene[0] if scene else "original opaque probe")
        workload = "300 draws + wait" if scene == ["small draws"] else "12 draws + copy + wait"
        values = re.findall("640x480 " + re.escape(workload) + r", n=160, median=([0-9.]+) ms,", trial)
        if len(values) != 1:
            raise ValueError(f"Missing or duplicate timing for {mode}")
        times[mode].append(float(values[0]))
        mhz = re.search(r"GPU MHz min/mean/max: (\d+/\d+/\d+) ", trial)
        clocks[mode].append(mhz[1] if mhz else "n/a")
    if len(scenes) != 1:
        raise ValueError("Mixed scenes")
    print(f"\n### {scenes.pop()}\n")
    print("| Mode | Three trial medians (ms) | Median (ms) | GPU MHz min/mean/max by trial |")
    print("|---|---|---:|---|")
    for mode in modes:
        values = ", ".join(f"{t:.3f}" for t in times[mode])
        print(f"| {mode} | {values} | {median(times[mode]):.3f} | {', '.join(clocks[mode])} |")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("Usage: python vulkan_summary.py LOG [LOG ...]")
    for filename in sys.argv[1:]:
        summarize(Path(filename).read_text(encoding="utf-8-sig"))
