<#
.SYNOPSIS
  Runs tools/perf/bench.sh through Git Bash, so benchmarks can be started from PowerShell.

.EXAMPLE
  .\bench.ps1 gamenative "Hades II" 10
  .\bench.ps1 --compare measurements\before.csv measurements\after.csv
#>
$ErrorActionPreference = 'Stop'
$candidates = @(
    "$env:ProgramFiles\Git\bin\bash.exe",
    "${env:ProgramFiles(x86)}\Git\bin\bash.exe",
    "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
)
$bash = $candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $bash) { Write-Error 'Git Bash not found. Install Git for Windows (git-scm.com).' }

Push-Location $PSScriptRoot
try {
    & $bash 'tools/perf/bench.sh' @args
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
