# GammaOS Next for the Retroid Pocket Classic (unofficial fork)

A performance-first, **unofficial** fork of [GammaOS Next](https://github.com/TheGammaSqueeze/GammaOSNext)
for the Retroid Pocket Classic (original board, made before March 2026).

This development branch also contains [Classic Lite emulator builds and A613 Vulkan experiments](docs/classic-graphics-lite.md).
They run on Android 14 without flashing a new image.

> **Unofficial.** This is a community fork, not a GammaOS release. GammaOS is the work of
> [TheGammaSqueeze](https://github.com/TheGammaSqueeze); please don't report problems with this fork
> to the upstream project. Flashing firmware can leave a device unbootable; you do it at your own
> risk, with no warranty (see `LICENSE`).

The upstream Classic release is still v1.0.0 from July 2025 (Android 13 / LineageOS 20). This fork:

- moves the Classic onto the current Android 14 GammaOS system image, built from
  [GammaOSNextDistribution-14](https://github.com/TheGammaSqueeze/GammaOSNextDistribution-14);
- fixes the bugs that hit the Classic on Android 14;
- tunes it for speed, RAM and battery.

The goal is a leaner, faster system, not a bigger one. Every change has to earn its place by
measurement.

> **Not for Classic units made from March 2026 onwards ("Rev Q").** They boot-loop on any
> GammaOS build. If your unit already boots GammaOS v1.0.0, it is the original board.

## Download

**[Releases](https://github.com/Sibes991/GammaOSNext-RetroidPocketClassic/releases)** has the ready-made
system image: GammaOS Next 1.4.4 **Lite** (Android 14, no Google services), with this fork's fixes
built in. The release notes have the install steps and checksums.

**Requirements:** an original-board Classic already running **GammaOS Next v1.0.0** (Lite or
Full), a Windows PC with platform-tools (adb and fastboot), and a full backup.

## How the upgrade works

Only the `system` partition changes. The boot chain (boot, vendor_boot, dtbo) and the vendor
partition stay as GammaOS v1.0.0 left them. The new system image is flashed from fastbootd.

- Coming from **v1.0.0 Lite**: no wipe should be needed; apps, saves and ROMs carry over.
- Coming from **v1.0.0 Full** (with Google services): **wipe internal storage once**, right after
  the flash (see `docs/wipe-and-first-boot.md`). Lite has no Google services, so Full's app data
  can't carry over. Back up first. This path is proven on a 6-button Classic in
[GammaOSNext issue #420](https://github.com/TheGammaSqueeze/GammaOSNext/issues/420). The 4-button
and 6-button models use the same board.

Why it works:

- The Classic's vendor is Android 12 (VNDK 32), and the Android 14 image carries the VNDK v32
  package.
- The bootloader is already unlocked.
- v1.0.0 never flashed vbmeta, so a different system image boots.

## What's in this repo

| Path | What it is |
|---|---|
| `magisk/rpc-shutdown-fix/` | Fixes the Android 14 power-off/reboot hang (screen goes dark, clocks stay high, battery drains). Install it **before** upgrading. |
| `magisk/rpc-power-profiles/` | Optional: Max mode that survives a reboot, audio-safe power-save, screen-off clock caps, fan curve with failsafe. |
| `magisk/rpc-memory/` | Optional: stops Android killing Wine child processes; more memory knobs are opt-in in `config.sh`. |
| `magisk/pack_modules.py` | Builds the Magisk zips on Windows: `python magisk/pack_modules.py` writes them to `magisk/dist/`. |
| `device/gammaos/rpclassic/` | The same fixes as a system-image component, so a fork build doesn't need Magisk for them. Inert on any device except the Classic. |
| `patches/` | Source patches: 0001 Performance tile defaults to *stock*; 0002 memory and lean-build changes; the vendor shutdown-hook fix. |
| `tools/perf/`, `tools/gpu/`, `docs/` | Read-only measurement scripts, the benchmark checklist and the debloat list. |
| `tools/device/` | Read-only device checks: `rpc_identify.sh` (board revision, kernel, VNDK) and `rpc_diag.sh` (verifies each fix). |
| `tools/rpc-install/` | Windows PowerShell: `rpc-preflight.ps1` (read-only snapshot), `rpc-backup.ps1` (saves plus partition images), `rpc-flash-system.ps1` (system-only flash with safety checks). |
| `tools/wsl/`, `tools/build/` | Build environment: WSL2 + Ubuntu 22.04 on drive G:, then fetch the source and build. |

## The plan, in order

The target is **GammaOS Next 1.4.4 Lite** (commit `592b6f2a`, product `lineage_arm64_bvN`, no
Google services), with this fork's fixes built into the image. The device currently runs
v1.0.0 **Full**. Going from Full to Lite needs **one data wipe of internal storage**, done in the
same session as the flash. The microSD card is not touched.

What Lite gives up: Google Play and every app that needs Google services. On the baselined unit
that's Minecraft and Terraria (paid Play Store games, which can't be re-downloaded or
license-checked without Google Play), Gmail and the Google app, and push notifications for apps
like Discord. Emulators, GameNative and Steam games are unaffected. Obtainium can update
GitHub-hosted apps.

Nothing in steps 1–3 changes the device.

1. **Measure the baseline on v1.0.0.** Done for the baselined unit: see
   `docs/baseline-v1.0.0.md`. Re-run the same measurements after the upgrade
   (`docs/BENCHMARK-CHECKLIST.md`, `.\bench.ps1`).
2. **Identify the unit.** `tools/device/rpc_identify.sh` confirms the original board
   (board-id 0x22). `tools/rpc-install/rpc-preflight.ps1` records the active slot. Use that slot
   everywhere; never assume `a`, and never change slots.
3. **Back up everything the wipe will erase.**
   - `rpc-backup.ps1 -AllSharedStorage` copies **all** of internal shared storage (/sdcard:
     saves, savestates, emulator folders, Download, Pictures) plus, with root, images of the boot
     chain, vbmeta, the device-unique partitions (persist, modemst, fsg) and system/vendor.
   - Emulators keep saves in many places (`mmjr2-vbi`, `citra-emu`, `RetroArch`, `PSP`,
     `Android/data/...`), which is why the whole of /sdcard is copied.
   - App-private data in /data (app settings, GameNative's Wine containers and installed Steam
     games) can't be copied without root and is lost. Steam games re-download; Steam Cloud keeps
     their saves.
   - Keep the v1.0.0 package, and download the original-board stock firmware
     (`RPClassic_20250416`, from the
     [wiki's Drive folder](https://github.com/TheGammaSqueeze/GammaOSNext/wiki/GammaOS-Next-Installation#retroid-pocket-classic)).
     The newer stock package has already disappeared.
4. **Build 1.4.4 Lite with the fork's changes** in WSL2 (`tools/wsl/setup-wsl.ps1`, then
   `tools/build/*.sh`). Apply the fork to the source tree first: device files, patches, and the
   `base.mk` hook. Plan for roughly 50 GB of downloads and 350–450 GB on G:. The first build
   takes several hours. Build Lite only; `develop` (1.5.0 beta) has no public Nano.
5. **Flash system only, then wipe**, from fastbootd. Probe with `rpc-flash-system.ps1 -ProbeOnly`,
   then flash with `-ExpectedProduct parrot -ExpectedSlot a -Image <path to the .img>`. Use the product
   the probe printed and the slot preflight printed, typed as plain words: PowerShell rejects `<` and `>`.
   Answer **N** when it offers to reboot. In the same fastbootd session, run `fastboot erase userdata` and
   `fastboot erase metadata`, then `fastboot reboot`. See `docs/wipe-and-first-boot.md`. Never use
   `fastboot -w`, `fastboot format`, or the v1.0.0 `EraseUserData.bat`, which runs `-w`.
6. **First boot and setup.** The fork's image carries the shutdown fix, so reboots shouldn't hang.
   If one does, hold Power 10–15 s, boot, and install `magisk/rpc-shutdown-fix` as a fallback.
   Copy the backed-up saves back, reinstall the emulators, and log in to Steam in GameNative.
7. **Verify, then measure again.** Check Android 14 and VNDK 32, controls with rumble, Wi-Fi,
   audio, the SD card, saves, power-off and reboot. Re-run the benchmarks.

Never run these: `FlashPartitions.bat` (it deletes partitions), `fastboot delete-logical-partition`,
`fastboot set_active`, `fastboot flashing lock`, or any flash of boot, vendor_boot, dtbo, vendor or
vbmeta. The only erase commands are the ones in step 5, after the system flash.

## Getting back

| Situation | What to do |
|---|---|
| Android 14 boots but you want v1.0.0 back | Flash the backed-up `system_<slot>.img`, answer N to the reboot prompt, then **wipe data** with the two erases in `docs/wipe-and-first-boot.md` (not `EraseUserData.bat`). Android 13 can't read data Android 14 has upgraded. Restore saves from the backup. |
| Boot chain damaged | Re-run the v1.0.0 `FlashPartitions.bat` from a complete extraction, wipe, restore saves. |
| No fastboot at all | QFIL/EDL with `RPClassic_20250416`. Never use `RPClassicQ_20260324` on this board (black screen). Factory-reset if storage shows 32 GB. Last resort only. |

## Known Classic issues this fork addresses

| Issue | Cause | Fix |
|---|---|---|
| Power-off/reboot hangs on Android 14 | v1.0.0 vendor's `exec` of `instant_shutdown_service.sh` waits for `sys.powerctl`, which LineageOS 21 never sets, so init blocks forever. Upstream fixed it in the vendor in April 2026 (GammaOSCoreVendor `111dd8d`), after v1.0.0. | `rpc-shutdown-fix` / system rc |
| Performance tile defaults to *max* | `PerformanceTile` writes max when unset; max pins CPU and GPU at full clocks, even with the screen off | patch 0001, and set the tile to *stock* |
| Crackling audio in power-save | Power-save pins the little cores at 499 MHz, below the stock 672 MHz floor | `rpc-power-profiles` |
| Controller tiles do nothing after upgrading | Android 14 tiles write `persist.gammaos.gamepad.*`; the v1.0.0 vendor gamepad daemon reads the older property names | property bridge in the system rc |
| Analog deadzone can't be reset to 0 | Vendor rc starts a service name that doesn't exist | system rc |
| Fan flaps near thresholds | No hysteresis in `setfan_auto.sh` | `rpc-power-profiles` |

SELinux must stay permissive. Every GammaOS vendor service on the Classic runs without its own
SELinux domain and only starts because Lineage's init tolerates that in permissive mode.

## Speed and efficiency

The ceiling first:

- The Classic has two fast cores (Cortex-A78 at 2.4 GHz), six slow ones and an entry-level
  Adreno 613 GPU.
- The GPU tops out at 1010 MHz. On this chip, anything higher resets the device under load, and
  CPU overclocking isn't possible either.
- No OS change makes demanding PS2, Switch or AAA PC games run well.
- What tuning *can* do: make borderline games playable, stop stutter and crashes, and save
  battery and heat.

Biggest levers for emulators, GameHub and GameNative, in rough order:

| Lever | Where | What it does |
|---|---|---|
| Per-app Vulkan driver | App settings | The Classic's v1.0.0 vendor ships Qualcomm's "819" driver (Vulkan 1.3.295), but it only allows 16 KB of compute shared memory and 4 descriptor sets, which some DirectX 11/12 games need more of. A Turnip driver can help there. In GameNative, VKD3D 3.x needs 5 descriptor sets, so DX12 games such as Hades II need **VKD3D 2.14.1** on this device. In GameNative, compare the built-in "A12 Fix" Turnip with the GammaOS developer's A613-tuned `GameNative-ubwc-nofp16-v7` build (TheGammaSqueeze/sd-tools). GameHub users on the Classic report the Qualcomm 819 adrenotools driver with DXVK 1.11 works. Turnip isn't always faster: in compute-heavy work the stock driver can be much quicker, so A/B per game. Back up saves first, since a bad driver can crash the device. |
| Lower resolution, frame cap | App settings | The GPU is memory-bandwidth bound, so fewer pixels is the main GPU lever. Use 620×540 (exactly half the screen) for PC games, 1x internal resolution for PS2 and GameCube, and "fast" CRT shaders only. Cap at 30 or 60 fps, never 40: on this 60 Hz screen 40 judders. |
| GameNative CPU list | App settings | GameNative's default 32-bit Wine core list is 4–7. On the Classic only 6–7 are fast cores. Try 0–7 per container and compare. |
| Async shaders and shader caches | App settings | Most "slowness" in Dolphin, Azahar, Eden and DXVK is shader-compile stutter. Turn on async or ubershaders and keep caches on internal storage. |
| `rpc-memory` module | Magisk | Stops Android killing Wine and Box64 child processes (more than 32, or busy in the background). Stability, not FPS. On v1.0.0 the same thing is one command: `adb shell settings put global settings_enable_monitor_phantom_procs false`. |
| `rpc-power-profiles` module | Magisk | Max mode actually stays Max after a reboot: today a vendor boot script quietly resets the CPU to normal clocks, and only the GPU stays pinned. Also: power-save without the audio crackle, clock caps with the screen off, and a fan curve with a run-at-full failsafe. |
| Performance tile defaults to *stock* | patch 0001 | Stops new installs running everything at full clocks, even with the screen off. |
| Possible 16–20 s per boot | build flag | The Lite image may use a garbage-collection mode the Classic's kernel doesn't match, which makes Android rebuild part of its runtime on every boot. **Confirm on the device before changing it** (see the memory patch notes). |
| Leaner Lite build | patch 0002, `docs/lite-debloat-list.txt` | Phantom-process default off in the source, the post-boot compaction loop limited to devices with 2 GB of RAM or less, unused Lineage apps removed, and the official updater removed so an upstream OTA can't overwrite the fork. Saves boot time and background work, not FPS. |

Ruled out: GPU or CPU overclocking (resets or brick risk; never run sd-tools' `flash_gpu_oc.sh`
on a Classic), replacing the system Vulkan driver in /vendor, a "user" build (GammaOS needs
userdebug), and reformatting the SD card to ext4 or f2fs (exFAT is fine).

### Measuring

`docs/BENCHMARK-CHECKLIST.md` is the protocol: the same scenes, warm caches, three 10-minute
runs per change, plus a battery soak. These read-only scripts run from Git Bash with USB
debugging on:

- `tools/perf/rpc-perf-log.sh --snapshot`: system state (clocks, cpusets, zram, phantom-process
  setting, Vulkan driver).
- `tools/perf/rpc-perf-log.sh -l <label>`: a timed CSV during a game. Summarize it with
  `python -I tools/perf/summarize_perf_csv.py`.
- `tools/perf/rpc-perf-inspect.sh`, `tools/perf/rpc-power-sample.sh`: CPU, governor, thermal and
  power detail.
- `tools/perf/inspect-memory.sh`: RAM, zram, lmkd, boot image and storage.
- `tools/gpu/inspect_gpu_readonly.sh`, `tools/gpu/sample_gpu_readonly.sh`: GPU driver, clocks and
  busy percentage.

Read FPS from the emulator's overlay or GameNative's performance HUD ("Export last run
metrics"). Measure power with USB unplugged.

## Status

- **In daily use since 2026-11-29** on one 4-button, 6 GB original-board Classic: GammaOS Next
  1.4.4 Lite with the fork's fixes, flashed system-only over v1.0.0 Full, then the two-erase wipe.
  Regular play with frequent restarts and power-offs, and no bugs found. That includes reboot and
  power-off, the main bug this fork fixes.
- **Not tested here:** the 6-button model (same board; upstream's v1.0.0 was tested on both), and
  coming from v1.0.0 **Lite** without a wipe.
- **Not measured yet:** before/after benchmarks against `docs/baseline-v1.0.0.md`.

Keep the backups, and keep the device charged and plugged in while flashing.

### Security

Like upstream GammaOS, this is a hobbyist build, not a locked-down one: it is a `userdebug` build
signed with public test keys, SELinux is permissive, and **adb is on and accepts any computer
without asking**. Don't plug it into a computer you don't trust, and turn off USB debugging in
Developer options when you don't need it.

## Credits and license

- [GammaOS Next](https://github.com/TheGammaSqueeze/GammaOSNext) and
  [GammaOSNextDistribution-14](https://github.com/TheGammaSqueeze/GammaOSNextDistribution-14) by
  TheGammaSqueeze, based on LineageOS and AOSP. This fork only adds Classic-specific patches,
  scripts and docs on top of the public 1.4.4 source.
- [GammaOSNext issue #420](https://github.com/TheGammaSqueeze/GammaOSNext/issues/420) for proving the
  system-only upgrade on the Classic and diagnosing the shutdown hang.
- This repo's own files are under the Apache License 2.0 (`LICENSE`), the same license as
  GammaOS Next.
- The system image includes the third-party apps that GammaOS Next 1.4.4 itself bundles, unchanged:
  RetroArch, PPSSPP, Flycast, Mupen64Plus AE, DraStic, Daijisho, Firefox, Aurora Store, MiXplorer
  and Magisk. Each belongs to its own authors and keeps its own license; DraStic and MiXplorer
  are not open source.
