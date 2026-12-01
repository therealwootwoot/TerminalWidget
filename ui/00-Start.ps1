# ==============================================================================
# v17.1: start phase - step timing (startup-times.log). Loaded first, right after
# the WinForms assemblies, so it must stay small and use nothing of the widget.
# ==============================================================================
$script:StartSteps = New-Object System.Collections.Generic.List[object]
$script:StartLastMs = 0L
$script:StartStepTotal = 28   # rough number of Set-StartStep calls, for the progress bar

function Set-StartStep {
    # closes the running step (its time goes to the log) and names the next one
    param([string]$Name, [string]$Text = "")
    try {
        $now = [long]$script:StartWatch.ElapsedMilliseconds
        $script:StartSteps.Add([PSCustomObject]@{ Name = $Name; Ms = ($now - $script:StartLastMs); At = $now })
        $script:StartLastMs = $now
        if (Get-Command Update-StartSplash -ErrorAction SilentlyContinue) { Update-StartSplash -Text $Text }
    } catch { }
}

function Write-StartTimes {
    # one line per start: total time to the window, then every step (ms)
    param([string]$Dir, [string]$Version, [long]$VisibleMs = 0)
    try {
        if (-not $Dir) { return }
        if (-not (Test-Path $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
        $path = Join-Path $Dir "startup-times.log"
        $host0 = "{0} {1}" -f $PSVersionTable.PSEdition, $PSVersionTable.PSVersion
        $parts = @($script:StartSteps | ForEach-Object { "{0}={1}" -f $_.Name, $_.Ms })
        $total = [long]$script:StartWatch.ElapsedMilliseconds
        $times = if ($VisibleMs -gt 0) { "sichtbar nach {0} ms | fertig nach {1} ms" -f $VisibleMs, $total } else { "fertig nach {0} ms" -f $total }
        $line = "{0} | v{1} | {2} | {3} | {4}" -f (Get-Date).ToString("yyyy-MM-dd HH:mm:ss"), $Version, $host0, $times, ($parts -join "; ")
        # keep the file small: the last 200 starts
        $old = if (Test-Path $path) { @([IO.File]::ReadAllLines($path, [Text.Encoding]::UTF8)) } else { @() }
        $all = @($old | Select-Object -Last 199) + $line
        [IO.File]::WriteAllLines($path, [string[]]$all, (New-Object System.Text.UTF8Encoding($true)))
    } catch { }
}

# ---- v17.1: splash window ------------------------------------------------------
# Shown before anything else is loaded: plain WinForms, colours from the saved theme
# (read straight from config.json with a regex - the JSON reader is not loaded yet).
function Get-StartDataDir {
    $root = if ($PSScriptRoot) { Split-Path -Parent $PSScriptRoot } else { (Get-Location).Path }
    if ($env:TW_SMOKE_TEST -and $env:TW_SMOKE_DIR) { return $env:TW_SMOKE_DIR }
    if (Test-Path (Join-Path $root "portable.txt")) { return (Join-Path $root "data") }
    return (Join-Path $env:LOCALAPPDATA "TerminalWidget")
}

function Show-StartSplash {
    if ($env:TW_SMOKE_TEST) { return }
    try {
        $root = if ($PSScriptRoot) { Split-Path -Parent $PSScriptRoot } else { (Get-Location).Path }
        $theme = ""; $ver = ""
        try {
            $cfgPath = Join-Path (Get-StartDataDir) "config.json"
            if (Test-Path $cfgPath) {
                $raw = [IO.File]::ReadAllText($cfgPath)
                $m = [regex]::Match($raw, '"Theme"\s*:\s*"([^"]+)"'); if ($m.Success) { $theme = $m.Groups[1].Value }
            }
            $vp = Join-Path $root "version.json"
            if (Test-Path $vp) { $m = [regex]::Match([IO.File]::ReadAllText($vp), '"version"\s*:\s*"([^"]+)"'); if ($m.Success) { $ver = $m.Groups[1].Value } }
        } catch { }
        # neutral dark unless the saved theme says otherwise
        $bg = [System.Drawing.Color]::FromArgb(28, 28, 32); $fg = [System.Drawing.Color]::FromArgb(244, 244, 245)
        $mu = [System.Drawing.Color]::FromArgb(161, 161, 170); $ac = [System.Drawing.Color]::FromArgb(56, 189, 248); $tr = [System.Drawing.Color]::FromArgb(48, 48, 54)
        switch -Regex ($theme) {
            '^Light'    { $bg = [System.Drawing.Color]::FromArgb(246, 246, 248); $fg = [System.Drawing.Color]::FromArgb(24, 24, 27); $mu = [System.Drawing.Color]::FromArgb(100, 100, 110); $ac = [System.Drawing.Color]::FromArgb(2, 132, 199); $tr = [System.Drawing.Color]::FromArgb(222, 222, 228) }
            '^Terminal' { $bg = [System.Drawing.Color]::Black; $fg = [System.Drawing.Color]::FromArgb(255, 176, 0); $mu = [System.Drawing.Color]::FromArgb(180, 125, 0); $ac = [System.Drawing.Color]::FromArgb(255, 176, 0); $tr = [System.Drawing.Color]::FromArgb(40, 30, 0) }
            '^OLED'     { $bg = [System.Drawing.Color]::Black }
            '^Graphite' { $bg = [System.Drawing.Color]::FromArgb(36, 37, 41) }
            '^Contrast' { $bg = [System.Drawing.Color]::Black; $fg = [System.Drawing.Color]::White; $mu = [System.Drawing.Color]::FromArgb(220, 220, 220); $ac = [System.Drawing.Color]::Yellow; $tr = [System.Drawing.Color]::FromArgb(60, 60, 60) }
        }
        $f = New-Object System.Windows.Forms.Form
        $f.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
        $f.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
        $f.ShowInTaskbar = $false
        $f.TopMost = $true
        $f.BackColor = $bg
        $f.Size = New-Object System.Drawing.Size(420, 132)
        $f.Text = "Terminal Widget"
        $title = New-Object System.Windows.Forms.Label
        $title.SetBounds(22, 18, 380, 30); $title.ForeColor = $fg; $title.BackColor = $bg
        $title.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 15)
        $title.Text = [string][char]0x25B2 + "  Terminal Widget" + $(if ($ver) { "  v$ver" } else { "" })
        $f.Controls.Add($title)
        $track = New-Object System.Windows.Forms.Panel
        $track.SetBounds(24, 70, 372, 6); $track.BackColor = $tr
        $fill = New-Object System.Windows.Forms.Panel
        $fill.SetBounds(0, 0, 8, 6); $fill.BackColor = $ac
        $track.Controls.Add($fill)
        $f.Controls.Add($track)
        $status = New-Object System.Windows.Forms.Label
        $status.SetBounds(22, 86, 380, 22); $status.ForeColor = $mu; $status.BackColor = $bg
        $status.Font = New-Object System.Drawing.Font("Segoe UI", 9)
        $status.Text = "Starte ..."
        $f.Controls.Add($status)
        # thin accent frame
        $f.Add_Paint({ param($sender, $e) $pn = New-Object System.Drawing.Pen($script:Splash.Accent, 1); $e.Graphics.DrawRectangle($pn, 0, 0, $sender.Width - 1, $sender.Height - 1); $pn.Dispose() })
        $script:Splash = @{ Form = $f; Fill = $fill; Track = $track; Status = $status; Accent = $ac; Steps = 0 }
        $f.Show()
        # a hidden / minimized start (.bat: start /min, -WindowStyle Hidden) can hand its show state
        # to the first window of the process - make sure the splash is really visible
        if ($f.WindowState -ne [System.Windows.Forms.FormWindowState]::Normal) { $f.WindowState = [System.Windows.Forms.FormWindowState]::Normal }
        $f.Visible = $true
        $f.BringToFront()
        $f.Refresh()
        $script:SplashInfo = "shown {0}x{1} at {2},{3} state {4}" -f $f.Width, $f.Height, $f.Left, $f.Top, $f.WindowState
    } catch { $script:SplashInfo = "failed: " + $_.Exception.Message; $script:Splash = $null }
}

function Update-StartSplash {
    # one step further: the bar grows with every start step (real progress, not a timer)
    param([string]$Text = "")
    $sp = $script:Splash
    if ($null -eq $sp -or $sp.Form.IsDisposed) { return }
    try {
        $sp.Steps++
        $w = [int]($sp.Track.Width * [math]::Min(1.0, $sp.Steps / [double]$script:StartStepTotal))
        $sp.Fill.Width = [math]::Max(8, $w)
        if ($Text) { $sp.Status.Text = $Text }
        $sp.Form.Refresh()
    } catch { }
}

function Close-StartSplash {
    $sp = $script:Splash
    $script:Splash = $null
    if ($null -eq $sp) { return }
    try { if (-not $sp.Form.IsDisposed) { $sp.Form.Close(); $sp.Form.Dispose() } } catch { }
}

# ---- v17.1: compiled helper types are cached as DLLs ------------------------------
# Add-Type -TypeDefinition compiles C# at every start (about 0.3-1 s each in Windows
# PowerShell 5.1). Add-TwType compiles once into <data>\typecache\tw-<hash>.dll and loads
# that DLL from then on. The hash covers the code, the references and the PowerShell /
# .NET version, so a changed class or another host compiles again. Any problem: plain Add-Type.
function Add-TwType {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$TypeDefinition, [string[]]$ReferencedAssemblies = @())
    $names = @([regex]::Matches($TypeDefinition, '(?m)public\s+(?:static\s+|sealed\s+|abstract\s+)*class\s+(\w+)') | ForEach-Object { $_.Groups[1].Value })
    if ($names.Count -gt 0 -and @($names | Where-Object { -not ($_ -as [type]) }).Count -eq 0) { return }   # already loaded in this session
    $refArgs = @{}
    if (@($ReferencedAssemblies).Count -gt 0) { $refArgs.ReferencedAssemblies = $ReferencedAssemblies }
    try {
        $key = "{0}|{1}|{2}|{3}" -f $TypeDefinition, (@($ReferencedAssemblies) -join ","), $PSVersionTable.PSVersion, [Environment]::Version
        $sha = [System.Security.Cryptography.SHA1]::Create()
        $hash = (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)) | ForEach-Object { $_.ToString("x2") }) -join "").Substring(0, 16)
        $sha.Dispose()
        $dir = Join-Path (Get-StartDataDir) "typecache"
        $dll = Join-Path $dir ("tw-{0}.dll" -f $hash)
        if (Test-Path $dll) {
            Add-Type -Path $dll -ErrorAction Stop
            return
        }
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $tmp = Join-Path $dir ("tw-{0}-{1}.part.dll" -f $hash, $PID)
        Add-Type -TypeDefinition $TypeDefinition @refArgs -OutputAssembly $tmp -OutputType Library -ErrorAction Stop
        # copy, not move: the host may already have loaded the new file
        Copy-Item -Path $tmp -Destination $dll -Force
        Remove-Item -Path $tmp -Force -ErrorAction SilentlyContinue
        if (@($names | Where-Object { -not ($_ -as [type]) }).Count -gt 0) { Add-Type -Path $dll -ErrorAction Stop }
        return
    } catch {
        $script:TwTypeCacheErrors = [string]$_.Exception.Message
    }
    if ($names.Count -gt 0 -and @($names | Where-Object { -not ($_ -as [type]) }).Count -eq 0) { return }
    Add-Type -TypeDefinition $TypeDefinition @refArgs -ErrorAction Stop
}
