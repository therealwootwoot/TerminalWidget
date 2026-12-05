# ==============================================================================
# core\12-System.ps1
# Settings pages and export, notes, mirror and backup health, diagnostics,
# version check, what is new
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

function Get-LogErrorCount {
    # v7.1.1: errors since the start of this process. Without its start line in
    # the given lines (long session), all of them belong to this session.
    param($Lines, [int]$ProcessId)
    $all = @($Lines)
    $from = 0
    $marker = "Script start (PID {0}," -f $ProcessId
    for ($i = $all.Count - 1; $i -ge 0; $i--) {
        if (([string]$all[$i]).Contains($marker)) { $from = $i; break }
    }
    $n = 0
    for ($i = $from; $i -lt $all.Count; $i++) { if (([string]$all[$i]) -match '\[ERROR\]') { $n++ } }
    return $n
}

function Compare-AppVersion {
    # -1 / 0 / 1 for "4.3" vs "4.10", "v4.4.1" ...
    param([string]$A, [string]$B)
    $pa = @(([string]$A).TrimStart('v', 'V') -split '\.' | ForEach-Object { $n = 0; [void][int]::TryParse($_, [ref]$n); $n })
    $pb = @(([string]$B).TrimStart('v', 'V') -split '\.' | ForEach-Object { $n = 0; [void][int]::TryParse($_, [ref]$n); $n })
    for ($i = 0; $i -lt [math]::Max($pa.Count, $pb.Count); $i++) {
        $x = if ($i -lt $pa.Count) { $pa[$i] } else { 0 }
        $y = if ($i -lt $pb.Count) { $pb[$i] } else { 0 }
        if ($x -lt $y) { return -1 }
        if ($x -gt $y) { return 1 }
    }
    return 0
}

function Get-LatestTagVersion {
    # GitHub /tags response -> highest "vX.Y[.Z]" (without the v), "" if none
    param($Json)
    $best = ""
    foreach ($t in @($Json)) {
        $n = [string]$t.name
        if ($n -notmatch '^v?\d+(\.\d+){1,2}$') { continue }
        $v = $n.TrimStart('v', 'V')
        if (-not $best -or (Compare-AppVersion $v $best) -gt 0) { $best = $v }
    }
    return $best
}

function Get-BackupInfo {
    # backups\yyyyMMdd_HHmmss_reason -> @{ When (DateTime); Reason }
    param([string]$FolderName)
    $o = @{ When = [DateTime]::MinValue; Reason = "" }
    if ($FolderName -match '^(\d{8}_\d{6})_?(.*)$') {
        $d = [DateTime]::MinValue
        if ([DateTime]::TryParseExact($Matches[1], "yyyyMMdd_HHmmss", [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { $o.When = $d }
        $o.Reason = ([string]$Matches[2]).Replace('_', ' ')
    }
    return $o
}

function Get-LatestVersionFromJson {
    # version.json in the repository: { "version": "4.8" }
    param($Json)
    try { $v = [string]$Json.version } catch { $v = "" }
    if ($v -match '^\d+(\.\d+){1,2}$') { return $v }
    return ""
}

# v5.3: settings window with pages, settings search, export / import
function Get-SettingsPages {
    # The eight pages of the settings window, in display order
    return @(
        [PSCustomObject]@{ Id = "Display"; De = "Darstellung";                 En = "Display" }
        [PSCustomObject]@{ Id = "Design";  De = "Design";                      En = "Design" }
        [PSCustomObject]@{ Id = "Layout";  De = "Layout";                      En = "Layout" }
        [PSCustomObject]@{ Id = "Data";    De = "Daten & Aktualisierung";      En = "Data & refresh" }
        [PSCustomObject]@{ Id = "Alerts";  De = "Alarme & Benachrichtigungen"; En = "Alerts & notifications" }
        [PSCustomObject]@{ Id = "Depot";   De = "Depot";                       En = "Depot" }
        [PSCustomObject]@{ Id = "Keyboard"; De = "Tastatur & Befehle";          En = "Keyboard & commands" }
        [PSCustomObject]@{ Id = "Misc";    De = "Sonstiges";                   En = "Other" }
    )
}

function Get-SettingsPageTitle {
    param([string]$Id, [string]$Language = "DE")
    foreach ($pg in (Get-SettingsPages)) {
        if ($pg.Id -eq $Id) { if ($Language -eq "EN") { return $pg.En } else { return $pg.De } }
    }
    return $Id
}

function Find-SettingsHits {
    # Entries: @(@{ Page; Search; Strong }) - Search = label, tooltip, items,
    # extra words; Strong (optional) = the same without the tooltip.
    # Returns @{ Entries = indices of matching entries; Counts = page -> hits;
    # StrongCounts = page -> hits in label / keywords; TitlePages = pages whose
    # title matches (German or English) }
    param($Entries, [string]$Query)
    $res = [PSCustomObject]@{ Entries = @(); Counts = [ordered]@{}; StrongCounts = [ordered]@{}; TitlePages = @() }
    foreach ($pg in (Get-SettingsPages)) { $res.Counts[$pg.Id] = 0; $res.StrongCounts[$pg.Id] = 0 }
    if (-not ([string]$Query).Trim()) { return $res }
    $idx = New-Object System.Collections.Generic.List[int]
    # (foreach, not @(): @() on a List[object] throws "Argument types do not match")
    $all = @(foreach ($x in $Entries) { $x })
    for ($i = 0; $i -lt $all.Count; $i++) {
        $e = $all[$i]
        if ($null -eq $e) { continue }
        if (Test-SettingMatch -Text ([string]$e.Search) -Query $Query) {
            $idx.Add($i)
            if ($res.Counts.Contains([string]$e.Page)) {
                $res.Counts[[string]$e.Page]++
                $st = if ($null -ne $e.PSObject.Properties["Strong"] -and $null -ne $e.Strong) { [string]$e.Strong } else { [string]$e.Search }
                if (Test-SettingMatch -Text $st -Query $Query) { $res.StrongCounts[[string]$e.Page]++ }
            }
        }
    }
    $res.Entries = $idx.ToArray()
    # page titles by word start, so "fresh" does not land on "Data & refresh"
    $qw = @((ConvertTo-SearchKey $Query).Trim() -split '\s+' | Where-Object { $_ })
    $titleHit = {
        param([string]$T)
        $tw = @((ConvertTo-SearchKey $T) -split '[^a-z0-9]+' | Where-Object { $_ })
        foreach ($w in $qw) { if (-not @($tw | Where-Object { $_.StartsWith($w) }).Count) { return $false } }
        return $true
    }
    $res.TitlePages = @(Get-SettingsPages | Where-Object { (& $titleHit $_.De) -or (& $titleHit $_.En) } | ForEach-Object { $_.Id })
    return $res
}

function Select-SettingsPage {
    # Which page to show for a search: a matching page title wins; then hits in
    # a label or keyword (current page first), then hits only in a tooltip
    param([string]$Current, $Hits)
    if ($null -eq $Hits) { return $Current }
    if (@($Hits.TitlePages).Count -gt 0) { return [string]@($Hits.TitlePages)[0] }
    $tables = @()
    if ($null -ne $Hits.PSObject.Properties["StrongCounts"] -and $null -ne $Hits.StrongCounts) { $tables += , $Hits.StrongCounts }
    $tables += , $Hits.Counts
    foreach ($t in $tables) {
        if ($t.Contains($Current) -and [int]$t[$Current] -gt 0) { return $Current }
        foreach ($k in @($t.get_Keys())) { if ([int]$t[$k] -gt 0) { return [string]$k } }
    }
    return $Current
}

function Test-SettingChanged {
    # "changed from default" marker: compares what a control shows with its
    # default (numbers by value, text case-sensitive, $null = no default)
    param($Value, $Default)
    if ($null -eq $Default) { return $false }
    if ($Value -is [bool] -or $Default -is [bool]) { return ([bool]$Value -ne [bool]$Default) }
    $dv = 0.0; $vv = 0.0
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $sty = [System.Globalization.NumberStyles]::Float
    if (($Default -is [int] -or $Default -is [long] -or $Default -is [double] -or $Default -is [decimal]) -and
        [double]::TryParse([string]::Format($inv, "{0}", $Value), $sty, $inv, [ref]$vv)) {
        $dv = [double]$Default
        return ([math]::Abs($vv - $dv) -gt 1e-9)
    }
    return (([string]$Value).Trim() -cne ([string]$Default).Trim())
}

function Get-PortableSettingKeys {
    # Settings that make sense on another PC. Not included: window positions,
    # histories, depots, the encrypted push token (bound to this Windows user)
    return @(
        "RefreshSeconds", "SlowRefreshSeconds", "HttpTimeoutSeconds", "ClosedPollMinutes",
        "SmaFastPeriod", "SmaSlowPeriod", "RsiPeriod", "RsiOverbought", "RsiOversold", "MaType", "LowerPanel",
        "Theme", "AccentColor", "AccentHex", "Language", "TopMost", "CompactTape",
        "UiStyle", "RowDensity", "TapeSpeed", "ZebraRows", "UseIcons", "ShowStatusBar", "PortSimOpen", "WatchDetail", "ShowToasts", "PerMonitorDpi", "DayChangePill", "Animations", "FollowHighContrast",
        "ShowTrayNotifications", "NotifyMarketOpen", "NotifyEarnings", "QuietFrom", "QuietTo",
        "Layout", "Opacity", "TerminalShowWatch", "TerminalShowPortfolio", "TerminalChartPct", "CompactShow",
        "UpDownScheme", "UpColor", "DownColor", "ShowArrows", "PriceFlash", "TrayFollowsDepot", "TrayClickGlance", "LiveTitle", "GlanceSections", "GlanceRows", "AlertListStyle", "AnaHidden", "DashBlocks", "DashSpans", "DashPeriod", "DashViews", "DashCompare", "PosView", "PosChartRange", "PosChartAvg", "PosChartMarks", "PosChartLevels", "SnapToEdges",
        "GlobalHotkey", "MonoFont", "FontScale", "AlignNumbersRight", "RoundCorners",
        "NewsRefreshMinutes", "NewsMoveThreshold", "NewsKeywords", "NewsKeywordWatch", "NewsMuted",
        "TooltipMode", "TooltipDelayMs", "HoverCards",
        "Currency", "AutoCurrency", "RiskFreePct",
        "ChartType", "ShowVolume", "ShowRsi", "PaneDivider", "ShowSma", "ShowVwap", "ShowBollinger", "ShowExtended", "ShowPrevClose", "LogScale",
        "UserLayouts", "GridLayouts",
        "PctAxis", "ShowSR", "SignalAlerts", "PeerGroups", "NewsFeeds",
        "NewsSources", "NewsSourcesMigrated", "NewsYahoo", "NewsYahooNotify", "NewsViewHidden", "NewsAliases",
        "NewsInclude", "NewsExclude", "NewsHighlight", "NewsMergeSimilar", "NewsPreview", "NewsImages", "NewsHistoryDays", "ShowNewsMarkers",
        "ColorRules", "CustomThemes", "OwnTargets", "ColumnSets", "ColumnSetMap", "KeyMap", "Favorites", "KpiTiles", "SavingsCalc", "IbkrTokenEnc", "IbkrQueryId", "IbkrDepotId", "IbkrSymbols", "CheckHidden", "UserProfiles",
        "AlertTemplates", "EarningsLeadDays", "ExDivLeadDays", "SummaryAuto", "GoalDepotValue", "GoalDividendYear", "DepotGoals", "GoalAllValue", "GoalAllDividend"
    )
}

function ConvertTo-SettingsExport {
    # Config -> export object (only the portable keys that exist)
    param($Config, [string]$Version, [DateTime]$Now = (Get-Date))
    $s = [ordered]@{}
    foreach ($k in (Get-PortableSettingKeys)) {
        $pp = $Config.PSObject.Properties[$k]
        if ($null -ne $pp) { $s[$k] = $pp.Value }
    }
    return [PSCustomObject]@{
        Format   = "TerminalWidget.Settings"
        Version  = [string]$Version
        Exported = $Now.ToString("yyyy-MM-ddTHH:mm:ss", [System.Globalization.CultureInfo]::InvariantCulture)
        Settings = [PSCustomObject]$s
    }
}

function ConvertFrom-SettingsExport {
    # Export object (from JSON) -> @{ Ok; Error; Settings (hashtable); Skipped }
    # Only portable keys the defaults know are taken; each value is converted to
    # the type of its default. Unknown or broken values are skipped, not guessed.
    param($Data, $Defaults)
    $r = [PSCustomObject]@{ Ok = $false; Error = ""; Settings = @{}; Skipped = @() }
    if ($null -eq $Data -or [string]$Data.Format -ne "TerminalWidget.Settings" -or $null -eq $Data.Settings) {
        $r.Error = "Keine Einstellungs-Datei des Terminal Widgets."
        return $r
    }
    $skipped = New-Object System.Collections.Generic.List[string]
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $portable = @(Get-PortableSettingKeys)
    foreach ($pp in $Data.Settings.PSObject.Properties) {
        $k = $pp.Name
        $dp = if ($null -ne $Defaults) { $Defaults.PSObject.Properties[$k] } else { $null }
        if ($k -notin $portable -or $null -eq $dp) { $skipped.Add($k); continue }
        $d = $dp.Value; $v = $pp.Value
        try {
            if ($d -is [bool]) {
                if ($v -is [bool]) { $r.Settings[$k] = $v }
                elseif ([string]$v -in @("true", "false", "True", "False")) { $r.Settings[$k] = ([string]$v -eq "true" -or [string]$v -eq "True") }
                else { $skipped.Add($k) }
            } elseif ($d -is [int] -or $d -is [long]) {
                $x = 0.0
                if ($null -ne $v -and $v -isnot [bool] -and [double]::TryParse([string]::Format($inv, "{0}", $v), [System.Globalization.NumberStyles]::Float, $inv, [ref]$x)) { $r.Settings[$k] = [int][math]::Round($x) } else { $skipped.Add($k) }
            } elseif ($d -is [double] -or $d -is [decimal]) {
                $x = 0.0
                if ($null -ne $v -and $v -isnot [bool] -and [double]::TryParse([string]::Format($inv, "{0}", $v), [System.Globalization.NumberStyles]::Float, $inv, [ref]$x)) { $r.Settings[$k] = [double]$x } else { $skipped.Add($k) }
            } elseif ($d -is [string]) {
                if ($null -eq $v -or $v -is [string] -or $v -is [ValueType]) { $r.Settings[$k] = [string]$v } else { $skipped.Add($k) }
            } elseif ($d -is [array]) {
                if ($null -eq $v) { $r.Settings[$k] = @() }
                elseif ($v -is [array]) { $r.Settings[$k] = @($v) }
                else { $skipped.Add($k) }
            } else {
                # objects (saved layouts, column widths): taken as they are
                if ($null -ne $v -and $v -isnot [string] -and $v -isnot [ValueType]) { $r.Settings[$k] = $v } else { $skipped.Add($k) }
            }
        } catch { $skipped.Add($k) }
    }
    $r.Skipped = $skipped.ToArray()
    $r.Ok = ($r.Settings.Count -gt 0)
    if (-not $r.Ok) { $r.Error = "Die Datei enthält keine bekannten Einstellungen." }
    return $r
}

# v5.5: per-ticker notes, health check, diagnostics
function ConvertTo-NoteText {
    # what is stored: trimmed, Windows line breaks, at most 4000 characters
    param([string]$Text)
    $t = ([string]$Text) -replace "`r`n", "`n" -replace "`r", "`n"
    $t = $t.Trim()
    if ($t.Length -gt 4000) { $t = $t.Substring(0, 4000) }
    return ($t -replace "`n", "`r`n")
}

function Get-NoteSnippet {
    # one line for the hover card / tooltips
    param([string]$Text, [int]$Max = 120)
    $t = (([string]$Text) -replace '\s+', ' ').Trim()
    if ($t.Length -le $Max) { return $t }
    return ($t.Substring(0, [math]::Max(1, $Max - 1)).TrimEnd() + [string][char]0x2026)
}

# ---- v13.2: second copy of the daily backup in a folder of the user's choice ----
function Get-MirrorSecretKeys {
    # access data that must not travel into the second copy (cloud folder, USB stick)
    return @("PushTokenEnc", "PushTopic", "PushChatId", "TwelveDataKeyEnc", "FinnhubKeyEnc", "IbkrTokenEnc")
}

function Remove-ConfigSecrets {
    param($Config)
    $c = $Config | ConvertTo-Json -Depth 8 | ConvertFrom-Json
    foreach ($k in (Get-MirrorSecretKeys)) { if ($null -ne $c.PSObject.Properties[$k]) { $c.$k = "" } }
    return $c
}

function Restore-ConfigSecrets {
    # import of a copy without access data: keep what this PC already has
    param($Imported, $Current)
    if ($null -eq $Imported -or $null -eq $Current) { return $Imported }
    foreach ($k in (Get-MirrorSecretKeys)) {
        $have = if ($null -ne $Current.PSObject.Properties[$k]) { [string]$Current.$k } else { "" }
        if (-not $have) { continue }
        if ($null -eq $Imported.PSObject.Properties[$k]) { $Imported | Add-Member -NotePropertyName $k -NotePropertyValue $have }
        elseif (-not [string]$Imported.$k) { $Imported.$k = $have }
    }
    return $Imported
}

function Get-MirrorFileName {
    param([string]$Computer, [DateTime]$When = (Get-Date))
    $pc = ([string]$Computer) -replace '[^A-Za-z0-9-]', ''
    if (-not $pc) { $pc = "PC" }
    return "TerminalWidget_Sicherung_{0}_{1}.zip" -f $pc, $When.ToString("yyyyMMdd_HHmmss", [System.Globalization.CultureInfo]::InvariantCulture)
}

function Get-MirrorPruneList {
    # which old copies to delete: only files with exactly our name for THIS computer, the newest Keep stay
    param([string[]]$Names, [string]$Computer, [int]$Keep = 10)
    $stem = (Get-MirrorFileName -Computer $Computer -When ([DateTime]::MinValue)) -replace '\d{8}_\d{6}\.zip$', ''
    $rx = '^' + [regex]::Escape($stem) + '\d{8}_\d{6}\.zip$'
    $mine = @(@($Names) | Where-Object { $_ -match $rx } | Sort-Object -Descending)
    if ($mine.Count -le [math]::Max(1, $Keep)) { return @() }
    return @($mine | Select-Object -Skip ([math]::Max(1, $Keep)))
}

function Get-MirrorHealth {
    param([string]$Dir, [string]$Last, [string]$ErrorText, [DateTime]$Now = (Get-Date))
    if (-not $Dir) { return [PSCustomObject]@{ State = "INFO"; Detail = "nicht eingerichtet: Die Daten liegen nur auf diesem PC (Befehl KOPIE richtet eine Zweitkopie ein, z. B. auf einem Laufwerk im Netz oder in der Cloud)" } }
    $d = [DateTime]::MinValue
    $has = [DateTime]::TryParseExact([string]$Last, "s", [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$d)
    $age = if ($has) { "letzte Kopie {0}" -f $d.ToString("dd.MM.yyyy HH:mm") } else { "noch keine Kopie" }
    if ($ErrorText) { return [PSCustomObject]@{ State = "WARN"; Detail = "letzter Versuch fehlgeschlagen ($ErrorText); $age" } }
    $st = if ($has -and ($Now - $d).TotalDays -lt 3) { "OK" } else { "WARN" }
    return [PSCustomObject]@{ State = $st; Detail = $age }
}

function Get-BackupHealth {
    # newest backup age -> OK (< 2 days) / WARN (< 8 days) / ERR
    param($Newest, [DateTime]$Now = (Get-Date))
    if ($null -eq $Newest) { return [PSCustomObject]@{ State = "ERR"; Days = [double]::NaN } }
    $d = ($Now - [DateTime]$Newest).TotalDays
    $st = if ($d -lt 2) { "OK" } elseif ($d -lt 8) { "WARN" } else { "ERR" }
    return [PSCustomObject]@{ State = $st; Days = $d }
}

function Format-HealthReport {
    # Checks: @(@{ Name; State = OK / WARN / ERR / INFO; Detail })
    param($Checks, [string]$Title = "Zustand")
    $sym = @{ "OK" = "OK  "; "WARN" = "!!  "; "ERR" = "XX  "; "INFO" = "    " }
    $lines = New-Object System.Collections.Generic.List[string]
    $nW = 0; $nE = 0
    foreach ($c in @($Checks)) {
        if ($null -eq $c) { continue }
        $st = [string]$c.State
        if ($st -eq "WARN") { $nW++ } elseif ($st -eq "ERR") { $nE++ }
        $pre = if ($sym.ContainsKey($st)) { $sym[$st] } else { "    " }
        $lines.Add(("{0}{1,-24} {2}" -f $pre, [string]$c.Name, [string]$c.Detail).TrimEnd())
    }
    $head = if ($nE -gt 0) { "{0}: {1} Fehler, {2} Warnung(en)" -f $Title, $nE, $nW } elseif ($nW -gt 0) { "{0}: {1} Warnung(en)" -f $Title, $nW } else { "{0}: alles in Ordnung" -f $Title }
    return (@($head, "") + $lines.ToArray()) -join "`r`n"
}

function Get-DiagnosticConfig {
    # config for a bug report: secrets and personal lists removed
    param($Config)
    $c = $Config | ConvertTo-Json -Depth 8 | ConvertFrom-Json
    foreach ($k in @("PushTokenEnc", "PushTopic", "PushChatId", "PushServer", "TwelveDataKeyEnc", "FinnhubKeyEnc", "IbkrTokenEnc", "IbkrQueryId", "MirrorDir", "MirrorError")) {
        if ($null -ne $c.PSObject.Properties[$k]) { $c.$k = $(if ([string]$c.$k) { "(entfernt)" } else { "" }) }
    }
    foreach ($k in @("Watchlist", "RecentTickers", "CommandHistory", "Depots", "TargetWeights", "WatchGroups", "OwnTargets", "UserProfiles", "GoalDepotValue", "GoalDividendYear", "DepotGoals", "GoalAllValue", "GoalAllDividend", "AlertTemplates")) {
        if ($null -ne $c.PSObject.Properties[$k]) { $c.$k = "(entfernt)" }
    }
    # v7.7: feed addresses may carry personal tokens or tickers
    if ($null -ne $c.PSObject.Properties["NewsSources"]) {
        $c.NewsSources = @(@($c.NewsSources) | Where-Object { $null -ne $_ } | ForEach-Object { [PSCustomObject]@{ Host = (Get-ProviderOfUrl ([string]$_.Url -replace '\{[a-z]+\}', 'x')); On = $_.On } })
    }
    foreach ($k in @("NewsFeeds", "NewsAliases")) {
        if ($null -ne $c.PSObject.Properties[$k] -and [string]$c.$k) { $c.$k = "(entfernt)" }
    }
    return $c
}

# ---- v5.5: privacy mask, CSV / HTML export, dialog placement ----
function Test-AmountColumn {
    # Columns whose values reveal money or position size (masked in privacy mode)
    param([string]$Header)
    $h = ConvertTo-SearchKey $Header
    if (-not $h -or $h.Contains("%") -or $h -match 'anteil|weight|rendite|return|kgv|ratio|kurs$|price') { return $false }
    foreach ($w in @("betrag", "wert", "gewinn", "verlust", "dividende", "einstand", "kosten", "summe", "saldo", "g/v", "brutto", "netto", "ertrag", "stuck", "beitrag", "kauf / verkauf", "einzahlung", "auszahlung",
                     "realisiert", "realized", "realised", "erwartet 12", "expected 12",
                     "amount", "value", "profit", "loss", "dividend", "cost", "total", "gross", "net", "income", "shares", "contribution", "balance", "deposit", "withdrawal")) {
        if ($h.Contains($w)) { return $true }
    }
    # money columns of the contribution and scenario tables, and "Gesamt" next to "Gesamt %" (whole header only)
    return ($h -in @("gesamt", "anfang", "kaufe", "verkaufe", "ende", "veranderung", "start", "end", "buys", "sales", "change"))
}

function Hide-AmountsInText {
    # "Summe: 1.234,56 EUR (+3,2 %)" -> "Summe: ••• EUR (+3,2 %)"; percentages stay
    param([string]$Text)
    if (-not $Text) { return $Text }
    $dots = [string][char]0x2022 * 3
    $cur = '(EUR|USD|CHF|GBP|JPY|CAD|AUD|SEK|NOK|DKK|PLN|HKD|€|\$|£)'
    $num = '[-+−]?\d[\d.,'' ]*\d|[-+−]?\d'
    $t = [regex]::Replace($Text, "(?<![\w.,])($num)(\s?)$cur(?!\w)", { param($m) $dots + $m.Groups[2].Value + $m.Groups[3].Value })
    $t = [regex]::Replace($t, "$cur(\s?)($num)(?![\d%])", { param($m) $m.Groups[1].Value + $m.Groups[2].Value + $dots })
    return $t
}

function Get-DialogPlacement {
    # Saved bounds of a dialog, only if at least 120 x 60 px of its top part
    # lie on one of the screens (monitor unplugged -> default position)
    # Saved: @{ X; Y; W; H }; Screens: @(@{ X; Y; W; H }) working areas
    param($Saved, $Screens, [int]$MinW = 200, [int]$MinH = 120)
    if ($null -eq $Saved) { return $null }
    $x = [int]$Saved.X; $y = [int]$Saved.Y; $w = [int]$Saved.W; $h = [int]$Saved.H
    if ($w -lt $MinW -or $h -lt $MinH) { return $null }
    foreach ($sc in @($Screens)) {
        if ($null -eq $sc) { continue }
        $ix = [math]::Min($x + $w, [int]$sc.X + [int]$sc.W) - [math]::Max($x, [int]$sc.X)
        $topIn = ($y -ge [int]$sc.Y - 4) -and ($y -le [int]$sc.Y + [int]$sc.H - 60)
        if ($ix -ge 120 -and $topIn) {
            # not larger than that screen
            $w2 = [math]::Min($w, [int]$sc.W); $h2 = [math]::Min($h, [int]$sc.H)
            return [PSCustomObject]@{ X = $x; Y = $y; W = $w2; H = $h2 }
        }
    }
    return $null
}

# ---- 15.0: what is new since the version that ran before ----
function Get-ScriptLocationInfo {
    # 20.10: where the widget files live. A network drive or UNC path makes every start slower
    # (about 100 small files are read). Only measures and advises; nothing is copied.
    param([string]$Path)
    $r = [PSCustomObject]@{ Network = $false; Kind = "lokal"; Text = "lokal" }
    if (-not $Path) { return $r }
    try {
        if ($Path.StartsWith("\\")) { $r.Network = $true; $r.Kind = "UNC" }
        else {
            $root = [IO.Path]::GetPathRoot($Path)
            if ($root -and $root.Length -ge 2 -and $root[1] -eq ':') {
                $di = New-Object System.IO.DriveInfo($root.Substring(0, 1))
                if ($di.DriveType -eq [System.IO.DriveType]::Network) { $r.Network = $true; $r.Kind = "Netzlaufwerk" }
            }
        }
    } catch { }
    if ($r.Network) { $r.Text = "$($r.Kind): der Start ist hier langsamer. Tipp: den Widget-Ordner (mit core und ui) auf einen lokalen Datenträger kopieren und von dort starten." }
    return $r
}

function Get-WhatsNewItems {
    # Since = version seen last ("" = older than 15.0). Open = window the entry can jump to, or "".
    param([string]$Since = "", [string]$Current = "15.0")
    $all = @(
        @("13.4", "Blick in der Taskleiste", "Linksklick auf das Tray-Symbol: Depotwert, größte Bewegungen, Alarme und Termine. Rechtsklick darin passt ihn an.", "Glance"),
        @("13.6", "Neues Dashboard (F6)", "Ersetzt die alte Übersicht. Blöcke wählen, sortieren und in der Breite ändern über 'Anpassen'.", "Dashboard"),
        @("13.8", "Kurschart je Position", "Deine Käufe, Verkäufe, Dividenden und der Einstandskurs im Verlauf.", ""),
        @("14.0", "Analyse mit Seitenleiste", "Die Seiten sind nach Themen gruppiert. Rechtsklick auf die Leiste blendet Seiten aus.", "Analysis"),
        @("14.2", "Alarme als Karten", "Mit Abstand zum Auslöser. Per Rechtsklick geht es zurück zur Zeilenliste.", ""),
        @("14.6", "Vergleich, Rekorde, Ansichten", "Index-Vergleich je Zeitraum, beste und schwächste Tage, eigene Dashboard-Ansichten speichern.", "Dashboard"),
        @("14.8", "Ziele und Alarme im Chart", "Eigener Zielkurs und Kursalarme als Linien im Positionschart.", ""),
        @("15.1", "Doppelte Buchungen fallen auf", "Nachfrage beim Buchen, Hinweis im Dashboard, wenn Portfolio und Buchungen nicht zusammenpassen.", "Dashboard"),
        @("15.2", "Mitarbeiteraktien", "Kauf mit Rabatt: bezahlter Preis und Marktkurs. Historie > Rechtsklick auf einen Kauf. Rabatt getrennt oder im Gewinn (Analyse > Rendite).", "Analysis"),
        @("15.4", "Zahlen, denen man trauen kann", "Zeiträume zeitgewichtet, Buchgewinn / realisiert / Dividenden getrennt. Cash nur noch aus Ein- und Auszahlungen.", "Dashboard"),
        @("15.6", "Dashboard 2", "Zeitraum im großen Chart, Aufteilung nach Währung / Sektor / Land / Broker, Kalender der Tagesrenditen, Dividenden der nächsten 12 Monate.", "Dashboard"),
        @("16.0", "Zeichnen im Chart", "Knopf 'Zeichnen' unter dem Chart: Linie, Trendlinie, Fibonacci, Zone, Notiz. Unterstützung und Widerstand stören die Kerzen nicht mehr.", ""),
        @("16.2", "News: nur Depot", "Standard ist jetzt 'Depot'. Neue Quellen: finanzen.ch, cash.ch, Handelsblatt, Der Standard, ABB-Pressemitteilungen.", ""),
        @("16.4", "Tray und Kurzblick", "Tagesergebnis als farbige Pille im Tray-Symbol. Kurzblick: Breite, Inhalt, Deckkraft, Öffnen beim Darüberfahren, Block 'Börsen und Währungen'.", "Glance"),
        @("16.6", "Aufgeräumt", "Der zweite Stil 'Refined' ist entfernt, alles läuft im Stil Fresh.", ""),
        @("18.0", "Intraday (Lernen)", "Eigenes Fenster: Kursmarken, Risikorechner, Scanner mit Alarmen und Journal. Zum Lernen, ohne Orders und ohne Signale. Menü Extras oder Befehl INTRA.", "Intraday"),
        @("19.0", "Intraday ausgebaut", "Eigene Kursmarken (Linie, Zone, Trendlinie, Notiz) mit Alarm, Alarme für relatives Volumen und Verlustlimit, Auswertung (Wochenrückblick, Regelverstöße), Replay vergangener Tage mit Übungs-Trades.", "Intraday"),
        @("20.1.1", "Handel (Lernen): Wochen- und Monatslinien, ATR-Stop, Vorlagen", "Das Intraday-Fenster heißt jetzt Handel (Lernen, auch per Befehl HANDEL). Neu: Wochenhoch/-tief, Monatshoch/-tief und Vormonatslinien als Linien und in der Tabelle (Alarm nur für Vorperioden); Etiketten überlappen nicht mehr, Ausreißer-Kerzen werden ausgeblendet; Werte aus Depot und Beobachtung per Rechtsklick auf die Symbolliste; Stop aus ATR(14) im Rechner; Setup-Vorlagen mit eigener Checkliste; Termine (Zahlen, Ex-Tag) und eigene Trendlinien in Woche und Monat; Replay auch als Wochenansicht.", "Intraday"),
        @("20.4", "Rechenkern aufgeteilt", "Der Rechenkern liegt jetzt in 13 Dateien im neuen Ordner core (nach Thema statt nach Version). Für dich ändert sich nichts, nur beim Kopieren muss der Ordner core mit. Dialoge werden erst beim ersten Öffnen geladen; die Ladezeit je Teil steht in HEALTH.", ""),
        @("20.8", "Datenquellen im Blick", "Unter ? > Datenquellen (oder QUELLEN) siehst du für jede Quelle (Yahoo-Kurse, Suche, Profile, Twelve Data, Finnhub, jeder News-Feed), wie oft sie seit dem Start geantwortet hat, ob die letzte Antwort fehlerhaft war und seit wann sie gestört ist. HEALTH warnt bei gestörten Quellen, die Diagnose enthält den Bericht.", ""),
        @("20.7", "Fenster Handel: schneller, Journal, Look", "Strg+1 bis Strg+5 wechseln die Seiten, im Replay Leertaste (Start/Pause), Pfeil rechts, Pos1, L, S, C. Der Risikorechner übernimmt den unter Marken gewählten Wert. Journal: Zeitraum (Heute, Woche, Monat, Alles), Klick auf den Spaltenkopf sortiert, Zusammenfassung in zwei Zeilen. Abschnittstitel im Rechner, Ergebnis als Karte, Titel über den Alarmen im Scanner, Platzhalter im Symbolfeld.", "Intraday"),
        @("20.6", "Swing-Modus im Fenster Handel", "Trades über mehrere Tage: Haken Swing im Rechner oder im Eintrag. Im Journal gibt es Swing (Übung) und Swing (echt) mit eigener Auswertung und Haltedauer; Swing-Trades zählen nicht in die Intraday-Statistik und nicht ins Tagesverlustlimit. Erreicht der Tagesschlusskurs eines offenen Swing-Trades Stop oder Ziel, erscheint oben ein Hinweis.", "Intraday"),
        @("20.5", "Erklärungen beim Darüberfahren im Fenster Handel", "Fahr mit der Maus über Reiter, Knöpfe, Felder, Spaltenköpfe und die Zeilen der Markentabelle: kurze Erklärung, z. B. wie Pivot, VWAP oder die Eröffnungsspanne berechnet werden, was R und Trefferquote im Journal heißen oder wofür ein Feld im Risikorechner da ist. Auch im Replay. Folgt der Einstellung für Erklärungen (aus / kurz / lang).", "Intraday"),
        @("20.3.2", "Korrekturen nach deinen Bildschirmfotos", "Auswahllisten im Fenster Handel und das Intervall oben sind jetzt im Design (statt weiß), Spalte Abstand breiter, Nachkauf-Rechner-Knopf folgt dem Designwechsel, Klumpen-Hinweis im Dashboard überdeckt den Ring nicht mehr, lange Hinweise in den Einstellungen werden umgebrochen.", ""),
        @("20.3.1", "Korrekturen nach der Durchsicht", "Replay: Wochen- und Monatshoch nutzen keine Tage nach dem abgespielten Tag mehr. Termine (Zahlen, Ex-Tag) der nächsten 14 Tage stehen jetzt rechts oben in Woche und Monat. Setup-Vorlage: (keine Vorlage) leert auch das Setup-Wort.", "Intraday"),
        @("20.3", "Woche in 15 Min oder 1 Std", "Im Fenster Handel hat die Woche jetzt eine Kerzengröße: 5 Min, 15 Min (Standard) oder 1 Std, oben rechts neben Tag / Woche / Monat. Stundenkerzen beginnen mit der Börseneröffnung. Auch im Replay als Woche wählbar.", "Intraday"),
        @("20.2", "Einheitliche Oberfläche", "Gemeinsame Regeln für Farben, Abstände und Schrift. Das Fenster Handel hat Reiter links und den Zeitraum-Schalter rechts, gleiche Abstände auf allen Seiten, Hauptknöpfe in der Akzentfarbe; Warnbalken mit lesbarer Schrift; Text auf Akzent-Knöpfen in allen Designs lesbar.", "Intraday"),
        @("20.8.1", "IBKR-Import geprüft", "Flex-Bericht mit Tagesauszügen: offene Positionen nur vom neuesten Tag. Devisenzeilen werden nicht gebucht, sondern gezählt. Test-Skript für IBKR korrigiert.", ""),
        @("20.9", "Abnahme-Korrekturen", "Ruhezustand wird im Protokoll nicht mehr als Hänger gemeldet. Google-News-Quellen heißen in der Datenquellen-Ansicht nach ihrer Suche.", ""),
        @("20.10", "Starttempo und Speicherort", "Fünf Teile des Rechenkerns werden erst beim Gebrauch geladen. HEALTH und Log melden, wenn das Widget auf einem Netzlaufwerk liegt (mit Tipp zur lokalen Kopie).", ""),
        @("20.11", "Esc schließt jedes Fenster", "Jedes Fenster aus der gemeinsamen Dialog-Vorlage lässt sich mit Esc schließen.", ""),
        @("20.12", "Swing-Feinschliff, Tray-Countdown", "Swing-Auswertung mit längster Verlustserie. Das Tray-Symbol zeigt im Tooltip, wann die Börse öffnet oder schließt.", ""),
        @("20.13", "Depotübertrag und Korrektur Mitarbeiterkauf", "Portfolio > Position in anderes Depot übertragen. Korrektur: Der Marktkurs eines Mitarbeiterkaufs ging nach dem Neustart verloren.", ""),
        @("20.14", "Steuer-Schätzung (KESt)", "Portfolio > Steuer-Schätzung (KESt): Veräußerungen, Dividenden, Verlustausgleich und Quellensteuer-Anrechnung als Schätzung für die Steuererklärung.", ""),
        @("21.0", "Roadmap bis 21.0 abgeschlossen", "Zusammenfassung seit 20.8: Depotübertrag, KESt-Schätzung, schnellerer Start, Tray-Countdown, Esc in Fenstern und mehrere Korrekturen.", ""),
        @("20.0", "Woche und Monat im Intraday-Chart", "Im Intraday-Fenster schaltet 'Tag / Woche / Monat' den Chart um: 5 Handelstage in 5-Minuten-Kerzen oder 22 Tageskerzen, mit Wochen- und Monatshoch/-tief und denen der Vorperiode. Eigene Linien, Zonen und Notizen gelten in jedem Zeitraum.", "Intraday")
    )
    $cur = $null; $old = $null
    if (-not [version]::TryParse($Current, [ref]$cur)) { return @() }
    if (-not [version]::TryParse($Since, [ref]$old)) { $old = [version]"0.0" }
    return @(foreach ($e in $all) {
        $v = [version]$e[0]
        if ($v -gt $old -and $v -le $cur) { [PSCustomObject]@{ Version = $e[0]; Title = $e[1]; Text = $e[2]; Open = $e[3] } }
    })
}
