# RPC before/after benchmark checklist

Goal: decide whether a new system image (or one setting) makes emulators, GameNative and
GameHub faster or more efficient on this Retroid Pocket Classic. Same games, same scenes, same
settings, three runs each, compare medians. A change "wins" only if the median moves by more than
the spread between runs.

## 0. Once per image
- [ ] `./rpc-perf-log.sh --snapshot -l <image>` (build, governors, Vulkan driver, zram, LMK,
      phantom-process setting, app versions). Keep the .meta.txt and .vkjson.txt.
- [ ] Boot time x3: `./rpc-perf-log.sh --boot -l <image>-boot<N>`, then reboot by hand.
      Compare `boot_progress_enable_screen` (ms since kernel start).
- [ ] Idle RAM: after boot, leave it on the home screen untouched for 120 s, then `--snapshot`.
      Compare `MemAvailable` and dumpsys `Used RAM`.

## 1. Fixed conditions for every run
- [ ] Same app versions and settings (export/backup emulator configs; GameNative: same container).
- [ ] Same GPU driver in each app (write down: system, Turnip A12 Fix, GammaOS-Turnip v7, ...).
- [ ] Same GammaOS performance mode and fan mode, written down. Do not use the lowest mode for
      audio-sensitive tests (crackle, issue #115).
- [ ] Brightness fixed (auto off), Bluetooth off, Wi-Fi off unless the app needs it.
- [ ] Battery 50-90 %. Unplug for battery and thermal runs (charging heats the battery and can
      switch the fan on). Plugged-in is fine for FPS-only runs, but say so.
- [ ] Start cool: battery temp under ~32 C (check the last snapshot or `bat_temp_dC`/10).
- [ ] Reboot, wait 120 s, then launch only the app under test.

## 2. Test set (one fixed scene each, savestate where possible)
| System / app | Emulator | Setting to keep fixed | What to read |
|---|---|---|---|
| PS2 | NetherSX2 and/or ARMSX2 | 1x native, Vulkan, same driver | speed % + FPS OSD |
| GameCube | Dolphin (dev build) | 1x, Vulkan, same driver | FPS + speed OSD |
| PSP | PPSSPP | 2x or 3x | FPS/speed counter |
| Dreamcast | Flycast | same internal res | FPS |
| 3DS | Azahar | 1x, Vulkan, async shaders on | FPS |
| Switch (optional) | Eden | 0.5x or 0.75x, light 2D title | perf overlay |
| RetroArch | one 2D core + a "fast" CRT shader | same shader | Statistics / framerate |
| PC (GameNative) | GameNative | same container, resolution, FPS cap off | Performance HUD + "Export last run metrics" |
| PC (GameHub Lite) | GameHub Lite | same settings | in-game HUD |

## 3. Per run
1. Launch, load the savestate, play or idle in the scene for 3 min (shader caches build; first-run
   stutter is not the steady state). For PC games play the same section for ~10 min.
2. Start the logger: `./rpc-perf-log.sh -l <image>-<game>-r<N> -i 2 -d 600`.
3. Optional, second terminal during the steady part: `./rpc-perf-log.sh --layers`, then
   `./rpc-perf-log.sh --frames '<part of the game layer name>' -l <image>-<game>-r<N> -d 120`.
4. Note the emulator's own FPS / speed at minutes 0, 5 and 10 (screenshot the OSD).
5. Exit the game, let the device cool (back under ~32 C), repeat. Three runs per game per image.
6. `python -I summarize_perf_csv.py <csv> [<frames.txt>]` and
   `python -I summarize_perf_csv.py --compare <before.csv> <after.csv>`.

## 4. Battery soak (separate)
- [ ] One game, unplugged, 60 min: `./rpc-perf-log.sh -l <image>-soak-<game> -i 30 -d 3600`.
- [ ] Compare `bat_pct_per_hour` and median mA / W. Same brightness and fan mode.

## 5. How to read a run
- Busiest core near 100 % on a big core (A78) while GPU busy is well under ~90 %: CPU-bound.
  Levers: emulator CPU options (cycle skip, Box64/FEX preset), keeping the game on the A78s.
  GPU and resolution changes will not help much.
- GPU near 99 % busy at 1010 MHz: GPU-bound (the Adreno 613 ceiling). Levers: lower internal or
  container resolution, lighter shaders, an FPS cap, driver choice. No OS change raises this.
- `scaling_max` of a policy dropping during the run, or the hottest zone climbing every run:
  thermal capping. Compare fan modes.
- Entries in `.kills.log` (am_kill, lmkd, PhantomProcess, signal 9): the OS killed something.
  Phantom-process or memory pressure, not speed.
- Display flips/s is an upper bound on game FPS (any moving UI counts). Trust the emulator OSD
  or the --frames capture of the game's own layer first.

## 6. Do not, while benchmarking
- Do not stop thermal-engine or force the fan or clocks from a shell to "help" a number.
- Do not try GPU overclocks: on this SoC family the platform power tables cap the GPU at
  1010 MHz, and higher clocks brown out the SoC (sd-tools research on the RG 55G1).
- Do not flash a different vendor Vulkan driver to test it; import drivers per app instead.
