# rpc-common.ps1 - shared helpers for the Retroid Pocket Classic (RPC) GammaOS install scripts.
# Windows PowerShell 5.1 compatible. Dot-sourced by rpc-preflight.ps1, rpc-backup.ps1, rpc-flash-system.ps1.
# Native tools are run through System.Diagnostics.Process so that fastboot's stderr output
# (where it prints getvar results) is captured as plain text and never turned into PowerShell errors,
# and so that no binary data is ever piped through PowerShell (5.1 corrupts binary pipes).

function Resolve-RpcTool {
    param([Parameter(Mandatory = $true)][string]$Name, [string]$Dir)
    if ($Dir) {
        $p = Join-Path $Dir ($Name + '.exe')
        if (Test-Path -LiteralPath $p) { return (Resolve-Path -LiteralPath $p).Path }
        throw ($Name + '.exe not found in ' + $Dir)
    }
    $c = Get-Command ($Name + '.exe') -ErrorAction SilentlyContinue
    if ($null -eq $c) { throw ($Name + '.exe not found on PATH. Install Google platform-tools and pass -PlatformTools <folder>.') }
    return $c.Source
}

function ConvertTo-RpcArgString {
    param([string[]]$ArgList)
    $parts = @()
    foreach ($a in $ArgList) {
        if ($null -eq $a) { continue }
        if ($a -match '[\s"]') { $parts += ('"' + ($a -replace '"', '\"') + '"') } else { $parts += $a }
    }
    return ($parts -join ' ')
}

function Invoke-RpcTool {
    param(
        [Parameter(Mandatory = $true)][string]$Exe,
        [string[]]$ArgList = @(),
        [int]$TimeoutSec = 120
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = ConvertTo-RpcArgString -ArgList $ArgList
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutSec * 1000)) {
        try { $p.Kill() } catch { }
        throw ('Timed out after ' + $TimeoutSec + ' s: ' + $Exe + ' ' + $psi.Arguments)
    }
    $p.WaitForExit()
    $o = $outTask.Result
    $e = $errTask.Result
    return [pscustomobject]@{ ExitCode = $p.ExitCode; StdOut = $o; StdErr = $e; All = ($o + "`n" + $e) }
}

function Get-RpcAdbDevices {
    param([string]$Adb)
    $r = Invoke-RpcTool -Exe $Adb -ArgList @('devices') -TimeoutSec 30
    $list = @()
    foreach ($line in ($r.StdOut -split "`r?`n")) {
        if ($line -match '^(\S+)\s+(device|unauthorized|offline|recovery|sideload)\s*$') {
            $list += [pscustomobject]@{ Serial = $Matches[1]; State = $Matches[2] }
        }
    }
    return ,$list
}

function Get-RpcFastbootDevices {
    param([string]$Fastboot)
    $r = Invoke-RpcTool -Exe $Fastboot -ArgList @('devices') -TimeoutSec 30
    $list = @()
    foreach ($line in ($r.All -split "`r?`n")) {
        if ($line -match '^(\S+)\s+(fastboot|fastbootd)\s*$') {
            $list += [pscustomobject]@{ Serial = $Matches[1]; State = $Matches[2] }
        }
    }
    return ,$list
}

function Get-RpcFastbootVar {
    param([string]$Fastboot, [string]$Serial, [string]$Var)
    $r = Invoke-RpcTool -Exe $Fastboot -ArgList @('-s', $Serial, 'getvar', $Var) -TimeoutSec 30
    $pattern = '^\s*' + [regex]::Escape($Var) + ':\s*(.*)$'
    foreach ($line in ($r.All -split "`r?`n")) {
        if ($line -match $pattern) { return $Matches[1].Trim() }
    }
    return $null
}

function Get-RpcFastbootVersion {
    param([string]$Fastboot)
    $r = Invoke-RpcTool -Exe $Fastboot -ArgList @('--version') -TimeoutSec 30
    if ($r.All -match 'fastboot version\s+(\d+)\.(\d+)\.(\d+)') {
        return [pscustomobject]@{ Major = [int]$Matches[1]; Minor = [int]$Matches[2]; Patch = [int]$Matches[3]; Text = $Matches[0] }
    }
    return $null
}

function Invoke-RpcAdbShell {
    # Runs a command in the device shell. Keep device commands free of double quotes.
    param([string]$Adb, [string]$Serial, [string]$Command, [switch]$Root, [int]$TimeoutSec = 120)
    if ($Root) { $Command = "su -c '" + $Command + "'" }
    return Invoke-RpcTool -Exe $Adb -ArgList @('-s', $Serial, 'shell', $Command) -TimeoutSec $TimeoutSec
}

function Write-RpcLog {
    param([string]$LogFile, [string]$Message, [string]$Color = 'Gray')
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    Write-Host $Message -ForegroundColor $Color
    if ($LogFile) { Add-Content -LiteralPath $LogFile -Value ($stamp + '  ' + $Message) -Encoding UTF8 }
}
