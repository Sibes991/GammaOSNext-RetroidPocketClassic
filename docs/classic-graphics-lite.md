# Classic Lite and A613 Vulkan experiments

These unofficial prototypes target the original Retroid Pocket Classic on GammaOS Next Lite 1.4.4. Start with the system GPU driver. Keep the existing emulators installed and use separate save directories for testing.

## What the builds change

The APKs have separate Android IDs ending in `.classiclite`. Each build targets arm64 and requests Cortex-A78 scheduling for native code. Compiler tuning alone cannot predict how an emulator's recompiler or a particular game will perform.

| System | Test package | Source revision | Changes to test |
| --- | --- | --- | --- |
| DS | melonDS Classic Lite | [909647b](https://github.com/rafaelvcaetano/melonDS-android/tree/909647ba95ce903797e0112fedae570732bfd9cc) | Four frame slots instead of nine, return the held slot on reset, skip inactive achievement processing, omit the GitHub updater. Check fast-forward, pause and resume. |
| GameCube / Wii | Dolphin Classic Lite | [413bd3d](https://github.com/dolphin-emu/dolphin/tree/413bd3dad0c594edfba8c06d38d3836d4536f0ff) | ARM64 release configuration with analytics, auto-update and tests disabled. No accuracy overrides. |
| 3DS | Azahar Classic Lite | [47578f8](https://github.com/azahar-emu/azahar/tree/47578f8e8a46557774abd4d3b50d8b60d27ba694) | Vanilla release with the x86-64 target removed. |
| PS1 | PCSX-ReARMed | [e18c574](https://github.com/libretro/pcsx_rearmed/tree/e18c57469424764a191275868fa292da5899cb42) | Android arm64 libretro core with asynchronous GPU and CD-ROM build flags. Requires a compatible 64-bit frontend. |
| PS2 | ARMSX2 Classic Lite | [2e86b7c](https://github.com/ARMSX2/ARMSX2/tree/2e86b7c172a1487d31661786e0514bbec766a941) | Play flavor with scoped storage and PINE debugger disabled. The default Gradle version label is 2.6.1. Use the commit to identify this build. |
| Vita | Vita3K Classic Lite | [7546104](https://github.com/Vita3K/Vita3K/tree/7546104ee237f8e217caf60e743c16a900de5efc) | ARM64 release with the upstream data and built-in shaders. |

The build jobs use temporary debug signing keys. A fresh build may have a different key and fail to update an earlier test APK. Export test saves before removing any test app. Android can delete its private files on uninstall. Keep the original apps and their saves separate. No games, console firmware or BIOS files are included.

## Driver choice

The Classic reports `AdrenoA12v1` through KGSL. Qualcomm Vulkan calls this device A12 and Mesa identifies it as Adreno 613. The tested device ID on both paths is `0x06010300`.

Both driver ZIPs contain [Mesa Turnip](https://docs.mesa3d.org/drivers/freedreno.html) 26.3.1 built against Android 14 with KGSL. The control uses upstream settings. The profiled variant defaults to Mesa's measured selection between system memory and tile memory on GPU 613, and respects explicit overrides.

On one Classic, the profiled build completed 300 small draws in **1.669 ms** versus **3.025 ms** for Qualcomm. A repeat gave 1.693 and 3.011 ms. Qualcomm won the two full-screen tests with readback. The workloads differ in overdraw, state changes and readback, so the results cannot isolate a single cause. Treat this as a reason to test individual games before changing any defaults.

For an optional per-app trial, stop emulation and open **Dolphin Classic Lite → Settings → Graphics → GPU Driver**, if available. Select **Install driver** and provide the inner `Classic-A613-profiled.zip`. Use the Vulkan backend. Return to **GPU Driver → Default** to switch back. The setting applies across that Dolphin installation. The probe below tests direct loading only. It does not verify import through Dolphin. Do not flash these ZIPs or copy libraries into system partitions.

## Reproduce the checks

1. See [Classic prototypes](../.github/workflows/classic-lab.yml), [Classic emulator builds](../.github/workflows/classic-emulators.yml) and [Classic offscreen Vulkan check](../.github/workflows/classic-probe.yml) for the Linux toolchains. The scripts fetch pinned source revisions. Compare the outer ZIP SHA-256 with GitHub Actions and verify the inner files against `SHA256SUMS`. APK jobs also check the signature, package ID and ABI. The core job checks exported entry points.
2. For the original P1 artifacts, extract the Turnip artifact under `measurements/Classic-P1/Classic-Turnip/` and keep the probe artifact zipped as `measurements/Classic-P1/Classic-probe.zip`. The runner pins both P1 driver hashes. Rebuilds can differ, so independently verify the build and update the pinned hashes before testing a new pair.
3. With one authorized Classic attached over USB, run the following from the repository root in Bash. The runner checks the firmware, loads each driver in its own process, then removes its temporary files.

```bash
dir=measurements/Classic-P1
probe=fe946d1516a35d3d6123de7f829ad153d7997807abc49b6e354c3bb0ff421257
python -I tools/vk-check/run.py "$dir" "$probe" > "$dir/opaque.txt"
python -I tools/vk-check/run.py "$dir" "$probe" --blend > "$dir/blend.txt"
python -I tools/vk-check/run.py "$dir" "$probe" --tiles > "$dir/tiles.txt"
python -I tools/perf/vulkan_summary.py "$dir/opaque.txt" "$dir/blend.txt" "$dir/tiles.txt"
```

Each scene uses three rotated trials per driver, 80 warmup iterations and 160 timed iterations at 640 × 480. The two full-screen scenes include 12 draws, a copy and a fence wait. The small-draw scene sets 300 different 32 × 32 scissors and waits on a fence. It reads back a separate untimed frame. The probe checks 307,200 pixels per trial and samples the GPU clock every eighth timed iteration. Add `--memory` to compare Qualcomm with Turnip's two memory preferences.

## Measure gameplay

Choose one scene and keep the renderer, resolution, power mode, fan, battery state and starting temperature consistent. Start from a copy of a compatible in-game save or a repeatable demo. Warm the shader cache before each timed test. Compare the original and Lite apps with the system driver first. Then change only the driver in a compatible Lite app.

```bash
bash tools/perf/bench.sh melonds same-scene 10
bash tools/perf/bench.sh melonds-lite same-scene 10
bash tools/perf/bench.sh --compare before.csv after.csv
```

Use the paths printed by the first two commands for the comparison. Record the emulator's own speed percentage or FPS at the start, middle and end, including units. The comparison reads these from adjacent `.notes.txt` files and flags differences in scene, duration, firmware, performance mode, fan mode and battery status. Compare audio, stutter, rendering accuracy and heat across repeated runs in both orders. A smaller APK can save storage without changing game speed.
