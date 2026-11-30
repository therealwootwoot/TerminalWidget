# ==============================================================================
# v17.1: start phase - step timing (startup-times.log). Loaded first, right after
# the WinForms assemblies, so it must stay small and use nothing of the widget.
# ==============================================================================
$script:StartSteps = New-Object System.Collections.Generic.List[object]
$script:StartLastMs = 0L
$script:StartStepTotal = 26   # rough number of Set-StartStep calls, for the progress bar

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
    param([string]$Dir, [string]$Version)
    try {
        if (-not $Dir) { return }
        if (-not (Test-Path $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
        $path = Join-Path $Dir "startup-times.log"
        $host0 = "{0} {1}" -f $PSVersionTable.PSEdition, $PSVersionTable.PSVersion
        $parts = @($script:StartSteps | ForEach-Object { "{0}={1}" -f $_.Name, $_.Ms })
        $line = "{0} | v{1} | {2} | Fenster nach {3} ms | {4}" -f (Get-Date).ToString("yyyy-MM-dd HH:mm:ss"), $Version, $host0, [long]$script:StartWatch.ElapsedMilliseconds, ($parts -join "; ")
        # keep the file small: the last 200 starts
        $old = if (Test-Path $path) { @([IO.File]::ReadAllLines($path, [Text.Encoding]::UTF8)) } else { @() }
        $all = @($old | Select-Object -Last 199) + $line
        [IO.File]::WriteAllLines($path, [string[]]$all, (New-Object System.Text.UTF8Encoding($true)))
    } catch { }
}
