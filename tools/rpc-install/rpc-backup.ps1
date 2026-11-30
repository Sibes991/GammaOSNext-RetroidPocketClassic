<#
.SYNOPSIS
  Backs up a Retroid Pocket Classic (GammaOS Next v1.0.0) to the PC before a system-only upgrade.

.DESCRIPTION
  1. User files: pulls known emulator/frontend folders from /sdcard (saves, states, configs).
     With -AllSharedStorage it pulls EVERYTHING in internal shared storage (/sdcard) instead:
     use that before a data wipe, so no save folder is missed.
  2. With Magisk root: images the boot chain, vbmeta, the device-unique Qualcomm partitions and the
     logical system/vendor partitions with dd into /data/local/tmp/rpc-backup on the device, checks
     SHA-256 on the device, pulls each image with adb pull, checks SHA-256 on the PC, then deletes the
     temporary copy on the device. Also archives /data/adb (Magisk and its modules).
  Writes only temporary files under /data/local/tmp/rpc-backup on the device; flashes and erases nothing.
  Output folder gets MANIFEST.csv and RESTORE.txt.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\rpc-backup.ps1 -PlatformTools G:\platform-tools
  powershell -ExecutionPolicy Bypass -File .\rpc-backup.ps1 -PlatformTools G:\platform-tools -IncludeRoms -IncludeSuper
  Before a wipe (copies all of /sdcard, plus the partition images):
  powershell -ExecutionPolicy Bypass -File .\rpc-backup.ps1 -AllSharedStorage
#>
param(
    [string]$PlatformTools,
    [string]$Serial,
    [string]$OutDir = ('G:\RPC-Backups\' + (Get-Date).ToString('yyyyMMdd-HHmmss')),
    [switch]$SkipUserFiles,
    [switch]$SkipPartitions,
    [switch]$IncludeRoms,
    [switch]$IncludeSuper,
    [switch]$AllSharedStorage,
    [string[]]$ExtraSdcardPaths = @()
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'rpc-common.ps1')

$adb = Resolve-RpcTool -Name 'adb' -Dir $PlatformTools
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$log = Join-Path $OutDir 'backup.log'
$manifest = Join-Path $OutDir 'MANIFEST.csv'
if (-not (Test-Path -LiteralPath $manifest)) { Set-Content -LiteralPath $manifest -Value 'kind,name,source,bytes,sha256' -Encoding UTF8 }

$devs = Get-RpcAdbDevices -Adb $adb
if ($Serial) { $devs = @($devs | Where-Object { $_.Serial -eq $Serial }) }
if ($devs.Count -ne 1) { throw ('Expected exactly one adb device, found ' + $devs.Count + '.') }
if ($devs[0].State -ne 'device') { throw ('adb device state is ' + $devs[0].State + '. Unlock the screen and accept the USB debugging prompt.') }
$s = $devs[0].Serial
Write-RpcLog $log ('Backing up device ' + $s + ' to ' + $OutDir) 'Cyan'

function Test-DevicePath([string]$Path) {
    $r = Invoke-RpcAdbShell -Adb $adb -Serial $s -Command ('ls -d "' + $Path + '" 2>/dev/null')
    return ($r.StdOut.Trim() -eq $Path)
}

function Assert-DeviceOnline([string]$Where) {
    # A device that drops off USB makes every later Test-DevicePath false, which would skip the
    # remaining folders without a word. Stop instead, so a partial backup never looks complete.
    $st = @(Get-RpcAdbDevices -Adb $adb | Where-Object { $_.Serial -eq $s })
    if ($st.Count -ne 1 -or $st[0].State -ne 'device') {
        Write-RpcLog $log ('DEVICE DISCONNECTED ' + $Where + '. The backup is INCOMPLETE. Reconnect (keep the screen on, use a direct USB port) and re-run with the same -OutDir.') 'Red'
        exit 3
    }
}

function Copy-FromDevice([string]$Remote, [string]$LocalParent) {
    New-Item -ItemType Directory -Force -Path $LocalParent | Out-Null
    Write-RpcLog $log ('adb pull ' + $Remote)
    $r = Invoke-RpcTool -Exe $adb -ArgList @('-s', $s, 'pull', '-a', $Remote, $LocalParent) -TimeoutSec 7200
    if ($r.ExitCode -ne 0) { Write-RpcLog $log ('  pull reported errors: ' + $r.All.Trim()) 'Yellow' }
    else { Write-RpcLog $log ('  ' + (($r.StdOut -split "`r?`n") | Where-Object { $_ -match 'pulled' } | Select-Object -Last 1)) }
}

# ---------- 1. User files ----------
if (-not $SkipUserFiles) {
    $userDir = Join-Path $OutDir 'sdcard'
    if ($AllSharedStorage) {
        # Everything at the top of internal shared storage, Android/ (data, media, obb) included.
        # Emulators keep saves in many differently named folders, so before a wipe copy them all.
        $top = (Invoke-RpcAdbShell -Adb $adb -Serial $s -Command 'ls -A /sdcard').StdOut -split "`r?`n"
        $paths = @($top | ForEach-Object { $_.Trim() } | Where-Object { $_ } | ForEach-Object { '/sdcard/' + $_ })
        Write-RpcLog $log ('Copying all of internal shared storage: ' + $paths.Count + ' top-level entries.') 'Cyan'
    } else {
        $paths = @('/sdcard/RetroArch', '/sdcard/ES-DE', '/sdcard/DraStic', '/sdcard/drastic-nano', '/sdcard/PSP',
                   '/sdcard/Daijisho', '/sdcard/Documents', '/sdcard/Download', '/sdcard/Pictures', '/sdcard/DCIM',
                   '/sdcard/mmjr2-vbi', '/sdcard/mmjr-revamp', '/sdcard/dolphin-mmjr', '/sdcard/citra-emu')
        if ($IncludeRoms) { $paths += '/sdcard/ROMs'; $paths += '/sdcard/Roms'; $paths += '/sdcard/roms' }
        # Emulator/frontend app folders under Android/data (saves, configs, Daijisho library data)
        $ad = (Invoke-RpcAdbShell -Adb $adb -Serial $s -Command 'ls /sdcard/Android/data').StdOut -split "`r?`n"
        foreach ($pkg in $ad) {
            $pkg = $pkg.Trim()
            if ($pkg -match '(?i)retroarch|daijishou|ppsspp|duckstation|drastic|dolphin|flycast|mupen|yaba|saturn|melonds|citra|azahar|lemuroid|es_de|esde|pcsx|aethersx2|nethersx2|armsx2|mgba|myboy|redream|vita3k|eden|yuzu|citron|sudachi|cocoonshell|obtainium|winlator|gamenative') {
                $paths += ('/sdcard/Android/data/' + $pkg)
            }
        }
    }
    $paths += $ExtraSdcardPaths
    foreach ($p in ($paths | Select-Object -Unique)) {
        Assert-DeviceOnline ('before ' + $p)
        if (Test-DevicePath $p) {
            $rel = $p.Substring('/sdcard/'.Length)
            $parentRel = Split-Path -Path ($rel -replace '/', '\') -Parent
            $parent = $userDir
            if ($parentRel) { $parent = Join-Path $userDir $parentRel }
            Copy-FromDevice -Remote $p -LocalParent $parent
            Assert-DeviceOnline ('while copying ' + $p)
            Add-Content -LiteralPath $manifest -Value ('userfiles,' + $rel + ',' + $p + ',,') -Encoding UTF8
        }
    }
    Write-RpcLog $log 'User files done. Note: the microSD card is not touched by a system-only flash; it is not copied here.' 'Green'
}

if ($SkipPartitions) { Write-RpcLog $log 'Skipping partition images (-SkipPartitions).' 'Yellow'; return }

# ---------- 2. Root check ----------
$idOut = (Invoke-RpcAdbShell -Adb $adb -Serial $s -Command 'id' -Root -TimeoutSec 60).StdOut
if ($idOut -notmatch 'uid=0') {
    Write-RpcLog $log 'No root shell. Open Magisk > Superuser and allow "Shell" (the first su call shows a prompt on the device), then re-run. Partition images were NOT taken.' 'Red'
    return
}

$byName = (Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -Command 'if [ -d /dev/block/by-name ]; then echo /dev/block/by-name; else echo /dev/block/bootdevice/by-name; fi').StdOut.Trim()
$physAvail = (Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -Command ('ls ' + $byName)).StdOut -split "\s+" | Where-Object { $_ }
$mapAvail = (Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -Command 'ls /dev/block/mapper').StdOut -split "\s+" | Where-Object { $_ }
Set-Content -LiteralPath (Join-Path $OutDir 'by-name.txt') -Value $physAvail -Encoding UTF8
Set-Content -LiteralPath (Join-Path $OutDir 'mapper.txt') -Value $mapAvail -Encoding UTF8
(Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -Command 'lpdump').All | Set-Content -LiteralPath (Join-Path $OutDir 'lpdump.txt') -Encoding UTF8

# Boot chain + verified boot metadata + device-unique Qualcomm partitions (calibration, MAC/EFS, unlock state).
$physWanted = @('boot_a','boot_b','vendor_boot_a','vendor_boot_b','init_boot_a','init_boot_b','dtbo_a','dtbo_b',
                'recovery_a','recovery_b','vbmeta_a','vbmeta_b','vbmeta_system_a','vbmeta_system_b','vbmeta_vendor_a','vbmeta_vendor_b',
                'misc','devinfo','persist','modemst1','modemst2','fsg','fsc','frp')
$targets = @()
foreach ($n in $physWanted) { if ($physAvail -contains $n) { $targets += [pscustomobject]@{ Name = $n; Dev = ($byName + '/' + $n) } } }
foreach ($n in $mapAvail) {
    if ($n -match '^(system|vendor|odm|product|system_ext|vendor_dlkm|system_dlkm|odm_dlkm)_(a|b)$') {
        $targets += [pscustomobject]@{ Name = $n; Dev = ('/dev/block/mapper/' + $n) }
    }
}
if ($IncludeSuper -and ($physAvail -contains 'super')) { $targets += [pscustomobject]@{ Name = 'super'; Dev = ($byName + '/super') } }

$tmp = '/data/local/tmp/rpc-backup'
Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -Command ('mkdir -p ' + $tmp + ' && chmod 0755 ' + $tmp) | Out-Null
$imgDir = Join-Path $OutDir 'partitions'
New-Item -ItemType Directory -Force -Path $imgDir | Out-Null

foreach ($t in $targets) {
    $remote = $tmp + '/' + $t.Name + '.img'
    $size = (Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -Command ('blockdev --getsize64 ' + $t.Dev)).StdOut.Trim()
    $free = (Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -Command 'df -k /data | tail -n 1').StdOut -split '\s+'
    [int64]$freeBytes = 0
    if ($free.Count -ge 4) { [int64]::TryParse($free[3], [ref]$freeBytes) | Out-Null; $freeBytes = $freeBytes * 1024 }
    [int64]$sizeBytes = 0
    [int64]::TryParse($size, [ref]$sizeBytes) | Out-Null
    if ($sizeBytes -le 0) { Write-RpcLog $log ('Skipping ' + $t.Name + ': could not read its size') 'Yellow'; continue }
    if ($freeBytes -gt 0 -and $sizeBytes -gt ($freeBytes - 1073741824)) {
        Write-RpcLog $log ('Skipping ' + $t.Name + ': not enough free space in /data for a ' + [math]::Round($sizeBytes / 1GB, 2) + ' GB temporary copy') 'Yellow'; continue
    }
    Write-RpcLog $log ('Imaging ' + $t.Dev + ' (' + [math]::Round($sizeBytes / 1MB, 1) + ' MB)')
    $dd = Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -TimeoutSec 7200 -Command ('dd if=' + $t.Dev + ' of=' + $remote + ' bs=4194304 && chmod 0644 ' + $remote)
    if ($dd.ExitCode -ne 0) { Write-RpcLog $log ('  dd failed: ' + $dd.All.Trim()) 'Red'; continue }
    $devHash = ((Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -TimeoutSec 3600 -Command ('sha256sum ' + $remote)).StdOut.Trim() -split '\s+')[0]
    $local = Join-Path $imgDir ($t.Name + '.img')
    $pull = Invoke-RpcTool -Exe $adb -ArgList @('-s', $s, 'pull', $remote, $local) -TimeoutSec 7200
    Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -Command ('rm -f ' + $remote) | Out-Null
    if ($pull.ExitCode -ne 0) { Write-RpcLog $log ('  pull failed: ' + $pull.All.Trim()) 'Red'; continue }
    $pcHash = (Get-FileHash -LiteralPath $local -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($pcHash -ne $devHash.ToLowerInvariant()) {
        Write-RpcLog $log ('  HASH MISMATCH for ' + $t.Name + ' (device ' + $devHash + ', pc ' + $pcHash + '). Re-run the backup.') 'Red'
        Rename-Item -LiteralPath $local -NewName ($t.Name + '.img.BAD')
        continue
    }
    Add-Content -LiteralPath $manifest -Value ('partition,' + $t.Name + ',' + $t.Dev + ',' + $sizeBytes + ',' + $pcHash) -Encoding UTF8
    Write-RpcLog $log ('  ok ' + $pcHash) 'Green'
}

# Magisk state (modules, su policies). Restore only onto the same boot image / Magisk version.
$tgz = $tmp + '/data_adb.tgz'
$tar = Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -TimeoutSec 1800 -Command ('tar -czf ' + $tgz + ' /data/adb && chmod 0644 ' + $tgz)
if ($tar.ExitCode -eq 0) {
    Invoke-RpcTool -Exe $adb -ArgList @('-s', $s, 'pull', $tgz, (Join-Path $OutDir 'data_adb.tgz')) -TimeoutSec 1800 | Out-Null
    Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -Command ('rm -f ' + $tgz) | Out-Null
    Write-RpcLog $log 'Saved /data/adb as data_adb.tgz' 'Green'
}
Invoke-RpcAdbShell -Adb $adb -Serial $s -Root -Command ('rmdir ' + $tmp) | Out-Null

$restore = @'
RESTORE NOTES (Retroid Pocket Classic, GammaOS Next v1.0.0 backup)

All restores are done from fastbootd ("adb reboot fastboot"; "fastboot getvar is-userspace" must print yes).
Use rpc-flash-system.ps1, which checks the mode, product, slot and image before writing.

  System only (back to the v1.0.0 system):
    rpc-flash-system.ps1 -Image partitions\system_<slot>.img -ExpectedProduct <product> -ExpectedSlot <slot>
    (<slot> = the letter preflight showed in ro.boot.slot_suffix.)
    Coming back from Android 14 to Android 13 ALWAYS needs a data wipe afterwards (Android does not
    downgrade user data). Answer N to the script's reboot prompt, then in the same fastbootd session run
      fastboot erase userdata
      fastboot erase metadata
      fastboot reboot
    and copy sdcard\ back after setup. Never use fastboot -w, fastboot format or EraseUserData.bat
    (it runs -w). Details: docs\wipe-and-first-boot.md in the fork repo.
    On Android 14 without the shutdown fix, "adb reboot fastboot" hangs. Instead hold Power 10-15 s
    to force it off, then hold Vol Up + Power for recovery and choose Enter fastboot.

  Boot chain (only if it was changed or corrupted):
    rpc-flash-system.ps1 -Partition boot_a        -Image partitions\boot_a.img        -AllowNonSystemPartition -ExpectedProduct <product> -ExpectedSlot <slot>
    (same for boot_b, vendor_boot_a, vendor_boot_b, dtbo_a, dtbo_b, vbmeta_a, vbmeta_b, vendor)

  persist / modemst1 / modemst2 / fsg / fsc / devinfo / misc / frp:
    Device-unique. Keep these files safe and do not flash them unless a Qualcomm EDL/QFIL restore
    has destroyed them (Wi-Fi/Bluetooth MAC or calibration lost). Then flash from the
    bootloader (not fastbootd): fastboot flash persist partitions\persist.img

  User files: adb push sdcard\<folder> /sdcard/
'@
Set-Content -LiteralPath (Join-Path $OutDir 'RESTORE.txt') -Value $restore -Encoding UTF8
Write-RpcLog $log ('Backup finished. Review ' + $manifest + ' and backup.log for any red lines.') 'Cyan'
