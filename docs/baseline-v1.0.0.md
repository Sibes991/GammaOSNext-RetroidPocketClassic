# Baseline: GammaOS Next v1.0.0 on this Retroid Pocket Classic

Captured 2026-11-28 over adb, read-only, without root. The full snapshot is in `measurements/`,
which is git-ignored because it contains the device serial.

## Identity

| | |
|---|---|
| Model | Retroid Pocket Classic, 4-button, 6 GB |
| Board | original revision: `qcom,board-id` = `0x22`, soc_id 654 (SG4250P, "Ravelin IDP") |
| System | GammaOS_Next_v1, Android 13, **Full** edition (`lineage_arm64_bgN`, "TrebleDroid with GApps"), userdebug, test-keys |
| Vendor | `RPClassic04161649` (Android 12, SKQ1.240613.001), VNDK 32, platform `parrot`, manufacturer `Moorechip` |
| Kernel | `5.10.209-android12-9` |
| Boot | slot **`_a`**, unlocked (`orange`), dynamic partitions, Virtual A/B |

The upgrade image must be **Full** (`buildfull.sh`, `arm64_bgN`) to match the installed edition. Lite
over Full without a data wipe would break apps that need Google services.

## Graphics

- GLES: Adreno A12, OpenGL ES 3.2 **V@0819.0.1** (2025-04-19).
- Vulkan: **1.3.295**, 112 device extensions, `maxComputeSharedMemorySize` 16 KB, no `shaderInt64`.
- GPU: 340–1010 MHz under `msm-adreno-tz`; idles at 340 MHz.

This corrects the research, which assumed the Vulkan 1.1.128 driver seen on another unit. The
system driver is already the "819" family that GameHub users pick by hand. The 16 KB compute
shared-memory limit (DirectX 11/12 compute shaders expect 32 KB) is the main reason to still
A/B a Turnip driver per app.

## CPU, thermals, fan

- policy0 = cpu0–5 (A55, 499–1958 MHz), policy6 = cpu6–7 (A78, 691–2400 MHz), both on `walt`.
  Time is spent almost entirely at the floor or at max.
- Cpusets: top-app and foreground use 0–7, background 0–3. uclamp minimums are 0.
- Performance mode `stock`, fan mode `auto` (currently off).
- Thermal zones 22 = `cpuss-0`, 23 = `cpuss-1`, 28 = `gpuss`, so the v1.0.0 fan script's
  hard-coded zones are right on this unit.
- Idle temperatures are about 36–39 °C while charging.

## Memory and processes

- MemTotal 5.4 GB. After about 7.8 h up: about 3.6 GB available, 1.98 GB used.
- zram 3 GB, `lzo-rle`, swappiness 100, 250 MB in swap.
- **Phantom-process killer active**: default setting, `max_phantom_processes` = 32.
  `max_cached_processes` = 32.

## Storage

- `/data` f2fs: 101 GB, **86% full** (15 GB free).
- microSD exFAT: 119 GB, **96% full** (5.6 GB free).
- I/O scheduler `bfq` on both eMMC and SD, read-ahead 512 KB.

## Boot-image GC check

`/proc/sys/vm/unprivileged_userfaultfd` exists, so the kernel has userfaultfd. That makes the
Android 14 boot-image mismatch likely (Lite and Full both build a CC boot image, while Android 14
ART picks userfaultfd when the kernel offers it). Confirm on the first Android 14 boot:
`boot*.art` should map from `/system/framework`, not from `dalvik-cache` or an anonymous mapping.
Only then enable the uffd build switch.

## Boot and idle (after a clean reboot)

- `boot_progress_enable_screen` at **24.4 s** after kernel start; `sys.boot_completed` at about
  **27 s** of uptime. Zygote started at 9.9 s, system_server ran at 13.1 s, package manager was
  ready at 17.8 s.
- Idle RAM at 150 s uptime: **2.13 GB used**, 3.56 GB available, swap essentially empty.
- CPU pressure (PSI some): avg60 6.2%, settling to about 3% at avg10.

Compare these against the **second** boot of the Android 14 image. The first boot also runs
one-off app optimization; issue #420 reported about 90 s for that first boot.

## Changes made on the device

| When | Change | Why | Undo |
|---|---|---|---|
| 2026-11-28 ~16:45 | `settings put global settings_enable_monitor_phantom_procs false` | At 16:37:32 Android killed GameNative and Hades II: "Killing PhantomProcessRecord … winedevice.exe: excessive cpu", then "Killing app.gamenative (adj 700): Caused by child process". GameNative was in the background at the time. | `adb shell settings delete global settings_enable_monitor_phantom_procs` |

Runs before this change keep Android's default process limits; runs after it don't.

## Game results (v1.0.0)

| Run | Mode | FPS (start / end) | Limit | Notes |
|---|---|---|---|---|
| GameNative, Stick of Truth, 10 min, charging (`20261128-165243`) | max | 19 / 21, stutter | **GPU**: 98% busy at 1010 MHz for the whole run. A78 cores 79%, A55 about 21%. | Peak 69 °C CPU, skin 46 °C, no thermal throttling. MemAvailable ≥ 2.36 GB, 350 MB swap. No kills. Next: lower the container screen size. |
| GameNative, Stick of Truth, smaller screen size, ~8.5 min (`20261128-171013`) | max | below 30 (user) | **CPU**: GPU busy fell to 51%. A78 cores still 78%, cpu0–3 about 36%, cpu4–5 about 2% (WoW64 CPU list probably 4–7, with 4–5 parked by core_ctl). | Same 70 °C peak. Next: CPU list and WoW64 list set to 0–7. |
| GameNative, Hades II | — | won't start | vkd3d-proton 3.0.1 needs 5 descriptor sets; Turnip A12 offers 4 | See `docs/test-scenes.md` for the fix (VKD3D 2.14.1). |

## Still to measure

- Per-game FPS with three 10-minute runs (`docs/BENCHMARK-CHECKLIST.md`).
- Battery drain per hour, unplugged.
