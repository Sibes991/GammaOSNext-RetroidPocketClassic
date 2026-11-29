<#
.SYNOPSIS
  Read-only snapshot of a Retroid Pocket Classic running GammaOS Next v1.0.0, taken before any upgrade.

.DESCRIPTION
  Changes nothing on the device. Needs USB debugging on and the device booted into Android.
  Root (Magisk, pre-installed by GammaOS v1.0.0) is used only for reads when available: the first
  "su" call shows a Magisk prompt on the device screen; allow it for "Shell".
  Output: <OutDir>\info\*.txt and a summary printed to the console.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\rpc-preflight.ps1 -PlatformTools G:\platform-tools -OutDir G:\RPC-Backups\preflight
#>
param(
    [string]$PlatformTools,
    [string]$Serial,
    [string]$OutDir = ('G:\RPC-Backups\' + (Get-Date).ToString('yyyyMMdd-HHmmss'))
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'rpc-common.ps1')

$adb = Resolve-RpcTool -Name 'adb' -Dir $PlatformTools
$info = Join-Path $OutDir 'info'
New-Item -ItemType Directory -Force -Path $info | Out-Null
$log = Join-Path $OutDir 'preflight.log'

$devs = Get-RpcAdbDevices -Adb $adb
if ($Serial) { $devs = @($devs | Where-Object { $_.Serial -eq $Serial }) }
if ($devs.Count -ne 1) { throw ('Expected exactly one adb device, found ' + $devs.Count + '. Connect only the RPC, or pass -Serial.') }
if ($devs[0].State -ne 'device') { throw ('adb device state is ' + $devs[0].State + '. Unlock the screen and accept the USB debugging prompt.') }
$s = $devs[0].Serial
Write-RpcLog $log ('Device: ' + $s) 'Cyan'

function Save-Shell([string]$Name, [string]$Cmd, [switch]$Root) {
    $r = Invoke-RpcAdbShell -Adb $adb -Serial $s -Command $Cmd -Root:$Root -TimeoutSec 120
    $path = Join-Path $info ($Name + '.txt')
    Set-Content -LiteralPath $path -Value $r.All -Encoding UTF8
    return $r.StdOut.Trim()
}

Save-Shell 'getprop' 'getprop' | Out-Null
$props = @('ro.product.device','ro.product.model','ro.product.vendor.device','ro.board.platform','ro.hardware',
           'ro.build.version.release','ro.build.fingerprint','ro.vendor.build.fingerprint','ro.bootimage.build.fingerprint',
           'ro.lineage.version','ro.lineage.display.version','ro.gammaos.variant','ro.gammaos.build.version',
           'ro.vndk.version','ro.boot.slot_suffix','ro.boot.dynamic_partitions','ro.virtual_ab.enabled',
           'ro.boot.verifiedbootstate','ro.boot.vbmeta.device_state','ro.boot.flash.locked','ro.bootloader','ro.boot.bootloader',
           'ro.serialno','ro.boot.hardware.revision','ro.boot.revision','ro.crypto.state','ro.crypto.type')
$summary = @()
foreach ($p in $props) {
    $v = (Invoke-RpcAdbShell -Adb $adb -Serial $s -Command ('getprop ' + $p)).StdOut.Trim()
    $summary += ('{0,-34} {1}' -f $p, $v)
}
Set-Content -LiteralPath (Join-Path $info 'summary-props.txt') -Value $summary -Encoding UTF8

$vending = (Invoke-RpcAdbShell -Adb $adb -Serial $s -Command 'pm list packages com.android.vending').StdOut
$variantGuess = 'Lite (no Play Store found) -> build with build.sh (64VN, lineage_arm64_bvN)'
if ($vending -match 'package:com.android.vending') { $variantGuess = 'Full (Play Store present) -> build with buildfull.sh (64GN, lineage_arm64_bgN)' }

Save-Shell 'battery' 'dumpsys battery' | Out-Null
Save-Shell 'df' 'df -h /data /sdcard' | Out-Null
Save-Shell 'packages' 'pm list packages -f' | Out-Null
Save-Shell 'power-rc' 'cat /vendor/etc/init/init.gammaos_power.rc' | Out-Null
Save-Shell 'instant-shutdown-script' 'ls -lZ /vendor/bin/instant_shutdown_service.sh; cat /vendor/bin/instant_shutdown_service.sh' | Out-Null
Save-Shell 'vendor-init-list' 'ls -l /vendor/etc/init' | Out-Null
Save-Shell 'dt-model' 'cat /sys/firmware/devicetree/base/model; echo; ls /sys/firmware/devicetree/base' | Out-Null

$rootOk = ((Invoke-RpcAdbShell -Adb $adb -Serial $s -Command 'id' -Root -TimeoutSec 60).StdOut -match 'uid=0')
if ($rootOk) {
    Save-Shell 'by-name' 'ls -l /dev/block/by-name 2>/dev/null || ls -l /dev/block/bootdevice/by-name' -Root | Out-Null
    Save-Shell 'mapper' 'ls -l /dev/block/mapper' -Root | Out-Null
    Save-Shell 'lpdump' 'lpdump' -Root | Out-Null
    Save-Shell 'proc-partitions' 'cat /proc/partitions' -Root | Out-Null
    Save-Shell 'cmdline' 'cat /proc/cmdline' -Root | Out-Null
    Save-Shell 'bootconfig' 'cat /proc/bootconfig' -Root | Out-Null
    Save-Shell 'dmesg-hw' 'dmesg | grep -i -E -e panel -e dsi -e mdss -e touch -e ddr -e board -e msm_id' -Root | Out-Null
    Save-Shell 'dt-board-id' 'od -An -tx4 /sys/firmware/devicetree/base/qcom,board-id; od -An -tx4 /sys/firmware/devicetree/base/qcom,msm-id' -Root | Out-Null
    Save-Shell 'magisk' 'magisk -v; magisk -V; ls /data/adb/modules' -Root | Out-Null
} else {
    Write-RpcLog $log 'Root not available (allow Shell in Magisk > Superuser, then re-run). Partition layout was not captured.' 'Yellow'
}

Write-Host ''
Write-Host '==== RPC preflight summary ====' -ForegroundColor Cyan
$summary | ForEach-Object { Write-Host $_ }
Write-Host ('Variant guess: ' + $variantGuess) -ForegroundColor Cyan
Write-Host ('Root via Magisk: ' + $rootOk)
Write-Host ('Saved to: ' + $info)
Write-Host ''
Write-Host 'Check before upgrading:' -ForegroundColor Cyan
Write-Host ' - ro.build.version.release should be 13 and ro.vndk.version 32 on GammaOS v1.0.0.'
Write-Host ' - Note ro.boot.slot_suffix (_a or _b). v1.0.0 wrote system to the slot that was current when it was installed. Pass that letter as -ExpectedSlot to rpc-flash-system.ps1, and never change slots.'
Write-Host ' - info\power-rc.txt / instant-shutdown-script.txt: if present, install the shutdown-fix Magisk module before the first Android 14 reboot.'
Write-Host ' - Remove any lock screen PIN/pattern/password before upgrading.'
