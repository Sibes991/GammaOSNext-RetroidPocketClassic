# Wiping data after a system flash, and the first boot

Use this when you change the Android version on the Retroid Pocket Classic:
- going up from v1.0.0 (Android 13) to the fork's 1.4.4 (Android 14);
- going back from Android 14 to Android 13.

Either way, the old data can't be used. Android 14 upgrades Android 13's data on its first boot, and Android 13
can't read data that Android 14 has upgraded. It works on this unit: it was used for the 1.4.4 Lite upgrade on 2026-11-29.

## Before you start

- **Back up first.** Run `rpc-backup.ps1 -AllSharedStorage` and check that `MANIFEST.csv` has hashes for
  `system_a` and the device's own partitions (persist, modemst1/2, fsg). The wipe erases all of internal
  storage, including app data that the backup can't reach without root.
- **Use Google platform-tools.** The checks below assume Google's `fastboot.exe`, version 35 or newer. Call it
  by its full path, for example `G:\platform-tools\fastboot.exe`.
- **Take out the microSD card.** The wipe doesn't touch it, but leave it out until setup is done.

## 1. Flash system and stay in fastbootd

Flash with `rpc-flash-system.ps1`. When it asks **Reboot into Android now?**, answer **N**. Booting the new
system on the old data is exactly what has to be avoided.

## 2. Check the state

In the same fastbootd session:

```powershell
& G:\platform-tools\fastboot.exe getvar is-userspace
& G:\platform-tools\fastboot.exe getvar current-slot
& G:\platform-tools\fastboot.exe getvar snapshot-update-status
```

You need `yes` (fastbootd, not the bootloader), the slot Android was running from (`a` on this unit), and
`none`. If any value is different, stop.

## 3. Erase userdata and metadata

```powershell
& G:\platform-tools\fastboot.exe erase userdata
& G:\platform-tools\fastboot.exe erase metadata
```

Wait for `OKAY` after each. On this unit both took a few seconds, but an eMMC erase can take much longer.
Don't unplug.

If `erase metadata` fails with `Partition doesn't exist`, run `fastboot reboot fastboot`, check step 2 again,
and retry once. If it still fails, carry on: erasing userdata alone also works.

## 4. Reboot

```powershell
& G:\platform-tools\fastboot.exe reboot
```

The first boot formats /metadata and /data on the device itself, encrypted (FBE v2 with metadata encryption,
keys in /metadata) and with casefolding. It can sit on the logo for several minutes. Leave it alone.

## Why these commands and not others

- **Never `fastboot -w` or `fastboot format`.** Both can make the filesystem on the PC and write it to
  userdata. That gives an unencrypted f2fs without casefolding, which Android then mounts as if it were
  already set up. They also abort if the PC tools needed to make the filesystem are missing.
- **Never the v1.0.0 `EraseUserData.bat`.** It runs `fastboot -w`.
- **`erase` only blanks the partitions.** The device formats them on first boot, the same as a factory reset.
- **Erasing metadata as well** drops the old encryption key, checkpoint state and OTA state.
- **The one combination to avoid** is erasing metadata while keeping data, because the data can no longer
  be decrypted.

## If the first boot fails

- **"Cannot load Android system", or a boot loop.** Hold Power for 10–15 s to force it off. Boot into the
  v1.0.0 recovery: boot_a and recovery are never flashed, so it's still there. Choose **Factory reset**
  once; it erases data and metadata the same way.
- **Still looping.** Flash the backed-up `partitions\system_a.img` with `rpc-flash-system.ps1`, then repeat
  steps 2–4.
- **Never** run `fastboot set_active`, touch boot, vendor or super, or use `RPClassicQ_20260324` on this board.

## Checks after setup

```powershell
& G:\platform-tools\adb.exe shell "getprop ro.build.version.release; getprop ro.boot.slot_suffix; getprop ro.vndk.version; getprop ro.crypto.state; getenforce"
```

Expected on the fork's 1.4.4: `14`, `_a`, `32`, `encrypted`, `Permissive`. `getprop sys.gammaos.rpclassic`
prints `1` when the fork's Classic fixes are active.
