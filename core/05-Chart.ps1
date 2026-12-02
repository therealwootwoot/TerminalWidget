# ==============================================================================
# core\05-Chart.ps1
# Chart math: price axis, zoom, drawings, trend lines, Fibonacci, bar lookup
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

# v4.8: log scale, chart event markers, version file
function Get-PriceFrac {
    # Price -> 0..1 position between MinP and MinP+SpanP (linear or logarithmic)
    param([double]$V, [double]$MinP, [double]$SpanP, [bool]$Log = $false)
    if ($SpanP -eq 0) { return 0.5 }
    if (-not $Log) { return (($V - $MinP) / $SpanP) }
    $top = $MinP + $SpanP
    if ($MinP -le 0 -or $top -le 0) { return (($V - $MinP) / $SpanP) }
    if ($V -le 0) { return -0.05 }
    $l0 = [math]::Log($MinP)
    return (([math]::Log($V) - $l0) / ([math]::Log($top) - $l0))
}

function Get-PriceFromFrac {
    # Inverse of Get-PriceFrac
    param([double]$F, [double]$MinP, [double]$SpanP, [bool]$Log = $false)
    if (-not $Log -or $MinP -le 0 -or ($MinP + $SpanP) -le 0) { return ($MinP + $F * $SpanP) }
    $l0 = [math]::Log($MinP)
    $l1 = [math]::Log($MinP + $SpanP)
    return [math]::Exp($l0 + $F * ($l1 - $l0))
}

function Get-LogPaddedRange {
    # Min/max with 8 % padding in log space; $null when log is impossible (<= 0)
    param([double]$Min, [double]$Max, [double]$Pad = 0.08)
    if ($Min -le 0 -or $Max -le 0) { return $null }
    $a = [math]::Log($Min); $b = [math]::Log($Max)
    if ($b -le $a) { $b = $a + 0.01 }
    $p = ($b - $a) * $Pad
    return @{ Min = [math]::Exp($a - $p); Max = [math]::Exp($b + $p) }
}

function ConvertFrom-ChartDividendEvents {
    # chart result (events=div) -> @(@{ Ts = unix seconds; Amount })
    param($Result)
    $out = @()
    try {
        $d = $Result.events.dividends
        if ($null -ne $d) {
            foreach ($p in $d.PSObject.Properties) {
                $e = $p.Value
                if ($null -ne $e -and $null -ne $e.date -and [double]$e.amount -gt 0) { $out += @{ Ts = [long]$e.date; Amount = [double]$e.amount } }
            }
        }
    } catch { }
    return @($out | Sort-Object -Property @{ Expression = { $_.Ts } })
}

function Get-NearestBarIndex {
    # Index of the bar whose time (ms) is closest to $TsMs, -1 when farther than $MaxGapMs
    param([long[]]$BarTsMs, [long]$TsMs, [long]$MaxGapMs)
    $best = -1; $bd = [long]::MaxValue
    for ($i = 0; $i -lt @($BarTsMs).Count; $i++) {
        $d = [math]::Abs([long]$BarTsMs[$i] - $TsMs)
        if ($d -lt $bd) { $bd = $d; $best = $i }
    }
    if ($best -lt 0 -or $bd -gt $MaxGapMs) { return -1 }
    return $best
}

# v5.0 Stage B: chart drawings, Heikin-Ashi, trend line alerts
function Get-FracIndexAtTs {
    # Bars are drawn evenly spaced: a time -> fractional bar index (linear
    # between two bars, extrapolated with the average spacing beyond the ends)
    param([long[]]$BarTs, [long]$Ts)
    $n = @($BarTs).Count
    if ($n -eq 0) { return [double]::NaN }
    if ($n -eq 1) { return 0.0 }
    $avg = [double]($BarTs[$n - 1] - $BarTs[0]) / ($n - 1)
    if ($avg -le 0) { return 0.0 }
    if ($Ts -le $BarTs[0]) { return [double]($Ts - $BarTs[0]) / $avg }
    if ($Ts -ge $BarTs[$n - 1]) { return ($n - 1) + [double]($Ts - $BarTs[$n - 1]) / $avg }
    $lo = 0; $hi = $n - 1
    while ($hi - $lo -gt 1) { $mid = [int](($lo + $hi) / 2); if ($BarTs[$mid] -le $Ts) { $lo = $mid } else { $hi = $mid } }
    $span = [double]($BarTs[$hi] - $BarTs[$lo])
    if ($span -le 0) { return [double]$lo }
    return $lo + [double]($Ts - $BarTs[$lo]) / $span
}

function Get-TsAtFracIndex {
    # Inverse of Get-FracIndexAtTs
    param([long[]]$BarTs, [double]$Idx)
    $n = @($BarTs).Count
    if ($n -eq 0) { return 0L }
    if ($n -eq 1) { return [long]$BarTs[0] }
    $avg = [double]($BarTs[$n - 1] - $BarTs[0]) / ($n - 1)
    if ($Idx -le 0) { return [long]([double]$BarTs[0] + $Idx * $avg) }
    if ($Idx -ge ($n - 1)) { return [long]([double]$BarTs[$n - 1] + ($Idx - ($n - 1)) * $avg) }
    $i = [int][math]::Floor($Idx)
    $f = $Idx - $i
    return [long]([double]$BarTs[$i] + $f * [double]($BarTs[$i + 1] - $BarTs[$i]))
}

function Get-FibLevels {
    # Retracement from P1 (start of the move) to P2 (end): 0 % = P2, 100 % = P1
    param([double]$P1, [double]$P2)
    $out = @()
    foreach ($pc in @(0.0, 23.6, 38.2, 50.0, 61.8, 78.6, 100.0)) { $out += [PSCustomObject]@{ Pct = $pc; Price = $P2 - ($P2 - $P1) * $pc / 100.0 } }
    return $out
}

function Get-PointLineDistance {
    # Pixel distance of (X, Y) to the segment (X1,Y1)-(X2,Y2); Ray = extends past (X2,Y2)
    param([double]$X, [double]$Y, [double]$X1, [double]$Y1, [double]$X2, [double]$Y2, [bool]$Ray = $false)
    $dx = $X2 - $X1; $dy = $Y2 - $Y1
    $len2 = $dx * $dx + $dy * $dy
    if ($len2 -le 0) { return [math]::Sqrt(($X - $X1) * ($X - $X1) + ($Y - $Y1) * ($Y - $Y1)) }
    $t = (($X - $X1) * $dx + ($Y - $Y1) * $dy) / $len2
    if ($t -lt 0) { $t = 0.0 }
    if (-not $Ray -and $t -gt 1) { $t = 1.0 }
    $px = $X1 + $t * $dx; $py = $Y1 + $t * $dy
    return [math]::Sqrt(($X - $px) * ($X - $px) + ($Y - $py) * ($Y - $py))
}

function Get-TrendPriceAt {
    # Price of a trend line (two points in time) at time T, linear in time
    param([long]$T1, [double]$P1, [long]$T2, [double]$P2, [long]$T)
    if ($T2 -eq $T1) { return [double]::NaN }
    return $P1 + ($P2 - $P1) * ([double]($T - $T1) / [double]($T2 - $T1))
}

function Get-NextChartType {
    # K key / button: Linie -> Kerzen -> Heikin-Ashi -> Linie
    param([string]$Current)
    switch ($Current) { "Line" { return "Candle" } "Candle" { return "HA" } default { return "Line" } }
}

function Set-CompareList {
    # v5.0: up to 3 comparison tickers. Adding a ticker that is already in
    # the list removes it. -> @{ List; Msg }
    param([string[]]$Current, [string]$Symbol, [int]$Max = 3)
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($c in @($Current)) { if ($c) { $u = ([string]$c).ToUpperInvariant(); if (-not $list.Contains($u)) { $list.Add($u) } } }
    $s = ([string]$Symbol).Trim().ToUpperInvariant()
    if (-not $s) { return [PSCustomObject]@{ List = @(); Msg = "removed all" } }
    if ($list.Contains($s)) { [void]$list.Remove($s); return [PSCustomObject]@{ List = @($list); Msg = "removed" } }
    if ($list.Count -ge $Max) { return [PSCustomObject]@{ List = @($list); Msg = "full" } }
    $list.Add($s)
    return [PSCustomObject]@{ List = @($list); Msg = "added" }
}

function Get-TradeBarIndex {
    # the chart bar a booking belongs to (-1 = outside the shown range).
    # Daily / intraday bars: the same day, else the next trading day (weekend, holiday);
    # a booking just after the last bar sits on the last bar.
    # Weekly / monthly bars: the period that contains the day.
    param([string[]]$BarDates, [string]$Date)
    $n = @($BarDates).Count
    if ($n -lt 2 -or -not $Date) { return -1 }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $d = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($Date, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { return -1 }
    if ([string]::CompareOrdinal($Date, $BarDates[0]) -lt 0) { return -1 }
    $at = -1
    for ($i = 0; $i -lt $n; $i++) {
        $c = [string]::CompareOrdinal($BarDates[$i], $Date)
        if ($c -eq 0) { return $i }
        if ($c -gt 0) { break }
        $at = $i
    }
    $day = { param([string]$s) [DateTime]::ParseExact($s, "yyyy-MM-dd", $inv) }
    $spacing = ((& $day $BarDates[$n - 1]) - (& $day $BarDates[0])).TotalDays / ($n - 1)
    if ($spacing -ge 5) {
        if (($d - (& $day $BarDates[$at])).TotalDays -le $spacing + 3) { return $at }
        return -1
    }
    if ($at + 1 -lt $n) {
        if (((& $day $BarDates[$at + 1]) - $d).TotalDays -le 7) { return $at + 1 }
        return -1
    }
    if (($d - (& $day $BarDates[$at])).TotalDays -le 4) { return $at }
    return -1
}

# ---- v5.5: chart - percent axis, drag zoom, zones; daily history cache ----
function Format-PctAxisLabel {
    # price -> change since the first visible bar ("+3.2%")
    param([double]$Value, [double]$Base)
    if ($Base -le 0 -or [double]::IsNaN($Value)) { return "" }
    $pc = ($Value / $Base - 1) * 100
    if ([math]::Abs($pc) -lt 0.05) { return "0%" }
    $fmt = if ([math]::Abs($pc) -ge 100) { "{0:+0;-0}%" } else { "{0:+0.0;-0.0}%" }
    return ($fmt -f $pc)
}

function Get-ZoomWindow {
    # Ctrl + drag from bar A to bar B (absolute indices) -> @{ Count; Offset }
    # for the chart view (Offset = bars hidden on the right); $null if too small
    param([int]$A, [int]$B, [int]$Total, [int]$MinBars = 10)
    if ($Total -lt 2) { return $null }
    $lo = [math]::Max(0, [math]::Min($A, $B)); $hi = [math]::Min($Total - 1, [math]::Max($A, $B))
    if ($hi - $lo + 1 -lt 3) { return $null }
    $cnt = $hi - $lo + 1
    if ($cnt -lt $MinBars) {
        $mid = ($lo + $hi) / 2.0
        $cnt = [math]::Min($Total, $MinBars)
        $lo = [int][math]::Round($mid - ($cnt - 1) / 2.0)
        $lo = [math]::Max(0, [math]::Min($Total - $cnt, $lo))
        $hi = $lo + $cnt - 1
    }
    if ($cnt -ge $Total) { return [PSCustomObject]@{ Count = 0; Offset = 0 } }
    return [PSCustomObject]@{ Count = $cnt; Offset = ($Total - 1 - $hi) }
}

function Test-PointInZone {
    # zone drawing: inside the rectangle, or within Tol of its border
    param([double]$X, [double]$Y, [double]$X1, [double]$Y1, [double]$X2, [double]$Y2, [double]$Tol = 4)
    $l = [math]::Min($X1, $X2) - $Tol; $r = [math]::Max($X1, $X2) + $Tol
    $t = [math]::Min($Y1, $Y2) - $Tol; $b = [math]::Max($Y1, $Y2) + $Tol
    return ($X -ge $l -and $X -le $r -and $Y -ge $t -and $Y -le $b)
}

# v8.0: price axis, colour rules, own themes, shortcuts, ordering, alerts,
#       notices, calendar export, summary, goals, risk figures, watchlist CSV
function Get-ScaledPriceRange {
    # Visible price range after the user scrolled the price axis.
    # Scale 1 / Shift 0 = automatic; Scale > 1 shows a wider range; Shift is a
    # share of the automatic range (positive = higher prices).
    param([double]$MinP, [double]$SpanP, [bool]$Log = $false, [double]$Scale = 1.0, [double]$Shift = 0.0)
    $sc = [math]::Min(8.0, [math]::Max(0.1, $Scale))
    $sh = [math]::Min(4.0, [math]::Max(-4.0, $Shift))
    $lo = Get-PriceFromFrac (0.5 + $sh - $sc / 2.0) $MinP $SpanP $Log
    $hi = Get-PriceFromFrac (0.5 + $sh + $sc / 2.0) $MinP $SpanP $Log
    return @{ Min = $lo; Span = ($hi - $lo) }
}

function Get-NearestDistancePct {
    # smallest distance in % between the price and any of the levels (> 0); NaN if none
    param([double]$Price, [double[]]$Levels)
    $best = [double]::NaN
    if ($Price -le 0) { return $best }
    foreach ($l in @($Levels)) {
        if ($null -eq $l -or $l -le 0) { continue }
        $d = [math]::Abs($l / $Price - 1.0) * 100.0
        if ([double]::IsNaN($best) -or $d -lt $best) { $best = $d }
    }
    return $best
}

# ---- 13.8: price chart of one position ----
function Get-PositionChartData {
    # Bookings of ONE symbol, brought to the price series: in today's share units
    # (Yahoo closes are split adjusted) and in the currency of the series.
    # -> @{ Markers = @(@{ Date; Kind B|S|D; Price; Shares; Booking }); Steps = @(@{ Date; Avg; Shares }) }
    # Avg = moving average cost per share including buy fees; NaN while nothing is held.
    param([array]$Bookings, [string]$Ticker, [string]$Currency, [hashtable]$Splits = @{}, [hashtable]$History = @{}, [hashtable]$FallbackFromEur = @{})
    $markers = New-Object System.Collections.Generic.List[object]
    $steps = New-Object System.Collections.Generic.List[object]
    $shares = 0.0; $cost = 0.0
    $order = @{ "Kauf" = 0; "Dividende" = 1; "Verkauf" = 2 }
    foreach ($t in @($Bookings | Where-Object { $order.ContainsKey([string]$_.Type) } | Sort-Object @{ Expression = { [string]$_.Date } }, @{ Expression = { $order[[string]$_.Type] } })) {
        $d = [string]$t.Date
        $type = [string]$t.Type
        if ($type -eq "Dividende") {
            $markers.Add([PSCustomObject]@{ Date = $d; Kind = "D"; Price = [double]::NaN; Shares = 0.0; Booking = $t })
            continue
        }
        $f = Get-SplitFactorAfter -Splits $Splits -Ticker $Ticker -Date $d
        if ($f -le 0) { $f = 1.0 }
        $n = [double]$t.Shares * $f
        if ($n -le 0) { continue }
        $px = (Convert-AmountOnDate -Amount ([double]$t.Price) -From ([string]$t.Currency) -To $Currency -Date $d -History $History -FallbackFromEur $FallbackFromEur).Value / $f
        if ($type -eq "Kauf") {
            $fee = (Convert-AmountOnDate -Amount ([double]$t.Fee) -From ([string]$t.Currency) -To $Currency -Date $d -History $History -FallbackFromEur $FallbackFromEur).Value
            $shares += $n; $cost += $n * $px + $fee
        } else {
            $sold = [math]::Min($n, $shares)
            if ($shares -gt 0) { $cost -= $cost * ($sold / $shares) }
            $shares -= $sold
            if ($shares -le 0.000001) { $shares = 0.0; $cost = 0.0 }
        }
        $markers.Add([PSCustomObject]@{ Date = $d; Kind = $(if ($type -eq "Kauf") { "B" } else { "S" }); Price = $px; Shares = $n; Booking = $t })
        $steps.Add([PSCustomObject]@{ Date = $d; Avg = $(if ($shares -gt 0) { $cost / $shares } else { [double]::NaN }); Shares = $shares })
    }
    return [PSCustomObject]@{ Markers = $markers.ToArray(); Steps = $steps.ToArray() }
}

function Get-RangeStartIndex {
    # first index of a daily series inside the range; Months 0 = everything
    param([string[]]$Dates, [int]$Months)
    if ($null -eq $Dates -or $Dates.Count -eq 0) { return 0 }
    if ($Months -le 0) { return 0 }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $cut = [DateTime]::ParseExact($Dates[$Dates.Count - 1], "yyyy-MM-dd", $inv).AddMonths(-$Months).ToString("yyyy-MM-dd")
    for ($i = 0; $i -lt $Dates.Count; $i++) { if ([string]::CompareOrdinal($Dates[$i], $cut) -ge 0) { return [math]::Max(0, [math]::Min($i, $Dates.Count - 2)) } }
    return 0
}

function Get-DateIndex {
    # last index on or before Date; -1 = before the series starts
    param([string[]]$Dates, [string]$Date)
    $lo = 0; $hi = $Dates.Count - 1; $res = -1
    while ($lo -le $hi) {
        $mid = [int][math]::Floor(($lo + $hi) / 2)
        if ([string]::CompareOrdinal($Dates[$mid], $Date) -le 0) { $res = $mid; $lo = $mid + 1 } else { $hi = $mid - 1 }
    }
    return $res
}

function Get-HeroRangeStart {
    # v15.6: first date of a dashboard hero range ("1M", "3M", "YTD", "1Y", "MAX"); "" = whole series
    param([string]$Range, [DateTime]$Today = (Get-Date))
    $t = $Today.Date
    switch ($Range.ToUpper()) {
        "1M"  { return $t.AddMonths(-1).ToString("yyyy-MM-dd") }
        "3M"  { return $t.AddMonths(-3).ToString("yyyy-MM-dd") }
        "YTD" { return (New-Object DateTime(($t.Year - 1), 12, 31)).ToString("yyyy-MM-dd") }
        "1Y"  { return $t.AddYears(-1).ToString("yyyy-MM-dd") }
        default { return "" }
    }
}
