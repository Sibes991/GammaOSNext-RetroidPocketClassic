<#
  setup-wsl.ps1 - WSL 2 + Ubuntu 22.04 with its virtual disk and swap on G:, for building
  GammaOS Next (GammaOSNextDistribution-14) on Windows 11 Home.

  Phase 1, in an elevated PowerShell (Run as administrator), then reboot Windows:
      powershell -ExecutionPolicy Bypass -File .\setup-wsl.ps1 -Phase 1
  Phase 2, in a normal PowerShell after the reboot:
      powershell -ExecutionPolicy Bypass -File .\setup-wsl.ps1 -Phase 2
  When Ubuntu opens for the first time, create your Linux user, then type `exit`.
#>
param(
    [Parameter(Mandatory = $true)][ValidateSet('1', '2')][string]$Phase,
    [string]$Distro = 'Ubuntu-22.04',
    [string]$Root = 'G:\WSL'
)

$ErrorActionPreference = 'Stop'

if ($Phase -eq '1') {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $admin = ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $admin) { throw 'Phase 1 must run in an elevated PowerShell (Run as administrator).' }
    # Enables the Virtual Machine Platform and installs the WSL package, no distro yet.
    wsl.exe --install --no-distribution
    Write-Host ''
    Write-Host 'Done. Reboot Windows, then run:  .\setup-wsl.ps1 -Phase 2  (normal PowerShell)'
    return
}

# ---- Phase 2 ----
wsl.exe --update
wsl.exe --version

New-Item -ItemType Directory -Force -Path $Root | Out-Null
$attr = (Get-Item $Root).Attributes
if (($attr -band [IO.FileAttributes]::Compressed) -or ($attr -band [IO.FileAttributes]::Encrypted)) {
    throw "$Root is NTFS-compressed or encrypted; WSL cannot keep a VHDX there. Clear that attribute first."
}

# .wslconfig before the distro exists, so defaultVhdSize applies to its disk.
$cfg = Join-Path $env:USERPROFILE '.wslconfig'
if (Test-Path $cfg) { Copy-Item $cfg "$cfg.bak" -Force; Write-Host "Saved the old config as $cfg.bak" }
$swap = ($Root -replace '\\', '\\') + '\\swap.vhdx'
$text = @"
[wsl2]
memory=26GB
processors=16
swap=32GB
swapFile=$swap
defaultVhdSize=1200GB
"@
Set-Content -Path $cfg -Value $text -Encoding Ascii
Write-Host "Wrote $cfg"
wsl.exe --shutdown

$target = Join-Path $Root $Distro
New-Item -ItemType Directory -Force -Path $target | Out-Null
Write-Host "Installing $Distro into $target (create your Linux user when asked, then type exit)"
wsl.exe --install -d $Distro --location $target
if ($LASTEXITCODE -ne 0) {
    Write-Host 'This WSL does not take --location here; installing to the default place, then moving it.'
    wsl.exe --install -d $Distro
    wsl.exe --shutdown
    wsl.exe --manage $Distro --move $target
}

wsl.exe --set-default $Distro
wsl.exe --list --verbose
Get-ChildItem HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss | ForEach-Object {
    '{0} -> {1}' -f $_.GetValue('DistributionName'), $_.GetValue('BasePath')
}
Write-Host ''
Write-Host "Check above that $Distro points into $target. Next: wsl -d $Distro, then run tools/build/bootstrap-ubuntu.sh"
