<#
.SYNOPSIS
    Copy the newest .deb to the iPod and install it over SSH.

.DESCRIPTION
    Uses scp to place the package in /tmp, installs it with dpkg -i, restarts
    Ecoute, then runs uicache. Credentials are never stored here: SSH keys or
    your agent (or an interactive prompt) handle authentication. Use ~/.ssh/config
    to define the DeviceHost alias, or pass a hostname/IP yourself.

.PARAMETER DeviceHost
    SSH host or ~/.ssh/config alias. Default: ipod.

.PARAMETER User
    SSH user. Default: root.

.PARAMETER Port
    SSH port. Default: 22.

.PARAMETER DebPath
    Specific .deb to install. Default: newest in <project>\packages.

.PARAMETER IdentityFile
    Optional private key passed to scp/ssh with -i.

.EXAMPLE
    .\scripts\deploy.ps1

.EXAMPLE
    .\scripts\deploy.ps1 -DeviceHost 192.168.1.50 -IdentityFile ~\.ssh\ipod_key
#>

[CmdletBinding()]
param(
    [string]$DeviceHost = "ipod",
    [string]$User = "root",
    [int]$Port = 22,
    [string]$DebPath = "",
    [string]$IdentityFile = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot

foreach ($tool in @("ssh.exe", "scp.exe")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "$tool not found. Enable the Windows OpenSSH Client optional feature."
    }
}

if ($DebPath) {
    $deb = Get-Item -LiteralPath $DebPath
} else {
    $packages = Join-Path $ProjectRoot "packages"
    $deb = Get-ChildItem -Path $packages -Filter *.deb -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTimeUtc -Descending |
        Select-Object -First 1
    if (-not $deb) {
        throw "No .deb found in $packages. Run scripts\build.ps1 first, or pass -DebPath."
    }
}

$target = "$User@$DeviceHost"
$remoteDeb = "/tmp/$($deb.Name)"

$sshArgs = @("-p", "$Port")
$scpArgs = @("-P", "$Port")
if ($IdentityFile) {
    $sshArgs += @("-i", $IdentityFile)
    $scpArgs += @("-i", $IdentityFile)
}

Write-Host "Copying $($deb.Name) to ${target}:$remoteDeb ..."
& scp.exe @scpArgs $deb.FullName "${target}:$remoteDeb"
if ($LASTEXITCODE -ne 0) {
    throw "scp failed (exit $LASTEXITCODE). If the device rejects the SFTP subsystem, retry with: scp -O ..."
}

# Note: if uicache is absent on this iOS 6 install, respring manually
# (killall -9 SpringBoard) after the install.
$remoteCmd = "dpkg -i $remoteDeb || exit 1; killall -9 Ecoute 2>/dev/null; uicache 2>/dev/null || echo 'uicache unavailable - respring manually'"

Write-Host "Installing on $target ..."
& ssh.exe @sshArgs $target $remoteCmd
if ($LASTEXITCODE -ne 0) {
    throw "Remote install failed (exit $LASTEXITCODE)."
}

Write-Host ""
Write-Host "Installed $($deb.Name) on $target" -ForegroundColor Green
Write-Host "uicache refreshes the app list; if it is missing on iOS 6, respring manually (killall -9 SpringBoard)."
