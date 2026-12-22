#!/usr/bin/env python3
"""Summarise logs written by rpc-perf-log.sh. Standard library only. Run with: python -I

  python -I summarize_perf_csv.py RUN.csv [RUN.frames.txt]
  python -I summarize_perf_csv.py --compare BEFORE.csv AFTER.csv

Numbers are only as good as the nodes the device exposes. Known caveats:
- gpu_busy_pct reads 0 while the GPU is pinned by a 'performance' devfreq governor or a forced
  pwrlevel; the gpubusy busy:total window ratio is used as a fallback.
- bat_current_now is normally microamps; sign differs between kernels. Magnitude is used, and
  only samples with status Discharging count (unplug the cable for battery runs).
- SurfaceFlinger flip counter counts every composited frame on the display, so it is an upper
  bound on the game's FPS (a moving overlay or UI animation also counts). Prefer the emulator's
  own FPS/speed counter, or the --frames capture of the game's own layer.
"""
import csv
from pathlib import Path
import statistics as st
import sys


def num(v):
    try:
        return float(v)
    except (TypeError, ValueError):
        return None


def load(path):
    meta, rows, header = [], [], None
    with open(path, newline="", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.rstrip("\r\n")
            if not line:
                continue
            if line.startswith("#"):
                meta.append(line)
                continue
            if header is None:
                header = next(csv.reader([line]))
                continue
            vals = next(csv.reader([line]))
            if len(vals) != len(header):
                continue
            rows.append(dict(zip(header, vals)))
    return meta, header or [], rows


def pct(xs, p):
    xs = sorted(xs)
    if not xs:
        return None
    k = (len(xs) - 1) * p / 100.0
    lo, hi = int(k), min(int(k) + 1, len(xs) - 1)
    return xs[lo] + (xs[hi] - xs[lo]) * (k - lo)


def fmt(x, nd=1):
    return "n/a" if x is None else f"{x:.{nd}f}"


def summarise(path):
    meta, header, rows = load(path)
    out = {"file": path, "samples": len(rows)}
    if len(rows) < 2:
        out["error"] = "fewer than 2 samples"
        return out
    t = [num(r["uptime_s"]) for r in rows]
    out["duration_s"] = t[-1] - t[0]

    # CPU frequency per policy
    pols = sorted({h.split("_")[0] for h in header if h.startswith("policy") and h.endswith("_cur_khz")})
    out["cpu"] = {}
    for p in pols:
        cur = [num(r[f"{p}_cur_khz"]) for r in rows if num(r[f"{p}_cur_khz"])]
        mx = [num(r[f"{p}_max_khz"]) for r in rows if num(r[f"{p}_max_khz"])]
        if not cur:
            continue
        top = max(mx) if mx else max(cur)
        out["cpu"][p] = {
            "mean_mhz": st.mean(cur) / 1000,
            "min_mhz": min(cur) / 1000,
            "pct_at_max": 100 * sum(1 for c in cur if c >= 0.98 * top) / len(cur),
            "scaling_max_mhz_min_seen": (min(mx) / 1000) if mx else None,  # drops => thermal cap
        }

    # Per-CPU utilisation from jiffy deltas
    ncpu = len([h for h in header if h.endswith("_busy_j")])
    util = {}
    for i in range(ncpu):
        b = [num(r[f"cpu{i}_busy_j"]) for r in rows]
        tt = [num(r[f"cpu{i}_total_j"]) for r in rows]
        u = []
        for k in range(1, len(rows)):
            if None in (b[k], b[k - 1], tt[k], tt[k - 1]):
                continue  # core offline in one of the samples
            dt = tt[k] - tt[k - 1]
            if dt > 0:
                u.append(100 * (b[k] - b[k - 1]) / dt)
        if u:
            util[i] = st.mean(u)
    out["cpu_util_pct"] = util
    out["busiest_cpu_util_pct"] = max(util.values()) if util else None

    # GPU
    gf = [num(r.get("gpu_cur_hz")) for r in rows if num(r.get("gpu_cur_hz"))]
    if gf:
        scale = 1e6 if max(gf) > 1e5 else 1.0  # devfreq reports Hz; gpuclk also Hz
        out["gpu_mean_mhz"] = st.mean(gf) / scale
        out["gpu_p95_mhz"] = pct(gf, 95) / scale
    busy = [num(r.get("gpu_busy_pct")) for r in rows if num(r.get("gpu_busy_pct")) is not None]
    ratio = []
    for r in rows:
        raw = r.get("gpu_busy_raw", "")
        if ":" in raw:
            a, b2 = (num(x) for x in raw.split(":", 1))
            if a is not None and b2:
                ratio.append(100 * a / b2)
    if busy and max(busy) > 0:
        out["gpu_busy_pct_mean"] = st.mean(busy)
    elif ratio:
        out["gpu_busy_pct_mean"] = st.mean(ratio)
        out["gpu_busy_note"] = "from gpubusy window ratio (gpu_busy_percentage read 0)"
    else:
        out["gpu_busy_note"] = "no GPU busy data (pinned governor zeroes the counters)"

    # Thermal
    tz = {}
    for h in header:
        if h.startswith("tz_") or h in ("gpu_temp", "bat_temp_dC"):
            v = [num(r[h]) for r in rows if num(r[h]) is not None]
            v = [x for x in v if -40000 < x < 150000]
            if not v:
                continue
            div = 10.0 if h == "bat_temp_dC" else (1000.0 if max(abs(x) for x in v) > 200 else 1.0)
            tz[h] = (max(v) / div, st.mean(v) / div)
    out["thermal_top"] = sorted(tz.items(), key=lambda kv: -kv[1][0])[:8]

    # Battery (discharging samples only)
    dis = [r for r in rows if r.get("bat_status", "").lower().startswith("dischar")]
    out["discharging_samples"] = len(dis)
    if len(dis) >= 2:
        cur = [abs(num(r["bat_current_now"])) for r in dis if num(r["bat_current_now"]) is not None]
        volt = [num(r["bat_voltage_now"]) for r in dis if num(r["bat_voltage_now"])]
        if cur:
            i_ma = st.median(cur) / (1000.0 if st.median(cur) > 10000 else 1.0)  # uA -> mA (no handheld draws 10 A)
            out["bat_current_ma_median"] = i_ma
            if volt:
                v_v = st.median(volt) / (1e6 if st.median(volt) > 1e5 else 1e3)
                out["bat_power_w_median"] = i_ma * v_v / 1000.0
                out["est_hours_5000mAh"] = 5000.0 / i_ma if i_ma else None
        c0, c1 = num(dis[0]["bat_cap_pct"]), num(dis[-1]["bat_cap_pct"])
        dt_h = (num(dis[-1]["uptime_s"]) - num(dis[0]["uptime_s"])) / 3600.0
        if c0 is not None and c1 is not None and dt_h > 0.05:
            out["bat_pct_per_hour"] = (c0 - c1) / dt_h

    # Memory
    ma = [num(r["mem_avail_kb"]) for r in rows if num(r.get("mem_avail_kb"))]
    if ma:
        out["mem_avail_mb_min"] = min(ma) / 1024
        out["mem_avail_mb_mean"] = st.mean(ma) / 1024
    sw = [(num(r["swap_total_kb"]) or 0) - (num(r["swap_free_kb"]) or 0) for r in rows]
    out["swap_used_mb_max"] = max(sw) / 1024 if sw else None

    fan = [num(r.get("fan")) for r in rows if num(r.get("fan")) is not None]
    out["fan_mean"] = st.mean(fan) if fan else None

    # Display flips
    fl = [(num(r["uptime_s"]), int(r["sf_flip_hex"], 16)) for r in rows if r.get("sf_flip_hex")]
    if len(fl) >= 2:
        per = [(b[1] - a[1]) / (b[0] - a[0]) for a, b in zip(fl, fl[1:]) if b[0] > a[0] and b[1] >= a[1]]
        out["sf_flips_per_s_mean"] = (fl[-1][1] - fl[0][1]) / (fl[-1][0] - fl[0][0])
        out["sf_flips_per_s_p5"] = pct(per, 5)
    out["meta"] = meta
    return out


def frames(path):
    period, present = None, set()
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            p = line.split()
            if len(p) == 1 and p[0].isdigit() and period is None:
                period = int(p[0])
            elif len(p) == 3 and all(x.isdigit() for x in p):
                a = int(p[1])
                if 0 < a < 9_000_000_000_000_000_000:
                    present.add(a)
    ts = sorted(present)
    d = [(b - a) / 1e6 for a, b in zip(ts, ts[1:]) if 0 < b - a < 1e9]  # drop gaps > 1 s
    if len(d) < 10:
        return {"file": path, "error": "too few frames (wrong layer, or layer not updating)"}
    per_ms = (period or 16_666_667) / 1e6
    worst = sorted(d)[-max(1, len(d) // 100):]
    return {
        "file": path,
        "frames": len(d) + 1,
        "refresh_ms": per_ms,
        "avg_fps": 1000.0 / st.mean(d),
        "median_frametime_ms": st.median(d),
        "p95_frametime_ms": pct(d, 95),
        "p99_frametime_ms": pct(d, 99),
        "one_pct_low_fps": 1000.0 / st.mean(worst),
        "pct_frames_over_1.5x_refresh": 100 * sum(1 for x in d if x > 1.5 * per_ms) / len(d),
    }


def show(s):
    print(f"== {s['file']}  samples={s['samples']}  duration={fmt(s.get('duration_s'), 0)} s")
    if "error" in s:
        print("  ", s["error"])
        return
    for m in s.get("meta", []):
        print("  ", m)
    for p, c in s["cpu"].items():
        print(f"  {p}: mean {fmt(c['mean_mhz'], 0)} MHz, min {fmt(c['min_mhz'], 0)}, "
              f"{fmt(c['pct_at_max'], 0)}% of samples at max, lowest scaling_max seen {fmt(c['scaling_max_mhz_min_seen'], 0)} MHz")
    if s["cpu_util_pct"]:
        print("  cpu util %: " + " ".join(f"cpu{k}={fmt(v, 0)}" for k, v in s["cpu_util_pct"].items())
              + f"  (busiest {fmt(s['busiest_cpu_util_pct'], 0)}% - near 100 on a big core = CPU-bound main thread)")
    print(f"  gpu: mean {fmt(s.get('gpu_mean_mhz'), 0)} MHz, p95 {fmt(s.get('gpu_p95_mhz'), 0)} MHz, "
          f"busy {fmt(s.get('gpu_busy_pct_mean'), 0)}% {s.get('gpu_busy_note', '')}")
    for name, (mx, mean) in s["thermal_top"]:
        print(f"  temp {name}: max {fmt(mx)} C, mean {fmt(mean)} C")
    print(f"  battery: discharging samples {s['discharging_samples']}, median {fmt(s.get('bat_current_ma_median'), 0)} mA, "
          f"{fmt(s.get('bat_power_w_median'), 2)} W, {fmt(s.get('bat_pct_per_hour'))} %/h, "
          f"~{fmt(s.get('est_hours_5000mAh'))} h on 5000 mAh at this draw")
    print(f"  memory: MemAvailable min {fmt(s.get('mem_avail_mb_min'), 0)} MB, mean {fmt(s.get('mem_avail_mb_mean'), 0)} MB, "
          f"swap used max {fmt(s.get('swap_used_mb_max'), 0)} MB")
    print(f"  fan mean: {fmt(s.get('fan_mean'), 0)}   display flips/s: mean {fmt(s.get('sf_flips_per_s_mean'))}, "
          f"p5 {fmt(s.get('sf_flips_per_s_p5'))}")


KEYS = ["busiest_cpu_util_pct", "gpu_mean_mhz", "gpu_busy_pct_mean", "bat_current_ma_median",
        "bat_power_w_median", "bat_pct_per_hour", "mem_avail_mb_min", "swap_used_mb_max",
        "fan_mean", "sf_flips_per_s_mean", "sf_flips_per_s_p5"]


def run_notes(csv_path):
    path = Path(csv_path).with_suffix(".notes.txt")
    if not path.is_file():
        return {}
    data = {}
    for line in path.read_text(encoding="utf-8-sig", errors="replace").splitlines():
        key, sep, value = line.partition("=")
        if sep:
            data[key] = "".join(c for c in value if c.isprintable())
    return data


def compare_notes(a, b):
    before, after = run_notes(a), run_notes(b)
    if not (before or after):
        return
    print("Emulator readings from run notes (start / middle / end)")
    for label, data in (("before", before), ("after", after)):
        readings = " / ".join(data.get("fps_" + point) or "?" for point in ("start", "middle", "end"))
        print(f"  {label}  {data.get('app', '?')}  {data.get('scene', '?')}  {readings}")
        for key in ("renderer", "notes"):
            if data.get(key):
                print(f"    {data[key]}")
    for key in ("scene", "minutes", "build", "performance_mode", "fan_mode", "battery_at_start"):
        if key in before and key in after and before[key] != after[key]:
            print(f"  Check differing {key} ({before[key]} vs {after[key]})")
    print()


def compare(a, b):
    sa, sb = summarise(a), summarise(b)
    compare_notes(a, b)
    print(f"{'metric':28} {'before':>10} {'after':>10} {'delta':>10}")
    for k in KEYS:
        x, y = sa.get(k), sb.get(k)
        d = (y - x) if (x is not None and y is not None) else None
        print(f"{k:28} {fmt(x):>10} {fmt(y):>10} {fmt(d):>10}")
    hx = sa["thermal_top"][0][1][0] if sa.get("thermal_top") else None
    hy = sb["thermal_top"][0][1][0] if sb.get("thermal_top") else None
    print(f"{'hottest_zone_max_C':28} {fmt(hx):>10} {fmt(hy):>10}")


def main(argv):
    if len(argv) >= 3 and argv[0] == "--compare":
        compare(argv[1], argv[2])
        return 0
    if not argv:
        print(__doc__)
        return 2
    for p in argv:
        if p.endswith(".frames.txt"):
            r = frames(p)
            print(f"== {p}")
            for k, v in r.items():
                if k != "file":
                    print(f"  {k}: {fmt(v, 2) if isinstance(v, float) else v}")
        else:
            show(summarise(p))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
