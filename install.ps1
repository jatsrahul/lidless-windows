# Lidless for Windows installer. Run it through install.cmd.
#
#   install.cmd              check this PC, install and start Lidless
#   install.cmd -CheckOnly   only run the checks (used by the build check)

param([switch]$CheckOnly)

$ErrorActionPreference = 'Stop'

$Source = Split-Path -Parent $MyInvocation.MyCommand.Path
$AppDir = Join-Path $env:LOCALAPPDATA 'Lidless'
$AppScript = Join-Path $AppDir 'Lidless.ps1'
$Startup = [Environment]::GetFolderPath('Startup')
$Shortcut = Join-Path $Startup 'Lidless.lnk'
$PowerShellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$RunArgs = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "{0}"' -f $AppScript

function Say([string]$Text) { Write-Host ''; Write-Host "==> $Text" }
function Fail([string]$Text) { Write-Host ''; Write-Host "Lidless install stopped: $Text" -ForegroundColor Red; exit 1 }

# --- Checks -------------------------------------------------------------------

Say 'Checking this PC'

if ($env:OS -ne 'Windows_NT') { Fail 'Lidless for Windows only runs on Windows.' }

$build = [Environment]::OSVersion.Version.Build
if ($build -lt 17763) { Fail 'Windows 10 (version 1809) or later is needed.' }

if ($PSVersionTable.PSVersion.Major -lt 5) { Fail 'Windows PowerShell 5.1 or later is needed.' }

if (-not (Test-Path $PowerShellExe)) { Fail 'Windows PowerShell was not found on this PC.' }

if (-not (Get-Command powercfg.exe -ErrorAction SilentlyContinue)) { Fail 'powercfg was not found on this PC.' }

$query = (& powercfg.exe /query SCHEME_CURRENT SUB_BUTTONS LIDACTION 2>$null) -join "`n"
$hasLid = ([regex]::Matches($query, '0x[0-9a-fA-F]{8}').Count -ge 2)
if ($hasLid) {
    Write-Host 'Lid close setting found.'
} else {
    Write-Host 'This PC has no lid close setting (a desktop, most likely).'
    Write-Host 'Lidless will still stop it from going to sleep when idle.'
}

if (-not (Test-Path (Join-Path $Source 'Lidless.ps1'))) { Fail 'Lidless.ps1 is missing. Run this from inside the lidless-windows folder.' }

# Make sure the app script has no syntax errors before installing it.
$parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $Source 'Lidless.ps1'), [ref]$null, [ref]$parseErrors)
if ($parseErrors -and $parseErrors.Count -gt 0) { Fail "Lidless.ps1 has errors: $($parseErrors[0].Message)" }

Write-Host 'All checks passed.'

if ($CheckOnly) { exit 0 }

# --- Install ------------------------------------------------------------------

Say 'Stopping any copy that is already running'
$running = Get-CimInstance -ClassName Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -like '*Lidless.ps1*' -and $_.ProcessId -ne $PID }
foreach ($process in $running) { Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue }
if ($running) { Start-Sleep -Seconds 1 }

Say "Installing to $AppDir"
if (-not (Test-Path $AppDir)) { New-Item -ItemType Directory -Path $AppDir | Out-Null }
Copy-Item -Path (Join-Path $Source 'Lidless.ps1') -Destination $AppScript -Force

Say 'Setting Lidless to start when you sign in'
$shell = New-Object -ComObject WScript.Shell
$link = $shell.CreateShortcut($Shortcut)
$link.TargetPath = $PowerShellExe
$link.Arguments = $RunArgs
$link.WorkingDirectory = $AppDir
$link.WindowStyle = 7
$link.Description = 'Lidless keeps this PC awake with the lid closed'
$link.Save()

Say 'Starting Lidless'
Start-Process -FilePath $PowerShellExe -ArgumentList $RunArgs -WindowStyle Hidden

Write-Host ''
Write-Host 'Lidless is running. Look for the green L icon in the system tray,'
Write-Host 'bottom right of the screen. If it is not visible, click the small'
Write-Host 'arrow there and drag the icon onto the taskbar.'
Write-Host ''
Write-Host '  - Always On is ticked by default: this PC stays awake, lid closed included.'
Write-Host '  - Click the icon and untick Always On to let the PC sleep normally.'
Write-Host '  - It starts by itself every time you sign in.'
Write-Host '  - To remove it: uninstall.cmd'
Write-Host ''
