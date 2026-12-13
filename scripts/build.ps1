<#
.SYNOPSIS
    Sync the project into WSL2, build the tweak with Theos, and copy the .deb back.

.DESCRIPTION
    Packs the project with Windows tar, extracts it at -RemoteRoot inside the WSL
    distro, runs `make package` with THEOS=-TheosPath, then copies the newest
    packages/*.deb back to <project>\packages.

    Requires: Windows 11 (tar.exe), WSL2 with the given distro, Theos at
    -TheosPath, and iPhoneOS6.1.sdk under <theos>\sdks. This script does not
    install anything.

.PARAMETER Distro
    WSL distro name. Default: Ubuntu-24.04.

.PARAMETER RemoteRoot
    Build directory inside WSL. Default: /root/work/EcouteLyrics.

.PARAMETER TheosPath
    Theos install path inside WSL. Default: /root/theos.

.PARAMETER SkipSync
    Reuse the existing remote tree instead of re-extracting from Windows.

.PARAMETER Probe
    Build ECProbe.xm only (Milestone 0 diagnostic) instead of the shipping tweak.

.PARAMETER Release
    Build a clean package without the +debug suffix (DEBUG=0, FINALPACKAGE=1).

.EXAMPLE
    .\scripts\build.ps1

.EXAMPLE
    .\scripts\build.ps1 -Distro Ubuntu-24.04 -TheosPath /root/theos
#>

[CmdletBinding()]
param(
    [string]$Distro = "Ubuntu-24.04",
    [string]$WslUser = "dev",
    [string]$RemoteRoot = "/home/dev/work/EcouteLyrics",
    [string]$TheosPath = "/home/dev/theos",
    [switch]$SkipSync,
    [switch]$Probe,
    [switch]$Release
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot

# Make wsl.exe emit UTF-8 and decode captured output as UTF-8.
$env:WSL_UTF8 = "1"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
    throw "wsl.exe not found. Install WSL2 with the '$Distro' distro first."
}

function Invoke-Wsl {
    param(
        [Parameter(Mandatory)][string]$Command,
        [switch]$Capture,
        [switch]$AllowFailure
    )

    $wslArgs = @("-d", $Distro, "-u", $WslUser, "--", "bash", "-lc", $Command)

    if ($Capture) {
        $output = & wsl.exe @wslArgs 2>&1
        $code = $LASTEXITCODE
        # wsl.exe can emit UTF-16 on some builds; strip NULs before using text.
        $text = (($output | ForEach-Object { "$_" }) -join "`n").Replace([string][char]0, "").Trim()
        if ($code -ne 0 -and -not $AllowFailure) {
            throw "WSL command failed (exit ${code}): $Command`n$text"
        }
        return $text
    }

    & wsl.exe @wslArgs
    if ($LASTEXITCODE -ne 0 -and -not $AllowFailure) {
        throw "WSL command failed (exit $LASTEXITCODE): $Command"
    }
}

$theosCheck = Invoke-Wsl -Capture -AllowFailure "if [ -d '$TheosPath' ]; then echo ok; else echo missing; fi"
if ($theosCheck -ne "ok") {
    throw "Theos not found at $TheosPath in $Distro. Install Theos there, or pass -TheosPath."
}

$sdkCheck = Invoke-Wsl -Capture -AllowFailure "if [ -d '$TheosPath/sdks/iPhoneOS6.1.sdk' ]; then echo ok; else echo missing; fi"
if ($sdkCheck -ne "ok") {
    Write-Warning "iPhoneOS6.1.sdk not found at $TheosPath/sdks/iPhoneOS6.1.sdk. 'make package' will fail until it is installed."
}

if (-not $SkipSync) {
    if (-not (Get-Command tar.exe -ErrorAction SilentlyContinue)) {
        throw "tar.exe not found. Windows 11 normally ships it at C:\Windows\System32\tar.exe."
    }

    $archive = Join-Path $env:TEMP "EcouteLyrics-sync.tar.gz"

    Write-Host "Packing $ProjectRoot ..."
    & tar.exe -C $ProjectRoot -czf $archive `
        --exclude=./.git `
        --exclude=./packages `
        --exclude=./tweak/packages `
        --exclude=./tweak/.theos `
        --exclude=./tweak/obj `
        --exclude=./tweak/.build `
        --exclude=./BrainzPod/.venv `
        --exclude=./BrainzPod/__pycache__ `
        --exclude=*.deb `
        .
    if ($LASTEXITCODE -ne 0) { throw "tar.exe failed (exit $LASTEXITCODE)." }

    $wslArchive = Invoke-Wsl -Capture "wslpath -a '$archive'"
    Write-Host "Syncing to $Distro`:$RemoteRoot ..."
    Invoke-Wsl "rm -rf '$RemoteRoot' && mkdir -p '$RemoteRoot' && tar -xzf '$wslArchive' -C '$RemoteRoot'"
} else {
    Write-Host "Skipping sync; building existing tree at $RemoteRoot"
}

Write-Host "Building (make package, THEOS=$TheosPath) ..."
$makeVars = "THEOS='$TheosPath'"
if ($Probe) {
    $makeVars += " PROBE=1"
    Write-Host "Probe build: ECProbe.xm only" -ForegroundColor Yellow
}
if ($Release) {
    $makeVars += " DEBUG=0 FINALPACKAGE=1"
    Write-Host "Release build: no debug suffix" -ForegroundColor Yellow
}
Invoke-Wsl "cd '$RemoteRoot/tweak' && $makeVars make package"

$remoteDeb = Invoke-Wsl -Capture "ls -1t '$RemoteRoot/tweak/packages/'*.deb 2>/dev/null | head -n 1"
if (-not $remoteDeb) {
    throw "No .deb produced under $RemoteRoot/tweak/packages. Check the make output above."
}

$localPackages = Join-Path $ProjectRoot "packages"
New-Item -ItemType Directory -Force -Path $localPackages | Out-Null
$wslLocalPackages = Invoke-Wsl -Capture "wslpath -a '$localPackages'"
Invoke-Wsl "cp -f '$remoteDeb' '$wslLocalPackages/'"

$localDeb = Join-Path $localPackages (Split-Path -Leaf $remoteDeb)
Write-Host ""
Write-Host "Package: $localDeb" -ForegroundColor Green
Write-Host "Next: .\scripts\deploy.ps1 -DeviceHost <host>"
