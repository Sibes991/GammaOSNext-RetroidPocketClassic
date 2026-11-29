# GammaOS Nano in 1.4.4 on the Retroid Pocket Classic

Research of 2026-11-28 against the public source at commit `592b6f2a` ("Version 1.4.4") of
GammaOSNextDistribution-14. A checker re-read the source files. None of this has run on the
device yet.

## What Nano is

"GammaOS Nano 1.4.4" is not a separate OS. It is a **second boot mode** of the same GammaOS Next
1.4.4 (Android 14) system image:

- A native home (`gammaos-nano`) draws a console-style menu, either straight to the display
  (DRM/KMS) or through SurfaceFlinger.
- Underneath, Android boots in a cut-down form: no SystemUI, no 32-bit zygote, about 120 system
  services skipped.
- `persist.bootanim.skip_nano` picks the mode: unset or `1` is normal Android, `0` is Nano.
  **A fresh flash boots normal Android first.**
- Switching takes a reboot each way: Android power menu > *Boot Nano*, or Nano > *Boot Android*.

## What's in the public 1.4.4 source

- **Included**, as ordinary public files rather than private submodules: the `gammaos-nano`
  home and **DraStic-nano** (a built-in DS player). Both are in every product via
  `base_system.mk`, so a **Full** build gets them.
- **Missing**: melonds-nano, azahar-nano (3DS) and RetroArch Nano. Those are 1.5.0 features in
  private repos.

## Will it make your games faster?

**Mostly no.** Dolphin, melonDS, RetroArch and GameNative run as the same Android apps on the
same CPU, GPU and driver in either mode. Nano helps with:

- faster boot and boot-to-game;
- lower idle CPU and RAM in menus. The measured gains are from 1 GB devices; on 6 GB, freeing
  a few hundred MB won't raise frame rates;
- DS through DraStic-nano: about 1.5 s to the first frame, much lower audio latency.

It also adds risks for your apps: they run under the cut-down framework, there's a Dolphin bug
report in Nano on another device, and Nano can force-stop apps you leave unless *Keep Running
in Background* is set.

**For speed, normal-Android 1.4.4 plus per-app tuning matters far more than Nano.** Nano is an
optional extra to try once normal 1.4.4 works.

## Classic-specific risk and fix

`gammaos-nano` decides between DRM-direct and SurfaceFlinger by `ro.board.platform`, and its
Qualcomm list doesn't include the Classic's `parrot`. So stock 1.4.4 grabs DRM master at every
boot. The developer's own comment says that on Qualcomm displays this "disrupts the backlight
controller".

- In normal-Android boots it gives the display back. The issue #420 1.4.2 build already
  contained the same binary and booted fine, on a 6-button unit with the Lite edition.
- In Nano mode, DRM-direct on the Classic is untested: there's a risk of a black or frozen panel.

Fix, also used by an unofficial Nano port for this exact board: treat `parrot` as Qualcomm and
force the SurfaceFlinger path.

- **Source patch** (see `patches/0003-nano-treat-parrot-as-qualcomm.sh`): in
  `frameworks/base/cmds/gammaos-nano/main.cpp` and `NanoMenu.cpp`, add `parrot` to the force-SF
  check.
- **Or at runtime**, before entering Nano: `adb shell su -c 'setprop persist.gammaos.nano.force_sf 1'`.

A Nano failure can't brick the device: first boot is normal Android, and adb works (the build
is userdebug with insecure adb). The escape hatch:

```
adb shell su -c 'setprop persist.bootanim.skip_nano 1; echo 1 > /data/misc/bootanim/nano_skip; reboot'
```

Another Nano-only risk: late-start services don't run in Nano mode, so the Classic's controller
daemon may not start there. Test the controller in the Nano menu first.

## Build (Full, 1.4.4)

At commit 592b6f2a there's no `buildfull.sh`. In the WSL2 tree:

```
export OVERRIDE_PRODUCT_COMPRESSED_APEX=false
mkdir -p out/home/build-output
HOME="$PWD/out/home" bash lineage_build_unified/buildbot_unified.sh treble 64GN nosync
```

Never pass `sync`. Output: `out/home/build-output/lineage-21.0-<date>-UNOFFICIAL-arm64_bgN.img`.
Check that `system/bin/gammaos-nano` and `system/bin/drastic-nano` are in the product output.

## Correction to the research

The checker said issue #420 doesn't mention the shutdown hang. That's wrong: the hang is in the
reporter's **follow-up comment** of 2026-10-29 (self-built 1.4.4, fixed with a Magisk module),
which was read directly earlier. The checker only read the issue body. The shutdown fix stays
mandatory.
