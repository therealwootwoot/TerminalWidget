# TerminalWidget UI part 12j (intraday learning window, 18.0: data, levels, chart, scanner, alerts) - dot-sourced by TerminalWidget.ps1 in order, same scope as the main script.
# Keep UTF-8 with BOM. Pure logic: core\13-Trading.ps1. The window places no orders.

$script:Intra = $null
$script:IntraState = $null
$script:IntraJournal = $null
$script:IntraOffline = $false   # the UI smoke test runs with made-up data and no requests

# ---- saved settings -------------------------------------------------------------
function Get-IntraPath { param([string]$Name) return (Join-Path $script:DataDir $Name) }

function Get-IntraState {
    if ($null -ne $script:IntraState) { return $script:IntraState }
    $raw = Load-JsonState -Path (Get-IntraPath "intraday.json") -DefaultValue $null
    $has = { param($n) $null -ne $raw -and $null -ne $raw.PSObject.Properties[$n] -and $null -ne $raw.$n }
    $val = { param($n, $d) if (& $has $n) { $raw.$n } else { $d } }
    $syms = if (& $has "Symbols") { @(Get-IntradaySymbolList @($raw.Symbols)) } else { @(Get-IntradaySymbolList @([string]$script:Config.ActiveTicker)) }
    $keys = if (& $has "AlertKeys") { @($raw.AlertKeys | ForEach-Object { [string]$_ }) } else { @("PrevHigh", "PrevLow", "PrevClose", "P", "R1", "S1", "WeekHigh", "WeekLow", "OrHigh", "OrLow") }
    $list = if (& $has "Checklist") { @($raw.Checklist | ForEach-Object { [string]$_ } | Where-Object { $_ }) } else { Import-LazyPart "12k-IntradayTrade" "Intraday"; @(Get-DefaultChecklist | ForEach-Object { Tr $_ }) }
    # the unchanged default list follows the widget language
    Import-LazyPart "12k-IntradayTrade" "Intraday"
    $german = @(Get-DefaultChecklist)
    $english = @($german | ForEach-Object { [string]$script:EnText[$_] })
    if (($list -join "|") -eq ($german -join "|") -or ($list -join "|") -eq ($english -join "|")) { $list = @($german | ForEach-Object { Tr $_ }) }
    $fired = @{}
    if (& $has "Fired") { $today = (Get-Date).AddDays(-2).ToString("yyyy-MM-dd"); foreach ($k in @($raw.Fired)) { $p = ([string]$k).Split('|'); if ($p.Count -eq 3 -and [string]::CompareOrdinal($p[1], $today) -ge 0) { $fired[[string]$k] = $true } } }
    $script:IntraState = [PSCustomObject]@{
        Symbols = $syms; Active = [string](& $val "Active" ""); OpeningMinutes = [int](& $val "OpeningMinutes" 15)
        AlertKeys = $keys; AlertsOn = [bool](& $val "AlertsOn" $true); Sound = [bool](& $val "Sound" $true)
        FeeProfiles = @(Merge-FeeProfiles -Saved @(& $val "FeeProfiles" @()))
        RiskMode = [string](& $val "RiskMode" "Percent"); RiskValue = [double](& $val "RiskValue" 1.0); AccountSize = [double](& $val "AccountSize" 0.0)
        AccountCurrency = [string](& $val "AccountCurrency" "EUR"); MinRewardRisk = [double](& $val "MinRewardRisk" 2.0); DailyLossLimit = [double](& $val "DailyLossLimit" 0.0)
        Practice = [bool](& $val "Practice" $true); Instrument = [string](& $val "Instrument" "CFD")
        ProfileByType = @{}; Checklist = $list; Fired = $fired
        Marks = @(Get-IntraMarkList @(& $val "Marks" @())); RelVolThreshold = [double](& $val "RelVolThreshold" 2.0); LossNear = [bool](& $val "LossNear" $true)
        WeekCandle = (Get-IntraCandleMinutes (& $val "WeekCandle" 15))
    }
    if (& $has "ProfileByType") { foreach ($pp in $raw.ProfileByType.PSObject.Properties) { $script:IntraState.ProfileByType[$pp.Name] = [string]$pp.Value } }
    if (@(5, 15, 30) -notcontains $script:IntraState.OpeningMinutes) { $script:IntraState.OpeningMinutes = 15 }
    if ($syms -notcontains $script:IntraState.Active) { $script:IntraState.Active = if ($syms.Count) { $syms[0] } else { "" } }
    return $script:IntraState
}

function Save-IntraState {
    $s = Get-IntraState
    Save-JsonState -Path (Get-IntraPath "intraday.json") -Data ([PSCustomObject]@{
        Symbols = @($s.Symbols); Active = $s.Active; OpeningMinutes = $s.OpeningMinutes; AlertKeys = @($s.AlertKeys); AlertsOn = $s.AlertsOn; Sound = $s.Sound
        FeeProfiles = @($s.FeeProfiles); RiskMode = $s.RiskMode; RiskValue = $s.RiskValue; AccountSize = $s.AccountSize; AccountCurrency = $s.AccountCurrency
        MinRewardRisk = $s.MinRewardRisk; DailyLossLimit = $s.DailyLossLimit; Practice = $s.Practice; Instrument = $s.Instrument
        ProfileByType = [PSCustomObject]$s.ProfileByType; Checklist = @($s.Checklist); Fired = @($s.Fired.Keys)
        RelVolThreshold = $s.RelVolThreshold; LossNear = $s.LossNear; WeekCandle = $s.WeekCandle
        Marks = @($s.Marks | ForEach-Object { [PSCustomObject]@{ Id = $_.Id; Symbol = $_.Symbol; Type = $_.Type; Name = $_.Name; Price = $_.Price; Price2 = $(if ([double]::IsNaN($_.Price2)) { $null } else { $_.Price2 }); Ts1 = $_.Ts1; Ts2 = $_.Ts2; Text = $_.Text; Alert = $_.Alert } })
    })
}

function Get-IntraText {
    # German / English pair by the widget language
    param([string]$De, [string]$En)
    if ([string]$script:Config.Language -eq "EN") { return $En }
    return $De
}

function Format-IntraNumber {
    param([double]$Value, [string]$Format = "N2", [string]$Suffix = "")
    if ([double]::IsNaN($Value)) { return "-" }
    return $Value.ToString($Format) + $Suffix
}

function Format-IntraPct {
    param([double]$Value)
    if ([double]::IsNaN($Value)) { return "-" }
    return ("{0:+0.00;-0.00;0.00} %" -f $Value)
}

# ---- data -------------------------------------------------------------------------
# live: 5-minute bars of the day every 30 s; daily bars and a month of 5-minute bars (for relative volume) once an hour, one symbol at a time
function Get-IntraSlot {
    param([string]$Symbol)
    $c = $script:Intra
    if (-not $c.Data.ContainsKey($Symbol)) {
        $c.Data[$Symbol] = @{ Chart = $null; Daily = $null; History = $null; Levels = $null; Scan = $null; PrevPrice = [double]::NaN; PrevAt = [DateTime]::MinValue; SlowAt = [DateTime]::MinValue; Error = "" }
    }
    return $c.Data[$Symbol]
}

function Test-IntraBackoff {
    param($Box)
    if (-not $Box.RateLimited) { return $false }
    $script:BackoffLevel = [math]::Min(5, $script:BackoffLevel + 1)
    $wait = [math]::Min(300, 30 * [math]::Pow(2, $script:BackoffLevel - 1))
    $script:BackoffUntil = (Get-Date).AddSeconds($wait)
    Write-WidgetLog "Intraday: rate limited, pausing for $wait s" "WARN"
    return $true
}

function Start-IntraLiveFetch {
    $c = $script:Intra
    if ($null -eq $c -or $c.Offline -or $c.LiveBusy) { return }
    $s = Get-IntraState
    if (@($s.Symbols).Count -eq 0 -or (Get-Date) -lt $script:BackoffUntil) { return }
    $urls = @(); $fallbacks = @{}; $map = @{}
    foreach ($sym in $s.Symbols) {
        $u = Get-ChartUrl -Symbol $sym -Interval "5m" -Range "1d" -PrePost
        $f = Get-ChartUrl -Symbol $sym -Interval "5m" -Range "5d" -PrePost
        $urls += $u; $fallbacks[$u] = $f; $map[$sym] = @($u, $f)
    }
    $c.LiveBusy = $true; $c.LiveAt = Get-Date
    Start-FetchJob -Urls $urls -Fallbacks $fallbacks -MaxConcurrency 4 -Context @{ Map = $map } -OnComplete {
        param($Box, $Ctx)
        $c = $script:Intra
        if ($null -eq $c) { return }
        $c.LiveBusy = $false
        [void](Test-IntraBackoff $Box)
        foreach ($sym in @($Ctx.Map.Keys)) {
            $chart = $null
            foreach ($u in @($Ctx.Map[$sym][1], $Ctx.Map[$sym][0])) {
                if ($null -ne $chart -or $null -eq $Box.Results[$u]) { continue }
                try { $chart = ConvertFrom-IntradayChart -Json $Box.Results[$u] } catch { Write-WidgetLog "Intraday ${sym}: $($_.Exception.Message)" "WARN" }
            }
            Set-IntraChart -Symbol $sym -Chart $chart
        }
        $c.LastLive = Get-Date
        Update-IntraViews
    }
}

function Set-IntraChart {
    # a failed request keeps the older data; its age is shown
    param([string]$Symbol, $Chart)
    $slot = Get-IntraSlot $Symbol
    if ($null -eq $Chart) { $slot.Error = (Get-IntraText "keine neuen Daten" "no new data"); return }
    $slot.Error = ""; $slot.Chart = $Chart
    Update-IntraDerived -Symbol $Symbol -CheckAlerts
}

function Update-IntraDerived {
    param([string]$Symbol, [switch]$CheckAlerts)
    $slot = Get-IntraSlot $Symbol
    if ($null -eq $slot.Chart) { return }
    $s = Get-IntraState
    $slot.Levels = Get-IntradayLevels -Chart $slot.Chart -Daily $slot.Daily -OpeningMinutes $s.OpeningMinutes -NowSec ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $slot.Scan = Get-IntradayScan -Chart $slot.Chart -Levels $slot.Levels -History $slot.History
    if (-not $CheckAlerts) { return }
    $price = $slot.Scan.Price
    # compare only with a recent value: after sleep or a long gap nothing is reported
    if ($s.AlertsOn -and ((Get-Date) - $slot.PrevAt).TotalSeconds -le 300) {
        $keys = @($s.AlertKeys)
        if (-not $slot.Levels.OrComplete) { $keys = @($keys | Where-Object { $_ -ne "OrHigh" -and $_ -ne "OrLow" }) }
        $hits = @(Get-LevelCrossAlerts -Symbol $Symbol -SessionDate $slot.Levels.SessionDate -PrevPrice $slot.PrevPrice -Price $price -Values $slot.Levels.Values -EnabledKeys $keys -Fired $s.Fired)
        foreach ($h in $hits) { Send-IntraAlert $h }
        # v19.0: own marks and relative volume
        $nowSec = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $mhits = @(Get-IntraMarkCrossAlerts -Marks $s.Marks -Symbol $Symbol -SessionDate $slot.Levels.SessionDate -PrevPrice $slot.PrevPrice -Price $price -NowSec $nowSec -Fired $s.Fired)
        foreach ($h in $mhits) { Send-IntraAlert $h }
        $rv = Get-RelVolAlert -Symbol $Symbol -SessionDate $slot.Levels.SessionDate -RelVol $slot.Scan.RelVol -Threshold $s.RelVolThreshold -Fired $s.Fired
        if ($null -ne $rv) { Send-IntraAlert $rv }
        if ($hits.Count -gt 0 -or $mhits.Count -gt 0 -or $null -ne $rv) { Save-IntraState }
    }
    $slot.PrevPrice = $price; $slot.PrevAt = Get-Date
}

function Send-IntraAlert {
    param($Hit)
    $title = Get-IntraText "Kursmarke" "Price level"
    if ($Hit.Key -eq "RVOL") {
        $title = Get-IntraText "Relatives Volumen" "Relative volume"
        $msg = "{0}: {1} {2:N1}x ({3} {4:N1}x)" -f $Hit.Symbol, (Get-IntraText "relatives Volumen" "relative volume"), $Hit.RelVol, (Get-IntraText "Schwelle" "threshold"), $Hit.Threshold
    } else {
        $label = if ([string]$Hit.Key -like "M:*") { [string]$Hit.Name } else { $def = Get-IntradayLevelDefs | Where-Object { $_.Key -eq $Hit.Key } | Select-Object -First 1; Get-IntraText $def.De $def.En }
        $msg = "{0}: {1} {2:N2} {3} ({4} {5:N2})" -f $Hit.Symbol, $label, $Hit.Level,
            $(if ($Hit.Up) { Get-IntraText "von unten erreicht" "reached from below" } else { Get-IntraText "von oben erreicht" "reached from above" }), (Get-IntraText "Kurs" "price"), $Hit.Price
    }
    $kind = if ((Get-IntraState).Sound) { "Alert" } else { "Level" }
    [void](Send-WidgetNotification -Title $title -Message $msg -Kind $kind -AllowPush $false)
    Write-WidgetLog "Intraday level: $msg"
    if ($null -ne $script:Intra) {
        $script:Intra.AlertLines.Insert(0, ("{0:HH:mm:ss}  {1}" -f (Get-Date), $msg))
        while ($script:Intra.AlertLines.Count -gt 30) { $script:Intra.AlertLines.RemoveAt(30) }
    }
}

function Start-IntraSlowFetch {
    # at most one symbol per call: spreads the requests and the parsing work
    $c = $script:Intra
    if ($null -eq $c -or $c.Offline -or $c.SlowBusy -or (Get-Date) -lt $script:BackoffUntil) { return }
    $sym = @((Get-IntraState).Symbols | Where-Object { ((Get-Date) - (Get-IntraSlot $_).SlowAt).TotalMinutes -ge 60 }) | Select-Object -First 1
    if (-not $sym) { return }
    $ud = Get-ChartUrl -Symbol $sym -Interval "1d" -Range "3mo"
    $uh = Get-ChartUrl -Symbol $sym -Interval "5m" -Range "1mo"
    $c.SlowBusy = $true
    (Get-IntraSlot $sym).SlowAt = Get-Date
    Start-FetchJob -Urls @($ud, $uh) -MaxConcurrency 2 -Context @{ Sym = $sym; Daily = $ud; Hist = $uh } -OnComplete {
        param($Box, $Ctx)
        $c = $script:Intra
        if ($null -eq $c) { return }
        $c.SlowBusy = $false
        $slot = Get-IntraSlot $Ctx.Sym
        if (Test-IntraBackoff $Box) { $slot.SlowAt = [DateTime]::MinValue; return }
        try {
            $d = ConvertFrom-YahooOhlc -Json $Box.Results[$Ctx.Daily]
            if ($null -ne $d) { $slot.Daily = $d } else { $slot.SlowAt = (Get-Date).AddMinutes(-58) }   # try again in 2 minutes
            $h = ConvertFrom-IntradayChart -Json $Box.Results[$Ctx.Hist]
            if ($null -ne $h) { $slot.History = $h; Save-IntraArchive -Symbol $Ctx.Sym -Chart $h }
        } catch { Write-WidgetLog "Intraday history $($Ctx.Sym): $($_.Exception.Message)" "WARN" }
        Update-IntraDerived -Symbol $Ctx.Sym
        Update-IntraViews
    }
}

function Invoke-IntraTick {
    $c = $script:Intra
    if ($null -eq $c) { return }
    if (((Get-Date) - $c.LiveAt).TotalSeconds -ge 30) { Start-IntraLiveFetch }
    elseif ($c.LiveBusy -and ((Get-Date) - $c.LiveAt).TotalSeconds -ge 90) { $c.LiveBusy = $false }
    Start-IntraSlowFetch
    Start-IntraSwingFetch
    Update-IntraStatus
}

function Start-IntraSwingFetch {
    # 20.6: daily bars of the open swing trades, at most once an hour, for the daily-close check of stop and target
    $c = $script:Intra
    if ($null -eq $c -or $c.Offline -or $c.SwingBusy -or (Get-Date) -lt $script:BackoffUntil) { return }
    if ($null -ne $c.SwingAt -and ((Get-Date) - $c.SwingAt).TotalMinutes -lt 60) { return }
    $syms = @(Get-IntraJournal | Where-Object { [bool]$_.Swing -and $null -eq $_.Result -and $_.Instrument -ne "Option" } | ForEach-Object { [string]$_.Symbol } | Select-Object -Unique | Select-Object -First 20)
    $c.SwingAt = Get-Date
    if ($syms.Count -eq 0) { $c.SwingDaily = @{}; $c.SwingCutoff = @{}; return }
    $urls = @{}
    foreach ($sym in $syms) { $urls[$sym] = Get-ChartUrl -Symbol $sym -Interval "1d" -Range "1mo" }
    $c.SwingBusy = $true
    Start-FetchJob -Urls @($urls.Values) -MaxConcurrency 2 -Context @{ Urls = $urls } -OnComplete {
        param($Box, $Ctx)
        $c = $script:Intra
        if ($null -eq $c) { return }
        $c.SwingBusy = $false
        if (Test-IntraBackoff $Box) { $c.SwingAt = $null; return }
        $daily = @{}; $cut = @{}
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        foreach ($sym in @($Ctx.Urls.Keys)) {
            try {
                $json = $Box.Results[$Ctx.Urls[$sym]]
                $d = ConvertFrom-YahooOhlc -Json $json
                if ($null -eq $d) { continue }
                $r = Get-ChartResult $json
                $daily[$sym] = $d
                $cut[$sym] = Get-SwingCloseCutoff -Tp $(if ($null -ne $r) { Get-TradingPeriodInfo $r.meta } else { $null }) -NowSec $now
            } catch { Write-WidgetLog "Swing check ${sym}: $($_.Exception.Message)" "WARN" }
        }
        $c.SwingDaily = $daily; $c.SwingCutoff = $cut
        Update-IntraBanner
    }
}

function Get-IntraSwingHits {
    $c = $script:Intra
    if ($null -eq $c -or $null -eq $c.SwingDaily) { return @() }
    return @(Get-SwingCheck -Entries (Get-IntraJournal) -Daily $c.SwingDaily -Cutoff $c.SwingCutoff)
}

# ---- source test ----------------------------------------------------------------------
function Get-IntraSourceReport {
    # what the loaded data really contains, per symbol; run during market hours it shows the delay of each market
    $s = Get-IntraState
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $lines = @(("Intraday source test {0:yyyy-MM-dd HH:mm:ss} (local time), source: Yahoo chart data" -f (Get-Date)),
        "symbol | exchange | market | price age | bars today | pre-market bars | volume | daily bars | history days")
    foreach ($sym in $s.Symbols) {
        $slot = Get-IntraSlot $sym
        $ch = $slot.Chart
        if ($null -eq $ch) { $lines += "$sym | no data"; continue }
        $day = $slot.Levels.SessionDate
        $today = @($ch.Bars | Where-Object { $_.Date -eq $day })
        $state = "?"
        if ($null -ne $ch.Tp) { $ms = Get-MarketState -Tp $ch.Tp -NowSec $now; if ($null -ne $ms) { $state = [string]$ms.State } }
        $histDays = if ($null -ne $slot.History) { @($slot.History.Bars | ForEach-Object { $_.Date } | Select-Object -Unique).Count } else { 0 }
        $lines += "{0} | {1} | {2} | {3} | {4} | {5} | {6} | {7} | {8}" -f $sym, $ch.Exchange, $state, (Get-PriceAgeText -PriceTs $ch.PriceTs -NowSec $now -Language "EN"), $today.Count,
            @($today | Where-Object { $_.Sess -eq "PRE" }).Count, $(if (@($today | Where-Object { $_.Volume -gt 0 }).Count) { "yes" } else { "no" }),
            $(if ($null -ne $slot.Daily) { @($slot.Daily.Dates).Count } else { 0 }), $histDays
    }
    $lines += "price age during the regular session = delay of the source (plus up to 30 s refresh)."
    return $lines
}

function Save-IntraSourceReport {
    try {
        $path = Get-IntraPath "intraday-sources.log"
        $text = (@(Get-IntraSourceReport) -join "`r`n") + "`r`n`r`n"
        [IO.File]::AppendAllText($path, $text, (New-Object System.Text.UTF8Encoding($true)))
        Show-HelpTextDialog -Title (Get-IntraText "Quellentest" "Source test") -Text ($text + $path)
    } catch { Write-WidgetLog "Intraday source test: $($_.Exception.Message)" "WARN" }
}

# ---- chart -------------------------------------------------------------------------
function Write-IntraLabelQueue {
    # level labels are drawn after the candles, on a card-colored backing, so candles and grid lines do not cut through the text
    param($G, $Queue)
    $p = $script:Pal
    $back = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(205, $p.Card))
    foreach ($q in @($Queue)) {
        $tw = [int][math]::Ceiling($G.MeasureString([string]$q.Text, $fontUi).Width) + (S 2)
        $tw = [math]::Min($tw, [int]$q.W)
        $G.FillRectangle($back, [float]$q.X, [float]($q.Y + (S 1)), [float]$tw, [float]($q.H - (S 2)))
        Write-OvText $G ([string]$q.Text) $fontUi $q.Color ([int]$q.X) ([int]$q.Y) ([int]$q.W) ([int]$q.H)
    }
    $back.Dispose()
}

function Write-IntraChart {
    param($G, [int]$W, [int]$H, $Slot = $null)
    $c = $script:Intra
    $p = $script:Pal
    $G.Clear($p.Card)
    if ($null -eq $c) { return }
    # PowerShell variable names are case-insensitive: $Slot and $slot are one variable, so remember the parameter first
    $isReplay = ($null -ne $Slot)
    $slot = if ($isReplay) { $Slot } else { Get-IntraSlot (Get-IntraState).Active }
    # v20.0: week / month view (main window only; the replay always shows the day)
    if (-not $isReplay -and [string]$c.View -in @("Week", "Month")) { Write-IntraRangeChart -G $G -W $W -H $H -Slot $slot -View ([string]$c.View); return }
    if ($isReplay -and [string]$Slot.View -eq "Week") { Write-IntraRangeChart -G $G -W $W -H $H -Slot $slot -View "Week"; return }
    if ($null -eq $slot.Chart -or $null -eq $slot.Levels -or @($slot.Chart.Bars).Count -eq 0) {
        Write-OvText $G (Get-IntraText "Noch keine Daten" "No data yet") $fontUi $p.Muted 0 0 $W $H "Center"; return
    }
    $bars = @($slot.Chart.Bars | Where-Object { $_.Date -eq $slot.Levels.SessionDate })
    if ($bars.Count -eq 0) { return }
    $G.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $lo = [double]($bars | Measure-Object -Property Low -Minimum).Minimum
    $hi = [double]($bars | Measure-Object -Property High -Maximum).Maximum
    # levels near the day's range widen the scale; far ones would flatten the chart and are only in the table
    $span = [math]::Max($hi * 0.002, $hi - $lo)
    $shown = @()
    $lowEdge = $lo - $span * 0.6; $highEdge = $hi + $span * 0.6
    foreach ($d in Get-IntradayLevelDefs) {
        if ($d.Key -in @("Open", "DayHigh", "DayLow", "Vwap", "CurWeekHigh", "CurWeekLow", "MonthHigh", "MonthLow")) { continue }
        $v = [double]$slot.Levels.Values[$d.Key]
        if (-not [double]::IsNaN($v) -and $v -ge $lowEdge -and $v -le $highEdge) { $shown += [PSCustomObject]@{ Def = $d; Value = $v } }
    }
    foreach ($x in $shown) { if ($x.Value -lt $lo) { $lo = $x.Value }; if ($x.Value -gt $hi) { $hi = $x.Value } }
    $pad = [math]::Max($hi * 0.001, ($hi - $lo) * 0.06); $lo -= $pad; $hi += $pad
    $L = S 10; $R = $W - (S 62); $top = S 26; $bottom = $H - (S 24)
    if ($R - $L -lt 80 -or $bottom - $top -lt 60) { return }
    $slotW = ($R - $L) / [double][math]::Max(30, $bars.Count)
    $toY = { param([double]$v) [float]($bottom - ($bottom - $top) * (($v - $lo) / ($hi - $lo))) }
    $gridPen = New-Object System.Drawing.Pen($p.Grid, 1)
    foreach ($q in 0..4) {
        $v = $lo + ($hi - $lo) * $q / 4.0; $y = & $toY $v
        $G.DrawLine($gridPen, [float]$L, $y, [float]$R, $y)
        Write-OvText $G ("{0:N2}" -f $v) $fontUi $p.Muted ($R + (S 4)) ([int]$y - (S 9)) (S 58) (S 18)
    }
    $gridPen.Dispose()
    # level lines with labels; labels that would overlap alternate between three columns
    $lastY = @(-1000, -1000, -1000, -1000, -1000)
    $labelQueue = @()
    foreach ($x in @($shown | Sort-Object Value -Descending)) {
        $y = & $toY $x.Value
        $col = if ($x.Def.Key -like "Prev*") { $p.Warn } elseif ($x.Def.Key -like "Or*") { $p.Accent } else { $p.Muted }
        $pen = New-Object System.Drawing.Pen($col, 1); $pen.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash
        $G.DrawLine($pen, [float]$L, $y, [float]$R, $y); $pen.Dispose()
        $k = 0; while ($k -lt 4 -and ([int]$y - $lastY[$k]) -lt (S 15)) { $k++ }
        $lastY[$k] = [int]$y
        $labelQueue += [PSCustomObject]@{ Text = (Get-IntraText $x.Def.De $x.Def.En); Color = $col; X = ($L + (S 2) + $k * (S 128)); Y = ([int]$y - (S 15)); W = (S 126); H = (S 15) }
    }
    # v19.0: own marks (line, zone, trend line, note) of the shown symbol
    $stM = Get-IntraState
    foreach ($mk in @($stM.Marks | Where-Object { $_.Symbol -eq $stM.Active })) {
        $nm = if ($mk.Name) { $mk.Name } else { Get-IntraMarkTypeText $mk.Type }
        switch ($mk.Type) {
            "Zone" {
                $y1 = [math]::Max($top, [math]::Min($bottom, (& $toY $mk.Price2))); $y2 = [math]::Max($top, [math]::Min($bottom, (& $toY $mk.Price)))
                if ($y2 -gt $y1) { $zb = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(45, $p.Accent)); $G.FillRectangle($zb, [float]$L, [float]$y1, [float]($R - $L), [float]($y2 - $y1)); $zb.Dispose() }
                Write-OvText $G $nm $fontUi $p.Accent ($L + (S 2)) ([int]$y1) (S 200) (S 15)
            }
            "Trend" {
                $bFirst = $bars[0]; $bLast = $bars[$bars.Count - 1]
                $pa = Get-IntraMarkPrice -Mark $mk -AtSec ([long]($bFirst.Ts / 1000)); $pb = Get-IntraMarkPrice -Mark $mk -AtSec ([long]($bLast.Ts / 1000))
                if (-not [double]::IsNaN($pa) -and -not [double]::IsNaN($pb)) {
                    $tp = New-Object System.Drawing.Pen($p.Accent, [single](S 2))
                    $G.DrawLine($tp, [float]($L + $slotW * 0.5), [float][math]::Max($top - 40, [math]::Min($bottom + 40, (& $toY $pa))), [float]($L + $slotW * ($bars.Count - 0.5)), [float][math]::Max($top - 40, [math]::Min($bottom + 40, (& $toY $pb)))); $tp.Dispose()
                    Write-OvText $G $nm $fontUi $p.Accent ($L + (S 2)) ([int][math]::Max($top, [math]::Min($bottom - (S 15), (& $toY $pa))) - (S 15)) (S 200) (S 15)
                }
            }
            default {
                if ($mk.Price -lt $lo -or $mk.Price -gt $hi) { continue }
                $yy = & $toY $mk.Price
                $mp = New-Object System.Drawing.Pen($p.Accent, 1); if ($mk.Type -eq "Note") { $mp.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dot }
                $G.DrawLine($mp, [float]$L, $yy, [float]$R, $yy); $mp.Dispose()
                $lbl = if ($mk.Type -eq "Note" -and $mk.Text) { $mk.Text } else { $nm }
                Write-OvText $G $lbl $fontUi $p.Accent ($L + (S 2)) ([int]$yy - (S 15)) (S 300) (S 15)
            }
        }
    }
    # v19.0: extra lines of the replay (open practice trade)
    foreach ($ov in @($slot.Overlay)) {
        if ($null -eq $ov -or $ov.Price -lt $lo -or $ov.Price -gt $hi) { continue }
        $oy = & $toY $ov.Price
        $op2 = New-Object System.Drawing.Pen($p.Warn, [single](S 1.5)); $op2.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash
        $G.DrawLine($op2, [float]$L, $oy, [float]$R, $oy); $op2.Dispose()
        Write-OvText $G ([string]$ov.Label) $fontUiBold $p.Warn ($R - (S 260)) ([int]$oy - (S 16)) (S 256) (S 15) "Right"
    }
    $gb = New-Object System.Drawing.SolidBrush($colGreen); $rb = New-Object System.Drawing.SolidBrush($colRed)
    $dimG = New-Object System.Drawing.SolidBrush((Get-MixColor -A $colGreen -B $p.Card -T 0.45)); $dimR = New-Object System.Drawing.SolidBrush((Get-MixColor -A $colRed -B $p.Card -T 0.45))
    $bw = [float][math]::Max(1.0, $slotW * 0.65)
    for ($i = 0; $i -lt $bars.Count; $i++) {
        $b = $bars[$i]
        $up = ($b.Close -ge $b.Open)
        $br = if ($b.Ext) { if ($up) { $dimG } else { $dimR } } else { if ($up) { $gb } else { $rb } }
        $cx = [float]($L + $slotW * ($i + 0.5))
        $wick = New-Object System.Drawing.Pen($br, 1)
        $G.DrawLine($wick, $cx, (& $toY $b.High), $cx, (& $toY $b.Low)); $wick.Dispose()
        $y1 = & $toY ([math]::Max($b.Open, $b.Close)); $y2 = & $toY ([math]::Min($b.Open, $b.Close))
        $G.FillRectangle($br, [float]($cx - $bw / 2), $y1, $bw, [float][math]::Max(1.0, $y2 - $y1))
    }
    $gb.Dispose(); $rb.Dispose(); $dimG.Dispose(); $dimR.Dispose()
    # VWAP over the regular bars
    $reg = @($bars | Where-Object { $_.Sess -eq "R" })
    if ($reg.Count -gt 1) {
        $vw = @(Compute-Vwap -Series $reg -GmtOffsetSec ([int]$slot.Chart.GmtOffset))
        $pts = New-Object System.Collections.Generic.List[System.Drawing.PointF]
        $j = 0
        for ($i = 0; $i -lt $bars.Count; $i++) {
            if ($bars[$i].Sess -ne "R") { continue }
            if (-not [double]::IsNaN($vw[$j])) { $pts.Add((New-Object System.Drawing.PointF([float]($L + $slotW * ($i + 0.5)), (& $toY $vw[$j])))) }
            $j++
        }
        if ($pts.Count -gt 1) {
            $pen = New-Object System.Drawing.Pen($p.Text, [single](S 2)); $G.DrawLines($pen, $pts.ToArray()); $pen.Dispose()
            Write-OvText $G "VWAP" $fontUiBold $p.Text ([int]$pts[$pts.Count - 1].X - (S 40)) ([int]$pts[$pts.Count - 1].Y + (S 2)) (S 48) (S 16) "Right"
        }
    }
    Write-IntraLabelQueue -G $G -Queue $labelQueue
    $every = [math]::Max(1, [int][math]::Ceiling((S 56) / $slotW))
    for ($i = 0; $i -lt $bars.Count; $i += $every) {
        $tod = [int]$bars[$i].Tod
        Write-OvText $G ("{0:00}:{1:00}" -f [int][math]::Floor($tod / 3600), [int][math]::Floor(($tod % 3600) / 60)) $fontUi $p.Muted ([int]($L + $slotW * $i)) ($bottom + (S 3)) (S 52) (S 18)
    }
    Write-OvText $G ("{0}  {1}  {2}  ({3})" -f (Get-IntraState).Active, (Format-IsoDateDe $slot.Levels.SessionDate), $slot.Chart.Currency, (Get-IntraText "Zeiten: Börsenzeit, blass = außerhalb Haupthandel" "times: exchange time, faded = outside regular session")) $fontUiBold $p.Text $L (S 4) ($W - 2 * $L) (S 20)
}

# ---- v20.0: week / month chart --------------------------------------------------------
function Write-IntraRangeChart {
    param($G, [int]$W, [int]$H, $Slot, [string]$View)
    $p = $script:Pal
    $pv = $null
    if ($null -ne $Slot.Levels) { $pv = Get-IntraPeriodView -Chart $Slot.Chart -History $Slot.History -Daily $Slot.Daily -View $View -SessionDate ([string]$Slot.Levels.SessionDate) -CandleMinutes $(if ($null -ne $Slot.CandleMinutes) { [int]$Slot.CandleMinutes } else { [int](Get-IntraState).WeekCandle }) }
    if ($null -eq $pv -or @($pv.Bars).Count -eq 0) {
        Write-OvText $G (Get-IntraText "Für diesen Zeitraum fehlen noch Daten (werden stündlich nachgeladen)" "Data for this period is still loading (refreshed hourly)") $fontUi $p.Muted 0 0 $W $H "Center"; return
    }
    $bars = @($pv.Bars)
    $G.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $lo = [double]($bars | Measure-Object -Property Low -Minimum).Minimum
    $hi = [double]($bars | Measure-Object -Property High -Maximum).Maximum
    $span = [math]::Max($hi * 0.002, $hi - $lo)
    $shown = @()
    foreach ($lv in @($pv.Levels)) { if ($lv.Value -ge ($lo - $span * 0.25) -and $lv.Value -le ($hi + $span * 0.25)) { $shown += $lv } }
    foreach ($x in $shown) { if ($x.Value -lt $lo) { $lo = $x.Value }; if ($x.Value -gt $hi) { $hi = $x.Value } }
    $pad = [math]::Max($hi * 0.001, ($hi - $lo) * 0.06); $lo -= $pad; $hi += $pad
    $L = S 10; $R = $W - (S 62); $top = S 26; $bottom = $H - (S 24)
    if ($R - $L -lt 80 -or $bottom - $top -lt 60) { return }
    $slotW = ($R - $L) / [double][math]::Max(30, $bars.Count)
    $toY = { param([double]$v) [float]($bottom - ($bottom - $top) * (($v - $lo) / ($hi - $lo))) }
    $gridPen = New-Object System.Drawing.Pen($p.Grid, 1)
    foreach ($q in 0..4) {
        $v = $lo + ($hi - $lo) * $q / 4.0; $y = & $toY $v
        $G.DrawLine($gridPen, [float]$L, $y, [float]$R, $y)
        Write-OvText $G ("{0:N2}" -f $v) $fontUi $p.Muted ($R + (S 4)) ([int]$y - (S 9)) (S 58) (S 18)
    }
    $gridPen.Dispose()
    $lastY = @(-1000, -1000, -1000, -1000, -1000)
    $labelQueue = @()
    foreach ($x in @($shown | Sort-Object Value -Descending)) {
        $y = & $toY $x.Value
        $col = if ($x.Key -like "Prev*") { $p.Warn } else { $p.Muted }
        $pen = New-Object System.Drawing.Pen($col, 1); $pen.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash
        $G.DrawLine($pen, [float]$L, $y, [float]$R, $y); $pen.Dispose()
        $k = 0; while ($k -lt 4 -and ([int]$y - $lastY[$k]) -lt (S 15)) { $k++ }
        $lastY[$k] = [int]$y
        $labelQueue += [PSCustomObject]@{ Text = (Get-IntraText $x.De $x.En); Color = $col; X = ($L + (S 2) + $k * (S 128)); Y = ([int]$y - (S 15)); W = (S 126); H = (S 15) }
    }
    # own marks: lines, notes and zones apply to every period (trend lines belong to the day chart)
    $stM = Get-IntraState
    $symR = if ($Slot.Symbol) { [string]$Slot.Symbol } else { [string]$stM.Active }
    foreach ($mk in @($stM.Marks | Where-Object { $_.Symbol -eq $symR })) {
        $nm = if ($mk.Name) { $mk.Name } else { Get-IntraMarkTypeText $mk.Type }
        if ($mk.Type -eq "Trend") {
            $pa = Get-IntraMarkPrice -Mark $mk -AtSec ([long]($bars[0].Ts / 1000)); $pb = Get-IntraMarkPrice -Mark $mk -AtSec ([long]($bars[$bars.Count - 1].Ts / 1000))
            if (-not [double]::IsNaN($pa) -and -not [double]::IsNaN($pb)) {
                $tp = New-Object System.Drawing.Pen($p.Accent, [single](S 2))
                $G.DrawLine($tp, [float]($L + $slotW * 0.5), [float][math]::Max($top - 40, [math]::Min($bottom + 40, (& $toY $pa))), [float]($L + $slotW * ($bars.Count - 0.5)), [float][math]::Max($top - 40, [math]::Min($bottom + 40, (& $toY $pb))))
                $tp.Dispose()
                $labelQueue += [PSCustomObject]@{ Text = $nm; Color = $p.Accent; X = ($L + (S 2)); Y = ([int][math]::Max($top, [math]::Min($bottom - (S 15), (& $toY $pa))) - (S 15)); W = (S 200); H = (S 15) }
            }
        } elseif ($mk.Type -eq "Zone") {
            $y1 = [math]::Max($top, [math]::Min($bottom, (& $toY $mk.Price2))); $y2 = [math]::Max($top, [math]::Min($bottom, (& $toY $mk.Price)))
            if ($y2 -gt $y1) { $zb = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(45, $p.Accent)); $G.FillRectangle($zb, [float]$L, [float]$y1, [float]($R - $L), [float]($y2 - $y1)); $zb.Dispose() }
            Write-OvText $G $nm $fontUi $p.Accent ($L + (S 2)) ([int]$y1) (S 200) (S 15)
        } elseif ($mk.Price -ge $lo -and $mk.Price -le $hi) {
            $yy = & $toY $mk.Price
            $mp = New-Object System.Drawing.Pen($p.Accent, 1); if ($mk.Type -eq "Note") { $mp.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dot }
            $G.DrawLine($mp, [float]$L, $yy, [float]$R, $yy); $mp.Dispose()
            $lbl = if ($mk.Type -eq "Note" -and $mk.Text) { $mk.Text } else { $nm }
            Write-OvText $G $lbl $fontUi $p.Accent ($L + (S 2)) ([int]$yy - (S 15)) (S 300) (S 15)
        }
    }
    foreach ($ov in @($Slot.Overlay)) {
        if ($null -eq $ov -or $ov.Price -lt $lo -or $ov.Price -gt $hi) { continue }
        $oy = & $toY $ov.Price
        $op2 = New-Object System.Drawing.Pen($p.Warn, [single](S 1.5)); $op2.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash
        $G.DrawLine($op2, [float]$L, $oy, [float]$R, $oy); $op2.Dispose()
        $labelQueue += [PSCustomObject]@{ Text = [string]$ov.Label; Color = $p.Warn; X = ($R - (S 130)); Y = ([int]$oy - (S 15)); W = (S 128); H = (S 15) }
    }
    # 20.1.1: dates of earnings and dividends as dotted vertical lines
    $evMarks = @(Get-IntraEventMarkers -Events $script:Events -Symbol $symR -FromDate ([string]$bars[0].Date) -ToDate ([string]$bars[$bars.Count - 1].Date) -UpcomingDays $(if ($Slot.Symbol) { 0 } else { 14 }))   # not in the replay
    $upY = $top + (S 2)
    foreach ($em in $evMarks) {
        if ($em.Upcoming) {
            # 20.3.1: coming dates (next 14 days) as a note at the right edge
            $dtx = [DateTime]::ParseExact($em.Date, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
            $labelQueue += [PSCustomObject]@{ Text = ("{0} {1}" -f (Get-IntraText $em.De $em.En), $dtx.ToString("dd.MM.")); Color = $p.Warn; X = ($R - (S 130)); Y = $upY; W = (S 128); H = (S 15) }
            $upY += S 16
            continue
        }
        $ix = -1; for ($i = 0; $i -lt $bars.Count; $i++) { if ([string]$bars[$i].Date -eq $em.Date) { $ix = $i; break } }
        if ($ix -lt 0) { continue }
        $evx = [float]($L + $slotW * $ix)
        $evp = New-Object System.Drawing.Pen($p.Warn, 1); $evp.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dot
        $G.DrawLine($evp, $evx, [float]$top, $evx, [float]$bottom); $evp.Dispose()
        $labelQueue += [PSCustomObject]@{ Text = (Get-IntraText $em.De $em.En); Color = $p.Warn; X = [int]$evx + (S 3); Y = ($top + (S 2)); W = (S 90); H = (S 15) }
    }
    $gb = New-Object System.Drawing.SolidBrush($colGreen); $rb = New-Object System.Drawing.SolidBrush($colRed)
    $bw = [float][math]::Max(1.0, $slotW * 0.65)
    $sepPen = New-Object System.Drawing.Pen($p.Grid, 1); $sepPen.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dot
    $prevDate = ""
    $every = [math]::Max(1, [int][math]::Ceiling((S 56) / $slotW))
    for ($i = 0; $i -lt $bars.Count; $i++) {
        $b = $bars[$i]
        $br = if ($b.Close -ge $b.Open) { $gb } else { $rb }
        $cx = [float]($L + $slotW * ($i + 0.5))
        $wick = New-Object System.Drawing.Pen($br, 1)
        $G.DrawLine($wick, $cx, (& $toY $b.High), $cx, (& $toY $b.Low)); $wick.Dispose()
        $y1 = & $toY ([math]::Max($b.Open, $b.Close)); $y2 = & $toY ([math]::Min($b.Open, $b.Close))
        $G.FillRectangle($br, [float]($cx - $bw / 2), $y1, $bw, [float][math]::Max(1.0, $y2 - $y1))
        $newDay = ([string]$b.Date -ne $prevDate)
        if ($View -eq "Week" -and $newDay -and $i -gt 0) { $G.DrawLine($sepPen, [float]($L + $slotW * $i), [float]$top, [float]($L + $slotW * $i), [float]$bottom) }
        if (($View -eq "Week" -and $newDay) -or ($View -eq "Month" -and ($i % [math]::Max(1, $every) -eq 0))) {
            $dt = [DateTime]::ParseExact(([string]$b.Date).Substring(0, 10), "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
            Write-OvText $G ($dt.ToString("dd.MM.")) $fontUi $p.Muted ([int]($L + $slotW * $i)) ($bottom + (S 3)) (S 52) (S 18)
        }
        $prevDate = [string]$b.Date
    }
    $sepPen.Dispose(); $gb.Dispose(); $rb.Dispose()
    Write-IntraLabelQueue -G $G -Queue $labelQueue
    $ttl = if ($View -eq "Week") { (Get-IntraText "Woche (5 Handelstage, {0}, nur reguläre Zeit)" "Week (5 sessions, {0}, regular hours only)") -f (Get-IntraCandleText ([int]$pv.CandleMinutes)) } else { Get-IntraText "Monat (Tageskerzen)" "Month (daily bars)" }
    Write-OvText $G ("{0}  {1}  ({2})" -f (Get-IntraState).Active, $Slot.Chart.Currency, $ttl) $fontUi $p.Muted $L (S 4) ($R - $L) (S 18)
}

# ---- views -------------------------------------------------------------------------
function Update-IntraStatus {
    $c = $script:Intra
    if ($null -eq $c) { return }
    $s = Get-IntraState
    $slot = if ($s.Active) { Get-IntraSlot $s.Active } else { $null }
    $parts = @()
    if ($null -ne $slot -and $null -ne $slot.Chart) {
        $parts += "{0}: {1} {2} {3}" -f $s.Active, (Get-IntraText "Quelle Yahoo, Kursalter" "source Yahoo, price age"), (Get-PriceAgeText -PriceTs $slot.Chart.PriceTs -NowSec ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) -Language ([string]$script:Config.Language)), $slot.Error
    }
    if ((Get-Date) -lt $script:BackoffUntil) { $parts += (Get-IntraText "Abruf pausiert bis {0:HH:mm:ss} (zu viele Anfragen)" "paused until {0:HH:mm:ss} (too many requests)") -f $script:BackoffUntil }
    elseif ($c.LiveBusy) { $parts += (Get-IntraText "lädt ..." "loading ...") }
    elseif ($c.LastLive -gt [DateTime]::MinValue) { $parts += "{0} {1:HH:mm:ss}" -f (Get-IntraText "zuletzt abgerufen" "last fetched"), $c.LastLive }
    $parts += (Get-IntraText "Kurse des Basiswerts, nicht die CFD-Kurse deines Brokers" "underlying prices, not your broker's CFD quotes")
    $c.Status.Text = ($parts -join "   ·   ")
}

function Update-IntraLayout {
    # 20.2: the pages start below the banner only while it is shown, so no empty strip stays above them
    $c = $script:Intra
    if ($null -eq $c -or $null -eq $c.PageTop) { return }
    $top = [int]$c.PageTop
    if ($c.Banner.Visible) { $top += (UiPx BannerH) + (UiPx Gap) }
    $h = $c.Form.ClientSize.Height - $top - [int]$c.PageBottom
    foreach ($pg in @($c.Pages.Values)) { $pg.SetBounds($pg.Left, $top, $pg.Width, [math]::Max((S 100), $h)) }
}

function Update-IntraBanner {
    $c = $script:Intra
    if ($null -eq $c) { return }
    $s = Get-IntraState
    $day = Get-JournalDayResult -Entries (Get-IntraJournal) -Date (Get-Date).ToString("yyyy-MM-dd") -Practice $s.Practice -AccountCurrency $s.AccountCurrency
    $st = Get-DailyLossState -DayResult $day -Limit $s.DailyLossLimit
    if ($st -eq "Near" -and -not $s.LossNear) { $st = "" }
    # 20.6: open swing trades whose last daily close reached the stop or the target
    $hits = @(Get-IntraSwingHits)
    $show = ($st -ne "" -or $hits.Count -gt 0)
    if ($c.Banner.Visible -ne $show) { $c.Banner.Visible = $show; Update-IntraLayout }
    if (-not $show) { return }
    $parts = @()
    if ($st -ne "") {
        $mode = if ($s.Practice) { Get-IntraText "Übung" "practice" } else { Get-IntraText "echt" "real" }
        if ($st -eq "Near") { $parts += (Get-IntraText "Tagesverlustlimit nähert sich ({0}): heute {1:N2} {2}, Limit {3:N2}. Nur ein Hinweis, nichts wird gesperrt." "Daily loss limit nearing ({0}): today {1:N2} {2}, limit {3:N2}. A warning only, nothing is blocked.") -f $mode, $day, $s.AccountCurrency, $s.DailyLossLimit }
        else { $parts += (Get-IntraText "Tagesverlustlimit erreicht ({0}): heute {1:N2} {2}, Limit {3:N2}. Nur ein Hinweis, nichts wird gesperrt." "Daily loss limit reached ({0}): today {1:N2} {2}, limit {3:N2}. A warning only, nothing is blocked.") -f $mode, $day, $s.AccountCurrency, $s.DailyLossLimit }
    }
    if ($hits.Count -gt 0) {
        $items = @($hits | Select-Object -First 3 | ForEach-Object {
                $what = if ($_.Kind -eq "Stop") { "Stop" } else { Get-IntraText "Ziel" "target" }
                "{0}{1} {2} {3:0.####} ({4} {5:0.####}, {6})" -f $_.Symbol, $(if ($_.Practice) { Get-IntraText " (Übung)" " (practice)" } else { "" }), (Get-IntraText "Schluss" "close"), $_.Close, $what, $_.Level, (Format-IsoDateDe $_.Date) })
        $more = if ($hits.Count -gt 3) { (Get-IntraText " und {0} weitere" " and {0} more") -f ($hits.Count - 3) } else { "" }
        $parts += (Get-IntraText "Swing: Schlusskurs erreicht Stop oder Ziel: {0}{1}. Bitte im Journal prüfen." "Swing: daily close reached stop or target: {0}{1}. Please check the journal.") -f ($items -join "; "), $more
    }
    Set-UiBanner -Label $c.Banner -Kind $(if ($st -eq "Reached") { "Danger" } else { "Warn" })
    $c.Banner.Text = $parts -join "   |   "
}

function Get-IntraMarkTypeText {
    param([string]$Type)
    switch ($Type) { "Line" { return (Get-IntraText "Linie" "Line") } "Zone" { return "Zone" } "Trend" { return (Get-IntraText "Trendlinie" "Trend line") } default { return (Get-IntraText "Notiz" "Note") } }
}

function Update-IntraLevelGrid {
    $c = $script:Intra
    if ($null -eq $c) { return }
    $s = Get-IntraState
    $slot = if ($s.Active) { Get-IntraSlot $s.Active } else { $null }
    $c.Filling = $true
    try {
        $g = $c.LevelGrid
        $defs = @(Get-IntradayLevelDefs)
        $marks = @($s.Marks | Where-Object { $_.Symbol -eq $s.Active })
        $want = (@($defs | ForEach-Object { $_.Key }) + @($marks | ForEach-Object { "M:" + $_.Id })) -join ","
        $have = (@($g.Rows | ForEach-Object { [string]$_.Tag }) -join ",")
        if ($want -ne $have) {
            $g.Rows.Clear()
            foreach ($d in $defs) {
                $i = $g.Rows.Add(); $g.Rows[$i].Tag = $d.Key
                $g.Rows[$i].Cells["Name"].Value = Get-IntraText $d.De $d.En
                $g.Rows[$i].Cells["Name"].ToolTipText = Get-IntraTip ("Level" + $d.Key)   # 20.4
                if (-not $d.CanAlert) { $g.Rows[$i].Cells["Alert"].ReadOnly = $true }
            }
            foreach ($mk in $marks) {
                $i = $g.Rows.Add(); $g.Rows[$i].Tag = "M:" + $mk.Id
                $g.Rows[$i].Cells["Name"].Value = ("{0}: {1}" -f (Get-IntraMarkTypeText $mk.Type), $(if ($mk.Name) { $mk.Name } elseif ($mk.Text) { $mk.Text } else { "-" }))
                if ($mk.Type -eq "Note") { $g.Rows[$i].Cells["Alert"].ReadOnly = $true }
                $g.Rows[$i].Cells["Name"].ToolTipText = Get-IntraTip "LevelOwn"
            }
        }
        $price = if ($null -ne $slot -and $null -ne $slot.Scan) { $slot.Scan.Price } else { [double]::NaN }
        $nowSec = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        foreach ($row in $g.Rows) {
            $key = [string]$row.Tag
            if ($key -like "M:*") {
                $mk = @($marks | Where-Object { "M:" + $_.Id -eq $key }) | Select-Object -First 1
                if ($null -eq $mk) { continue }
                $v = if ($mk.Type -eq "Trend") { Get-IntraMarkPrice -Mark $mk -AtSec $nowSec } else { [double]$mk.Price }
                $row.Cells["Alert"].Value = [bool]$mk.Alert
                $row.Cells["Level"].Value = if ($mk.Type -eq "Zone") { "{0:N2} - {1:N2}" -f $mk.Price, $mk.Price2 } else { Format-IntraNumber $v }
                $row.Cells["Dist"].Value = if (-not [double]::IsNaN($v) -and -not [double]::IsNaN($price) -and $price -gt 0) { Format-IntraPct (($v / $price - 1.0) * 100.0) } else { "-" }
                continue
            }
            $v = if ($null -ne $slot -and $null -ne $slot.Levels) { [double]$slot.Levels.Values[$key] } else { [double]::NaN }
            $row.Cells["Alert"].Value = ($s.AlertKeys -contains $key)
            $txt = Format-IntraNumber $v
            if ($key -like "Or*" -and -not [double]::IsNaN($v) -and -not $slot.Levels.OrComplete) { $txt += " " + (Get-IntraText "(läuft)" "(forming)") }
            $row.Cells["Level"].Value = $txt
            $row.Cells["Dist"].Value = if (-not [double]::IsNaN($v) -and -not [double]::IsNaN($price) -and $price -gt 0) { Format-IntraPct (($v / $price - 1.0) * 100.0) } else { "-" }
        }
    } finally { $c.Filling = $false }
}

function Update-IntraScanGrid {
    $c = $script:Intra
    if ($null -eq $c) { return }
    $s = Get-IntraState
    $g = $c.ScanGrid
    $c.Filling = $true
    try {
        $g.Rows.Clear()
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        foreach ($sym in $s.Symbols) {
            $slot = Get-IntraSlot $sym
            $sc = $slot.Scan
            $i = $g.Rows.Add(); $r = $g.Rows[$i]
            $r.Cells["Symbol"].Value = $sym
            if ($null -eq $sc) { $r.Cells["Age"].Value = $(if ($slot.Error) { $slot.Error } else { "..." }); continue }
            $r.Cells["Price"].Value = Format-IntraNumber $sc.Price
            $r.Cells["Change"].Value = Format-IntraPct $sc.ChangePct
            $r.Cells["Gap"].Value = Format-IntraPct $sc.GapPct
            $r.Cells["RelVol"].Value = Format-IntraNumber $sc.RelVol "0.00" "x"
            $r.Cells["VwapDist"].Value = Format-IntraPct $sc.VwapDistPct
            $r.Cells["Age"].Value = Get-PriceAgeText -PriceTs $slot.Chart.PriceTs -NowSec $now -Language ([string]$script:Config.Language)
            foreach ($pair in @(@("Change", $sc.ChangePct), @("Gap", $sc.GapPct), @("VwapDist", $sc.VwapDistPct))) {
                if (-not [double]::IsNaN([double]$pair[1])) { $r.Cells[$pair[0]].Style.ForeColor = if ([double]$pair[1] -ge 0) { $colGreen } else { $colRed } }
            }
        }
        $g.ClearSelection()
    } finally { $c.Filling = $false }
    $c.AlertList.BeginUpdate(); $c.AlertList.Items.Clear()
    foreach ($ln in $c.AlertLines) { [void]$c.AlertList.Items.Add($ln) }
    $c.AlertList.EndUpdate()
}

function Update-IntraViews {
    $c = $script:Intra
    if ($null -eq $c) { return }
    if ($c.Page -eq "Levels") { Update-IntraLevelGrid; $c.Chart.Invalidate() }
    elseif ($c.Page -eq "Scan") { Update-IntraScanGrid }
    Update-IntraBanner
    Update-IntraStatus
}

function Update-IntraSymbolList {
    $c = $script:Intra
    $s = Get-IntraState
    $c.Filling = $true
    try {
        $c.SymbolList.Items.Clear()
        foreach ($sym in $s.Symbols) { [void]$c.SymbolList.Items.Add($sym) }
        if ($s.Active) { $c.SymbolList.SelectedItem = $s.Active }
    } finally { $c.Filling = $false }
}

function Add-IntraSymbols {
    param([string]$Text)
    $s = Get-IntraState
    $new = @(Get-IntradaySymbolList (@($s.Symbols) + @($Text)))
    $asked = @(Get-IntradaySymbolList @($Text))
    if (@($asked | Where-Object { $new -notcontains $_ }).Count -gt 0) { Set-TransientStatus (Get-IntraText "Höchstens 10 Werte in der Intraday-Liste" "At most 10 symbols in the intraday list") 5 }
    $s.Symbols = $new
    if ($asked.Count -gt 0 -and $new -contains $asked[0]) { $s.Active = $asked[0] }
    Save-IntraState
    Update-IntraSymbolList
    $script:Intra.LiveAt = [DateTime]::MinValue
    Update-IntraViews
}

function Remove-IntraSymbol {
    $s = Get-IntraState
    if (-not $s.Active) { return }
    $gone = $s.Active
    $s.Symbols = @($s.Symbols | Where-Object { $_ -ne $gone })
    $s.Active = if ($s.Symbols.Count) { $s.Symbols[0] } else { "" }
    $script:Intra.Data.Remove($gone)
    Save-IntraState
    Update-IntraSymbolList
    Update-IntraViews
}

function Set-IntraView {
    param([string]$View)
    $c = $script:Intra
    if ($null -eq $c) { return }
    $c.View = $View
    foreach ($b in @($c.ViewBtns)) { Set-UiButtonRole -Btn $b -Role $(if ([string]$b.Tag -eq $View) { "SegmentActive" } else { "Segment" }) }
    Update-IntraCandleButtons
    if ($null -ne $c.Chart) { $c.Chart.Invalidate() }
}

function Get-IntraCandleText {
    param([int]$Minutes)
    if ($Minutes -ge 60) { return (Get-IntraText "1-Std-Kerzen" "1-hour bars") }
    return ((Get-IntraText "{0}-Min-Kerzen" "{0}-minute bars") -f $Minutes)
}

function Update-IntraCandleButtons {
    # 20.3: the candle size only matters for the week chart
    $c = $script:Intra
    if ($null -eq $c -or $null -eq $c.CandleBtns) { return }
    $show = ([string]$c.Page -eq "Levels" -and [string]$c.View -eq "Week")
    $cur = [int](Get-IntraState).WeekCandle
    foreach ($b in @($c.CandleBtns)) {
        $b.Visible = $show
        Set-UiButtonRole -Btn $b -Role $(if ([int]$b.Tag -eq $cur) { "SegmentActive" } else { "Segment" })
    }
}

function Set-IntraWeekCandle {
    param([int]$Minutes)
    $s = Get-IntraState
    $s.WeekCandle = Get-IntraCandleMinutes $Minutes
    Save-IntraState
    Update-IntraCandleButtons
    if ($null -ne $script:Intra -and $null -ne $script:Intra.Chart) { $script:Intra.Chart.Invalidate() }
    if ($null -ne $script:IntraReplay -and $null -ne $script:IntraReplay.Panel) { $script:IntraReplay.Panel.Invalidate() }
}

function Get-IntraPageKeyIndex {
    # 20.7: 0-4 for the keys 1-5 (top row or number pad), else -1
    param([int]$KeyCode)
    foreach ($base in @([int][System.Windows.Forms.Keys]::D1, [int][System.Windows.Forms.Keys]::NumPad1)) { if ($KeyCode -ge $base -and $KeyCode -lt $base + 5) { return ($KeyCode - $base) } }
    return -1
}

function Set-IntraPage {
    param([string]$Page)
    $c = $script:Intra
    $c.Page = $Page
    foreach ($k in @($c.Pages.Keys)) { $c.Pages[$k].Visible = ($k -eq $Page) }
    foreach ($vb in @($c.ViewBtns)) { $vb.Visible = ($Page -eq "Levels") }   # the period only matters for the chart page
    Update-IntraCandleButtons
    foreach ($b in $c.Tabs) { Set-UiButtonRole -Btn $b -Role $(if ([string]$b.Tag -eq $Page) { "TabActive" } else { "Tab" }) }
    if ($Page -eq "Calc") { Sync-IntraCalcSymbol; Update-IntraCalc }   # 20.7: follows the symbol chosen under Marken
    elseif ($Page -eq "Journal") { Update-IntraJournalView }
    elseif ($Page -eq "Learn") { $c.LearnGrid.AutoResizeRows(); $c.LearnGrid.ClearSelection() }
    Update-IntraViews
}

function New-IntraLevelPage {
    param($Page, [int]$W, [int]$H)
    $c = $script:Intra
    $aTL = [System.Windows.Forms.AnchorStyles]"Top, Left"
    $list = New-Object System.Windows.Forms.ListBox
    $list.SetBounds(0, 0, (S 120), ($H - (S 104))); $list.BackColor = $script:Pal.Input; $list.ForeColor = $script:Pal.Text
    $list.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle; $list.IntegralHeight = $false; $list.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Bottom, Left"
    $list.Add_SelectedIndexChanged({ if ($null -ne $script:Intra -and -not $script:Intra.Filling -and $null -ne $script:Intra.SymbolList.SelectedItem) { (Get-IntraState).Active = [string]$script:Intra.SymbolList.SelectedItem; Update-IntraViews } })
    $Page.Controls.Add($list); $c.SymbolList = $list
    Set-IntraTip $list "SymbolList"   # 20.4
    # 20.1.1: any value of the depot or the watchlist can be added from a menu
    $cmsList = New-Object System.Windows.Forms.ContextMenuStrip
    [void]$cmsList.Items.Add((Get-IntraText "Aus Depot / Beobachtung hinzufügen ..." "Add from depot / watchlist ..."), $null, { Show-IntraPickDialog })
    $list.ContextMenuStrip = $cmsList
    $box = New-V8Text $Page "" 0 ($H - (S 96)) (S 120)
    $box.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left"
    $box.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $e.SuppressKeyPress = $true; Add-IntraSymbols $sender.Text; $sender.Text = "" } })
    $c.SymbolBox = $box; Set-IntraTip $box "SymbolBox"
    Set-CueText $box (Get-IntraText "Symbol + Enter" "Symbol + Enter")   # 20.7: placeholder
    $add = New-V8Button $Page (Tr "Hinzufügen") 0 ($H - (S 64)) (S 120); $add.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left"
    $add.Add_Click({ Add-IntraSymbols $script:Intra.SymbolBox.Text; $script:Intra.SymbolBox.Text = "" })
    $del = New-V8Button $Page (Tr "Entfernen") 0 ($H - (S 28)) (S 120); $del.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left"
    $del.Add_Click({ Remove-IntraSymbol })
    Set-IntraTip $add "SymbolAdd"; Set-IntraTip $del "SymbolRemove"

    $g = New-V8Grid $Page (S 128) 0 (S 400) ($H - (S 68)) -Editable
    $g.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Bottom, Left"
    # 20.3.2: wider distance column ("+37,22 %" was cut to "+37,...")
    Add-V8Column $g "Alert" "Alarm" 48 "check"
    Add-V8Column $g "Name" "Marke" 140 -ReadOnly
    Add-V8Column $g "Level" "Kurs" 72 -ReadOnly
    Add-V8Column $g "Dist" "Abstand" 82 -ReadOnly
    $g.Add_CurrentCellDirtyStateChanged({ param($sender, $e) if ($sender.IsCurrentCellDirty) { [void]$sender.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit) } })
    $g.Add_CellValueChanged({
        param($sender, $e)
        if ($null -eq $script:Intra -or $script:Intra.Filling -or $e.RowIndex -lt 0 -or $sender.Columns[$e.ColumnIndex].Name -ne "Alert") { return }
        $s = Get-IntraState
        $key = [string]$sender.Rows[$e.RowIndex].Tag
        if ($key -like "M:*") {
            $mk = @($s.Marks | Where-Object { "M:" + $_.Id -eq $key }) | Select-Object -First 1
            if ($null -ne $mk) { $mk.Alert = [bool]$sender.Rows[$e.RowIndex].Cells["Alert"].Value; Save-IntraState }
            return
        }
        $keys = @($s.AlertKeys | Where-Object { $_ -ne $key })
        if ([bool]$sender.Rows[$e.RowIndex].Cells["Alert"].Value) { $keys += $key }
        $s.AlertKeys = $keys
        Save-IntraState
    })
    $c.LevelGrid = $g
    Set-IntraColumnTips $g @{ Alert = "ColAlert"; Name = "ColMark"; Level = "ColLevel"; Dist = "ColDist" }
    $bAdd = New-V8Button $Page (Tr "Marke +") (S 128) ($H - (S 60)) (S 128); $bAdd.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left"
    $bAdd.Add_Click({ Show-IntraMarkDialog })
    $bDel = New-V8Button $Page (Tr "Marke löschen") (S 264) ($H - (S 60)) (S 128); $bDel.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left"
    $bDel.Add_Click({ Remove-IntraMark })
    $bAl = New-V8Button $Page (Tr "Alarme ...") (S 400) ($H - (S 60)) (S 128); $bAl.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left"
    $bAl.Add_Click({ Show-IntraAlertSettings })
    Set-IntraTip $bAdd "MarkAdd"; Set-IntraTip $bDel "MarkDel"; Set-IntraTip $bAl "AlertSettings"
    [void](New-V8Label $Page (Tr "Eröffnungsspanne:") (S 128) ($H - (S 24) + (S 2)) (S 128) -Muted)
    $page0 = $Page.Controls[$Page.Controls.Count - 1]; $page0.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left"
    $or = New-ThemedCombo
    $or.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList; $or.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $or.BackColor = $script:Pal.Input; $or.ForeColor = $script:Pal.Text
    $or.SetBounds((S 264), ($H - (S 24)), (S 92), (S 24)); $or.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left"
    foreach ($m in 5, 15, 30) { [void]$or.Items.Add("$m min") }
    $or.SelectedIndex = [array]::IndexOf(@(5, 15, 30), [int](Get-IntraState).OpeningMinutes)
    $or.Add_SelectedIndexChanged({ param($sender, $e) $s = Get-IntraState; $s.OpeningMinutes = @(5, 15, 30)[$sender.SelectedIndex]; Save-IntraState; foreach ($sym in $s.Symbols) { Update-IntraDerived -Symbol $sym }; Update-IntraViews })
    $Page.Controls.Add($or)
    Set-IntraTip $or "OpeningRange"; Set-IntraTip $page0 "OpeningRange"

    $pn = New-Object System.Windows.Forms.Panel
    $pn.SetBounds((S 536), 0, ($W - (S 536)), $H); $pn.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Bottom, Left, Right"
    Enable-DoubleBuffering -Control $pn
    $pn.Add_Paint({ param($sender, $e) try { Write-IntraChart -G $e.Graphics -W $sender.ClientSize.Width -H $sender.ClientSize.Height } catch { Write-WidgetLog "Intraday chart: $($_.Exception.Message)" "WARN" } })
    $pn.Add_Resize({ param($sender, $e) $sender.Invalidate() })
    $Page.Controls.Add($pn); $c.Chart = $pn
}

function New-IntraScanPage {
    param($Page, [int]$W, [int]$H)
    $c = $script:Intra
    $s = Get-IntraState
    $g = New-V8Grid $Page 0 0 $W ($H - (S 212))   # 20.7: room for the title of the alert list
    $g.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Bottom, Left, Right"
    foreach ($col in @(@("Symbol", "Symbol", 90), @("Price", "Kurs", 80), @("Change", "Tag", 70), @("Gap", "Gap", 70), @("RelVol", "Rel. Volumen", 80), @("VwapDist", "Abstand VWAP", 90), @("Age", "Kursalter", 80))) { Add-V8Column $g $col[0] $col[1] $col[2] }
    $g.Add_CellDoubleClick({ param($sender, $e) if ($e.RowIndex -ge 0) { (Get-IntraState).Active = [string]$sender.Rows[$e.RowIndex].Cells["Symbol"].Value; Update-IntraSymbolList; Set-IntraPage "Levels" } })
    $c.ScanGrid = $g
    Set-IntraColumnTips $g @{ Symbol = "ScanSymbol"; Price = "ScanPrice"; Change = "ScanChange"; Gap = "ScanGap"; RelVol = "ScanRelVol"; VwapDist = "ScanVwapDist"; Age = "ScanAge" }
    $bottomLeft = [System.Windows.Forms.AnchorStyles]"Bottom, Left"
    $y = $H - (S 204)
    foreach ($def in @(@("AlertsOn", "Alarme, wenn der Kurs eine angehakte Marke erreicht (nur bei offenem Fenster, je Marke einmal am Tag)", 0), @("Sound", "mit Ton", 600))) {
        $cb = New-Object System.Windows.Forms.CheckBox
        $cb.SetBounds((S $def[2]), ($y + (S 2)), (S $(if ($def[2]) { 100 } else { 592 })), (UiPx CheckH)); $cb.Text = Tr $def[1]; $cb.Tag = $def[0]; $cb.Checked = [bool]$s.($def[0]); $cb.Anchor = $bottomLeft
        $cb.Add_CheckedChanged({ param($sender, $e) $st = Get-IntraState; $st.([string]$sender.Tag) = [bool]$sender.Checked; Save-IntraState })
        $Page.Controls.Add($cb)
        Set-IntraTip $cb ("Scan" + $def[0])   # 20.4
    }
    $test = New-V8Button $Page (Tr "Quellentest speichern ...") ($W - (S 220)) $y (S 220); $test.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Right"
    $test.Add_Click({ Save-IntraSourceReport }); Set-IntraTip $test "ScanSourceTest"
    $lb = New-Object System.Windows.Forms.ListBox
    $lb.SetBounds(0, ($H - (S 140)), $W, (S 140)); $lb.BackColor = $script:Pal.Input; $lb.ForeColor = $script:Pal.Text; $lb.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $lb.IntegralHeight = $false; $lb.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left, Right"
    $Page.Controls.Add($lb); $c.AlertList = $lb
    $at = New-V8Label $Page (Get-IntraText "Alarme seit dem Öffnen des Fensters" "Alerts since the window was opened") 0 ($H - (S 168)) $W (UiPx LabelH)
    $at.Font = $fontUiBold; $at.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left, Right"; Set-IntraTip $at "ScanAlertTitle"
    Set-IntraTip $lb "ScanAlertList"
}

function Show-IntradayWindow {
    if ($null -ne $script:Intra -and -not $script:Intra.Form.IsDisposed) {
        if ($script:Intra.Form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) { $script:Intra.Form.WindowState = [System.Windows.Forms.FormWindowState]::Normal }
        $script:Intra.Form.Activate(); return
    }
    $s = Get-IntraState
    $W = 1180; $H = 740
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $d = New-DialogForm -Title (Tr "Handel (Lernen)") -W ([math]::Min((S $W), $wa.Width - (S 20))) -H ([math]::Min((S $H), $wa.Height - (S 48))) -Key "Intraday"
    $d.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $d.MaximizeBox = $true; $d.MinimizeBox = $true; $d.ShowInTaskbar = $true
    $d.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    # 20.7: Ctrl+1 to Ctrl+5 switch the pages
    $d.KeyPreview = $true
    $d.Add_KeyDown({
        param($sender, $e)
        if (-not $e.Control -or $e.Alt -or $null -eq $script:Intra) { return }
        $i = Get-IntraPageKeyIndex ([int]$e.KeyCode)
        if ($i -lt 0) { return }
        Set-IntraPage @("Levels", "Calc", "Scan", "Journal", "Learn")[$i]
        $e.Handled = $true; $e.SuppressKeyPress = $true
    })
    $cw = $d.ClientSize.Width; $chh = $d.ClientSize.Height
    $script:Intra = @{ Form = $d; Page = "Levels"; Pages = @{}; Tabs = @(); Data = @{}; Filling = $false; LiveBusy = $false; SlowBusy = $false
        LiveAt = [DateTime]::MinValue; LastLive = [DateTime]::MinValue; AlertLines = (New-Object System.Collections.ArrayList); Offline = [bool]$script:IntraOffline; Timer = $null }
    # 20.2 (stage 8): header after the shared UI rules - page tabs left, period switch right, 12 px margins, 8 px gaps
    $m = UiPx Margin; $gap = UiPx Gap; $bh = UiPx ButtonH
    $x = $m
    foreach ($def in @(@("Levels", "Marken"), @("Calc", "Risikorechner"), @("Scan", "Scanner"), @("Journal", "Journal"), @("Learn", "Lernen"))) {
        $b = New-V8Button $d (Tr $def[1]) $x $m (S 112) -Role Tab; $b.Tag = $def[0]   # 20.3: 112 instead of 128, so the candle switch fits
        $b.Add_Click({ param($sender, $e) Set-IntraPage ([string]$sender.Tag) })
        Set-IntraTip $b ("Tab" + $def[0])   # 20.4
        $script:Intra.Tabs += $b
        $x += (S 112) + $gap
    }
    $rpBtn = New-V8Button $d (Get-IntraText "Replay ..." "Replay ...") ($x + (UiPx Section) - $gap) $m (S 112)
    $rpBtn.Add_Click({ Show-IntraReplayWindow }); Set-IntraTip $rpBtn "Replay"
    # v20.0: period of the chart (day / week / month); 20.2: a segmented switch at the right edge
    $script:Intra.View = "Day"; $script:Intra.ViewBtns = @()
    $views = @(@("Day", "Tag"), @("Week", "Woche"), @("Month", "Monat"))
    $vx = $cw - $m - $views.Count * (UiPx SegmentW) - ($views.Count - 1) * (UiPx XsGap)
    foreach ($vd in $views) {
        $vb = New-V8Button $d (Tr $vd[1]) $vx $m (UiPx SegmentW) -Role Segment; $vb.Tag = $vd[0]
        $vb.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Right"
        $vb.Add_Click({ param($sender, $e) Set-IntraView ([string]$sender.Tag) })
        Set-IntraTip $vb ("View" + $vd[0])
        $script:Intra.ViewBtns += $vb
        $vx += (UiPx SegmentW) + (UiPx XsGap)
    }
    # 20.3: candle size of the week (5 Min / 15 Min / 1 Std), left of the period switch, only shown for the week
    $script:Intra.CandleBtns = @()
    $cands = @(@(5, "5 Min"), @(15, "15 Min"), @(60, "1 Std"))
    $cx = $cw - $m - $views.Count * (UiPx SegmentW) - ($views.Count - 1) * (UiPx XsGap) - (UiPx Section) - $cands.Count * (UiPx SegmentW) - ($cands.Count - 1) * (UiPx XsGap)
    foreach ($cd in $cands) {
        $cbn = New-V8Button $d (Tr $cd[1]) $cx $m (UiPx SegmentW) -Role Segment; $cbn.Tag = [int]$cd[0]
        $cbn.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Right"
        $cbn.Add_Click({ param($sender, $e) Set-IntraWeekCandle ([int]$sender.Tag) })
        Set-IntraTip $cbn ("Candle" + $cd[0])
        $script:Intra.CandleBtns += $cbn
        $cx += (UiPx SegmentW) + (UiPx XsGap)
    }
    $top = $m + $bh + $gap
    $banner = New-Object System.Windows.Forms.Label
    $banner.SetBounds($m, $top, ($cw - 2 * $m), (UiPx BannerH)); $banner.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left, Right"
    Set-UiBanner -Label $banner -Kind Danger; $banner.Visible = $false
    $d.Controls.Add($banner); $script:Intra.Banner = $banner; Set-IntraTip $banner "Banner"
    $status = New-V8Label $d "" $m ($chh - $m - (UiPx StatusH)) ($cw - 2 * $m) (UiPx StatusH) -Muted
    $status.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left, Right"; $status.AutoEllipsis = $true; $status.Font = $fontUiCaption
    $script:Intra.Status = $status; Set-IntraTip $status "Status"
    # pages fill the room between header and status line; the banner pushes them down only while it is shown (Update-IntraLayout)
    $script:Intra.PageTop = $top; $script:Intra.PageBottom = $m + (UiPx StatusH) + $gap
    $pw = $cw - 2 * $m; $ph = $chh - $top - $script:Intra.PageBottom
    foreach ($name in "Levels", "Calc", "Scan", "Journal", "Learn") {
        $pg = New-Object System.Windows.Forms.Panel
        $pg.SetBounds($m, $top, $pw, $ph); $pg.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Bottom, Left, Right"; $pg.AutoScroll = ($name -eq "Calc")
        $pg.Visible = $false; $pg.BackColor = $d.BackColor
        $d.Controls.Add($pg); $script:Intra.Pages[$name] = $pg
    }
    New-IntraLevelPage $script:Intra.Pages.Levels $pw $ph
    New-IntraCalcPage $script:Intra.Pages.Calc $pw $ph
    New-IntraScanPage $script:Intra.Pages.Scan $pw $ph
    New-IntraJournalPage $script:Intra.Pages.Journal $pw $ph
    New-IntraLearnPage $script:Intra.Pages.Learn $pw $ph
    Update-IntraSymbolList
    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 2000
    $timer.Add_Tick({ try { Invoke-IntraTick } catch { Write-WidgetLog "Intraday tick: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)" "WARN" } })
    $script:Intra.Timer = $timer
    $d.Add_FormClosed({
        if ($null -eq $script:Intra) { return }
        try { $script:Intra.Timer.Stop(); $script:Intra.Timer.Dispose() } catch { }
        try { Save-IntraState } catch { }
        $script:Intra = $null
    })
    Set-IntraPage "Levels"
    Set-IntraView "Day"
    $d.Show()
    $timer.Start()
    Invoke-IntraTick
}

foreach ($pair in @(
    @('Intraday (Lernen)', 'Intraday (learning)'), @('Intraday (Lernen) ...', 'Intraday (learning) ...'), @('Marken', 'Levels'), @('Marke', 'Level'), @('Risikorechner', 'Risk calculator'), @('Lernen', 'Learn'), @('Hinzufügen', 'Add'), @('Entfernen', 'Remove'),
    @('Abstand', 'Distance'), @('Eröffnungsspanne:', 'Opening range:'), @('Tag', 'Day'), @('Stop aus ATR setzen', 'Set stop from ATR'), @('Stop-Abstand in ATR', 'Stop distance in ATR'), @('Woche', 'Week'), @('Monat', 'Month'), @('1 Std', '1 h'), @('Kerzen', 'Candles'), @('Rel. Volumen', 'Rel. volume'), @('Abstand VWAP', 'From VWAP'), @('Kursalter', 'Price age'),
    @('Alarme, wenn der Kurs eine angehakte Marke erreicht (nur bei offenem Fenster, je Marke einmal am Tag)', 'Alerts when the price reaches a ticked level (only while the window is open, once per level and day)'), @('mit Ton', 'with sound'), @('Quellentest speichern ...', 'Save source test ...')
)) { if (-not $script:EnText.ContainsKey($pair[0])) { $script:EnText[$pair[0]] = $pair[1] } }

# ---- v19.0: own marks and alert settings ----------------------------------------------
function Remove-IntraMark {
    $c = $script:Intra
    if ($null -eq $c -or $null -eq $c.LevelGrid.CurrentRow) { return }
    $key = [string]$c.LevelGrid.CurrentRow.Tag
    if ($key -notlike "M:*") { return }
    $s = Get-IntraState
    $s.Marks = @($s.Marks | Where-Object { "M:" + $_.Id -ne $key })
    Save-IntraState
    Update-IntraViews
}

function Show-IntraMarkDialog {
    $s = Get-IntraState
    if (-not $s.Active) { return }
    $slot = Get-IntraSlot $s.Active
    $day = if ($null -ne $slot.Levels -and $slot.Levels.SessionDate) { [string]$slot.Levels.SessionDate } else { (Get-Date).ToString("yyyy-MM-dd") }
    $gmt = if ($null -ne $slot.Chart) { [int]$slot.Chart.GmtOffset } else { 0 }
    $dlg = New-DialogForm -Title "Neue Marke" -W (S 420) -H (S 344) -Key "IntraMark"
    $typeKeys = @("Line", "Zone", "Trend", "Note")
    $typeTexts = @($typeKeys | ForEach-Object { Get-IntraMarkTypeText $_ })
    $y = S 12
    [void](New-V8Label $dlg (Tr "Art") (S 12) ($y + (S 2)) (S 136)); $cbType = New-V8Combo $dlg $typeTexts $typeTexts[0] (S 156) $y (S 248); $y += UiPx RowStep
    [void](New-V8Label $dlg (Tr "Name") (S 12) ($y + (S 2)) (S 136)); $tbName = New-V8Text $dlg "" (S 156) $y (S 248); $y += UiPx RowStep
    [void](New-V8Label $dlg (Tr "Kurs (Zone: unten)") (S 12) ($y + (S 2)) (S 136)); $tbP1 = New-V8Text $dlg "" (S 156) $y (S 248); $y += UiPx RowStep
    [void](New-V8Label $dlg (Tr "Kurs 2 (Zone: oben)") (S 12) ($y + (S 2)) (S 136)); $tbP2 = New-V8Text $dlg "" (S 156) $y (S 248); $y += UiPx RowStep
    [void](New-V8Label $dlg (Tr "Trend: Zeit 1 (HH:mm)") (S 12) ($y + (S 2)) (S 136)); $tbT1 = New-V8Text $dlg "" (S 156) $y (S 248); $y += UiPx RowStep
    [void](New-V8Label $dlg (Tr "Trend: Zeit 2 (HH:mm)") (S 12) ($y + (S 2)) (S 136)); $tbT2 = New-V8Text $dlg "" (S 156) $y (S 248); $y += UiPx RowStep
    [void](New-V8Label $dlg (Tr "Notiz") (S 12) ($y + (S 2)) (S 136)); $tbNote = New-V8Text $dlg "" (S 156) $y (S 248); $y += UiPx RowStep
    $cbAlert = New-Object System.Windows.Forms.CheckBox
    $cbAlert.SetBounds((S 156), $y, (S 248), (UiPx CheckH)); $cbAlert.Text = (Tr "Alarm bei Berührung"); $cbAlert.Checked = $true; $cbAlert.ForeColor = $script:Pal.Text
    $dlg.Controls.Add($cbAlert); $y += S 40
    $lblErr = New-V8Label $dlg "" (S 12) $y (S 392) -Muted
    # event handlers do not reliably see the locals of this function: everything they need is in one $script: value
    $script:IntraMarkDlg = @{ Dlg = $dlg; Type = $cbType; Keys = $typeKeys; Name = $tbName; P1 = $tbP1; P2 = $tbP2; T1 = $tbT1; T2 = $tbT2; Note = $tbNote; Alert = $cbAlert; Err = $lblErr; Day = $day; Gmt = $gmt }
    $ok = New-V8Button $dlg (Tr "Speichern") (S 308) ($y + (S 28)) (UiPx ButtonW) -Role Primary; $dlg.AcceptButton = $ok
    $ok.Add_Click({
        $f = $script:IntraMarkDlg; $st = Get-IntraState
        $p1 = ConvertFrom-UserNumber $f.P1.Text; $p2 = ConvertFrom-UserNumber $f.P2.Text
        $raw = [PSCustomObject]@{ Symbol = $st.Active; Type = $f.Keys[[math]::Max(0, $f.Type.SelectedIndex)]; Name = $f.Name.Text; Price = $(if ([double]::IsNaN($p1)) { $null } else { $p1 }); Price2 = $(if ([double]::IsNaN($p2)) { $null } else { $p2 })
            Ts1 = (ConvertTo-IntraTimeSec $f.T1.Text $f.Day $f.Gmt); Ts2 = (ConvertTo-IntraTimeSec $f.T2.Text $f.Day $f.Gmt); Text = $f.Note.Text; Alert = $f.Alert.Checked }
        $new = ConvertTo-IntraMark $raw
        if ($null -eq $new) { $f.Err.Text = (Get-IntraText "Eingaben unvollständig: Kurs (bei Zone/Trend auch Kurs 2, bei Trend zwei Zeiten) nötig." "Incomplete: price (zone/trend also need price 2, trend two times)."); return }
        $st.Marks = @(Get-IntraMarkList (@($st.Marks) + $new))
        Save-IntraState
        $f.Dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
    })
    [void]$dlg.ShowDialog($script:Intra.Form)
    $dlg.Dispose()
    Update-IntraViews
}

function Show-IntraAlertSettings {
    $s = Get-IntraState
    $dlg = New-DialogForm -Title "Alarme" -W (S 440) -H (S 232) -Key "IntraAlerts"
    [void](New-V8Label $dlg (Tr "Relatives Volumen ab (0 = aus)") (S 12) ((S 12) + (S 2)) (S 232)); $tbRv = New-V8Text $dlg ("{0:0.#}" -f $s.RelVolThreshold) (S 252) (S 12) (S 100)
    $cbNear = New-Object System.Windows.Forms.CheckBox
    $cbNear.SetBounds((S 12), (S 52), (S 416), (UiPx CheckH)); $cbNear.Text = (Tr "Warnen, wenn das Tagesverlustlimit zu 80 % erreicht ist"); $cbNear.Checked = $s.LossNear; $cbNear.ForeColor = $script:Pal.Text
    $dlg.Controls.Add($cbNear)
    [void](New-V8Label $dlg (Tr "VWAP und Eröffnungsspanne stellst du in der Tabelle mit dem Haken Alarm ein.") (S 12) (S 88) (S 416) (S 40) -Muted)
    $ok = New-V8Button $dlg (Tr "Speichern") (S 332) (S 192) (UiPx ButtonW) -Role Primary; $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK; $dlg.AcceptButton = $ok
    if ($dlg.ShowDialog($script:Intra.Form) -eq [System.Windows.Forms.DialogResult]::OK) {
        $rv = ConvertFrom-UserNumber $tbRv.Text
        if (-not [double]::IsNaN($rv) -and $rv -ge 0 -and $rv -le 100) { $s.RelVolThreshold = $rv }
        $s.LossNear = $cbNear.Checked
        Save-IntraState
        Update-IntraViews
    }
    $dlg.Dispose()
}

# ---- 20.1.1: add values from the depot / watchlist -----------------------------------------
function Show-IntraPickDialog {
    $s = Get-IntraState
    $have = @($s.Symbols)
    $cands = @(@($script:Portfolio.Keys) + @($script:Config.Watchlist) | ForEach-Object { ([string]$_).Trim().ToUpperInvariant() } | Where-Object { $_ -and $have -notcontains $_ } | Select-Object -Unique)
    $room = 10 - $have.Count
    if ($cands.Count -eq 0 -or $room -le 0) { Set-TransientStatus $(if ($room -le 0) { Get-IntraText "Die Liste ist voll (10 Werte)." "The list is full (10 symbols)." } else { Get-IntraText "Alle Werte aus Depot und Beobachtung sind schon in der Liste." "All depot and watchlist symbols are already in the list." }); return }
    $dlg = New-DialogForm -Title (Get-IntraText "Aus Depot / Beobachtung" "From depot / watchlist") -W (S 380) -H (S 420) -Key "IntraPick"
    [void](New-V8Label $dlg ((Get-IntraText "Wähle bis zu {0} Werte:" "Pick up to {0} symbols:") -f $room) (S 12) (S 12) (S 356))
    $cl = New-Object System.Windows.Forms.CheckedListBox
    $cl.SetBounds((S 12), (S 36), (S 356), (S 336)); $cl.CheckOnClick = $true; $cl.IntegralHeight = $false
    $cl.BackColor = $script:Pal.Input; $cl.ForeColor = $script:Pal.Text; $cl.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    foreach ($x in $cands) { [void]$cl.Items.Add($x) }
    $dlg.Controls.Add($cl)
    $ok = New-V8Button $dlg (Tr "Hinzufügen") (S 272) (S 380) (UiPx ButtonW) -Role Primary; $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK; $dlg.AcceptButton = $ok
    if ($dlg.ShowDialog($script:Intra.Form) -eq [System.Windows.Forms.DialogResult]::OK) {
        $pick = @($cl.CheckedItems | ForEach-Object { [string]$_ } | Select-Object -First $room)
        if ($pick.Count -gt 0) { Add-IntraSymbols ($pick -join " ") }
    }
    $dlg.Dispose()
}

# ---- v19.0: archive of intraday bars and replay of past days -----------------------------
function Get-IntraArchivePath {
    param([string]$Symbol)
    return (Get-IntraPath ("archive-" + ($Symbol.ToUpperInvariant() -replace '[^A-Z0-9\.\-]', '_') + ".json"))
}

function Get-IntraArchive {
    # saved days of one symbol: @{ Days = hashtable; GmtOffset; Currency }
    param([string]$Symbol)
    $raw = Load-JsonState -Path (Get-IntraArchivePath $Symbol) -DefaultValue $null
    $gmt = 0; $cur = ""
    if ($null -ne $raw) { if ($null -ne $raw.GmtOffset) { $gmt = [int]$raw.GmtOffset }; if ($null -ne $raw.Currency) { $cur = [string]$raw.Currency } }
    return @{ Days = (ConvertFrom-IntraArchiveRaw $raw); GmtOffset = $gmt; Currency = $cur }
}

function Save-IntraArchive {
    # every history fetch adds its days; days older than 90 days are dropped
    param([string]$Symbol, $Chart)
    try {
        if ($null -eq $Chart -or @($Chart.Bars).Count -eq 0) { return }
        $a = Get-IntraArchive $Symbol
        $days = Merge-IntraArchiveDays -Days $a.Days -Bars @($Chart.Bars) -KeepDays 90
        Save-JsonState -Path (Get-IntraArchivePath $Symbol) -Data (ConvertTo-IntraArchiveRaw -Symbol $Symbol -Days $days -GmtOffset ([int]$Chart.GmtOffset) -Currency ([string]$Chart.Currency))
    } catch { Write-WidgetLog "Intraday archive ${Symbol}: $($_.Exception.Message)" "WARN" }
}

function Get-IntraReplayTrades {
    $raw = Load-JsonState -Path (Get-IntraPath "intraday-replay.json") -DefaultValue $null
    if ($null -eq $raw -or $null -eq $raw.Trades) { return @() }
    return @($raw.Trades | Where-Object { $null -ne $_ -and $_.Symbol })
}

function Save-IntraReplayTrades {
    param([array]$Trades)
    Save-JsonState -Path (Get-IntraPath "intraday-replay.json") -Data ([PSCustomObject]@{ Trades = @($Trades) })
}

function Update-IntraReplayView {
    $r = $script:IntraReplay
    if ($null -eq $r) { return }
    $s = Get-IntraState
    $n = [int]$r.Upto
    $chart = Get-IntraReplayChart -Base $r.Base -Bars $r.Bars -Upto $n -GmtOffset $r.Gmt -Currency $r.Currency
    $last = if ($chart.Bars.Count -gt 0) { $chart.Bars[$chart.Bars.Count - 1] } else { $null }
    $nowSec = if ($null -ne $last) { [long]($last.Ts / 1000) + 300 } else { 0L }
    $levels = Get-IntradayLevels -Chart $chart -Daily $r.Daily -OpeningMinutes $s.OpeningMinutes -NowSec $nowSec
    $scan = Get-IntradayScan -Chart $chart -Levels $levels -History $r.History
    $overlay = @()
    if ($null -ne $r.Open) { $overlay += @{ Price = [double]$r.Open.EntryPrice; Label = ("{0} {1:N2}" -f $r.Open.Direction, $r.Open.EntryPrice) } }
    $r.Slot = @{ Chart = $chart; Daily = $r.Daily; History = $null; Levels = $levels; Scan = $scan; Overlay = $overlay; Symbol = $r.Symbol; View = $(if ($r.WeekMode) { "Week" } else { "Day" }); CandleMinutes = [int]$r.Candle }
    if (-not $r.WeekMode) { $r.Slot.History = $r.History }
    $r.Panel.Invalidate()
    $tod = if ($null -ne $last) { [int]$last.Tod } else { 0 }
    $txt = "{0}  {1:00}:{2:00}  ({3}/{4})" -f (Format-IsoDateDe $r.Date), [int][math]::Floor($tod / 3600), [int][math]::Floor(($tod % 3600) / 60), $n, @($r.Bars).Count
    if ($null -ne $last) { $txt += "   " + ((Get-IntraText "Kurs {0:N2}" "Price {0:N2}") -f $last.Close) }
    if ($null -ne $r.Open -and $null -ne $last) { $res = Get-ReplayTradeResult -Direction $r.Open.Direction -Entry ([double]$r.Open.EntryPrice) -Exit ([double]$last.Close); $txt += "   " + ((Get-IntraText "Offen: {0} ab {1:N2}, jetzt {2:+0.00;-0.00;0.00} ({3:+0.00;-0.00;0.00} %)" "Open: {0} from {1:N2}, now {2:+0.00;-0.00;0.00} ({3:+0.00;-0.00;0.00} %)") -f $r.Open.Direction, $r.Open.EntryPrice, $res.Points, $res.Percent) }
    $r.Status.Text = $txt
    $st = Get-ReplayStats -Trades @(Get-IntraReplayTrades)
    $r.Stats.Text = ((Get-IntraText "Replay-Trades (getrennt von Übung und echt): {0}   Trefferquote: {1}   Punkte: {2:+0.00;-0.00;0.00}   Ø {3}" "Replay trades (apart from practice and real): {0}   Win rate: {1}   Points: {2:+0.00;-0.00;0.00}   Avg {3}") -f $st.Count, (Format-IntraNumber $st.WinRate "0" " %"), $st.Points, (Format-IntraNumber $st.AvgPercent "+0.00;-0.00;0.00" " %"))
}

function Set-IntraReplayDay {
    $r = $script:IntraReplay
    if ($null -eq $r) { return }
    $sym = [string]$r.SymCombo.SelectedItem; $day = [string]$r.DayCombo.SelectedItem
    if (-not $sym -or -not $day) { return }
    $r.Timer.Stop(); $r.Play.Text = (Tr "Start")
    $a = Get-IntraArchive $sym
    $slot = Get-IntraSlot $sym
    $bars = @(Get-IntraArchiveBars -Days $a.Days -Date $day)
    # 20.1.1: week view = the four sessions before the day are shown complete, the chosen day is replayed bar by bar
    # 20.3: "Woche 15 Min" etc. - the candle size of the week; the replayed day is cut into candles from the visible bars only
    $r.WeekMode = ([int]$r.ViewCombo.SelectedIndex -gt 0)
    $r.Candle = @(5, 5, 15, 60)[[math]::Max(0, $r.ViewCombo.SelectedIndex)]
    $offset = 0
    if ($r.WeekMode) {
        $pre = New-Object System.Collections.Generic.List[object]
        foreach ($d in @($a.Days.Keys | Where-Object { [string]::CompareOrdinal($_, $day) -lt 0 } | Sort-Object | Select-Object -Last 4)) { foreach ($b in (Get-IntraArchiveBars -Days $a.Days -Date $d)) { $pre.Add($b) } }
        $offset = $pre.Count
        foreach ($b in $bars) { $pre.Add($b) }
        $bars = $pre.ToArray()
    }
    $r.Symbol = $sym; $r.Date = $day; $r.Bars = $bars; $r.Gmt = [int]$a.GmtOffset; $r.Currency = [string]$a.Currency
    $r.Base = $slot.History
    # earlier days only: daily bars before the day, and the archived 5-minute bars of earlier days for the volume comparison
    $r.Daily = $slot.Daily
    $earlier = New-Object System.Collections.Generic.List[object]
    foreach ($d in @($a.Days.Keys | Sort-Object)) { if ([string]::CompareOrdinal($d, $day) -lt 0) { foreach ($b in (Get-IntraArchiveBars -Days $a.Days -Date $d)) { $earlier.Add($b) } } }
    $r.History = [PSCustomObject]@{ Bars = $earlier.ToArray() }
    $r.Open = $null
    $firstReg = $offset; for ($i = $offset; $i -lt $bars.Count; $i++) { if ($bars[$i].Sess -eq "R") { $firstReg = $i; break } }
    $r.Upto = [math]::Min($bars.Count, $firstReg + 1)
    Update-IntraReplayView
}

function Show-IntraReplayWindow {
    $s = Get-IntraState
    $archived = @($s.Symbols | Where-Object { @((Get-IntraArchive $_).Days.Keys).Count -gt 0 })
    if ($archived.Count -eq 0) {
        [void][System.Windows.Forms.MessageBox]::Show((Get-IntraText "Noch kein Archiv: Es füllt sich, sobald das Widget die Verlaufsdaten deiner Scanner-Werte geladen hat (ca. 1 Minute nach dem Öffnen des Intraday-Fensters). Danach wächst es mit jedem Abruf bis auf 90 Tage." "No archive yet: it fills once the widget has loaded the history of your scanner symbols (about a minute after opening the Intraday window). Then it grows with every fetch up to 90 days."), "Replay")
        return
    }
    $dlg = New-DialogForm -Title "Replay" -W (S 1088) -H (S 700) -Key "IntraReplay"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $script:IntraReplay = @{ Dlg = $dlg; Slot = $null; Open = $null; Bars = @(); Upto = 0 }
    $r = $script:IntraReplay
    # 20.2: one tool row after the UI rules - inputs centred on the 28 px buttons, 8 px gaps, a wider gap before the trade buttons
    $m = UiPx Margin
    $rx = Get-UiRowPositions -X $m -Widths @((S 112), (S 128), (S 120), (S 92), (S 92), (S 92), (S 80), (S 80), (S 80), (S 92)) -Gap (UiPx Gap)
    $iy = $m + (S 2)
    $r.SymCombo = New-V8Combo $dlg $archived $(if ($archived -contains $s.Active) { $s.Active } else { $archived[0] }) $rx[0] $iy (S 112)
    $r.DayCombo = New-V8Combo $dlg @() "" $rx[1] $iy (S 128)
    $r.ViewCombo = New-V8Combo $dlg @((Tr "Tag"), ((Tr "Woche") + " 5 Min"), ((Tr "Woche") + " 15 Min"), ((Tr "Woche") + " " + (Tr "1 Std"))) (Tr "Tag") $rx[2] $iy (S 120)
    $r.Play = New-V8Button $dlg (Tr "Start") $rx[3] $m (S 92) -Role Primary
    $bStep = New-V8Button $dlg (Tr "Schritt") $rx[4] $m (S 92)
    $bBack = New-V8Button $dlg (Tr "Anfang") $rx[5] $m (S 92)
    $r.Speed = New-V8Combo $dlg @("1 / s", "2 / s", "5 / s", "10 / s") "2 / s" $rx[6] $iy (S 80)
    $tg = (UiPx Section) - (UiPx Gap)
    $bLong = New-V8Button $dlg (Tr "Long") ($rx[7] + $tg) $m (S 80)
    $bShort = New-V8Button $dlg (Tr "Short") ($rx[8] + $tg) $m (S 80)
    $bClose = New-V8Button $dlg (Tr "Schließen") ($rx[9] + $tg) $m (S 92)
    # 20.4: hover explanations
    foreach ($tp in @(@($r.SymCombo, "ReplaySymbol"), @($r.DayCombo, "ReplayDay"), @($r.ViewCombo, "ReplayView"), @($r.Play, "ReplayPlay"), @($bStep, "ReplayStep"), @($bBack, "ReplayBack"), @($r.Speed, "ReplaySpeed"), @($bLong, "ReplayLong"), @($bShort, "ReplayShort"), @($bClose, "ReplayClose"))) { Set-IntraTip $tp[0] $tp[1] }
    $cwr = $dlg.ClientSize.Width; $chr = $dlg.ClientSize.Height
    $r.Status = New-V8Label $dlg "" $m ($m + (UiPx ButtonH) + (UiPx Gap)) ($cwr - 2 * $m) -Muted
    $r.Stats = New-V8Label $dlg "" $m ($chr - $m - (UiPx LabelH)) ($cwr - 2 * $m) -Muted
    $r.Status.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left, Right"; $r.Stats.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left, Right"
    Set-IntraTip $r.Stats "ReplayStats"
    $chartTop = $r.Status.Bottom + (UiPx XsGap)
    $pn = New-Object System.Windows.Forms.Panel
    $pn.SetBounds($m, $chartTop, ($cwr - 2 * $m), ($r.Stats.Top - (UiPx XsGap) - $chartTop)); $pn.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Bottom, Left, Right"
    Enable-DoubleBuffering -Control $pn
    $pn.Add_Paint({ param($sender, $e) try { Write-IntraChart -G $e.Graphics -W $sender.ClientSize.Width -H $sender.ClientSize.Height -Slot $script:IntraReplay.Slot } catch { Write-WidgetLog "Replay chart: $($_.Exception.Message)" "WARN" } })
    $pn.Add_Resize({ param($sender, $e) $sender.Invalidate() })
    $dlg.Controls.Add($pn); $r.Panel = $pn
    $r.Timer = New-Object System.Windows.Forms.Timer; $r.Timer.Interval = 500
    # 20.7: keys - Space play/pause, Right one bar, Home start, L / S / C long, short, close
    $r.KeyMap = @{ ([int][System.Windows.Forms.Keys]::Space) = $r.Play; ([int][System.Windows.Forms.Keys]::Right) = $bStep; ([int][System.Windows.Forms.Keys]::Home) = $bBack
        ([int][System.Windows.Forms.Keys]::L) = $bLong; ([int][System.Windows.Forms.Keys]::S) = $bShort; ([int][System.Windows.Forms.Keys]::C) = $bClose }
    $dlg.KeyPreview = $true
    $dlg.Add_KeyDown({
        param($sender, $e)
        $q = $script:IntraReplay
        if ($null -eq $q -or $e.Control -or $e.Alt -or $sender.ActiveControl -is [System.Windows.Forms.TextBoxBase]) { return }
        $btn = $q.KeyMap[[int]$e.KeyCode]
        if ($null -eq $btn) { return }
        $btn.PerformClick()
        $e.Handled = $true; $e.SuppressKeyPress = $true
    })
    $fillDays = {
        $q = $script:IntraReplay; $a = Get-IntraArchive ([string]$q.SymCombo.SelectedItem)
        $q.DayCombo.Items.Clear()
        foreach ($d in @($a.Days.Keys | Sort-Object -Descending)) { if (@($a.Days[$d] | Where-Object { $_[7] -eq "R" }).Count -ge 10) { [void]$q.DayCombo.Items.Add($d) } }
        if ($q.DayCombo.Items.Count -gt 0) { $q.DayCombo.SelectedIndex = 0 }
    }
    $script:IntraReplayFillDays = $fillDays
    $r.SymCombo.Add_SelectedIndexChanged({ & $script:IntraReplayFillDays })
    $r.DayCombo.Add_SelectedIndexChanged({ Set-IntraReplayDay })
    $r.ViewCombo.Add_SelectedIndexChanged({ Set-IntraReplayDay })
    $r.Timer.Add_Tick({
        $q = $script:IntraReplay
        if ($q.Upto -ge @($q.Bars).Count) { $q.Timer.Stop(); $q.Play.Text = (Tr "Start"); return }
        $q.Upto++; Update-IntraReplayView
    })
    $r.Play.Add_Click({
        $q = $script:IntraReplay
        if ($q.Timer.Enabled) { $q.Timer.Stop(); $q.Play.Text = (Tr "Start"); return }
        if ($q.Upto -ge @($q.Bars).Count) { return }
        $q.Timer.Interval = [int](1000 / [double](([string]$q.Speed.SelectedItem) -replace ' .*$', '')); $q.Timer.Start(); $q.Play.Text = (Tr "Pause")
    })
    $r.Speed.Add_SelectedIndexChanged({ $q = $script:IntraReplay; $q.Timer.Interval = [int](1000 / [double](([string]$q.Speed.SelectedItem) -replace ' .*$', '')) })
    $bStep.Add_Click({ $q = $script:IntraReplay; $q.Timer.Stop(); $q.Play.Text = (Tr "Start"); if ($q.Upto -lt @($q.Bars).Count) { $q.Upto++; Update-IntraReplayView } })
    $bBack.Add_Click({ Set-IntraReplayDay })
    $openTrade = { param([string]$Dir)
        $q = $script:IntraReplay
        if ($null -ne $q.Open -or $q.Upto -lt 1) { return }
        $lastBar = $q.Bars[$q.Upto - 1]
        $q.Open = [PSCustomObject]@{ Id = [Guid]::NewGuid().ToString("N"); Symbol = $q.Symbol; Date = $q.Date; Direction = $Dir; EntryTs = [long]$lastBar.Ts; EntryPrice = [double]$lastBar.Close; ExitTs = $null; ExitPrice = $null }
        Update-IntraReplayView
    }
    $script:IntraReplayOpen = $openTrade
    $bLong.Add_Click({ & $script:IntraReplayOpen "Long" })
    $bShort.Add_Click({ & $script:IntraReplayOpen "Short" })
    $bClose.Add_Click({
        $q = $script:IntraReplay
        if ($null -eq $q.Open -or $q.Upto -lt 1) { return }
        $lastBar = $q.Bars[$q.Upto - 1]
        $q.Open.ExitTs = [long]$lastBar.Ts; $q.Open.ExitPrice = [double]$lastBar.Close
        Save-IntraReplayTrades -Trades (@(Get-IntraReplayTrades) + $q.Open)
        $q.Open = $null
        Update-IntraReplayView
    })
    $dlg.Add_FormClosed({ try { $script:IntraReplay.Timer.Stop(); $script:IntraReplay.Timer.Dispose() } catch { }; $script:IntraReplay = $null })
    & $fillDays
    [void]$dlg.ShowDialog($script:Intra.Form)
    $dlg.Dispose()
}
