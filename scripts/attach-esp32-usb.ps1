<#
.SYNOPSIS
Automates the per-session Windows-host steps needed before `cargo run` /
espflash can reach a physical ESP32-family board from a Docker container
running under Docker Desktop's WSL2 backend (see README.md for the full
usbipd-win/WSL2 story and why each step below is needed):

  1. Finds the board over USB by its vendor ID via `usbipd list`, rather
     than requiring you to hunt for the BUSID by hand.
  2. `usbipd bind`s it, if not already bound (one-time per physical USB
     port -- skipped if already done).
  3. `usbipd attach`es it into the target WSL2 distro with --auto-attach,
     in a separate window that keeps running for the session (needed
     because most ESP32 boards reset/re-enumerate mid-flash, which a
     one-shot attach wouldn't survive).
  4. Loads the `cdc_acm` kernel module inside that distro -- confirmed
     empirically that nothing else triggers this (the docker-desktop
     distro has no udev to autoload it on hotplug), so without this step
     the board is visible via `usbipd`/`lsusb` but never gets a
     /dev/ttyACM0 node. Boards using an external USB-serial bridge chip
     (CP210x/CH340) instead of native USB may need cp210x/ch341 loaded
     instead -- pass -KernelModule to override.

Run this once per Docker Desktop session (after starting Docker Desktop,
before using your project's dev container), with the board plugged in:

    .\attach-esp32-usb.ps1

Re-run it if you replug the board into a different USB port, or after
restarting Docker Desktop (the attach window and the loaded kernel module
don't survive that).

Requires an elevated (Administrator) PowerShell -- usbipd bind changes
system-wide driver bindings. Self-elevates via UAC if not already running
as one.

.PARAMETER Vid
USB vendor ID to search for, hex, no prefix. Default 303a (Espressif) --
covers any board using the chip's native USB (most ESP32-S2/S3/C3/C6
dev kits). Override for boards that instead expose an external
USB-serial bridge chip, e.g. 10c4 (Silicon Labs CP210x) or 1a86 (CH340).

.PARAMETER WslDistribution
Which WSL2 distribution to attach the device through. Default
docker-desktop, correct for Docker Desktop's WSL2 backend -- NOT
docker-desktop-data (that one's just image/layer storage with no running
container context). Confirm the running distro name with `wsl -l -v` if
this ever stops matching after a Docker Desktop upgrade.

.PARAMETER KernelModule
Kernel module to load inside the WSL distro so the device gets a
/dev/tty* node. Default cdc_acm (native-USB boards). Use cp210x or ch341
for boards with those external bridge chips instead.
#>
param(
    [string]$Vid = "303a",
    [string]$WslDistribution = "docker-desktop",
    [string]$KernelModule = "cdc_acm"
)

$ErrorActionPreference = "Stop"

$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Not running elevated -- relaunching as Administrator..." -ForegroundColor Yellow
    $argList = @("-NoExit", "-File", "`"$PSCommandPath`"", "-Vid", $Vid, "-WslDistribution", $WslDistribution, "-KernelModule", $KernelModule)
    Start-Process powershell -Verb RunAs -ArgumentList $argList
    exit
}

Write-Host "Looking for a USB device with VID $Vid..."
$listOutput = usbipd list
$deviceLines = @($listOutput | Where-Object { $_ -match "^(?<busid>\S+)\s+${Vid}:" })

if ($deviceLines.Count -eq 0) {
    Write-Host "No device with VID $Vid found. Is the board plugged in?" -ForegroundColor Red
    Write-Host ($listOutput -join "`n")
    exit 1
}

if ($deviceLines.Count -gt 1) {
    Write-Host "Multiple matching devices found -- bind/attach the right one by hand:" -ForegroundColor Red
    $deviceLines | ForEach-Object { Write-Host $_ }
    exit 1
}

$deviceLine = $deviceLines[0]
$busid = ($deviceLine -split "\s+")[0]
Write-Host "Found device at BUSID $busid"

if ($deviceLine -match "Not shared") {
    Write-Host "Binding $busid for sharing..."
    usbipd bind --busid $busid
} else {
    Write-Host "$busid is already bound."
}

if ($deviceLine -match "Attached") {
    Write-Host "$busid is already attached."
    $attached = $true
} else {
    Write-Host "Starting attach watcher (new window) for $busid -> $WslDistribution..."
    Start-Process powershell -ArgumentList "-NoExit", "-Command", "usbipd attach --wsl $WslDistribution --busid $busid --auto-attach"

    Write-Host "Waiting for attach to complete..."
    $attached = $false
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Seconds 1
        $line = (usbipd list) | Where-Object { $_ -match "^$busid\s" }
        if ($line -match "Attached") {
            $attached = $true
            break
        }
    }
}

if (-not $attached) {
    Write-Host "Device did not reach 'Attached' state within 20s -- check the attach window for errors." -ForegroundColor Red
    exit 1
}

Write-Host "Attached. Loading $KernelModule in the $WslDistribution WSL distro..."
wsl -d $WslDistribution -- modprobe $KernelModule

Write-Host "Verifying serial device node..."
wsl -d $WslDistribution -- sh -c "ls /dev/ttyACM* /dev/ttyUSB* 2>&1"

Write-Host ""
Write-Host "Done. The board should now be visible inside your dev container." -ForegroundColor Green
