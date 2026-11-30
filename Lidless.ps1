# Lidless for Windows: keeps a laptop awake, even with the lid closed, from the system tray.
#
# How it works: while "Always On" is ticked, Lidless sets the Windows "when I
# close the lid" action to "Do nothing" and asks Windows not to sleep when
# idle. When it is unticked, paused or quit, the original lid setting is put
# back exactly as it was.

$ErrorActionPreference = 'Stop'

$AppDir = Join-Path $env:LOCALAPPDATA 'Lidless'
$StateFile = Join-Path $AppDir 'state.json'
$LogFile = Join-Path $AppDir 'lidless.log'
$LowBatteryCutoff = 15

if (-not (Test-Path $AppDir)) { New-Item -ItemType Directory -Path $AppDir | Out-Null }

function Write-Log([string]$Message) {
    try {
        $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
        Add-Content -Path $LogFile -Value $line -Encoding ASCII
    } catch { }
}

# Only one copy should ever run.
$createdNew = $false
$script:Mutex = New-Object System.Threading.Mutex($true, 'Local\LidlessForWindows', [ref]$createdNew)
if (-not $createdNew) { exit 0 }

try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    Add-Type -Namespace Lidless -Name Power -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll", SetLastError = true)]
public static extern uint SetThreadExecutionState(uint esFlags);
'@

    # --- State ---------------------------------------------------------------

    $script:Wanted = $true        # the Always On toggle; on by default
    $script:Holding = $false      # whether sleep is actually being held off
    $script:Paused = $false       # stepped back for low battery
    $script:Since = $null         # when the current awake stretch started
    $script:SetupProblem = $false
    $script:OrigAC = $null        # lid action to put back (plugged in)
    $script:OrigDC = $null        # lid action to put back (on battery)

    function Save-State {
        $data = @{ alwaysOn = $script:Wanted; origAC = $script:OrigAC; origDC = $script:OrigDC }
        $data | ConvertTo-Json | Set-Content -Path $StateFile -Encoding ASCII
    }

    if (Test-Path $StateFile) {
        try {
            $saved = Get-Content -Path $StateFile -Raw | ConvertFrom-Json
            if ($null -ne $saved.alwaysOn) { $script:Wanted = [bool]$saved.alwaysOn }
            # If Lidless was stopped without cleaning up, these are the real
            # original values and must not be overwritten.
            if ($null -ne $saved.origAC) { $script:OrigAC = [int]$saved.origAC }
            if ($null -ne $saved.origDC) { $script:OrigDC = [int]$saved.origDC }
        } catch { Write-Log "Could not read saved state: $_" }
    }

    # --- Power ---------------------------------------------------------------

    # Returns the current lid close action as two numbers: plugged in, on battery.
    function Get-LidAction {
        $text = (& powercfg.exe /query SCHEME_CURRENT SUB_BUTTONS LIDACTION 2>$null) -join "`n"
        $found = [regex]::Matches($text, '0x[0-9a-fA-F]{8}')
        if ($found.Count -lt 2) { return $null }
        $ac = [Convert]::ToInt32($found[$found.Count - 2].Value, 16)
        $dc = [Convert]::ToInt32($found[$found.Count - 1].Value, 16)
        return @($ac, $dc)
    }

    function Set-LidAction([int]$Ac, [int]$Dc) {
        & powercfg.exe /setacvalueindex SCHEME_CURRENT SUB_BUTTONS LIDACTION $Ac 2>$null | Out-Null
        $ok = ($LASTEXITCODE -eq 0)
        & powercfg.exe /setdcvalueindex SCHEME_CURRENT SUB_BUTTONS LIDACTION $Dc 2>$null | Out-Null
        $ok = $ok -and ($LASTEXITCODE -eq 0)
        & powercfg.exe /setactive SCHEME_CURRENT 2>$null | Out-Null
        return ($ok -and ($LASTEXITCODE -eq 0))
    }

    # Desktops and some virtual machines have no lid setting. Lidless then
    # only stops idle sleep and leaves the lid setting alone.
    $script:HasLid = ($null -ne (Get-LidAction))

    function Set-Hold([bool]$On) {
        if ($On) {
            if ($script:HasLid -and ($null -eq $script:OrigAC -or $null -eq $script:OrigDC)) {
                $current = Get-LidAction
                if ($null -ne $current) {
                    $script:OrigAC = $current[0]
                    $script:OrigDC = $current[1]
                } else {
                    $script:OrigAC = 1
                    $script:OrigDC = 1
                }
                Save-State
            }
            $ok = $true
            if ($script:HasLid) { $ok = Set-LidAction 0 0 }
            $script:SetupProblem = -not $ok
            if (-not $ok) { Write-Log 'powercfg refused to change the lid action'; return }
            # ES_CONTINUOUS | ES_SYSTEM_REQUIRED
            [Lidless.Power]::SetThreadExecutionState([uint32]2147483649) | Out-Null
            $script:Holding = $true
            $script:Since = Get-Date
            Write-Log 'Holding the PC awake'
        } else {
            $ac = 1; $dc = 1
            if ($null -ne $script:OrigAC) { $ac = $script:OrigAC }
            if ($null -ne $script:OrigDC) { $dc = $script:OrigDC }
            $ok = $true
            if ($script:HasLid) { $ok = Set-LidAction $ac $dc }
            # ES_CONTINUOUS only: normal idle sleep returns
            [Lidless.Power]::SetThreadExecutionState([uint32]2147483648) | Out-Null
            $script:SetupProblem = -not $ok
            $script:Holding = $false
            $script:Since = $null
            if ($ok) {
                $script:OrigAC = $null
                $script:OrigDC = $null
                Save-State
            }
            Write-Log 'Normal sleep restored'
        }
    }

    function Test-LowBattery {
        $status = [System.Windows.Forms.SystemInformation]::PowerStatus
        if ($status.BatteryChargeStatus -band [System.Windows.Forms.BatteryChargeStatus]::NoSystemBattery) { return $false }
        if ($status.PowerLineStatus -ne [System.Windows.Forms.PowerLineStatus]::Offline) { return $false }
        $percent = [int]($status.BatteryLifePercent * 100)
        return ($percent -le $LowBatteryCutoff)
    }

    # --- Tray ----------------------------------------------------------------

    function Format-Span([TimeSpan]$Span) {
        if ($Span.TotalDays -ge 1) { return ('{0}d {1}h' -f [int][math]::Floor($Span.TotalDays), $Span.Hours) }
        if ($Span.TotalHours -ge 1) { return ('{0}h {1}m' -f [int][math]::Floor($Span.TotalHours), $Span.Minutes) }
        return ('{0}m' -f $Span.Minutes)
    }

    function New-DotIcon([System.Drawing.Color]$Color) {
        $bitmap = New-Object System.Drawing.Bitmap 32, 32
        $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.Clear([System.Drawing.Color]::Transparent)
        $brush = New-Object System.Drawing.SolidBrush $Color
        $graphics.FillEllipse($brush, 2, 2, 28, 28)
        $font = New-Object System.Drawing.Font 'Segoe UI', 15, ([System.Drawing.FontStyle]::Bold), ([System.Drawing.GraphicsUnit]::Pixel)
        $format = New-Object System.Drawing.StringFormat
        $format.Alignment = [System.Drawing.StringAlignment]::Center
        $format.LineAlignment = [System.Drawing.StringAlignment]::Center
        $rect = New-Object System.Drawing.RectangleF 0, 0, 32, 32
        $graphics.DrawString('L', $font, [System.Drawing.Brushes]::White, $rect, $format)
        $graphics.Dispose()
        return [System.Drawing.Icon]::FromHandle($bitmap.GetHicon())
    }

    $script:IconOn = New-DotIcon ([System.Drawing.Color]::FromArgb(34, 160, 80))
    $script:IconOff = New-DotIcon ([System.Drawing.Color]::FromArgb(120, 120, 120))
    $script:IconPaused = New-DotIcon ([System.Drawing.Color]::FromArgb(215, 140, 20))

    $script:Tray = New-Object System.Windows.Forms.NotifyIcon
    $script:Menu = New-Object System.Windows.Forms.ContextMenuStrip

    $script:StatusItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $script:StatusItem.Enabled = $false
    $script:UptimeItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $script:UptimeItem.Enabled = $false
    $script:ToggleItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $script:ToggleItem.Text = 'Always On'
    $script:InfoItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $script:InfoItem.Text = "Pauses itself at $LowBatteryCutoff% battery"
    $script:InfoItem.Enabled = $false
    $script:QuitItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $script:QuitItem.Text = 'Quit Lidless (normal sleep returns)'

    [void]$script:Menu.Items.Add($script:StatusItem)
    [void]$script:Menu.Items.Add($script:UptimeItem)
    [void]$script:Menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    [void]$script:Menu.Items.Add($script:ToggleItem)
    [void]$script:Menu.Items.Add($script:InfoItem)
    [void]$script:Menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    [void]$script:Menu.Items.Add($script:QuitItem)
    $script:Tray.ContextMenuStrip = $script:Menu

    function Get-StatusLine {
        if ($script:SetupProblem) { return 'Setup needed: run install.cmd again' }
        if ($script:Holding -and $null -ne $script:Since) {
            $text = 'Awake for ' + (Format-Span ((Get-Date) - $script:Since))
            if ($script:HasLid) { $text += ', lid closed included' }
            return $text
        }
        if ($script:Wanted -and $script:Paused) {
            return "Paused: battery at or below $LowBatteryCutoff%. Resumes when charging."
        }
        return 'Off: this PC sleeps normally'
    }

    function Update-Tray {
        if ($script:SetupProblem) {
            $script:Tray.Icon = $script:IconPaused
            $tip = 'Lidless: setup needed'
        } elseif ($script:Holding -and $null -ne $script:Since) {
            $script:Tray.Icon = $script:IconOn
            $tip = 'Lidless: awake for ' + (Format-Span ((Get-Date) - $script:Since))
        } elseif ($script:Wanted -and $script:Paused) {
            $script:Tray.Icon = $script:IconPaused
            $tip = 'Lidless: paused (low battery)'
        } else {
            $script:Tray.Icon = $script:IconOff
            $tip = 'Lidless: off'
        }
        # Windows allows at most 63 characters here.
        if ($tip.Length -gt 60) { $tip = $tip.Substring(0, 60) }
        $script:Tray.Text = $tip
        $script:StatusItem.Text = Get-StatusLine
        $script:ToggleItem.Checked = $script:Wanted
    }

    function Update-Everything {
        try {
            $script:Paused = Test-LowBattery
            $shouldHold = $script:Wanted -and (-not $script:Paused)
            if ($shouldHold -ne $script:Holding) { Set-Hold $shouldHold }
            Update-Tray
        } catch { Write-Log "Refresh failed: $_" }
    }

    $script:Menu.add_Opening({
        Update-Everything
        try {
            $boot = (Get-CimInstance -ClassName Win32_OperatingSystem).LastBootUpTime
            $script:UptimeItem.Text = 'Windows running since restart: ' + (Format-Span ((Get-Date) - $boot))
        } catch {
            $script:UptimeItem.Text = 'Windows running since restart: unknown'
        }
    })

    $script:ToggleItem.add_Click({
        $script:Wanted = -not $script:Wanted
        Save-State
        Update-Everything
    })

    $script:QuitItem.add_Click({
        [System.Windows.Forms.Application]::Exit()
    })

    # A normal left click opens the same menu as a right click.
    $script:Tray.add_MouseUp({
        param($sender, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
            $flags = [System.Reflection.BindingFlags]'Instance, NonPublic'
            $method = [System.Windows.Forms.NotifyIcon].GetMethod('ShowContextMenu', $flags)
            if ($null -ne $method) { [void]$method.Invoke($script:Tray, $null) }
        }
    })

    $script:Timer = New-Object System.Windows.Forms.Timer
    $script:Timer.Interval = 20000
    $script:Timer.add_Tick({ Update-Everything })

    Save-State
    Update-Everything
    $script:Tray.Visible = $true
    $script:Timer.Start()
    Write-Log ('Lidless started (lid setting available: {0})' -f $script:HasLid)

    [System.Windows.Forms.Application]::Run()
}
catch {
    Write-Log "Lidless stopped with an error: $_"
}
finally {
    # Always hand the PC back in its normal state.
    try { if ($script:Timer) { $script:Timer.Stop() } } catch { }
    try { if ($script:Holding) { Set-Hold $false } } catch { Write-Log "Cleanup failed: $_" }
    try { if ($script:Tray) { $script:Tray.Visible = $false; $script:Tray.Dispose() } } catch { }
    try { $script:Mutex.ReleaseMutex() } catch { }
    Write-Log 'Lidless closed'
}
