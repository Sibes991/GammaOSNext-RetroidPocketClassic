<#
.SYNOPSIS
  Flashes ONLY the system partition of a Retroid Pocket Classic from fastbootd, with safety checks.

.DESCRIPTION
  Refuses to do anything unless:
    - exactly one fastboot device is connected (or -Serial picks one),
    - "fastboot getvar is-userspace" returns yes (fastbootd, not the bootloader),
    - "fastboot getvar product" equals -ExpectedProduct,
    - the device reports unlocked=yes, its current slot equals -ExpectedSlot (the slot Android
      was running from, shown by rpc-preflight.ps1 as ro.boot.slot_suffix), and system_<slot>
      is a logical partition. A pending Virtual A/B snapshot also stops it (extra caution:
      fastbootd itself would cancel the snapshot for system and flash anyway),
    - the image exists, is not an archive (.xz/.zip/.7z) and looks like a sparse, ext4 or erofs image,
    - you type FLASH to confirm.
  It never erases or formats anything (no userdata/cache/metadata wipe, no -w), never deletes or
  creates logical partitions itself (fastboot resizes system_<slot> on its own), never changes the
  active slot and never touches boot, vendor_boot, dtbo, vendor or vbmeta. Restoring one of those from
  your own backup needs -Partition <name> together with -AllowNonSystemPartition.
  It does not reboot unless you answer y at the end.

.EXAMPLE
  adb reboot fastboot
  powershell -ExecutionPolicy Bypass -File .\rpc-flash-system.ps1 -PlatformTools G:\platform-tools -ProbeOnly
  powershell -ExecutionPolicy Bypass -File .\rpc-flash-system.ps1 -PlatformTools G:\platform-tools -ExpectedProduct <product from probe> -ExpectedSlot <a or b, from preflight> -Image G:\gammaos\lineage-21.0-UNOFFICIAL-arm64_bvN.img
  Run it plainly in a console. Do not pipe or redirect its output (PowerShell 5.1 can abort mid-flash).
#>
param(
    [string]$Image,
    [string]$ExpectedProduct,
    [string]$PlatformTools,
    [string]$Serial,
    [string]$Partition = 'system',
    [switch]$AllowNonSystemPartition,
    [ValidateSet('', 'a', 'b')][string]$ExpectedSlot = '',
    [switch]$ProbeOnly,
    [switch]$SkipImageCheck
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'rpc-common.ps1')

$log = Join-Path $PSScriptRoot ('rpc-flash-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.log')
function Stop-Rpc([string]$Why) {
    Write-RpcLog $log ('REFUSING: ' + $Why) 'Red'
    Write-RpcLog $log 'Nothing was written to the device.' 'Red'
    exit 2
}

# ---------- Partition policy ----------
$never = '^(userdata|metadata|super|cache|persist|modemst1|modemst2|fsg|fsc|devinfo|misc|frp|xbl.*|abl.*|tz.*|hyp.*|keymaster.*|rpm.*|aop.*|devcfg.*|qupfw.*|uefi.*|modem.*|dsp.*|bluetooth.*|imagefv.*|shrm.*|cpucp.*|featenabler.*|splash.*|logo.*)$'
$nonSystemAllowed = '^(system_a|system_b|boot_a|boot_b|vendor_boot_a|vendor_boot_b|dtbo_a|dtbo_b|vbmeta_a|vbmeta_b|vbmeta_system_a|vbmeta_system_b|vendor|vendor_a|vendor_b)$'
if ($Partition -match $never) { Stop-Rpc ('partition ' + $Partition + ' is never flashed by this script') }
if ($Partition -ne 'system') {
    if (-not $AllowNonSystemPartition) { Stop-Rpc ('-Partition ' + $Partition + ' needs -AllowNonSystemPartition (this script only flashes system by default)') }
    if ($Partition -notmatch $nonSystemAllowed) { Stop-Rpc ('partition ' + $Partition + ' is not on the restore allow-list') }
}

# ---------- Tools ----------
$fastboot = Resolve-RpcTool -Name 'fastboot' -Dir $PlatformTools
$ver = Get-RpcFastbootVersion -Fastboot $fastboot
if ($null -eq $ver) { Stop-Rpc 'could not read "fastboot --version"' }
Write-RpcLog $log ('Using ' + $fastboot + ' (' + $ver.Text + ')')
if ($ver.Major -lt 31) { Stop-Rpc ('fastboot ' + $ver.Text + ' is too old; install current Google platform-tools (35.x or newer)') }

# ---------- Device ----------
$devs = Get-RpcFastbootDevices -Fastboot $fastboot
if ($Serial) { $devs = @($devs | Where-Object { $_.Serial -eq $Serial }) }
if ($devs.Count -eq 0) { Stop-Rpc 'no fastboot device. Run "adb reboot fastboot" first, and check Device Manager has a driver for the fastboot interface (Google USB Driver).' }
if ($devs.Count -gt 1) { Stop-Rpc 'more than one fastboot device; disconnect the others or pass -Serial' }
$s = $devs[0].Serial

$userspace = Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var 'is-userspace'
$product   = Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var 'product'
$unlocked  = Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var 'unlocked'
$slot      = Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var 'current-slot'
$snap      = Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var 'snapshot-update-status'
$superName = Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var 'super-partition-name'
$maxdl     = Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var 'max-download-size'
if ($slot) { $slot = $slot.Trim().TrimStart('_') }

$target = $Partition
if ($Partition -eq 'system' -or $Partition -eq 'vendor') { $target = $Partition + '_' + $slot }
$isLogical = Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var ('is-logical:' + $target)
$curSize   = Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var ('partition-size:' + $target)

Write-Host ''
Write-Host '==== fastboot state ====' -ForegroundColor Cyan
foreach ($pair in @(@('serial', $s), @('is-userspace', $userspace), @('product', $product), @('unlocked', $unlocked),
                    @('current-slot', $slot), @('snapshot-update-status', $snap), @('super-partition-name', $superName),
                    @('max-download-size', $maxdl), @(('is-logical:' + $target), $isLogical), @(('partition-size:' + $target), $curSize))) {
    Write-RpcLog $log ('{0,-28} {1}' -f $pair[0], $pair[1])
}
if ($curSize -match '^0x[0-9a-fA-F]+$') { Write-RpcLog $log ('current ' + $target + ' size: ' + [math]::Round([Convert]::ToInt64($curSize.Substring(2), 16) / 1GB, 2) + ' GB') }
if ($ProbeOnly) { Write-RpcLog $log 'Probe only: nothing written.' 'Green'; exit 0 }

# ---------- Hard gates ----------
if ($userspace -ne 'yes') { Stop-Rpc ('is-userspace is "' + $userspace + '", not "yes". This is the bootloader, not fastbootd. Run "fastboot reboot fastboot" and try again.') }
if (-not $ExpectedProduct) { Stop-Rpc ('pass -ExpectedProduct ' + $product + ' after checking that this really is the Retroid Pocket Classic') }
if ($product -ne $ExpectedProduct) { Stop-Rpc ('product is "' + $product + '", expected "' + $ExpectedProduct + '"') }
if ($unlocked -ne 'yes') { Stop-Rpc ('unlocked is "' + $unlocked + '"; fastbootd will not flash a locked device') }
if ($slot -ne 'a' -and $slot -ne 'b') { Stop-Rpc ('could not read current-slot ("' + $slot + '")') }
if (-not $ExpectedSlot) { Stop-Rpc ('pass -ExpectedSlot ' + $slot + ' after checking that rpc-preflight.ps1 showed ro.boot.slot_suffix=_' + $slot + ' while Android was running') }
if ($slot -ne $ExpectedSlot) { Stop-Rpc ('fastbootd reports slot ' + $slot + ' but Android was running from slot ' + $ExpectedSlot + '. Do not flash or change slots; investigate first.') }
if ($snap -and $snap -ne 'none' -and $snap -notmatch 'not supported') { Stop-Rpc ('snapshot-update-status is "' + $snap + '" (a Virtual A/B update is pending or merging). Extra caution: boot Android once and let it finish first.') }
if ($target -match '^(system|vendor)_[ab]$') {
    if ($isLogical -ne 'yes') { Stop-Rpc ($target + ' is not reported as a logical partition (is-logical: ' + $isLogical + ')') }
}

# ---------- Image checks ----------
if (-not $Image) { Stop-Rpc 'pass -Image <path to the raw or sparse partition image>' }
if (-not (Test-Path -LiteralPath $Image -PathType Leaf)) { Stop-Rpc ('image not found: ' + $Image) }
$Image = (Resolve-Path -LiteralPath $Image).Path
$len = (Get-Item -LiteralPath $Image).Length
$fs = [System.IO.File]::OpenRead($Image)
try { $buf = New-Object byte[] 4096; [void]$fs.Read($buf, 0, 4096) } finally { $fs.Close() }
$isSparse = ($buf[0] -eq 0x3A -and $buf[1] -eq 0xFF -and $buf[2] -eq 0x26 -and $buf[3] -eq 0xED)
$isErofs  = ($buf[1024] -eq 0xE2 -and $buf[1025] -eq 0xE1 -and $buf[1026] -eq 0xF5 -and $buf[1027] -eq 0xE0)
$isExt4   = ($buf[1080] -eq 0x53 -and $buf[1081] -eq 0xEF)
$isXz     = ($buf[0] -eq 0xFD -and $buf[1] -eq 0x37 -and $buf[2] -eq 0x7A -and $buf[3] -eq 0x58)
$isZip    = ($buf[0] -eq 0x50 -and $buf[1] -eq 0x4B)
$is7z     = ($buf[0] -eq 0x37 -and $buf[1] -eq 0x7A -and $buf[2] -eq 0xBC -and $buf[3] -eq 0xAF)
$isBootImg = ($buf[0] -eq 0x41 -and $buf[1] -eq 0x4E -and $buf[2] -eq 0x44 -and $buf[3] -eq 0x52)   # ANDROID!
$isVendorBoot = ($buf[0] -eq 0x56 -and $buf[1] -eq 0x4E -and $buf[2] -eq 0x44 -and $buf[3] -eq 0x52) # VNDRBOOT
if ($isXz -or $isZip -or $is7z) { Stop-Rpc 'the image is still compressed (.xz/.zip/.7z). Extract it with 7-Zip first.' }
if (-not $SkipImageCheck) {
    if ($target -match '^(system|vendor)_[ab]$') {
        if (-not ($isSparse -or $isErofs -or $isExt4)) { Stop-Rpc 'image does not look like a sparse, ext4 or erofs filesystem image' }
        if ($Partition -eq 'system' -and ($len -lt 1GB -or $len -gt 6GB)) { Stop-Rpc ('image size ' + [math]::Round($len / 1GB, 2) + ' GB is outside the 1-6 GB range expected for a GammaOS system image') }
    }
    if ($Partition -match '^boot_' -and -not $isBootImg) { Stop-Rpc 'image is not an Android boot image (no ANDROID! magic)' }
    if ($Partition -match '^vendor_boot_' -and -not $isVendorBoot) { Stop-Rpc 'image is not a vendor_boot image (no VNDRBOOT magic)' }
}
$kind = 'unknown'
if ($isSparse) { $kind = 'sparse' } elseif ($isErofs) { $kind = 'erofs' } elseif ($isExt4) { $kind = 'ext4' } elseif ($isBootImg) { $kind = 'boot image' } elseif ($isVendorBoot) { $kind = 'vendor_boot image' }
Write-RpcLog $log ('Image: ' + $Image + ' (' + [math]::Round($len / 1GB, 3) + ' GB, ' + $kind + ')')
Write-RpcLog $log 'Computing SHA-256 of the image for the log...'
Write-RpcLog $log ('SHA-256: ' + (Get-FileHash -LiteralPath $Image -Algorithm SHA256).Hash.ToLowerInvariant())

# ---------- Confirm ----------
Write-Host ''
Write-Host ('About to run: fastboot -s ' + $s + ' flash ' + $target + ' "' + $Image + '"') -ForegroundColor Yellow
Write-Host 'Nothing else will be flashed, erased or deleted. User data stays as it is.' -ForegroundColor Yellow
$answer = Read-Host 'Type FLASH to continue'
if ($answer -cne 'FLASH') { Stop-Rpc 'not confirmed' }

# Re-check the mode right before writing (the device could have been rebooted meanwhile).
if ((Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var 'is-userspace') -ne 'yes') { Stop-Rpc 'device left fastbootd before flashing' }

# ---------- Flash (output streams straight to the console) ----------
Write-RpcLog $log ('Flashing ' + $target + ' ...') 'Cyan'
& $fastboot -s $s flash $target $Image
$rc = $LASTEXITCODE
Write-RpcLog $log ('fastboot exit code: ' + $rc)
if ($rc -ne 0) {
    Write-RpcLog $log ('FLASH FAILED. Do not reboot yet. The device is still in fastbootd. If the error was "Not enough space to resize partition", nothing was written and the old ' + $target + ' is intact; if it failed while writing, run this script again with the same image or with your backup image.') 'Red'
    exit 1
}
$newSize = Get-RpcFastbootVar -Fastboot $fastboot -Serial $s -Var ('partition-size:' + $target)
Write-RpcLog $log ('Done. partition-size:' + $target + ' is now ' + $newSize) 'Green'
Write-Host 'If this flash changes the Android version (13 to 14, or back), answer N and wipe first:' -ForegroundColor Yellow
Write-Host '  fastboot erase userdata, fastboot erase metadata, then fastboot reboot (docs\wipe-and-first-boot.md).' -ForegroundColor Yellow
$rb = Read-Host 'Reboot into Android now? First boot takes about 90 s or more; do not interrupt it. (y/N)'
if ($rb -eq 'y') { & $fastboot -s $s reboot; Write-RpcLog $log 'Reboot sent.' }
else { Write-RpcLog $log 'Not rebooting. Run "fastboot reboot" when ready.' }
exit 0
