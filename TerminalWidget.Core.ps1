# ==============================================================================
# TerminalWidget.Core.ps1 - pure logic of the Terminal Widget (loader)
# ------------------------------------------------------------------------------
# No UI, no network, no config access. Since 20.4 the logic lives in core\*.ps1
# (one file per topic); this file loads them in order into the caller's scope,
# so everything behaves as if it were still one file.
# Dot-sourced by TerminalWidget.ps1 and by TerminalWidget.Core.Tests.ps1 (Pester):
#     Invoke-Pester .\TerminalWidget.Core.Tests.ps1
# Keep this file and the core folder next to TerminalWidget.ps1.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible
# (no ??, ?., &&, ternary). New logic goes into the matching core\ file, with tests.
#
#   01-Market     market hours, time zones, holidays
#   02-Format     number parsing and formatting, currencies
#   03-Data       Yahoo responses, caches, freshness, profiles, data providers
#   04-Analysis   indicators, signals, fundamentals, sectors
#   05-Chart      chart math (axis, zoom, drawings)
#   06-Portfolio  transactions, ledger, returns, cash, dividends, goals, fees
#   07-Report     yearly report, closed trades, HTML / SVG export
#   08-Import     CSV and broker import, booking checks
#   09-Alerts     alerts, push, calendar export, summary
#   10-News       news and feeds
#   11-Ui         layouts, themes, design tokens, glossary, command line
#   12-System     settings, notes, mirror, diagnostics, version
#   13-Trading    trading window (Handel)
#
# $script:CoreSkipParts (set by the caller before loading, optional): names of
# parts NOT to load now. The widget loads those on first use (see TerminalWidget.ps1).
# ==============================================================================

$script:CoreDir = [IO.Path]::Combine($PSScriptRoot, "core")   # .NET calls: no module autoload
$script:CoreParts = @("01-Market", "02-Format", "03-Data", "04-Analysis", "05-Chart", "06-Portfolio", "07-Report", "08-Import", "09-Alerts", "10-News", "11-Ui", "12-System", "13-Trading")
$script:CorePartTimes = [System.Collections.Generic.List[string]]::new()
foreach ($twCorePart in $script:CoreParts) {
    if ($script:CoreSkipParts -and (@($script:CoreSkipParts) -contains $twCorePart)) { continue }
    $twCoreFile = [IO.Path]::Combine($script:CoreDir, "$twCorePart.ps1")
    if (-not [IO.File]::Exists($twCoreFile)) { throw "core\$twCorePart.ps1 fehlt (Ordner core neben TerminalWidget.Core.ps1)" }
    $twCoreStart = [DateTime]::UtcNow
    # dot-sourced at the top level of this file (never inside a function): the
    # functions land in the same scope as before the split
    . $twCoreFile
    $script:CorePartTimes.Add(("{0} {1} ms" -f $twCorePart, [int]([DateTime]::UtcNow - $twCoreStart).TotalMilliseconds))
}
