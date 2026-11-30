# Removes Lidless for Windows completely and puts the lid setting back.
# Run it through uninstall.cmd.

$ErrorActionPreference = 'Continue'

$AppDir = Join-Path $env:LOCALAPPDATA 'Lidless'
$StateFile = Join-Path $AppDir 'state.json'
$Shortcut = Join-Path ([Environment]::GetFolderPath('Startup')) 'Lidless.lnk'

Write-Host '==> Stopping Lidless'
$running = Get-CimInstance -ClassName Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -like '*Lidless.ps1*' -and $_.ProcessId -ne $PID }
foreach ($process in $running) { Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue }
if ($running) { Start-Sleep -Seconds 1 }

Write-Host '==> Putting the lid setting back'
# Lidless was stopped abruptly above, so restore what it had saved.
$ac = $null; $dc = $null
if (Test-Path $StateFile) {
    try {
        $saved = Get-Content -Path $StateFile -Raw | ConvertFrom-Json
        if ($null -ne $saved.origAC) { $ac = [int]$saved.origAC }
        if ($null -ne $saved.origDC) { $dc = [int]$saved.origDC }
    } catch { }
}
if ($null -ne $ac -and $null -ne $dc) {
    & powercfg.exe /setacvalueindex SCHEME_CURRENT SUB_BUTTONS LIDACTION $ac | Out-Null
    & powercfg.exe /setdcvalueindex SCHEME_CURRENT SUB_BUTTONS LIDACTION $dc | Out-Null
    & powercfg.exe /setactive SCHEME_CURRENT | Out-Null
}

Write-Host '==> Removing files'
Remove-Item -Path $Shortcut -Force -ErrorAction SilentlyContinue
Remove-Item -Path $AppDir -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ''
Write-Host 'Lidless is removed. This PC sleeps normally again.'
exit 0
