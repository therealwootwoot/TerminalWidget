# ==============================================================================
# core\13-Trading.ps1
# Trading window (Handel): levels, scanner, fees, position size, journal and
# import, marks, archive and replay, period view
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

# v18.0: intraday learning window - levels, scanner, level alerts, position size,
# fees, journal. Pure logic; the window is in ui\12j-Intraday*.ps1.
# Nothing here places orders or gives buy / sell signals.

# ---- data ----------------------------------------------------------------------
function ConvertFrom-IntradayChart {
    # Yahoo chart JSON (intraday interval) -> bars with local day, time of day and session
    param($Json)
    $r = Get-ChartResult $Json
    if ($null -eq $r -or $null -eq $r.meta) { return $null }
    $meta = $r.meta
    $raw = [string]$meta.currency
    $unit = [double](Normalize-CurrencyAndPrice -Price 1.0 -RawCurrency $raw).Price
    $cur = [string](Normalize-CurrencyAndPrice -Price 1.0 -RawCurrency $raw).Currency
    $tp = Get-TradingPeriodInfo -Meta $meta
    $gmt = if ($null -ne $meta.gmtoffset) { [int]$meta.gmtoffset } else { 0 }
    $bars = New-Object System.Collections.Generic.List[object]
    if ($null -ne $r.timestamp -and $null -ne $r.indicators -and $null -ne $r.indicators.quote) {
        $q = @($r.indicators.quote)[0]
        $ts = @($r.timestamp); $o = @($q.open); $h = @($q.high); $l = @($q.low); $c = @($q.close); $v = @($q.volume)
        for ($i = 0; $i -lt [math]::Min($ts.Count, $c.Count); $i++) {
            if ($null -eq $c[$i] -or [double]$c[$i] -le 0) { continue }
            $sec = [long]$ts[$i]
            $off = if ($null -ne $tp) { Get-TpOffsetAt -Tp $tp -TsSec $sec } else { $gmt }
            $local = $sec + $off
            $cl = [double]$c[$i] * $unit
            $op = if ($i -lt $o.Count -and $null -ne $o[$i]) { [double]$o[$i] * $unit } else { $cl }
            $hi = if ($i -lt $h.Count -and $null -ne $h[$i]) { [double]$h[$i] * $unit } else { [math]::Max($op, $cl) }
            $lo = if ($i -lt $l.Count -and $null -ne $l[$i]) { [double]$l[$i] * $unit } else { [math]::Min($op, $cl) }
            $sess = Get-BarSession -TsSec $sec -Tp $tp
            # single off-exchange prints give long wicks outside the regular session (same repair as the main chart)
            if ($sess -ne "R") {
                $top = [math]::Max($op, $cl); $bot = [math]::Min($op, $cl)
                if ($hi -gt ($top * 1.01)) { $hi = $top }
                if ($lo -lt ($bot * 0.99)) { $lo = $bot }
            }
            $bars.Add([PSCustomObject]@{
                Ts = $sec * 1000L; Date = [DateTimeOffset]::FromUnixTimeSeconds($local).UtcDateTime.ToString("yyyy-MM-dd")
                Tod = [int]($local % 86400); Sess = $sess; Ext = ($sess -ne "R")
                Open = $op; High = $hi; Low = $lo; Close = $cl
                Volume = $(if ($i -lt $v.Count -and $null -ne $v[$i]) { [double]$v[$i] } else { 0.0 })
            })
        }
    }
    $price = if ($null -ne $meta.regularMarketPrice) { [double]$meta.regularMarketPrice * $unit } else { 0.0 }
    $priceTs = if ($null -ne $meta.regularMarketTime) { [long]$meta.regularMarketTime } else { 0L }
    # outside the regular session the newest bar is the newer price
    if ($bars.Count -gt 0) {
        $last = $bars[$bars.Count - 1]
        if ($price -le 0 -or ($last.Sess -ne "R" -and [long]($last.Ts / 1000) -gt $priceTs)) { $price = $last.Close; $priceTs = [long]($last.Ts / 1000) }
    }
    return [PSCustomObject]@{
        Symbol = [string]$meta.symbol; Name = $(if ($meta.shortName) { [string]$meta.shortName } else { [string]$meta.symbol })
        Currency = $cur; Exchange = $(if ($null -ne $tp) { [string]$tp.Exchange } else { [string]$meta.exchangeName })
        Price = $price; PriceTs = $priceTs; Tp = $tp; GmtOffset = $gmt; Bars = $bars.ToArray()
    }
}

function Get-PivotLevels {
    # classic floor pivots from the previous day
    param([double]$High, [double]$Low, [double]$Close)
    $p = ($High + $Low + $Close) / 3.0
    return [PSCustomObject]@{ P = $p; R1 = 2 * $p - $Low; S1 = 2 * $p - $High; R2 = $p + ($High - $Low); S2 = $p - ($High - $Low) }
}

function Get-IntradayLevelDefs {
    # Key; German label; English label; can raise a level alert (moving extremes cannot)
    $defs = @(
        @("PrevHigh", "Vortageshoch", "Previous day high", $true), @("PrevLow", "Vortagestief", "Previous day low", $true), @("PrevClose", "Vortagesschluss", "Previous close", $true),
        @("R2", "Pivot R2", "Pivot R2", $true), @("R1", "Pivot R1", "Pivot R1", $true), @("P", "Pivot P", "Pivot P", $true), @("S1", "Pivot S1", "Pivot S1", $true), @("S2", "Pivot S2", "Pivot S2", $true),
        @("WeekHigh", "Vorwochenhoch", "Previous week high", $true), @("WeekLow", "Vorwochentief", "Previous week low", $true),
        @("CurWeekHigh", "Wochenhoch", "Week high", $false), @("CurWeekLow", "Wochentief", "Week low", $false),
        @("MonthHigh", "Monatshoch", "Month high", $false), @("MonthLow", "Monatstief", "Month low", $false),
        @("PrevMonthHigh", "Vormonatshoch", "Previous month high", $true), @("PrevMonthLow", "Vormonatstief", "Previous month low", $true),
        @("PreHigh", "Vorbörse Hoch", "Pre-market high", $true), @("PreLow", "Vorbörse Tief", "Pre-market low", $true),
        @("OrHigh", "Eröffnungsspanne Hoch", "Opening range high", $true), @("OrLow", "Eröffnungsspanne Tief", "Opening range low", $true),
        @("Vwap", "VWAP", "VWAP", $true),
        @("Open", "Eröffnung", "Open", $false), @("DayHigh", "Tageshoch", "Day high", $false), @("DayLow", "Tagestief", "Day low", $false)
    )
    return @(foreach ($d in $defs) { [PSCustomObject]@{ Key = $d[0]; De = $d[1]; En = $d[2]; CanAlert = [bool]$d[3] } })
}

function Get-IntradayLevels {
    # Chart: ConvertFrom-IntradayChart; Daily: ConvertFrom-YahooOhlc (daily bars).
    # The "session day" is the day of the newest intraday bar. Missing values are NaN.
    param($Chart, $Daily, [int]$OpeningMinutes = 15, [long]$NowSec = 0)
    $v = @{}; foreach ($d in Get-IntradayLevelDefs) { $v[$d.Key] = [double]::NaN }
    $res = [PSCustomObject]@{ SessionDate = ""; Values = $v; OrComplete = $false; HasRegular = $false }
    if ($null -eq $Chart -or @($Chart.Bars).Count -eq 0) { return $res }
    $bars = @($Chart.Bars)
    $day = [string]$bars[$bars.Count - 1].Date
    $res.SessionDate = $day
    $today = @($bars | Where-Object { $_.Date -eq $day })
    $reg = @($today | Where-Object { $_.Sess -eq "R" })
    $pre = @($today | Where-Object { $_.Sess -eq "PRE" })
    if ($pre.Count -gt 0) {
        $v.PreHigh = [double]($pre | Measure-Object -Property High -Maximum).Maximum
        $v.PreLow = [double]($pre | Measure-Object -Property Low -Minimum).Minimum
    }
    if ($reg.Count -gt 0) {
        $res.HasRegular = $true
        $v.Open = [double]$reg[0].Open
        $v.DayHigh = [double]($reg | Measure-Object -Property High -Maximum).Maximum
        $v.DayLow = [double]($reg | Measure-Object -Property Low -Minimum).Minimum
        $start = if ($null -ne $Chart.Tp -and -not $Chart.Tp.Is247) { [int]$Chart.Tp.RegStartTod } else { [int]$reg[0].Tod }
        $end = $start + 60 * $OpeningMinutes
        $or = @($reg | Where-Object { $_.Tod -ge $start -and $_.Tod -lt $end })
        if ($or.Count -gt 0) {
            $v.OrHigh = [double]($or | Measure-Object -Property High -Maximum).Maximum
            $v.OrLow = [double]($or | Measure-Object -Property Low -Minimum).Minimum
        }
        $done = (@($reg | Where-Object { $_.Tod -ge $end }).Count -gt 0)
        if (-not $done -and $NowSec -gt 0) {
            $off = if ($null -ne $Chart.Tp) { Get-TpOffsetAt -Tp $Chart.Tp -TsSec $NowSec } else { [int]$Chart.GmtOffset }
            $nowDay = [DateTimeOffset]::FromUnixTimeSeconds($NowSec + $off).UtcDateTime.ToString("yyyy-MM-dd")
            $done = ([string]::CompareOrdinal($nowDay, $day) -gt 0) -or ($nowDay -eq $day -and (($NowSec + $off) % 86400) -ge $end)
        }
        $res.OrComplete = [bool]$done
        $vw = @(Compute-Vwap -Series $reg -GmtOffsetSec ([int]$Chart.GmtOffset))
        if ($vw.Count -gt 0) { $v.Vwap = [double]$vw[$vw.Count - 1] }
    }
    if ($null -ne $Daily -and @($Daily.Dates).Count -gt 0) {
        $dates = [string[]]$Daily.Dates
        $pi0 = -1
        for ($i = 0; $i -lt $dates.Count; $i++) { if ([string]::CompareOrdinal($dates[$i], $day) -lt 0) { $pi0 = $i } }
        if ($pi0 -ge 0) {
            $v.PrevHigh = [double]$Daily.High[$pi0]; $v.PrevLow = [double]$Daily.Low[$pi0]; $v.PrevClose = [double]$Daily.Close[$pi0]
            $pv = Get-PivotLevels -High $v.PrevHigh -Low $v.PrevLow -Close $v.PrevClose
            $v.P = $pv.P; $v.R1 = $pv.R1; $v.R2 = $pv.R2; $v.S1 = $pv.S1; $v.S2 = $pv.S2
        }
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $dt = [DateTime]::ParseExact($day, "yyyy-MM-dd", $inv)
        $monday = $dt.AddDays(-((([int]$dt.DayOfWeek) + 6) % 7))
        $from = $monday.AddDays(-7).ToString("yyyy-MM-dd"); $to = $monday.ToString("yyyy-MM-dd")
        $wh = [double]::NaN; $wl = [double]::NaN
        for ($i = 0; $i -lt $dates.Count; $i++) {
            if ([string]::CompareOrdinal($dates[$i], $from) -lt 0 -or [string]::CompareOrdinal($dates[$i], $to) -ge 0) { continue }
            if ([double]::IsNaN($wh) -or $Daily.High[$i] -gt $wh) { $wh = [double]$Daily.High[$i] }
            if ([double]::IsNaN($wl) -or $Daily.Low[$i] -lt $wl) { $wl = [double]$Daily.Low[$i] }
        }
        $v.WeekHigh = $wh; $v.WeekLow = $wl
        # 20.1.1: this week and this / the previous month from the daily bars; today's bars (not yet in the daily data) are added
        $tdH = $v.DayHigh; $tdL = $v.DayLow
        if ([double]::IsNaN($tdH) -and $today.Count -gt 0) { $tdH = [double]($today | Measure-Object -Property High -Maximum).Maximum; $tdL = [double]($today | Measure-Object -Property Low -Minimum).Minimum }
        $range = {
            param([string]$FromIso, [string]$ToIso, [bool]$WithToday)
            $h = [double]::NaN; $l = [double]::NaN
            for ($i = 0; $i -lt $dates.Count; $i++) {
                if ([string]::CompareOrdinal($dates[$i], $FromIso) -lt 0 -or [string]::CompareOrdinal($dates[$i], $ToIso) -ge 0 -or $dates[$i] -eq $day) { continue }
                if ([double]::IsNaN($h) -or $Daily.High[$i] -gt $h) { $h = [double]$Daily.High[$i] }
                if ([double]::IsNaN($l) -or $Daily.Low[$i] -lt $l) { $l = [double]$Daily.Low[$i] }
            }
            if ($WithToday -and -not [double]::IsNaN($tdH)) { if ([double]::IsNaN($h) -or $tdH -gt $h) { $h = $tdH }; if ([double]::IsNaN($l) -or $tdL -lt $l) { $l = $tdL } }
            return @($h, $l)
        }
        # 20.3.1: up to the session day only - in the replay the daily bars also hold the days after it
        $cw = & $range $monday.ToString("yyyy-MM-dd") $day $true
        $v.CurWeekHigh = [double]$cw[0]; $v.CurWeekLow = [double]$cw[1]
        $m0 = New-Object DateTime ($dt.Year), ($dt.Month), 1
        $cm = & $range $m0.ToString("yyyy-MM-dd") $day $true
        $v.MonthHigh = [double]$cm[0]; $v.MonthLow = [double]$cm[1]
        $pm = & $range $m0.AddMonths(-1).ToString("yyyy-MM-dd") $m0.ToString("yyyy-MM-dd") $false
        $v.PrevMonthHigh = [double]$pm[0]; $v.PrevMonthLow = [double]$pm[1]
    }
    return $res
}

function Get-IntradayScan {
    # gap, day change, relative volume (completed bars up to the same time of day, at least 3 earlier days), distance to VWAP
    param($Chart, $Levels, $History = $null)
    $o = [PSCustomObject]@{ Price = [double]::NaN; ChangePct = [double]::NaN; GapPct = [double]::NaN; RelVol = [double]::NaN; VwapDistPct = [double]::NaN }
    if ($null -eq $Chart -or $null -eq $Levels) { return $o }
    $v = $Levels.Values
    if ($Chart.Price -gt 0) { $o.Price = [double]$Chart.Price }
    if (-not [double]::IsNaN($v.PrevClose) -and $v.PrevClose -gt 0) {
        if (-not [double]::IsNaN($o.Price)) { $o.ChangePct = ($o.Price / $v.PrevClose - 1.0) * 100.0 }
        if (-not [double]::IsNaN($v.Open)) { $o.GapPct = ($v.Open / $v.PrevClose - 1.0) * 100.0 }
    }
    if (-not [double]::IsNaN($v.Vwap) -and $v.Vwap -gt 0 -and -not [double]::IsNaN($o.Price)) { $o.VwapDistPct = ($o.Price / $v.Vwap - 1.0) * 100.0 }
    if ($null -ne $History -and $Levels.HasRegular) {
        $day = $Levels.SessionDate
        $todayReg = @(@($Chart.Bars) | Where-Object { $_.Date -eq $day -and $_.Sess -eq "R" })
        if ($todayReg.Count -ge 2) {
            $cut = [int]$todayReg[$todayReg.Count - 1].Tod   # the newest bar is still forming
            $now = 0.0; foreach ($b in $todayReg) { if ($b.Tod -lt $cut) { $now += $b.Volume } }
            $sum = @{}
            foreach ($b in @($History.Bars)) {
                if ($b.Sess -ne "R" -or [string]::CompareOrdinal([string]$b.Date, $day) -ge 0 -or $b.Tod -ge $cut) { continue }
                $sum[$b.Date] = [double]$sum[$b.Date] + [double]$b.Volume
            }
            $vals = @($sum.Values | Where-Object { $_ -gt 0 })
            if ($vals.Count -ge 3 -and $now -gt 0) {
                $avg = [double]($vals | Measure-Object -Average).Average
                if ($avg -gt 0) { $o.RelVol = $now / $avg }
            }
        }
    }
    return $o
}

function Get-LevelCrossAlerts {
    # a level is hit when the price moves from one side to it or through it between two refreshes.
    # Fired: hashtable "SYM|date|level" (one alert per level and day); it is updated.
    param([string]$Symbol, [string]$SessionDate, [double]$PrevPrice, [double]$Price, $Values, [string[]]$EnabledKeys, [hashtable]$Fired)
    $out = @()
    if ([double]::IsNaN($PrevPrice) -or [double]::IsNaN($Price) -or $PrevPrice -le 0 -or $Price -le 0 -or -not $SessionDate) { return $out }
    foreach ($d in Get-IntradayLevelDefs) {
        if (-not $d.CanAlert -or $EnabledKeys -notcontains $d.Key) { continue }
        $lv = [double]$Values[$d.Key]
        if ([double]::IsNaN($lv)) { continue }
        $up = ($PrevPrice -lt $lv -and $Price -ge $lv)
        $down = ($PrevPrice -gt $lv -and $Price -le $lv)
        if (-not ($up -or $down)) { continue }
        $key = "{0}|{1}|{2}" -f $Symbol.ToUpper(), $SessionDate, $d.Key
        if ($Fired.ContainsKey($key)) { continue }
        $Fired[$key] = $true
        $out += [PSCustomObject]@{ Symbol = $Symbol.ToUpper(); Key = $d.Key; Level = $lv; Up = $up; Price = $Price }
    }
    return $out
}

function Get-PriceAgeText {
    param([long]$PriceTs, [long]$NowSec, [string]$Language = "DE")
    if ($PriceTs -le 0) { return "-" }
    $s = [math]::Max(0, $NowSec - $PriceTs)
    if ($s -lt 90) { return ("{0} s" -f [int]$s) }
    if ($s -lt 5400) { return ("{0} min" -f [int][math]::Round($s / 60.0)) }
    if ($s -lt 172800) { return ("{0} h" -f [int][math]::Round($s / 3600.0)) }
    return ("{0} {1}" -f [int][math]::Floor($s / 86400.0), $(if ($Language -eq "EN") { "days" } else { "Tage" }))
}

function Get-IntradaySymbolList {
    # up to 10 symbols, upper case, no duplicates
    param($Items)
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($x in @($Items)) {
        foreach ($p in @(([string]$x) -split '[\s,;]+')) {
            $s = $p.Trim().ToUpperInvariant()
            if ($s -match '^[A-Z0-9\^][A-Z0-9\.\-=\^]{0,19}$' -and -not $out.Contains($s) -and $out.Count -lt 10) { $out.Add($s) }
        }
    }
    return $out.ToArray()
}

# ---- fees and position size ------------------------------------------------------
function New-FeeProfile {
    param([string]$Id, [string]$Name, [string]$Type, [double]$PerUnit = 0, [double]$Percent = 0, [double]$Min = 0, [double]$MaxPercent = 0, [double]$Max = 0, [double]$FxValuePct = 0, [double]$FxResultPct = 0, [string]$Checked = "", [string]$Source = "", [string]$Note = "")
    return [PSCustomObject]@{ Id = $Id; Name = $Name; Type = $Type; PerUnit = $PerUnit; Percent = $Percent; Min = $Min; MaxPercent = $MaxPercent; Max = $Max; ExtraPerOrder = 0.0; ExtraPerUnit = 0.0; FxValuePct = $FxValuePct; FxResultPct = $FxResultPct; Checked = $Checked; Source = $Source; Note = $Note }
}

function Get-DefaultFeeProfiles {
    # Commission amounts are in the currency of the instrument. Checked 2026-12-01; all values can be edited in the window.
    $d = "2026-12-01"
    $t212 = "helpcentre.trading212.com"
    $ib = "interactivebrokers.ie/en/pricing"
    return @(
        (New-FeeProfile -Id "t212-cfd" -Name "Trading 212 CFD" -Type "CFD" -FxResultPct 0.5 -Checked $d -Source $t212 -Note "Spread und Übernachtzinsen kommen dazu (laut App je Produkt).")
        (New-FeeProfile -Id "ibkr-cfd-us" -Name "IBKR CFD US-Aktien" -Type "CFD" -PerUnit 0.005 -Min 1 -Checked $d -Source "interactivebrokers.co.uk/en/pricing/commissions-cfd-share.php" -Note "Britische IBKR-Seite; Spread, Finanzierung und Währungstausch nicht enthalten.")
        (New-FeeProfile -Id "ibkr-cfd-eur" -Name "IBKR CFD Europa (EUR)" -Type "CFD" -Percent 0.05 -Min 3 -Checked $d -Source "interactivebrokers.co.uk/en/pricing/commissions-cfd-share.php" -Note "Britische IBKR-Seite; Spread, Finanzierung und Währungstausch nicht enthalten.")
        (New-FeeProfile -Id "t212-invest" -Name "Trading 212 Invest (Aktien/ETFs)" -Type "Stock" -FxValuePct 0.15 -Checked $d -Source $t212 -Note "Steuern und Börsenabgaben je Markt nicht enthalten.")
        (New-FeeProfile -Id "ibkr-us-fixed" -Name "IBKR US-Aktien Fixed" -Type "Stock" -PerUnit 0.005 -Min 1 -MaxPercent 1 -Checked $d -Source $ib -Note "Währungstausch nicht enthalten.")
        (New-FeeProfile -Id "ibkr-us-tiered" -Name "IBKR US-Aktien Tiered (erste Stufe)" -Type "Stock" -PerUnit 0.0035 -Min 0.35 -MaxPercent 1 -Checked $d -Source $ib -Note "Börsen-, Clearing- und Abgaben kommen dazu (Felder '+ Order' / '+ Stück').")
        (New-FeeProfile -Id "ibkr-eu-fixed" -Name "IBKR DE/AT-Aktien Fixed (SmartRouting)" -Type "Stock" -Percent 0.05 -Min 3 -Checked $d -Source $ib -Note "Währungstausch nicht enthalten.")
        (New-FeeProfile -Id "ibkr-eu-tiered" -Name "IBKR DE/AT-Aktien Tiered (erste Stufe)" -Type "Stock" -Percent 0.05 -Min 1.25 -Max 29 -Checked $d -Source $ib -Note "Börsen- und Clearingentgelte kommen dazu (Felder '+ Order' / '+ Stück').")
        (New-FeeProfile -Id "ibkr-opt-us" -Name "IBKR US-Optionen Fixed" -Type "Option" -PerUnit 0.65 -Min 1 -Checked $d -Source "interactivebrokers.ie/en/pricing/commissions-home.php" -Note "Obergrenze je Kontrakt; Abgaben können dazukommen.")
        (New-FeeProfile -Id "ibkr-fut-us" -Name "IBKR US-Futures Fixed" -Type "Future" -PerUnit 0.85 -Checked $d -Source "interactivebrokers.ie/en/pricing/commissions-home.php" -Note "Obergrenze je Kontrakt; Börsengebühren kommen dazu (Felder '+ Order' / '+ Stück').")
        (New-FeeProfile -Id "manual" -Name "Ohne Gebühren / selbst eingetragen" -Type "Any")
    )
}

function Merge-FeeProfiles {
    # saved (edited) values win; profiles added in later versions appear automatically
    param($Saved)
    $num = @("PerUnit", "Percent", "Min", "MaxPercent", "Max", "ExtraPerOrder", "ExtraPerUnit", "FxValuePct", "FxResultPct")
    $out = @()
    foreach ($def in Get-DefaultFeeProfiles) {
        $s = @(@($Saved) | Where-Object { $null -ne $_ -and [string]$_.Id -eq $def.Id }) | Select-Object -First 1
        if ($null -ne $s) {
            foreach ($n in $num) { if ($null -ne $s.PSObject.Properties[$n]) { $def.$n = [math]::Max(0.0, [double]$s.$n) } }
            if ($null -ne $s.PSObject.Properties["Checked"]) { $def.Checked = [string]$s.Checked }
        }
        $out += $def
    }
    return $out
}

function Get-OrderFee {
    # commission of ONE order in the currency of the instrument
    param($FeeProfile, [double]$Qty, [double]$Price, [double]$Multiplier = 1)
    if ($null -eq $FeeProfile -or $Qty -le 0) { return 0.0 }
    $value = $Qty * [math]::Max(0.0, $Price) * $Multiplier
    $fee = [double]$FeeProfile.PerUnit * $Qty + [double]$FeeProfile.Percent / 100.0 * $value
    if ($fee -lt [double]$FeeProfile.Min) { $fee = [double]$FeeProfile.Min }
    # a percent cap also wins over the minimum (IBKR US shares)
    if ([double]$FeeProfile.MaxPercent -gt 0) { $fee = [math]::Min($fee, [double]$FeeProfile.MaxPercent / 100.0 * $value) }
    if ([double]$FeeProfile.Max -gt 0) { $fee = [math]::Min($fee, [double]$FeeProfile.Max) }
    return $fee + [double]$FeeProfile.ExtraPerOrder + [double]$FeeProfile.ExtraPerUnit * $Qty
}

function Get-TradeCosts {
    # result of buying and selling (or the reverse), amounts in ACCOUNT currency.
    # FxRate: account currency per 1 unit of the instrument currency. Spread: price units, counted once per round trip.
    # NoExitOrder: an option that expires worthless needs no second order.
    param($FeeProfile, [double]$Qty, [double]$Entry, [double]$Exit, [string]$Direction = "Long", [double]$Multiplier = 1, [double]$FxRate = 1, [bool]$Foreign = $false, [double]$Spread = 0, [bool]$NoExitOrder = $false)
    $sign = if ($Direction -eq "Short") { -1.0 } else { 1.0 }
    $gross = ($Exit - $Entry) * $sign * $Qty * $Multiplier * $FxRate
    $comm = Get-OrderFee -FeeProfile $FeeProfile -Qty $Qty -Price $Entry -Multiplier $Multiplier
    if (-not $NoExitOrder) { $comm += Get-OrderFee -FeeProfile $FeeProfile -Qty $Qty -Price $Exit -Multiplier $Multiplier }
    $comm *= $FxRate
    $spr = $Spread * $Qty * $Multiplier * $FxRate
    $fx = 0.0
    if ($Foreign -and $null -ne $FeeProfile) {
        $fx = [double]$FeeProfile.FxValuePct / 100.0 * ($Entry + $Exit) * $Qty * $Multiplier * $FxRate
        $fx += [double]$FeeProfile.FxResultPct / 100.0 * [math]::Abs($gross - $spr)
    }
    $costs = $comm + $spr + $fx
    return [PSCustomObject]@{ Gross = $gross; Commission = $comm; Spread = $spr; FxFee = $fx; Costs = $costs; Net = $gross - $costs }
}

function Get-BreakEvenPrice {
    # exit price at which the result after all costs is zero; NaN when it cannot be reached
    param($FeeProfile, [double]$Qty, [double]$Entry, [string]$Direction = "Long", [double]$Multiplier = 1, [double]$FxRate = 1, [bool]$Foreign = $false, [double]$Spread = 0)
    if ($Qty -le 0 -or $Entry -le 0 -or $FxRate -le 0 -or $Multiplier -le 0) { return [double]::NaN }
    $a = $Entry
    $b = if ($Direction -eq "Short") { 0.0 } else { $Entry * 3.0 + $Spread * 3.0 }
    $netAt = { param([double]$x) (Get-TradeCosts -FeeProfile $FeeProfile -Qty $Qty -Entry $Entry -Exit $x -Direction $Direction -Multiplier $Multiplier -FxRate $FxRate -Foreign $Foreign -Spread $Spread).Net }
    if ((& $netAt $a) -ge -1e-9) { return $Entry }
    if ((& $netAt $b) -lt 0) { return [double]::NaN }
    for ($i = 0; $i -lt 60; $i++) {
        $m = ($a + $b) / 2.0
        if ((& $netAt $m) -ge 0) { $b = $m } else { $a = $m }
    }
    return $b
}

function Get-ContractMultiplier {
    # futures: value of 1.00 price move = tick value / tick size
    param([double]$TickSize, [double]$TickValue)
    if ($TickSize -le 0 -or $TickValue -le 0) { return [double]::NaN }
    return $TickValue / $TickSize
}

function Get-MaxRiskAmount {
    # Mode "Fixed": Value is an amount; "Percent": percent of the typed account size
    param([string]$Mode, [double]$Value, [double]$AccountSize = 0)
    if ($Value -le 0) { return 0.0 }
    if ($Mode -eq "Percent") { return [math]::Max(0.0, $AccountSize) * $Value / 100.0 }
    return $Value
}

function Get-PositionPlan {
    # Type: CFD / Stock / Option / Future. For options all prices are premiums and only buying is covered.
    # Qty 0 = use the suggested quantity (largest one whose loss at the stop, with all costs, stays within MaxRisk).
    param([string]$Type = "CFD", [string]$Direction = "Long", [double]$Entry = 0, [double]$Stop = [double]::NaN, [double]$Target = [double]::NaN,
          [double]$MaxRisk = 0, [double]$FxRate = 1, [bool]$Foreign = $false, $FeeProfile = $null, [double]$Multiplier = 1, [double]$Step = 1,
          [double]$Leverage = 1, [double]$MarginPerUnit = 0, [double]$Spread = 0, [double]$Qty = 0)
    $o = [PSCustomObject]@{
        Ok = $false; Error = ""; Direction = $Direction; SuggestedQty = [double]::NaN; Qty = [double]::NaN; StopState = "ok"
        PositionValue = [double]::NaN; Margin = [double]::NaN; RiskAmount = [double]::NaN; RewardAmount = [double]::NaN
        RewardRisk = [double]::NaN; GrossRewardRisk = [double]::NaN; BreakEven = [double]::NaN; RoundTripCosts = [double]::NaN
    }
    if ($Type -eq "Option") { $Direction = "Long"; $o.Direction = "Long" }
    if ($Entry -le 0) { $o.Error = "entry"; return $o }
    if ($FxRate -le 0) { $o.Error = "fx"; return $o }
    if ($Multiplier -le 0 -or [double]::IsNaN($Multiplier)) { $o.Error = "multiplier"; return $o }
    if ($Step -le 0) { $Step = 1 }
    $noStop = [double]::IsNaN($Stop) -or ($Stop -le 0 -and -not ($Type -eq "Option" -and $Stop -eq 0))
    $exitStop = $Stop
    if ($noStop) {
        $o.StopState = "none"
        if ($Type -eq "Option") { $exitStop = 0.0 }   # without a stop the whole premium is at risk
    } elseif (($Direction -eq "Long" -and $Stop -ge $Entry) -or ($Direction -eq "Short" -and $Stop -le $Entry)) { $o.StopState = "wrong" }
    $canRisk = ($o.StopState -eq "ok") -or ($o.StopState -eq "none" -and $Type -eq "Option")
    $worthless = ($Type -eq "Option" -and $exitStop -eq 0)
    $lossAt = {
        param([double]$q)
        -1.0 * (Get-TradeCosts -FeeProfile $FeeProfile -Qty $q -Entry $Entry -Exit $exitStop -Direction $Direction -Multiplier $Multiplier -FxRate $FxRate -Foreign $Foreign -Spread $Spread -NoExitOrder $worthless).Net
    }
    if ($canRisk -and $MaxRisk -gt 0) {
        $perStep = [math]::Abs($Entry - $exitStop) * $Step * $Multiplier * $FxRate
        $lo = 0L; $hi = [long][math]::Floor($MaxRisk / $perStep) + 1L
        while ($lo -lt $hi) {
            $mid = [long][math]::Floor(($lo + $hi + 1) / 2.0)
            if ((& $lossAt ($mid * $Step)) -le ($MaxRisk + 1e-7)) { $lo = $mid } else { $hi = $mid - 1 }
        }
        $o.SuggestedQty = [math]::Round($lo * $Step, 6)
    }
    $use = if ($Qty -gt 0) { $Qty } else { $o.SuggestedQty }
    if ([double]::IsNaN($use) -or $use -le 0) { $o.Ok = $true; $o.Qty = $(if ([double]::IsNaN($use)) { $use } else { 0.0 }); return $o }
    $o.Qty = $use
    $o.PositionValue = $use * $Entry * $Multiplier * $FxRate
    $o.Margin = switch ($Type) {
        "CFD"    { $o.PositionValue / [math]::Max(1.0, $Leverage) }
        "Future" { if ($MarginPerUnit -gt 0) { $MarginPerUnit * $use * $FxRate } else { [double]::NaN } }
        default  { $o.PositionValue }
    }
    if ($canRisk) { $o.RiskAmount = & $lossAt $use }
    $flat = Get-TradeCosts -FeeProfile $FeeProfile -Qty $use -Entry $Entry -Exit $Entry -Direction $Direction -Multiplier $Multiplier -FxRate $FxRate -Foreign $Foreign -Spread $Spread
    $o.RoundTripCosts = $flat.Costs
    $o.BreakEven = Get-BreakEvenPrice -FeeProfile $FeeProfile -Qty $use -Entry $Entry -Direction $Direction -Multiplier $Multiplier -FxRate $FxRate -Foreign $Foreign -Spread $Spread
    $goodTarget = (-not [double]::IsNaN($Target)) -and (($Direction -eq "Long" -and $Target -gt $Entry) -or ($Direction -eq "Short" -and $Target -lt $Entry -and $Target -ge 0))
    if ($goodTarget) {
        $t = Get-TradeCosts -FeeProfile $FeeProfile -Qty $use -Entry $Entry -Exit $Target -Direction $Direction -Multiplier $Multiplier -FxRate $FxRate -Foreign $Foreign -Spread $Spread
        $o.RewardAmount = $t.Net
        if ($canRisk -and $o.RiskAmount -gt 0) {
            $o.RewardRisk = $t.Net / $o.RiskAmount
            $o.GrossRewardRisk = [math]::Abs($Target - $Entry) / [math]::Abs($Entry - $exitStop)
        }
    }
    $o.Ok = $true
    return $o
}

function Get-RuleWarnings {
    # warnings only, nothing is blocked. Returns codes.
    param($Plan, [double]$MaxRisk = 0, [double]$MinRewardRisk = 0, [double]$AccountSize = 0, [double]$DayResult = 0, [double]$DailyLossLimit = 0)
    $out = @()
    if ($null -ne $Plan) {
        if ($Plan.StopState -eq "none") { $out += "NoStop" }
        if ($Plan.StopState -eq "wrong") { $out += "StopSide" }
        if ($MaxRisk -gt 0 -and -not [double]::IsNaN($Plan.RiskAmount) -and $Plan.RiskAmount -gt ($MaxRisk + 0.005)) { $out += "RiskTooHigh" }
        if ($MaxRisk -gt 0 -and -not [double]::IsNaN($Plan.SuggestedQty) -and $Plan.SuggestedQty -le 0) { $out += "TooSmall" }
        if ($MinRewardRisk -gt 0 -and -not [double]::IsNaN($Plan.RewardRisk) -and $Plan.RewardRisk -lt $MinRewardRisk) { $out += "LowRewardRisk" }
        if ($AccountSize -gt 0 -and -not [double]::IsNaN($Plan.Margin) -and $Plan.Margin -gt $AccountSize) { $out += "MarginAboveAccount" }
    }
    if (Test-DailyLossReached -DayResult $DayResult -Limit $DailyLossLimit) { $out += "DailyLimit" }
    return $out
}

function Test-DailyLossReached {
    param([double]$DayResult, [double]$Limit)
    return ($Limit -gt 0 -and $DayResult -le (-1.0 * $Limit + 0.005))
}

# ---- journal ----------------------------------------------------------------------
function ConvertTo-JournalEntry {
    # normalises a saved or new entry; $null without symbol or date
    param($Raw)
    if ($null -eq $Raw -or -not $Raw.Symbol -or -not ([string]$Raw.Date -match '^\d{4}-\d{2}-\d{2}$')) { return $null }
    $num = { param($x) if ($null -eq $x -or "$x" -eq "" -or "$x" -eq "NaN") { $null } else { [double]$x } }
    $str = { param($x, $d) if ($null -eq $x -or "$x" -eq "") { $d } else { [string]$x } }
    return [PSCustomObject]@{
        Id = (& $str $Raw.Id ([Guid]::NewGuid().ToString("N")))
        Date = [string]$Raw.Date; Time = (& $str $Raw.Time "")
        ExitDate = (& $str $Raw.ExitDate ""); ExitTime = (& $str $Raw.ExitTime "")
        Symbol = ([string]$Raw.Symbol).Trim().ToUpperInvariant()
        Instrument = (& $str $Raw.Instrument "CFD"); Direction = (& $str $Raw.Direction "Long")
        Practice = [bool]$Raw.Practice; Setup = (& $str $Raw.Setup "").Trim()
        Qty = (& $num $Raw.Qty); Entry = (& $num $Raw.Entry); Stop = (& $num $Raw.Stop); Target = (& $num $Raw.Target); Exit = (& $num $Raw.Exit)
        Currency = (& $str $Raw.Currency ""); AccountCurrency = (& $str $Raw.AccountCurrency "EUR")
        RiskAmount = (& $num $Raw.RiskAmount); Fees = (& $num $Raw.Fees); Result = (& $num $Raw.Result)
        Multiplier = $(if ($null -ne (& $num $Raw.Multiplier)) { & $num $Raw.Multiplier } else { 1.0 })
        FxRate = $(if ($null -ne (& $num $Raw.FxRate)) { & $num $Raw.FxRate } else { 1.0 })
        FeeProfileId = (& $str $Raw.FeeProfileId "manual"); Spread = $(if ($null -ne (& $num $Raw.Spread)) { & $num $Raw.Spread } else { 0.0 })
        Note = (& $str $Raw.Note ""); ResultManual = [bool]$Raw.ResultManual; RiskManual = [bool]$Raw.RiskManual
        Swing = [bool]$Raw.Swing   # 20.5: multi-day trade, kept apart from the intraday statistics
    }
}

function Get-RMultiple {
    param($Entry)
    if ($null -eq $Entry.Result -or $null -eq $Entry.RiskAmount -or [double]$Entry.RiskAmount -le 0) { return [double]::NaN }
    return [double]$Entry.Result / [double]$Entry.RiskAmount
}

function Get-JournalGroup {
    param([array]$Items, [string]$Name)
    $wins = 0; $sum = 0.0; $rs = 0.0; $rn = 0
    foreach ($e in @($Items)) {
        $sum += [double]$e.Result
        if ([double]$e.Result -gt 0) { $wins++ }
        $r = Get-RMultiple $e
        if (-not [double]::IsNaN($r)) { $rs += $r; $rn++ }
    }
    $n = @($Items).Count
    return [PSCustomObject]@{ Name = $Name; Count = $n; Wins = $wins; WinRate = $(if ($n) { 100.0 * $wins / $n } else { [double]::NaN }); Total = $sum; AvgR = $(if ($rn) { $rs / $rn } else { [double]::NaN }); RCount = $rn }
}

function Get-JournalStats {
    # closed trades of one mode (practice or real) in one account currency.
    # A win is a result above zero. Hours are the hour of the entry. Drawdown: largest fall of the summed result from an earlier high (start = 0).
    # 20.5: -Swing $true counts only swing trades, the default only intraday trades
    param([array]$Entries, [bool]$Practice, [string]$AccountCurrency = "EUR", [bool]$Swing = $false)
    $mine = @(@($Entries) | Where-Object { $null -ne $_ -and [bool]$_.Practice -eq $Practice -and [bool]$_.Swing -eq $Swing })
    $closed = @($mine | Where-Object { $null -ne $_.Result -and [string]$_.AccountCurrency -eq $AccountCurrency } |
        Sort-Object @{ Expression = { "{0} {1}" -f $(if ($_.ExitDate) { $_.ExitDate } else { $_.Date }), $(if ($_.ExitTime) { $_.ExitTime } else { $_.Time }) } }, Date, Time)
    $all = Get-JournalGroup -Items $closed -Name "all"
    $curve = New-Object System.Collections.Generic.List[double]
    $sum = 0.0; $peak = 0.0; $dd = 0.0
    foreach ($e in $closed) {
        $sum += [double]$e.Result; $curve.Add($sum)
        if ($sum -gt $peak) { $peak = $sum }
        if (($peak - $sum) -gt $dd) { $dd = $peak - $sum }
    }
    $bySetup = @($closed | Group-Object -Property { if ($_.Setup) { $_.Setup } else { "-" } } | Sort-Object Name | ForEach-Object { Get-JournalGroup -Items @($_.Group) -Name $_.Name })
    $byHour = @($closed | Group-Object -Property { if ([string]$_.Time -match '^(\d{1,2}):') { "{0:00}:00" -f [int]$Matches[1] } else { "-" } } | Sort-Object Name | ForEach-Object { Get-JournalGroup -Items @($_.Group) -Name $_.Name })
    return [PSCustomObject]@{
        Overall = $all; Open = @($mine | Where-Object { $null -eq $_.Result }).Count
        OtherCurrency = @($mine | Where-Object { $null -ne $_.Result -and [string]$_.AccountCurrency -ne $AccountCurrency }).Count
        Curve = $curve.ToArray(); MaxDrawdown = $dd; BySetup = $bySetup; ByHour = $byHour
    }
}

function Get-JournalDayResult {
    # summed result of the trades closed on one day
    param([array]$Entries, [string]$Date, [bool]$Practice, [string]$AccountCurrency = "EUR", [bool]$Swing = $false)
    $sum = 0.0
    foreach ($e in @($Entries)) {
        if ($null -eq $e -or $null -eq $e.Result -or [bool]$e.Practice -ne $Practice -or [string]$e.AccountCurrency -ne $AccountCurrency -or [bool]$e.Swing -ne $Swing) { continue }
        $d = if ($e.ExitDate) { [string]$e.ExitDate } else { [string]$e.Date }
        if ($d -eq $Date) { $sum += [double]$e.Result }
    }
    return $sum
}

# ---- learning help -------------------------------------------------------------------
function Get-IntradayGlossary {
    $g = @(
        @("Long / Short", "Long: Gewinn bei steigendem Kurs. Short: Gewinn bei fallendem Kurs. Bei Short ist der mögliche Verlust ohne Stop nicht begrenzt.", "Long gains when the price rises, short gains when it falls. A short position without a stop has no loss limit."),
        @("Stop", "Kurs, bei dem du aussteigst, wenn der Trade nicht aufgeht. Ein Stop ist keine Garantie: bei Kurssprüngen kann die Ausführung schlechter sein.", "The price at which you get out when the trade fails. It is no guarantee: in a gap the fill can be worse."),
        @("R und Chance/Risiko", "1 R ist dein geplantes Risiko. +2 R heißt doppelt so viel gewonnen wie riskiert. Chance/Risiko = Gewinn am Ziel geteilt durch Verlust am Stop.", "1 R is the planned risk. +2 R means twice the risk was won. Reward/risk is the gain at the target divided by the loss at the stop."),
        @("Break-even", "Ausstiegskurs, bei dem nach Spread, Gebühren und Währungsgebühr genau null bleibt.", "The exit price at which exactly zero is left after spread, fees and the currency fee."),
        @("Spread", "Abstand zwischen Kauf- und Verkaufskurs. Er kostet bei jedem Trade und ist bei dünn gehandelten Werten größer.", "The gap between buy and sell price. Every trade pays it; it is wider in thinly traded instruments."),
        @("CFD, Hebel, Margin", "Ein CFD bildet eine Kursbewegung ab, ohne dass du den Wert besitzt. Margin ist die hinterlegte Sicherheit = Positionswert / Hebel. Gewinn und Verlust rechnen mit dem vollen Positionswert.", "A CFD tracks a price without owning the asset. Margin is the deposit = position value / leverage. Gains and losses use the full position value."),
        @("Übernachtfinanzierung", "Zinsen für CFD-Positionen, die über den Handelsschluss hinaus offen bleiben. Der Rechner enthält sie nicht.", "Interest on CFD positions held past the close. The calculator does not include it."),
        @("VWAP", "Volumengewichteter Durchschnittskurs des Tages (nur Haupthandel). Ohne verlässliches Volumen wird er nicht gezeigt.", "Volume-weighted average price of the day (regular session only). Without reliable volume it is not shown."),
        @("Eröffnungsspanne", "Hoch und Tief der ersten 5, 15 oder 30 Minuten des Haupthandels.", "High and low of the first 5, 15 or 30 minutes of the regular session."),
        @("Pivot-Punkte", "Aus dem Vortag berechnet: P=(H+T+S)/3, R1=2P-T, S1=2P-H, R2=P+(H-T), S2=P-(H-T). Es sind Rechenmarken, keine Vorhersage.", "From the previous day: P=(H+L+C)/3, R1=2P-L, S1=2P-H, R2=P+(H-L), S2=P-(H-L). Calculated levels, not a forecast."),
        @("Gap", "Abstand der heutigen Eröffnung vom Vortagesschluss.", "Distance of today's open from the previous close."),
        @("Relatives Volumen", "Heutiges Volumen bis jetzt im Vergleich zum Schnitt früherer Tage bis zur selben Uhrzeit. 2,0 = doppelt so viel.", "Today's volume so far against the average of earlier days up to the same time. 2.0 = twice as much."),
        @("Trefferquote", "Anteil der Trades mit Gewinn. Allein sagt sie wenig: wichtig ist auch, wie groß Gewinne und Verluste sind (durchschnittliches R).", "Share of winning trades. On its own it says little: the size of wins and losses (average R) matters too."),
        @("Drawdown", "Größter Rückgang der aufsummierten Ergebnisse von einem früheren Höchststand.", "Largest fall of the summed results from an earlier high."),
        @("Option, Prämie", "Der Rechner deckt nur den Kauf von Optionen ab. Die Prämie kann vollständig verloren gehen; sie ändert sich auch durch Zeit und Schwankung, nicht nur durch den Kurs.", "The calculator only covers buying options. The whole premium can be lost; it also changes with time and volatility, not only with the price."),
        @("Future, Tick", "Ein Tick ist die kleinste Kursstufe. Wert einer Bewegung = Ticks x Tickwert x Kontrakte. Futures sind gehebelt, der Verlust kann die Margin übersteigen.", "A tick is the smallest price step. Value of a move = ticks x tick value x contracts. Futures are leveraged; the loss can exceed the margin.")
    )
    return @(foreach ($x in $g) { [PSCustomObject]@{ Term = $x[0]; De = $x[1]; En = $x[2] } })
}

function Get-DefaultChecklist {
    return @("Ich habe einen Stop und weiß, warum er dort liegt.", "Das Risiko liegt innerhalb meines Maximums.", "Chance/Risiko passt zu meiner Regel.", "Ich habe Spread und Gebühren angesehen.", "Ich kenne Termine, die heute den Kurs bewegen können.", "Mein Tagesverlustlimit ist nicht erreicht.", "Ich handle nach Plan, nicht um Verluste zurückzuholen.")
}

function ConvertFrom-UserNumber {
    # "1.234,5", "1234.5", "1,5" -> number; NaN when empty or not a number. With only one kind of mark it is the decimal mark.
    param([string]$Text)
    $t = ([string]$Text).Trim() -replace '[\s'']', ''
    if (-not $t) { return [double]::NaN }
    $c = $t.LastIndexOf(','); $d = $t.LastIndexOf('.')
    if ($c -ge 0 -and $d -ge 0) { if ($c -gt $d) { $t = $t.Replace('.', '').Replace(',', '.') } else { $t = $t.Replace(',', '') } }
    elseif ($c -ge 0) { $t = $t.Replace(',', '.') }
    $v = 0.0
    if ([double]::TryParse($t, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
    return [double]::NaN
}

function Complete-JournalEntry {
    # fills planned risk, fees and result from the prices; a result typed by hand (ResultManual) is left alone
    param($Entry, $FeeProfile)
    $e = $Entry
    $foreign = ($e.Currency -and $e.Currency -ne $e.AccountCurrency)
    $has = ($null -ne $e.Qty -and $e.Qty -gt 0 -and $null -ne $e.Entry -and $e.Entry -gt 0)
    if ($has -and $null -eq $e.RiskAmount -and $null -ne $e.Stop) {
        $stopOk = if ($e.Instrument -eq "Option" -or $e.Direction -eq "Long") { $e.Stop -lt $e.Entry } else { $e.Stop -gt $e.Entry }
        if ($stopOk) {
            $r = Get-TradeCosts -FeeProfile $FeeProfile -Qty $e.Qty -Entry $e.Entry -Exit $e.Stop -Direction $e.Direction -Multiplier $e.Multiplier -FxRate $e.FxRate -Foreign $foreign -Spread $e.Spread -NoExitOrder ($e.Instrument -eq "Option" -and $e.Stop -eq 0)
            $e.RiskAmount = [math]::Round(-1.0 * $r.Net, 2)
        }
    }
    $manual = ($null -ne $e.PSObject.Properties["ResultManual"] -and [bool]$e.ResultManual)
    if (-not $manual) {
        if ($has -and $null -ne $e.Exit) {
            $r = Get-TradeCosts -FeeProfile $FeeProfile -Qty $e.Qty -Entry $e.Entry -Exit $e.Exit -Direction $e.Direction -Multiplier $e.Multiplier -FxRate $e.FxRate -Foreign $foreign -Spread $e.Spread -NoExitOrder ($e.Instrument -eq "Option" -and $e.Exit -eq 0)
            $e.Fees = [math]::Round($r.Costs, 2); $e.Result = [math]::Round($r.Net, 2)
            if (-not $e.ExitDate) { $e.ExitDate = $e.Date }
        } else { $e.Result = $null; $e.Fees = $null }
    }
    return $e
}

# ---- journal import from broker CSV files (18.0) ------------------------------
# Only closed trades are imported, always as real trades. Account numbers and
# names in a file are never read. Times: Trading 212 files are in UTC; the IBKR
# Flex file has no time zone, so the caller chooses it.
function Get-JournalCsvKind {
    param([string[]]$Headers)
    $has = { param([string[]]$need) foreach ($n in $need) { if ($Headers -notcontains $n) { return $false } } return $true }
    if (& $has @("Record Type", "Position ID", "Account currency", "Total result (account currency)", "Date closed (UTC)")) { return "T212" }
    if (& $has @("AssetClass", "Symbol", "Buy/Sell", "Quantity", "TradePrice", "IBCommission", "CurrencyPrimary", "FXRateToBase", "FifoPnlRealized", "Open/CloseIndicator", "TradeID", "DateTime")) { return "IBKR" }
    return ""
}

function ConvertFrom-BrokerNumber {
    # broker files use a decimal point; NaN when empty or not a number
    param([string]$Text)
    $v = 0.0
    if ([double]::TryParse(([string]$Text).Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
    return [double]::NaN
}

function Get-ImportTimeZone {
    # NewYork / Utc / Local
    param([string]$Name)
    if ($Name -eq "Utc") { return [TimeZoneInfo]::Utc }
    if ($Name -eq "NewYork") {
        foreach ($id in "Eastern Standard Time", "America/New_York") { try { return [TimeZoneInfo]::FindSystemTimeZoneById($id) } catch { } }
        throw "Time zone New York not found."
    }
    return [TimeZoneInfo]::Local
}

function New-JournalImportResult {
    param([string]$Kind)
    return [PSCustomObject]@{ Kind = $Kind; Error = ""; Items = @(); Open = @(); CashRows = 0; OtherRows = 0; CancelledRows = 0; BaseMismatch = $false }
}

function ConvertFrom-T212JournalCsv {
    # one journal entry per "Closed position" row. Its total result already contains
    # FX fee, overnight interest and dividend adjustment, so the single rows are ignored.
    param([array]$Rows, [TimeZoneInfo]$TargetZone = [TimeZoneInfo]::Local)
    $res = New-JournalImportResult "T212"
    $items = New-Object System.Collections.ArrayList
    $closedIds = @{}
    $toLocal = {
        param([string]$s)
        $dto = [DateTimeOffset]::MinValue
        if (-not [DateTimeOffset]::TryParse($s, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref]$dto)) { return $null }
        return [TimeZoneInfo]::ConvertTime($dto, $TargetZone)
    }
    foreach ($r in @($Rows)) {
        if ($r."Record Type" -ne "Closed position") { continue }
        $closedIds[[string]$r."Position ID"] = $true
        $qty = ConvertFrom-BrokerNumber $r.Units
        $in = ConvertFrom-BrokerNumber $r."Average price (instrument currency)"
        $out = ConvertFrom-BrokerNumber $r."Close price (instrument currency)"
        $total = ConvertFrom-BrokerNumber $r."Total result (account currency)"
        $gross = ConvertFrom-BrokerNumber $r."Result (account currency)"
        $open = & $toLocal $r."Date opened (UTC)"
        $close = & $toLocal $r."Date closed (UTC)"
        if ($null -eq $close -or $null -eq $open -or [double]::IsNaN($total) -or [double]::IsNaN($qty) -or -not $r.Symbol) { $res.OtherRows++; continue }
        $dir = if ($r.Direction -eq "Sell") { "Short" } else { "Long" }
        $sign = if ($dir -eq "Short") { -1.0 } else { 1.0 }
        $acc = ([string]$r."Account currency").ToUpperInvariant()
        $cur = ([string]$r."Instrument currency").ToUpperInvariant()
        $rate = ConvertFrom-BrokerNumber $r."Exchange rate"
        if ([double]::IsNaN($rate) -or $rate -le 0) { $rate = 1.0 }
        $warn = @()
        if (-not [double]::IsNaN($gross) -and -not [double]::IsNaN($in) -and -not [double]::IsNaN($out)) {
            $move = $sign * ($out - $in) * $qty
            $tol = 0.02 + [math]::Abs($gross) * 0.005
            if ([math]::Abs($move * $rate - $gross) -gt $tol) {
                # the direction of the exchange rate is not known from a sample: try the other one
                if ([math]::Abs($move / $rate - $gross) -le $tol) { $rate = 1.0 / $rate } else { $warn += "ResultMismatch" }
            }
        }
        $fees = $null
        if (-not [double]::IsNaN($gross)) { $fees = [math]::Round($gross - $total, 2) }
        $id = "t212:{0}:{1}:{2}:{3}" -f $r."Position ID", $r."Order ID", $close.ToUnixTimeSeconds(), ([string]$r.Units)
        $entry = ConvertTo-JournalEntry ([PSCustomObject]@{
            Id = $id; Date = $open.ToString("yyyy-MM-dd"); Time = $open.ToString("HH:mm"); ExitDate = $close.ToString("yyyy-MM-dd"); ExitTime = $close.ToString("HH:mm")
            Symbol = $r.Symbol; Instrument = "CFD"; Direction = $dir; Practice = $false; Qty = $qty
            Entry = $(if ([double]::IsNaN($in)) { $null } else { $in }); Exit = $(if ([double]::IsNaN($out)) { $null } else { $out })
            Currency = $cur; AccountCurrency = $acc; FxRate = $rate; Result = [math]::Round($total, 2); Fees = $fees; ResultManual = $true
            Note = "Import Trading 212: $($r.Instrument)"
        })
        [void]$items.Add([PSCustomObject]@{ Entry = $entry; Warnings = $warn })
    }
    $res.Items = @($items.ToArray())
    $res.Open = @(@($Rows) | Where-Object { $_."Record Type" -eq "Order" -and $_.Status -eq "EXECUTED" -and $_.Intent -eq "OPEN" -and -not $closedIds.ContainsKey([string]$_."Position ID") } |
        ForEach-Object { [string]$_.Symbol })
    return $res
}

function ConvertFrom-IbkrJournalCsv {
    # one journal entry per closing order; opening executions are matched first in,
    # first out. The result is IBKR's own realised P/L (FifoPnlRealized) times the
    # rate to the base currency. The base currency is not in the file.
    param([array]$Rows, [string]$BaseCurrency = "EUR", [TimeZoneInfo]$SourceZone = [TimeZoneInfo]::Local, [TimeZoneInfo]$TargetZone = [TimeZoneInfo]::Local)
    $res = New-JournalImportResult "IBKR"
    $types = @{ STK = "Stock"; OPT = "Option"; FUT = "Future"; CFD = "CFD" }
    $fills = New-Object System.Collections.ArrayList
    $seen = @{}
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    foreach ($r in @($Rows)) {
        if ($r.TradeID -eq "TradeID") { continue }   # repeated header line
        if ($r.PSObject.Properties["LevelOfDetail"] -and $r.LevelOfDetail -and $r.LevelOfDetail -ne "EXECUTION") { continue }
        $class = ([string]$r.AssetClass).ToUpperInvariant()
        if ($class -eq "CASH") { $res.CashRows++; continue }
        if (-not $types.ContainsKey($class)) { $res.OtherRows++; continue }
        $codes = @(([string]$r."Notes/Codes") -split ';')
        if ($codes -ccontains "Ca" -or ([string]$r."Buy/Sell") -match '\(Ca') { $res.CancelledRows++; continue }
        if ($r.TradeID -and $seen.ContainsKey([string]$r.TradeID)) { continue }
        $seen[[string]$r.TradeID] = $true
        $when = [DateTime]::MinValue; $hasTime = $false
        $stamp = ([string]$r.DateTime) -replace '[;, ]+', ' '
        if ([DateTime]::TryParseExact($stamp, [string[]]@("yyyyMMdd HHmmss", "yyyyMMdd HH:mm:ss"), $inv, [System.Globalization.DateTimeStyles]::None, [ref]$when)) {
            $hasTime = $true
            try { $when = [TimeZoneInfo]::ConvertTime([DateTime]::SpecifyKind($when, [DateTimeKind]::Unspecified), $SourceZone, $TargetZone) } catch { }
        } elseif (-not [DateTime]::TryParseExact($stamp, "yyyyMMdd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$when)) { $res.OtherRows++; continue }
        $qty = ConvertFrom-BrokerNumber $r.Quantity
        $price = ConvertFrom-BrokerNumber $r.TradePrice
        if ([double]::IsNaN($qty) -or $qty -eq 0 -or [double]::IsNaN($price)) { $res.OtherRows++; continue }
        $num = { param($t, [double]$d) $v = ConvertFrom-BrokerNumber $t; if ([double]::IsNaN($v)) { $d } else { $v } }
        $cur = ([string]$r.CurrencyPrimary).ToUpperInvariant()
        $fx = & $num $r.FXRateToBase 1.0
        if ($cur -eq $BaseCurrency -and [math]::Abs($fx - 1.0) -gt 0.000001) { $res.BaseMismatch = $true }
        if ($cur -ne $BaseCurrency -and [math]::Abs($fx - 1.0) -lt 0.000001) { $res.BaseMismatch = $true }
        $key = if ($r.Conid) { [string]$r.Conid } else { "{0}|{1}|{2}|{3}" -f $r.Symbol, $r.Expiry, $r.Strike, $r."Put/Call" }
        $oc = ([string]$r."Open/CloseIndicator").ToUpperInvariant()
        $name = if (($class -eq "OPT" -or $class -eq "FUT") -and $r.UnderlyingSymbol) { [string]$r.UnderlyingSymbol } else { [string]$r.Symbol }
        $comCur = ([string]$r.IBCommissionCurrency).ToUpperInvariant()
        $tradeNo = [long]0; [void][long]::TryParse([string]$r.TradeID, [ref]$tradeNo)
        [void]$fills.Add([PSCustomObject]@{
            Key = "$key|$cur"; Symbol = $name; Text = [string]$(if ($r.Description) { $r.Description } else { $r.Symbol }); Type = $types[$class]; When = $when; HasTime = $hasTime
            OpenFirst = $(if ($oc -like "*C*") { 1 } else { 0 }); TradeNo = $tradeNo; TradeId = [string]$r.TradeID; OrderId = [string]$(if ($r.IBOrderID) { $r.IBOrderID } else { $r.TradeID })
            Buy = ($qty -gt 0); Qty = [math]::Abs($qty); Price = $price; Indicator = $oc; Currency = $cur; Fx = $fx
            Commission = (& $num $r.IBCommission 0.0); OtherCommissionCurrency = [bool]($comCur -and $comCur -ne $cur)
            Pnl = (& $num $r.FifoPnlRealized 0.0); Multiplier = (& $num $r.Multiplier 1.0)
        })
    }
    $lots = @{}
    $closes = [ordered]@{}
    foreach ($f in @($fills | Sort-Object When, OpenFirst, TradeNo)) {
        if (-not $lots.ContainsKey($f.Key)) { $lots[$f.Key] = New-Object System.Collections.ArrayList }
        $queue = $lots[$f.Key]
        $rest = $f.Qty
        if ($f.Indicator -like "*C*") {
            $dir = if ($f.Buy) { "Short" } else { "Long" }
            $matched = 0.0; $cost = 0.0; $openCom = 0.0; $first = $null; $otherCom = $f.OtherCommissionCurrency
            $i = 0
            while ($rest -gt 0.0000001 -and $i -lt $queue.Count) {
                $lot = $queue[$i]
                if ($lot.Dir -ne $dir) { $i++; continue }
                $take = [math]::Min($lot.Left, $rest)
                $matched += $take; $cost += $take * $lot.Fill.Price
                $openCom += $lot.Fill.Commission * $take / $lot.Fill.Qty
                if ($lot.Fill.OtherCommissionCurrency) { $otherCom = $true }
                if ($null -eq $first -or $lot.Fill.When -lt $first.When) { $first = $lot.Fill }
                $lot.Left -= $take; $rest -= $take
                if ($lot.Left -le 0.0000001) { $queue.RemoveAt($i) } else { $i++ }
            }
            # "C;O" turns the position around: the rest opens the other side
            $flip = ($f.Indicator -like "*O*")
            $closedQty = if ($flip) { $f.Qty - $rest } else { $f.Qty }
            if ($flip -and $closedQty -le 0.0000001) { $closedQty = $f.Qty; $rest = 0.0; $flip = $false }
            $gk = "{0}|{1}|{2}" -f $f.Key, $f.OrderId, $dir
            if (-not $closes.Contains($gk)) { $closes[$gk] = @{ Fill = $f; Dir = $dir; Qty = 0.0; Value = 0.0; Pnl = 0.0; PnlBase = 0.0; Commission = 0.0; CommissionBase = 0.0; Matched = 0.0; Cost = 0.0; First = $null; Last = $f.When; Ids = @(); OtherCom = $false } }
            $g = $closes[$gk]
            $com = $openCom + $f.Commission * $closedQty / $f.Qty
            $g.Qty += $closedQty; $g.Value += $closedQty * $f.Price; $g.Pnl += $f.Pnl; $g.PnlBase += $f.Pnl * $(if ($f.Currency -eq $BaseCurrency) { 1.0 } else { $f.Fx })
            $g.Commission += $com; $g.CommissionBase += $com * $(if ($f.Currency -eq $BaseCurrency) { 1.0 } else { $f.Fx })
            $g.Matched += $matched; $g.Cost += $cost; $g.Ids += $f.TradeId
            if ($null -ne $first -and ($null -eq $g.First -or $first.When -lt $g.First.When)) { $g.First = $first }
            if ($f.When -gt $g.Last) { $g.Last = $f.When }
            if ($otherCom) { $g.OtherCom = $true }
            if ($flip -and $rest -gt 0.0000001) { [void]$queue.Add([PSCustomObject]@{ Dir = $(if ($f.Buy) { "Long" } else { "Short" }); Left = $rest; Fill = $f }) }
        } elseif ($f.Indicator -like "*O*") {
            [void]$queue.Add([PSCustomObject]@{ Dir = $(if ($f.Buy) { "Long" } else { "Short" }); Left = $rest; Fill = $f })
        } else { $res.OtherRows++ }
    }
    $items = New-Object System.Collections.ArrayList
    foreach ($g in $closes.Values) {
        $f = $g.Fill
        $warn = @()
        $full = ($g.Matched -ge $g.Qty - 0.000001)
        $exit = $g.Value / $g.Qty
        $entryPrice = $null
        if ($full) {
            $entryPrice = $g.Cost / $g.Matched
            $sign = if ($g.Dir -eq "Short") { -1.0 } else { 1.0 }
            $own = $sign * ($exit - $entryPrice) * $g.Qty * $f.Multiplier + $g.Commission
            if (-not $g.OtherCom -and [math]::Abs($own - $g.Pnl) -gt (0.02 + [math]::Abs($g.Pnl) * 0.005)) { $warn += "ResultMismatch" }
        } else { $warn += "NoOpening" }
        if ($g.OtherCom) { $warn += "CommissionCurrency" }
        $openAt = if ($full -and $null -ne $g.First) { $g.First } else { $null }
        $rate = if ($f.Currency -eq $BaseCurrency) { 1.0 } else { $f.Fx }
        $entry = ConvertTo-JournalEntry ([PSCustomObject]@{
            Id = "ibkr:" + (@($g.Ids | Sort-Object) -join "+")
            Date = $(if ($openAt) { $openAt.When.ToString("yyyy-MM-dd") } else { $g.Last.ToString("yyyy-MM-dd") })
            Time = $(if ($openAt -and $openAt.HasTime) { $openAt.When.ToString("HH:mm") } else { "" })
            ExitDate = $g.Last.ToString("yyyy-MM-dd"); ExitTime = $(if ($f.HasTime) { $g.Last.ToString("HH:mm") } else { "" })
            Symbol = $f.Symbol; Instrument = $f.Type; Direction = $g.Dir; Practice = $false; Qty = [math]::Round($g.Qty, 8)
            Entry = $(if ($null -ne $entryPrice) { [math]::Round($entryPrice, 8) } else { $null }); Exit = [math]::Round($exit, 8)
            Currency = $f.Currency; AccountCurrency = $BaseCurrency; FxRate = $rate; Multiplier = $f.Multiplier
            Result = [math]::Round($g.PnlBase, 2); Fees = [math]::Round(-1.0 * $g.CommissionBase, 2); ResultManual = $true
            Note = "Import IBKR: $($f.Text)"
        })
        [void]$items.Add([PSCustomObject]@{ Entry = $entry; Warnings = $warn })
    }
    $res.Items = @($items.ToArray())
    $res.Open = @(foreach ($q in $lots.Values) { if ($q.Count) { $q[0].Fill.Symbol } })
    return $res
}

function ConvertFrom-JournalCsv {
    param([string]$Text, [string]$BaseCurrency = "EUR", [string]$IbkrZone = "NewYork", [TimeZoneInfo]$TargetZone = [TimeZoneInfo]::Local)
    $clean = ([string]$Text).TrimStart([char]0xFEFF)
    $rows = @()
    try { $rows = @($clean | ConvertFrom-Csv) } catch { $r = New-JournalImportResult ""; $r.Error = "unreadable"; return $r }
    if ($rows.Count -eq 0) { $r = New-JournalImportResult ""; $r.Error = "empty"; return $r }
    $kind = Get-JournalCsvKind -Headers @($rows[0].PSObject.Properties.Name)
    if ($kind -eq "T212") { return (ConvertFrom-T212JournalCsv -Rows $rows -TargetZone $TargetZone) }
    if ($kind -eq "IBKR") { return (ConvertFrom-IbkrJournalCsv -Rows $rows -BaseCurrency $BaseCurrency -SourceZone (Get-ImportTimeZone $IbkrZone) -TargetZone $TargetZone) }
    $r = New-JournalImportResult ""; $r.Error = "format"; return $r
}

function Get-JournalImportState {
    # "imported": this file row is already in the journal; "similar": a real entry typed
    # by hand with the same symbol, entry or exit day and quantity; else "new"
    param($Entry, [array]$Existing)
    foreach ($e in @($Existing)) { if ($null -ne $e -and $e.Id -eq $Entry.Id) { return "imported" } }
    foreach ($e in @($Existing)) {
        if ($null -eq $e -or $e.Practice -or [string]$e.Id -match '^(t212|ibkr):' -or $e.Symbol -ne $Entry.Symbol) { continue }
        if ($e.Date -ne $Entry.Date -and (-not $e.ExitDate -or $e.ExitDate -ne $Entry.ExitDate)) { continue }
        if ($null -ne $e.Qty -and $null -ne $Entry.Qty -and [math]::Abs($e.Qty - $Entry.Qty) -lt 0.000001) { return "similar" }
    }
    return "new"
}

# v19.0: own price marks (line, zone, trend line, note) and two more alerts
# (relative volume, daily loss limit nearing). Pure logic; the window is in ui\12j-Intraday.ps1.
function ConvertTo-IntraMark {
    # normalises a saved or new mark; $null when it cannot be used
    # Type: Line (Price) | Zone (Price = lower, Price2 = upper) | Trend (Ts1/Price, Ts2/Price2) | Note (Price + Text)
    param($Raw)
    if ($null -eq $Raw) { return $null }
    $has = { param($n) $null -ne $Raw.PSObject.Properties[$n] -and $null -ne $Raw.$n -and [string]$Raw.$n -ne "" }
    $sym = if (& $has "Symbol") { ([string]$Raw.Symbol).Trim().ToUpperInvariant() } else { "" }
    $type = if (& $has "Type") { [string]$Raw.Type } else { "Line" }
    if (-not $sym -or @("Line", "Zone", "Trend", "Note") -notcontains $type) { return $null }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $num = { param($n) $x = 0.0; if ((& $has $n) -and [double]::TryParse(([string]$Raw.$n).Replace(",", "."), [System.Globalization.NumberStyles]::Float, $inv, [ref]$x) -and -not [double]::IsNaN($x) -and -not [double]::IsInfinity($x)) { $x } else { [double]::NaN } }
    $p1 = & $num "Price"; $p2 = & $num "Price2"
    if ([double]::IsNaN($p1) -or $p1 -le 0) { return $null }
    $ts1 = 0L; $ts2 = 0L
    if ($type -eq "Zone" -or $type -eq "Trend") {
        if ([double]::IsNaN($p2) -or $p2 -le 0) { return $null }
        if ($type -eq "Zone" -and $p2 -lt $p1) { $t = $p1; $p1 = $p2; $p2 = $t }
    }
    if ($type -eq "Trend") {
        if (-not (& $has "Ts1") -or -not (& $has "Ts2")) { return $null }
        $ts1 = [long]$Raw.Ts1; $ts2 = [long]$Raw.Ts2
        if ($ts1 -eq $ts2 -or $ts1 -le 0 -or $ts2 -le 0) { return $null }
    }
    $id = if (& $has "Id") { ([string]$Raw.Id) -replace '[^A-Za-z0-9_\-]', '' } else { "" }
    if (-not $id) { $id = "m" + [Guid]::NewGuid().ToString("N").Substring(0, 8) }
    $name = if (& $has "Name") { ([string]$Raw.Name).Trim() } else { "" }
    if ($name.Length -gt 40) { $name = $name.Substring(0, 40) }
    $text = if (& $has "Text") { ([string]$Raw.Text).Trim() } else { "" }
    if ($text.Length -gt 200) { $text = $text.Substring(0, 200) }
    $alert = if (& $has "Alert") { [bool]$Raw.Alert } else { $false }
    if ($type -eq "Note") { $alert = $false }
    return [PSCustomObject]@{ Id = $id; Symbol = $sym; Type = $type; Name = $name; Price = $p1; Price2 = $(if ($type -eq "Line" -or $type -eq "Note") { [double]::NaN } else { $p2 }); Ts1 = $ts1; Ts2 = $ts2; Text = $text; Alert = $alert }
}

function Get-IntraMarkList {
    # saved marks -> list of valid ones (at most 40 per symbol, no duplicate ids)
    param($Items)
    $out = New-Object System.Collections.Generic.List[object]
    $ids = @{}; $count = @{}
    foreach ($x in @($Items)) {
        $m = ConvertTo-IntraMark $x
        if ($null -eq $m -or $ids.ContainsKey($m.Id)) { continue }
        if ([int]$count[$m.Symbol] -ge 40) { continue }
        $ids[$m.Id] = $true; $count[$m.Symbol] = [int]$count[$m.Symbol] + 1
        $out.Add($m)
    }
    return @($out.ToArray())
}

function Get-IntraMarkPrice {
    # price of a trend line at a time (straight line through its two points, extended)
    param($Mark, [long]$AtSec)
    if ($null -eq $Mark -or $Mark.Type -ne "Trend" -or $Mark.Ts1 -eq $Mark.Ts2) { return [double]::NaN }
    $slope = ($Mark.Price2 - $Mark.Price) / [double]($Mark.Ts2 - $Mark.Ts1)
    return [double]($Mark.Price + $slope * [double]($AtSec - $Mark.Ts1))
}

function Get-IntraMarkLevels {
    # levels that can raise an alert: Key (unique per mark and edge), Name, Level
    param([array]$Marks, [string]$Symbol, [long]$NowSec = 0)
    $out = @()
    foreach ($m in @($Marks)) {
        if ($null -eq $m -or $m.Symbol -ne $Symbol.ToUpperInvariant() -or -not $m.Alert) { continue }
        $nm = if ($m.Name) { $m.Name } else { $m.Type }
        switch ($m.Type) {
            "Line"  { $out += [PSCustomObject]@{ Key = "M:" + $m.Id; Name = $nm; Level = [double]$m.Price } }
            "Zone"  { $out += [PSCustomObject]@{ Key = "M:" + $m.Id + ":Lo"; Name = "$nm (unten)"; Level = [double]$m.Price }
                      $out += [PSCustomObject]@{ Key = "M:" + $m.Id + ":Hi"; Name = "$nm (oben)"; Level = [double]$m.Price2 } }
            "Trend" { if ($NowSec -gt 0) { $lv = Get-IntraMarkPrice -Mark $m -AtSec $NowSec; if (-not [double]::IsNaN($lv) -and $lv -gt 0) { $out += [PSCustomObject]@{ Key = "M:" + $m.Id; Name = $nm; Level = $lv } } } }
        }
    }
    return $out
}

function Get-IntraMarkCrossAlerts {
    # same rule as Get-LevelCrossAlerts: from one side to the level or through it, once per level and day
    param([array]$Marks, [string]$Symbol, [string]$SessionDate, [double]$PrevPrice, [double]$Price, [long]$NowSec, [hashtable]$Fired)
    $out = @()
    if ([double]::IsNaN($PrevPrice) -or [double]::IsNaN($Price) -or $PrevPrice -le 0 -or $Price -le 0 -or -not $SessionDate) { return $out }
    foreach ($l in Get-IntraMarkLevels -Marks $Marks -Symbol $Symbol -NowSec $NowSec) {
        $up = ($PrevPrice -lt $l.Level -and $Price -ge $l.Level)
        $down = ($PrevPrice -gt $l.Level -and $Price -le $l.Level)
        if (-not ($up -or $down)) { continue }
        $key = "{0}|{1}|{2}" -f $Symbol.ToUpperInvariant(), $SessionDate, $l.Key
        if ($Fired.ContainsKey($key)) { continue }
        $Fired[$key] = $true
        $out += [PSCustomObject]@{ Symbol = $Symbol.ToUpperInvariant(); Key = $l.Key; Name = $l.Name; Level = $l.Level; Up = $up; Price = $Price }
    }
    return $out
}

function Get-RelVolAlert {
    # relative volume reaches the threshold: once per symbol and day
    param([string]$Symbol, [string]$SessionDate, [double]$RelVol, [double]$Threshold, [hashtable]$Fired)
    if ($Threshold -le 0 -or [double]::IsNaN($RelVol) -or $RelVol -lt $Threshold -or -not $SessionDate) { return $null }
    $key = "{0}|{1}|RVOL" -f $Symbol.ToUpperInvariant(), $SessionDate
    if ($Fired.ContainsKey($key)) { return $null }
    $Fired[$key] = $true
    return [PSCustomObject]@{ Symbol = $Symbol.ToUpperInvariant(); Key = "RVOL"; RelVol = $RelVol; Threshold = $Threshold }
}

function Get-DailyLossState {
    # "Reached" at the limit (as Test-DailyLossReached), "Near" from Fraction of the limit on, else ""
    param([double]$DayResult, [double]$Limit, [double]$Fraction = 0.8)
    if ($Limit -le 0) { return "" }
    if (Test-DailyLossReached -DayResult $DayResult -Limit $Limit) { return "Reached" }
    if ($DayResult -le (-1.0 * $Limit * $Fraction)) { return "Near" }
    return ""
}

function ConvertTo-IntraTimeSec {
    # "HH:mm" exchange time on a session day -> unix seconds (0 when not valid); GmtOffset in seconds
    param([string]$Hm, [string]$Date, [int]$GmtOffset = 0)
    if ($Hm -notmatch '^\s*(\d{1,2}):(\d{2})\s*$') { return 0L }
    $h = [int]$Matches[1]; $mi = [int]$Matches[2]
    if ($h -gt 23 -or $mi -gt 59) { return 0L }
    $d = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($Date, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { return 0L }
    $mid = ([DateTimeOffset]::new([DateTime]::SpecifyKind($d, [DateTimeKind]::Utc))).ToUnixTimeSeconds()
    return [long]($mid + $h * 3600 + $mi * 60 - $GmtOffset)
}

# ---- v19.0: review - rule breaks, week, more splits ------------------------------------
function Get-JournalRuleBreaks {
    # closed trades of one mode and account currency; a trade can break several rules:
    # NoStop (no stop price), NoRisk (no risk amount), LowRR (planned reward/risk below the minimum),
    # AfterLimit (entered after the day's closed result had already reached the daily loss limit; intraday only)
    param([array]$Entries, [bool]$Practice, [string]$AccountCurrency = "EUR", [double]$MinRewardRisk = 0.0, [double]$DailyLossLimit = 0.0, [bool]$Swing = $false)
    $mine = @(@($Entries) | Where-Object { $null -ne $_ -and [bool]$_.Practice -eq $Practice -and [string]$_.AccountCurrency -eq $AccountCurrency -and $null -ne $_.Result -and [bool]$_.Swing -eq $Swing })
    $out = @()
    foreach ($e in $mine) {
        $b = @()
        if ($null -eq $e.Stop) { $b += "NoStop" }
        if ($null -eq $e.RiskAmount -or [double]$e.RiskAmount -le 0) { $b += "NoRisk" }
        if ($MinRewardRisk -gt 0 -and $null -ne $e.Stop -and $null -ne $e.Target -and $null -ne $e.Entry) {
            $risk = [math]::Abs([double]$e.Entry - [double]$e.Stop); $gain = [math]::Abs([double]$e.Target - [double]$e.Entry)
            if ($risk -gt 0 -and ($gain / $risk) -lt ($MinRewardRisk - 0.0001)) { $b += "LowRR" }
        }
        if (-not $Swing -and $DailyLossLimit -gt 0 -and $e.Date -and $e.Time) {
            $before = 0.0
            foreach ($o in $mine) {
                if ($o.Id -eq $e.Id) { continue }
                $od = if ($o.ExitDate) { [string]$o.ExitDate } else { [string]$o.Date }
                $ot = if ($o.ExitTime) { [string]$o.ExitTime } else { [string]$o.Time }
                if ($od -eq [string]$e.Date -and $ot -and [string]::CompareOrdinal($ot, [string]$e.Time) -le 0) { $before += [double]$o.Result }
            }
            if (Test-DailyLossReached -DayResult $before -Limit $DailyLossLimit) { $b += "AfterLimit" }
        }
        if ($b.Count -gt 0) { $out += [PSCustomObject]@{ Id = $e.Id; Date = $e.Date; Time = $e.Time; Symbol = $e.Symbol; Breaks = $b; Result = [double]$e.Result } }
    }
    return @($out | Sort-Object Date, Time)
}

function Get-JournalWeek {
    # review of the calendar week (Monday to Sunday) that contains Date; trades count on their closing day
    param([array]$Entries, [string]$Date, [bool]$Practice, [string]$AccountCurrency = "EUR", [bool]$Swing = $false)
    $d = [DateTime]::ParseExact($Date, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
    $mon = $d.AddDays(-((([int]$d.DayOfWeek) + 6) % 7))
    $from = $mon.ToString("yyyy-MM-dd"); $to = $mon.AddDays(6).ToString("yyyy-MM-dd")
    $items = @(@($Entries) | Where-Object {
        if ($null -eq $_ -or $null -eq $_.Result -or [bool]$_.Practice -ne $Practice -or [string]$_.AccountCurrency -ne $AccountCurrency -or [bool]$_.Swing -ne $Swing) { return $false }
        $day = if ($_.ExitDate) { [string]$_.ExitDate } else { [string]$_.Date }
        return ([string]::CompareOrdinal($day, $from) -ge 0 -and [string]::CompareOrdinal($day, $to) -le 0)
    })
    $g = Get-JournalGroup -Items $items -Name ("{0} - {1}" -f $from, $to)
    $days = @()
    for ($i = 0; $i -lt 7; $i++) {
        $dd = $mon.AddDays($i).ToString("yyyy-MM-dd")
        $days += [PSCustomObject]@{ Date = $dd; Result = (Get-JournalDayResult -Entries $items -Date $dd -Practice $Practice -AccountCurrency $AccountCurrency -Swing $Swing) }
    }
    $best = $null; $worst = $null
    foreach ($e in $items) { if ($null -eq $best -or [double]$e.Result -gt [double]$best.Result) { $best = $e }; if ($null -eq $worst -or [double]$e.Result -lt [double]$worst.Result) { $worst = $e } }
    return [PSCustomObject]@{ From = $from; To = $to; Group = $g; Days = $days; Best = $best; Worst = $worst }
}

function Get-JournalSplits {
    # more splits of the closed trades: by instrument type, direction and weekday of the entry
    param([array]$Entries, [bool]$Practice, [string]$AccountCurrency = "EUR", [bool]$Swing = $false)
    $closed = @(@($Entries) | Where-Object { $null -ne $_ -and [bool]$_.Practice -eq $Practice -and [string]$_.AccountCurrency -eq $AccountCurrency -and $null -ne $_.Result -and [bool]$_.Swing -eq $Swing })
    $mk = { param($key) @($closed | Group-Object -Property $key | Sort-Object Name | ForEach-Object { Get-JournalGroup -Items @($_.Group) -Name $_.Name }) }
    return [PSCustomObject]@{
        ByInstrument = & $mk { if ($_.Instrument) { $_.Instrument } else { "-" } }
        ByDirection = & $mk { if ($_.Direction) { $_.Direction } else { "-" } }
        ByWeekday = & $mk { $x = [DateTime]::MinValue; if ([DateTime]::TryParseExact([string]$_.Date, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$x)) { "{0}" -f ((([int]$x.DayOfWeek) + 6) % 7) } else { "-" } }
    }
}

# ---- v19.0: intraday archive (grows with every history fetch) and replay -------------------
# Archive of one symbol: Days = hashtable "yyyy-MM-dd" -> list of compact bars
# [Ts(ms), Tod, Open, High, Low, Close, Volume, Sess]; kept for KeepDays days.
function Merge-IntraArchiveDays {
    param($Days, $Bars, [int]$KeepDays = 90)
    $out = @{}
    if ($null -ne $Days) { foreach ($k in @($Days.Keys)) { $out[[string]$k] = @($Days[$k]) } }
    $by = @{}
    foreach ($b in @($Bars)) {
        if ($null -eq $b -or -not $b.Date) { continue }
        if (-not $by.ContainsKey($b.Date)) { $by[$b.Date] = New-Object System.Collections.Generic.List[object] }
        $by[$b.Date].Add(@([long]$b.Ts, [int]$b.Tod, [math]::Round([double]$b.Open, 4), [math]::Round([double]$b.High, 4), [math]::Round([double]$b.Low, 4), [math]::Round([double]$b.Close, 4), [double]$b.Volume, [string]$b.Sess))
    }
    foreach ($d in @($by.Keys)) {
        # a day that is still forming is replaced by the later, longer version; a shorter one never replaces a longer one
        if (-not $out.ContainsKey($d) -or $by[$d].Count -ge @($out[$d]).Count) { $out[$d] = @($by[$d].ToArray()) }
    }
    if ($out.Count -gt 0) {
        $newest = @($out.Keys | Sort-Object)[-1]
        $cut = [DateTime]::ParseExact($newest, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture).AddDays(-$KeepDays).ToString("yyyy-MM-dd")
        foreach ($d in @($out.Keys)) { if ([string]::CompareOrdinal($d, $cut) -lt 0) { $out.Remove($d) } }
    }
    return $out
}

function ConvertFrom-IntraArchiveRaw {
    # saved JSON (Days as an object with one property per day) -> hashtable of days
    param($Raw)
    $days = @{}
    if ($null -eq $Raw -or $null -eq $Raw.Days) { return $days }
    foreach ($p in $Raw.Days.PSObject.Properties) {
        if ([string]$p.Name -notmatch '^\d{4}-\d{2}-\d{2}$') { continue }
        $rows = @()
        foreach ($r in @($p.Value)) { $a = @($r); if ($a.Count -ge 8) { $rows += , $a } }
        if ($rows.Count) { $days[[string]$p.Name] = $rows }
    }
    return $days
}

function ConvertTo-IntraArchiveRaw {
    param([string]$Symbol, $Days, [int]$GmtOffset = 0, [string]$Currency = "")
    $o = [ordered]@{}
    foreach ($k in @($Days.Keys | Sort-Object)) { $o[$k] = @($Days[$k]) }
    return [PSCustomObject]@{ Version = 1; Symbol = $Symbol; GmtOffset = $GmtOffset; Currency = $Currency; Days = [PSCustomObject]$o }
}

function Get-IntraArchiveBars {
    # compact bars of one day -> bar objects like those of ConvertFrom-IntradayChart
    param($Days, [string]$Date)
    $out = New-Object System.Collections.Generic.List[object]
    if ($null -eq $Days -or -not $Days.ContainsKey($Date)) { return @() }
    foreach ($a in @($Days[$Date])) {
        $out.Add([PSCustomObject]@{ Ts = [long]$a[0]; Date = $Date; Tod = [int]$a[1]; Sess = [string]$a[7]; Ext = ([string]$a[7] -ne "R"); Open = [double]$a[2]; High = [double]$a[3]; Low = [double]$a[4]; Close = [double]$a[5]; Volume = [double]$a[6] })
    }
    return @($out.ToArray() | Sort-Object Ts)
}

function Get-IntraReplayChart {
    # the chart as it looked after the first Upto bars of a day: nothing later is in it.
    # Base supplies Tp, GmtOffset and Currency (Tp may be $null).
    param($Base, [array]$Bars, [int]$Upto, [int]$GmtOffset = 0, [string]$Currency = "")
    $n = [math]::Max(0, [math]::Min([int]$Upto, @($Bars).Count))
    $vis = if ($n -gt 0) { @(@($Bars)[0..($n - 1)]) } else { @() }
    $last = if ($n -gt 0) { $vis[$n - 1] } else { $null }
    return [PSCustomObject]@{
        Bars = $vis; Price = $(if ($null -ne $last) { [double]$last.Close } else { 0.0 }); PriceTs = $(if ($null -ne $last) { [long]($last.Ts / 1000) } else { 0L })
        Tp = $(if ($null -ne $Base) { $Base.Tp } else { $null }); GmtOffset = $(if ($null -ne $Base) { [int]$Base.GmtOffset } else { $GmtOffset })
        Currency = $(if ($null -ne $Base) { [string]$Base.Currency } else { $Currency })
    }
}

function Get-ReplayTradeResult {
    # points and percent of a practice trade in the replay (no fees, no spread)
    param([string]$Direction, [double]$Entry, [double]$Exit)
    $sign = if ($Direction -eq "Short") { -1.0 } else { 1.0 }
    $pts = $sign * ($Exit - $Entry)
    return [PSCustomObject]@{ Points = $pts; Percent = $(if ($Entry -gt 0) { 100.0 * $pts / $Entry } else { [double]::NaN }) }
}

function Get-ReplayStats {
    # replay trades are counted apart from practice and real trades
    param([array]$Trades)
    $closed = @(@($Trades) | Where-Object { $null -ne $_ -and $null -ne $_.ExitPrice })
    $n = $closed.Count; $wins = 0; $pts = 0.0; $pct = 0.0
    foreach ($t in $closed) {
        $r = Get-ReplayTradeResult -Direction ([string]$t.Direction) -Entry ([double]$t.EntryPrice) -Exit ([double]$t.ExitPrice)
        $pts += $r.Points; if (-not [double]::IsNaN($r.Percent)) { $pct += $r.Percent }
        if ($r.Points -gt 0) { $wins++ }
    }
    return [PSCustomObject]@{ Count = $n; Wins = $wins; WinRate = $(if ($n) { 100.0 * $wins / $n } else { [double]::NaN }); Points = $pts; AvgPercent = $(if ($n) { $pct / $n } else { [double]::NaN }) }
}

# v20.0: chart over several periods (day / week / month) for the trading window
function New-IntraPeriodLevel {
    param([string]$Key, [string]$De, [string]$En, [double]$Value)
    if ([double]::IsNaN($Value)) { return @() }
    return @([PSCustomObject]@{ Key = $Key; De = $De; En = $En; Value = $Value })
}

function Get-IntraCandleMinutes {
    # 20.3: candle sizes of the week view; anything else falls back to 15 minutes
    param($Value)
    $v = 0
    if (-not [int]::TryParse([string]$Value, [ref]$v)) { return 15 }
    if (@(5, 15, 60) -contains $v) { return $v }
    return 15
}

function ConvertTo-IntraCandles {
    # 20.3: 5-minute bars -> bigger candles (15 or 60 minutes) per day. Buckets start at the session open
    # (the earliest time of day in the bars, e.g. 9:30 -> 9:30-10:30), so the first hour is a full one.
    # Open = first, Close = last, High / Low = extremes, Volume = sum. Only the given bars are used, so a
    # replay that hands over the visible bars never sees later prices in a candle.
    param([array]$Bars, [int]$Minutes = 15)
    $list = @(@($Bars) | Where-Object { $null -ne $_ })
    if ($Minutes -le 5 -or $list.Count -eq 0) { return $list }
    $step = $Minutes * 60
    $anchor = [int]($list | Measure-Object -Property Tod -Minimum).Minimum
    $out = New-Object System.Collections.Generic.List[object]
    $cur = $null; $curKey = ""
    foreach ($b in @($list | Sort-Object { [long]$_.Ts })) {
        $slotNo = [int][math]::Floor(([int]$b.Tod - $anchor) / [double]$step)
        $key = "{0}|{1}" -f [string]$b.Date, $slotNo
        if ($key -ne $curKey) {
            if ($null -ne $cur) { $out.Add($cur) }
            $curKey = $key
            $cur = [PSCustomObject]@{ Ts = [long]$b.Ts; Date = [string]$b.Date; Tod = [int]($anchor + $slotNo * $step); Sess = [string]$b.Sess; Ext = [bool]$b.Ext
                Open = [double]$b.Open; High = [double]$b.High; Low = [double]$b.Low; Close = [double]$b.Close; Volume = [double]$b.Volume; Count = 1 }
        } else {
            if ([double]$b.High -gt $cur.High) { $cur.High = [double]$b.High }
            if ([double]$b.Low -lt $cur.Low) { $cur.Low = [double]$b.Low }
            $cur.Close = [double]$b.Close; $cur.Volume += [double]$b.Volume; $cur.Count++
        }
    }
    if ($null -ne $cur) { $out.Add($cur) }
    return $out.ToArray()
}

function Get-IntraPeriodView {
    # Day: not handled here (the day chart uses the live bars). Week: the last 5 sessions of regular 5-minute bars
    # (history + live), levels = this week's high/low and the previous week's high/low from the daily bars.
    # Month: the last 22 daily bars, levels = this month's and the previous month's high/low.
    # 20.3: CandleMinutes (5, 15 or 60) sets the candle size of the week; levels always come from the 5-minute bars
    param($Chart, $History, $Daily, [string]$View, [string]$SessionDate, [int]$CandleMinutes = 5)
    $lvl = @()
    $dayOf = { param([string]$s) $o = [DateTime]::MinValue; if ([DateTime]::TryParseExact($s.Substring(0, 10), "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$o)) { return $o }; return $null }
    $sd = if ($SessionDate) { & $dayOf $SessionDate } else { $null }
    if ($null -eq $sd) { return $null }
    if ($View -eq "Week") {
        $all = @{}
        foreach ($src in @($History, $Chart)) {
            if ($null -eq $src) { continue }
            foreach ($b in @($src.Bars)) { if ($b.Sess -eq "R" -and [string]$b.Date -le $SessionDate) { $all[[string][long]$b.Ts] = $b } }
        }
        $bars = @($all.Values | Sort-Object { [long]$_.Ts })
        if ($bars.Count -eq 0) { return $null }
        # a single bar without volume whose range is far above the typical one is a bad tick: not drawn, not counted
        $ranges = @($bars | ForEach-Object { [double]$_.High - [double]$_.Low } | Sort-Object)
        $med = [double]$ranges[[int][math]::Floor($ranges.Count / 2)]
        if ($med -gt 0) { $bars = @($bars | Where-Object { -not ([double]$_.Volume -le 0 -and ([double]$_.High - [double]$_.Low) -gt 6 * $med) }) }
        if ($bars.Count -eq 0) { return $null }
        $dates = @($bars | ForEach-Object { [string]$_.Date } | Select-Object -Unique | Sort-Object | Select-Object -Last 5)
        $bars = @($bars | Where-Object { $dates -contains [string]$_.Date })
        $lvl += @(New-IntraPeriodLevel -Key "WeekHigh" -De "Wochenhoch" -En "Week high" -Value (([double]($bars | Measure-Object -Property High -Maximum).Maximum)))
        $lvl += @(New-IntraPeriodLevel -Key "WeekLow" -De "Wochentief" -En "Week low" -Value (([double]($bars | Measure-Object -Property Low -Minimum).Minimum)))
        if ($null -ne $Daily) {
            $monday = $sd.AddDays(-(([int]$sd.DayOfWeek + 6) % 7))
            $ph = [double]::NaN; $pl = [double]::NaN
            for ($i = 0; $i -lt @($Daily.Dates).Count; $i++) {
                $dd = & $dayOf ([string]$Daily.Dates[$i])
                if ($null -eq $dd -or $dd -ge $monday -or $dd -lt $monday.AddDays(-7)) { continue }
                if ([double]::IsNaN($ph) -or $Daily.High[$i] -gt $ph) { $ph = [double]$Daily.High[$i] }
                if ([double]::IsNaN($pl) -or $Daily.Low[$i] -lt $pl) { $pl = [double]$Daily.Low[$i] }
            }
            $lvl += @(New-IntraPeriodLevel -Key "PrevWeekHigh" -De "Vorwochenhoch" -En "Prev. week high" -Value ($ph))
            $lvl += @(New-IntraPeriodLevel -Key "PrevWeekLow" -De "Vorwochentief" -En "Prev. week low" -Value ($pl))
        }
        $cm = Get-IntraCandleMinutes $CandleMinutes
        if ($cm -gt 5) { $bars = @(ConvertTo-IntraCandles -Bars $bars -Minutes $cm) }
        return [PSCustomObject]@{ View = "Week"; Bars = $bars; Levels = $lvl; Dates = $dates; CandleMinutes = $cm }
    }
    if ($View -eq "Month") {
        if ($null -eq $Daily -or @($Daily.Dates).Count -eq 0) { return $null }
        $rows = New-Object System.Collections.Generic.List[object]
        for ($i = 0; $i -lt @($Daily.Dates).Count; $i++) {
            $ds = [string]$Daily.Dates[$i]
            $dd = & $dayOf $ds
            if ($null -eq $dd -or $ds -gt $SessionDate) { continue }
            $ts = [long]([DateTimeOffset]::new($dd, [TimeSpan]::Zero).ToUnixTimeSeconds()) * 1000
            $rows.Add([PSCustomObject]@{ Ts = $ts; Date = $ds; Tod = 0; Sess = "R"; Ext = $false; Open = [double]$Daily.Open[$i]; High = [double]$Daily.High[$i]; Low = [double]$Daily.Low[$i]; Close = [double]$Daily.Close[$i]; Volume = [double]$Daily.Volume[$i] })
        }
        if ($rows.Count -eq 0) { return $null }
        # today's daily bar is incomplete or missing: build it from the live 5-minute bars of the session day
        $todayBars = if ($null -ne $Chart) { @($Chart.Bars | Where-Object { $_.Sess -eq "R" -and [string]$_.Date -eq $SessionDate }) } else { @() }
        if ($todayBars.Count -gt 0) {
            $t0 = [long]([DateTimeOffset]::new($sd, [TimeSpan]::Zero).ToUnixTimeSeconds()) * 1000
            $tb = [PSCustomObject]@{ Ts = $t0; Date = $SessionDate; Tod = 0; Sess = "R"; Ext = $false; Open = [double]$todayBars[0].Open
                High = [double]($todayBars | Measure-Object -Property High -Maximum).Maximum; Low = [double]($todayBars | Measure-Object -Property Low -Minimum).Minimum
                Close = [double]$todayBars[$todayBars.Count - 1].Close; Volume = [double]($todayBars | Measure-Object -Property Volume -Sum).Sum }
            $keep = @($rows | Where-Object { $_.Date -ne $SessionDate })
            $rows = New-Object System.Collections.Generic.List[object]
            foreach ($r0 in $keep) { $rows.Add($r0) }
            $rows.Add($tb)
        }
        $bars = @($rows | Select-Object -Last 22)
        $cur = @($rows | Where-Object { $_.Date.Substring(0, 7) -eq $sd.ToString("yyyy-MM") })
        $prevKey = $sd.AddMonths(-1).ToString("yyyy-MM")
        $prev = @($rows | Where-Object { $_.Date.Substring(0, 7) -eq $prevKey })
        if ($cur.Count -gt 0) {
            $lvl += @(New-IntraPeriodLevel -Key "MonthHigh" -De "Monatshoch" -En "Month high" -Value (([double]($cur | Measure-Object -Property High -Maximum).Maximum)))
            $lvl += @(New-IntraPeriodLevel -Key "MonthLow" -De "Monatstief" -En "Month low" -Value (([double]($cur | Measure-Object -Property Low -Minimum).Minimum)))
        }
        if ($prev.Count -gt 0) {
            $lvl += @(New-IntraPeriodLevel -Key "PrevMonthHigh" -De "Vormonatshoch" -En "Prev. month high" -Value (([double]($prev | Measure-Object -Property High -Maximum).Maximum)))
            $lvl += @(New-IntraPeriodLevel -Key "PrevMonthLow" -De "Vormonatstief" -En "Prev. month low" -Value (([double]($prev | Measure-Object -Property Low -Minimum).Minimum)))
        }
        return [PSCustomObject]@{ View = "Month"; Bars = $bars; Levels = $lvl; Dates = @($bars | ForEach-Object { $_.Date }) }
    }
    return $null
}

# v20.1.1: ATR (average daily range) for the stop distance, setup statistics
function Get-AtrFromDaily {
    # simple average of the true range of the last Period completed days; days from BeforeDate on (today, incomplete) are left out
    param($Daily, [int]$Period = 14, [string]$BeforeDate = "")
    if ($null -eq $Daily -or @($Daily.Dates).Count -lt 2) { return [double]::NaN }
    $tr = New-Object System.Collections.Generic.List[double]
    for ($i = 1; $i -lt @($Daily.Dates).Count; $i++) {
        if ($BeforeDate -and [string]::CompareOrdinal([string]$Daily.Dates[$i], $BeforeDate) -ge 0) { break }
        $h = [double]$Daily.High[$i]; $l = [double]$Daily.Low[$i]; $pc = [double]$Daily.Close[$i - 1]
        $tr.Add([math]::Max($h - $l, [math]::Max([math]::Abs($h - $pc), [math]::Abs($l - $pc))))
    }
    if ($tr.Count -eq 0) { return [double]::NaN }
    $take = [math]::Min($Period, $tr.Count)
    $sum = 0.0; for ($k = $tr.Count - $take; $k -lt $tr.Count; $k++) { $sum += $tr[$k] }
    return $sum / $take
}

function Get-AtrStopPrice {
    param([string]$Direction, [double]$Entry, [double]$Atr, [double]$Multiple)
    if ([double]::IsNaN($Atr) -or $Atr -le 0 -or $Entry -le 0 -or $Multiple -le 0) { return [double]::NaN }
    $d = $Atr * $Multiple
    if ($Direction -eq "Short") { return $Entry + $d }
    return [math]::Max(0.0, $Entry - $d)
}

function Get-IntraEventMarkers {
    # earnings / ex-dividend / payment dates of one symbol that fall into [FromDate, ToDate] (yyyy-MM-dd); Events = the widget's event store.
    # 20.3.1: with -UpcomingDays also dates up to that many days after ToDate (Upcoming = $true); the store mostly holds the NEXT
    # dates, which lie after the last candle, so without this the markers almost never appeared.
    param($Events, [string]$Symbol, [string]$FromDate, [string]$ToDate, [int]$UpcomingDays = 0)
    $out = @()
    if ($null -eq $Events -or -not $Symbol) { return $out }
    $e = $Events[$Symbol.ToUpperInvariant()]
    if ($null -eq $e) { return $out }
    foreach ($pair in @(@("EarningsDate", "Zahlen", "Earnings"), @("ExDividendDate", "Ex-Tag", "Ex-div"), @("DividendDate", "Zahltag", "Pay date"))) {
        $v = [string]$e.($pair[0])
        if ($v.Length -lt 10) { continue }
        $v = $v.Substring(0, 10)
        if ([string]::CompareOrdinal($v, $FromDate) -lt 0) { continue }
        $up = $false
        if ([string]::CompareOrdinal($v, $ToDate) -gt 0) {
            $last = [DateTime]::MinValue
            if ($UpcomingDays -le 0 -or -not [DateTime]::TryParseExact($ToDate.Substring(0, [math]::Min(10, $ToDate.Length)), "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$last)) { continue }
            if ([string]::CompareOrdinal($v, $last.AddDays($UpcomingDays).ToString("yyyy-MM-dd")) -gt 0) { continue }
            $up = $true
        }
        $out += [PSCustomObject]@{ Date = $v; De = $pair[1]; En = $pair[2]; Upcoming = $up }
    }
    return $out
}

function Get-IntraSetupTemplates {
    # setup name + extra checklist points that come on top of the general checklist
    return @(
        [PSCustomObject]@{ Key = "Breakout"; De = "Ausbruch"; En = "Breakout"; De2 = @("Ausbruch über eine klare Marke (Tageshoch, Eröffnungsspanne, Wochenhoch)", "Volumen höher als sonst um diese Uhrzeit", "Stop unter der durchbrochenen Marke"); En2 = @("Break above a clear level (day high, opening range, week high)", "Volume above normal for this time of day", "Stop below the broken level") },
        [PSCustomObject]@{ Key = "Pullback"; De = "Rücksetzer"; En = "Pullback"; De2 = @("Trend vorher klar (höhere Hochs und Tiefs)", "Rücksetzer an VWAP, Pivot oder bekannte Marke", "Abnehmendes Volumen im Rücksetzer"); En2 = @("Clear trend before (higher highs and lows)", "Pullback to VWAP, pivot or a known level", "Volume fading in the pullback") },
        [PSCustomObject]@{ Key = "GapGo"; De = "Gap und weiter"; En = "Gap and go"; De2 = @("Gap über 2 % mit Anlass (Nachricht, Zahlen)", "Kurs hält über der Eröffnungsspanne", "Relatives Volumen über 2"); En2 = @("Gap above 2 % with a reason (news, earnings)", "Price holds above the opening range", "Relative volume above 2") },
        [PSCustomObject]@{ Key = "VwapReclaim"; De = "VWAP zurückerobert"; En = "VWAP reclaim"; De2 = @("Kurs war unter dem VWAP und schließt wieder darüber", "Stop unter dem letzten Tief", "Kein Termin in der nächsten Stunde"); En2 = @("Price was below VWAP and closes back above", "Stop below the last low", "No event in the next hour") },
        [PSCustomObject]@{ Key = "Reversal"; De = "Umkehr"; En = "Reversal"; De2 = @("Starker Lauf in eine Richtung, dann Gegenkerze mit Volumen", "Marke aus Woche oder Monat in der Nähe", "Kleiner Stop, Ziel mindestens das Doppelte"); En2 = @("Strong run in one direction, then a counter bar with volume", "Week or month level nearby", "Small stop, target at least twice that") }
    )
}

# ------------------------------------------------------------------------------
# 20.5: swing mode - multi-day trades with their own statistics and a daily-close
# check of stop and target (a note only, no live alerts, no orders)
# ------------------------------------------------------------------------------
function Get-JournalHoldDays {
    # calendar days from entry to exit (open trades: to AsOfDate); 0 = closed the same day, NaN without a valid date
    param($Entry, [string]$AsOfDate = "")
    $ci = [System.Globalization.CultureInfo]::InvariantCulture
    $a = [DateTime]::MinValue; $b = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact([string]$Entry.Date, "yyyy-MM-dd", $ci, [System.Globalization.DateTimeStyles]::None, [ref]$a)) { return [double]::NaN }
    $to = if ($null -ne $Entry.Result -and $Entry.ExitDate) { [string]$Entry.ExitDate } elseif ($null -ne $Entry.Result) { [string]$Entry.Date } else { $AsOfDate }
    if (-not [DateTime]::TryParseExact($to, "yyyy-MM-dd", $ci, [System.Globalization.DateTimeStyles]::None, [ref]$b)) { return [double]::NaN }
    return [double][math]::Max(0, ($b - $a).Days)
}

function Get-SwingHoldBucket {
    param([double]$Days)
    if ([double]::IsNaN($Days)) { return "-" }
    if ($Days -le 1) { return "0-1" }
    if ($Days -le 5) { return "2-5" }
    if ($Days -le 10) { return "6-10" }
    if ($Days -le 20) { return "11-20" }
    return "21+"
}

function Get-SwingStats {
    # swing trades of one mode and account currency: the journal statistics plus holding time
    # (average days of all, winning and losing closed trades, by holding-time bucket) and the open trades with their days so far
    param([array]$Entries, [bool]$Practice, [string]$AccountCurrency = "EUR", [string]$AsOfDate = "")
    $base = Get-JournalStats -Entries $Entries -Practice $Practice -AccountCurrency $AccountCurrency -Swing $true
    $closed = @(@($Entries) | Where-Object { $null -ne $_ -and [bool]$_.Swing -and [bool]$_.Practice -eq $Practice -and [string]$_.AccountCurrency -eq $AccountCurrency -and $null -ne $_.Result })
    $avg = {
        param($items)
        $v = @($items | ForEach-Object { Get-JournalHoldDays $_ } | Where-Object { -not [double]::IsNaN($_) })
        if ($v.Count) { return [double](($v | Measure-Object -Sum).Sum / $v.Count) } else { return [double]::NaN }
    }
    $order = @{ "0-1" = 0; "2-5" = 1; "6-10" = 2; "11-20" = 3; "21+" = 4; "-" = 5 }
    $byHold = @($closed | Group-Object -Property { Get-SwingHoldBucket (Get-JournalHoldDays $_) } | Sort-Object @{ Expression = { $order[$_.Name] } } | ForEach-Object { Get-JournalGroup -Items @($_.Group) -Name $_.Name })
    $open = @(@($Entries) | Where-Object { $null -ne $_ -and [bool]$_.Swing -and [bool]$_.Practice -eq $Practice -and $null -eq $_.Result } | Sort-Object Date | ForEach-Object {
            [PSCustomObject]@{ Id = $_.Id; Symbol = $_.Symbol; Date = $_.Date; Direction = $_.Direction; Entry = $_.Entry; Stop = $_.Stop; Target = $_.Target; Days = (Get-JournalHoldDays $_ $AsOfDate) } })
    $longest = [double]::NaN
    foreach ($e in $closed) { $h = Get-JournalHoldDays $e; if (-not [double]::IsNaN($h) -and ([double]::IsNaN($longest) -or $h -gt $longest)) { $longest = $h } }
    # 20.12: longest run of losing closed trades (by exit date), a number swing traders watch
    $streak = 0; $lossStreak = 0
    foreach ($e in @($closed | Sort-Object @{ Expression = { "{0} {1}" -f $(if ($_.ExitDate) { $_.ExitDate } else { $_.Date }), $(if ($_.ExitTime) { $_.ExitTime } else { $_.Time }) } })) {
        if ([double]$e.Result -lt 0) { $streak++; if ($streak -gt $lossStreak) { $lossStreak = $streak } } else { $streak = 0 }
    }
    return [PSCustomObject]@{
        LossStreak = $lossStreak
        Stats = $base; AvgHoldDays = (& $avg $closed); AvgHoldWin = (& $avg @($closed | Where-Object { [double]$_.Result -gt 0 }))
        AvgHoldLoss = (& $avg @($closed | Where-Object { [double]$_.Result -le 0 })); LongestHold = $longest; ByHold = $byHold; OpenTrades = $open
    }
}

function Get-SwingCloseCutoff {
    # last exchange day whose daily bar is complete: today once the regular session has ended, else yesterday
    param($Tp, [long]$NowSec)
    if ($null -eq $Tp) { return "" }
    $today = Get-ExchangeLocalDate -Tp $Tp -TsSec $NowSec
    $endDay = Get-ExchangeLocalDate -Tp $Tp -TsSec ([long]$Tp.RegEnd)
    if ($NowSec -ge [long]$Tp.RegEnd -and $endDay -eq $today) { return $today.ToString("yyyy-MM-dd") }
    return $today.AddDays(-1).ToString("yyyy-MM-dd")
}

function Get-SwingCheck {
    # open swing trades whose last complete daily close is at or beyond the stop or the target.
    # Daily: symbol -> daily bars (ConvertFrom-YahooOhlc); Cutoff: symbol -> last complete day (Get-SwingCloseCutoff).
    # Options are skipped (their stop and target are premiums, not prices of the underlying).
    param([array]$Entries, [hashtable]$Daily, [hashtable]$Cutoff)
    $out = @()
    foreach ($e in @($Entries)) {
        if ($null -eq $e -or -not [bool]$e.Swing -or $null -ne $e.Result -or [string]$e.Instrument -eq "Option") { continue }
        $sym = [string]$e.Symbol
        if ($null -eq $Daily -or -not $Daily.ContainsKey($sym) -or $null -eq $Daily[$sym]) { continue }
        $d = $Daily[$sym]
        $cut = if ($null -ne $Cutoff -and $Cutoff.ContainsKey($sym)) { [string]$Cutoff[$sym] } else { "" }
        $idx = -1
        for ($i = @($d.Dates).Count - 1; $i -ge 0; $i--) {
            $di = [string]$d.Dates[$i]
            if ($cut -and [string]::CompareOrdinal($di, $cut) -gt 0) { continue }
            if ([string]::CompareOrdinal($di, [string]$e.Date) -lt 0) { break }
            $idx = $i; break
        }
        if ($idx -lt 0) { continue }
        $close = [double]$d.Close[$idx]
        $long = ([string]$e.Direction -ne "Short")
        $kind = ""; $level = [double]::NaN
        if ($null -ne $e.Stop -and $(if ($long) { $close -le [double]$e.Stop } else { $close -ge [double]$e.Stop })) { $kind = "Stop"; $level = [double]$e.Stop }
        elseif ($null -ne $e.Target -and $(if ($long) { $close -ge [double]$e.Target } else { $close -le [double]$e.Target })) { $kind = "Target"; $level = [double]$e.Target }
        if ($kind) { $out += [PSCustomObject]@{ Id = $e.Id; Symbol = $sym; Practice = [bool]$e.Practice; Kind = $kind; Close = $close; Level = $level; Date = [string]$d.Dates[$idx] } }
    }
    return $out
}

function Select-JournalPeriod {
    # 20.7: journal entries whose entry date lies in the period of Today (yyyy-MM-dd).
    # Period: All / Today / Week (Monday to Sunday) / Month; anything else = All.
    param([array]$Entries, [string]$Period = "All", [string]$Today = "")
    if ($Period -notin @("Today", "Week", "Month")) { return @($Entries | Where-Object { $null -ne $_ }) }
    if (-not $Today) { $Today = (Get-Date).ToString("yyyy-MM-dd") }
    $d = [datetime]::ParseExact($Today, "yyyy-MM-dd", [Globalization.CultureInfo]::InvariantCulture)
    $from = $d; $to = $d
    if ($Period -eq "Week") { $from = $d.AddDays(-((([int]$d.DayOfWeek) + 6) % 7)); $to = $from.AddDays(6) }
    elseif ($Period -eq "Month") { $from = New-Object DateTime($d.Year, $d.Month, 1); $to = $from.AddMonths(1).AddDays(-1) }
    $f = $from.ToString("yyyy-MM-dd"); $t = $to.ToString("yyyy-MM-dd")
    return @($Entries | Where-Object { $null -ne $_ -and [string]::CompareOrdinal([string]$_.Date, $f) -ge 0 -and [string]::CompareOrdinal([string]$_.Date, $t) -le 0 })
}

function Compare-JournalSortValue {
    # 20.7: sort order of two journal cells; numbers by value, numbers before text ("-", "offen"), text without case
    param($A, $B)
    $na = ($A -is [double] -or $A -is [int] -or $A -is [long]) -and -not [double]::IsNaN([double]$A)
    $nb = ($B -is [double] -or $B -is [int] -or $B -is [long]) -and -not [double]::IsNaN([double]$B)
    if ($na -and $nb) { return [math]::Sign([double]$A - [double]$B) }
    if ($na) { return -1 }
    if ($nb) { return 1 }
    return [math]::Sign([string]::Compare([string]$A, [string]$B, [StringComparison]::OrdinalIgnoreCase))
}
