# ==============================================================================
# core\04-Analysis.ps1
# Indicators (SMA, EMA, MACD, RSI, VWAP, Bollinger), signals, support /
# resistance, fundamentals, sectors, peers
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

function Get-TimeframeParams {
    param([string]$Tf)
    switch ($Tf) {
        "1d"  { return @{ Interval = "2m";  Range = "1d"  } }
        "5d"  { return @{ Interval = "15m"; Range = "5d"  } }
        "1mo" { return @{ Interval = "1h";  Range = "1mo" } }
        "3mo" { return @{ Interval = "1d";  Range = "3mo" } }
        "6mo" { return @{ Interval = "1d";  Range = "6mo" } }
        "1y"  { return @{ Interval = "1d";  Range = "1y"  } }
        default { return @{ Interval = "2m"; Range = "1d" } }
    }
}

function Get-WarmupParams {
    # 18.0: same bar size as the chart, longer range - the extra bars only feed SMA / RSI / MACD / Bollinger
    param([string]$Tf)
    $p = Get-TimeframeParams -Tf $Tf
    $range = switch ($Tf) { "5d" { "1mo" } "1mo" { "3mo" } "3mo" { "1y" } "6mo" { "2y" } "1y" { "2y" } default { "5d" } }
    return @{ Interval = $p.Interval; Range = $range }
}

function Get-WarmupCloses {
    # the closes of up to Max bars before the first shown bar, oldest first
    param([array]$Bars, [long]$BeforeTs, [int]$Max = 300, [bool]$IncludeExtended = $true)
    $list = New-Object System.Collections.Generic.List[double]
    foreach ($b in @($Bars)) {
        if ($null -eq $b -or [long]$b.Ts -ge $BeforeTs -or [double]$b.Close -le 0) { continue }
        if (-not $IncludeExtended -and $b.Ext) { continue }
        $list.Add([double]$b.Close)
    }
    if ($list.Count -gt $Max) { $list.RemoveRange(0, $list.Count - $Max) }
    return , $list.ToArray()
}

function Compute-Sma {
    param([double[]]$Prices, [int]$Period)
    $n = $Prices.Count
    $sma = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $sma[$i] = [double]::NaN }
    if ($n -lt $Period -or $Period -lt 1) { return $sma }

    $sum = 0.0
    for ($i = 0; $i -lt $n; $i++) {
        $sum += $Prices[$i]
        if ($i -ge $Period) { $sum -= $Prices[$i - $Period] }
        if ($i -ge ($Period - 1)) { $sma[$i] = $sum / [double]$Period }
    }
    return $sma
}

function Compute-BollingerBands {
    param([double[]]$Prices, [int]$Period = 20, [double]$Multiplier = 2.0)
    $n = $Prices.Count
    $upper = New-Object double[] $n
    $lower = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) {
        $upper[$i] = [double]::NaN
        $lower[$i] = [double]::NaN
    }
    if ($n -lt $Period -or $Period -lt 2) { return @{ Upper = $upper; Lower = $lower } }

    $sma = Compute-Sma -Prices $Prices -Period $Period
    for ($i = ($Period - 1); $i -lt $n; $i++) {
        $mean = $sma[$i]
        $sqSum = 0.0
        for ($j = ($i - $Period + 1); $j -le $i; $j++) {
            $d = $Prices[$j] - $mean
            $sqSum += ($d * $d)
        }
        $stdDev = [math]::Sqrt($sqSum / [double]$Period)
        $upper[$i] = $mean + ($Multiplier * $stdDev)
        $lower[$i] = $mean - ($Multiplier * $stdDev)
    }
    return @{ Upper = $upper; Lower = $lower }
}

function Compute-Vwap {
    # VWAP is a per-session measure: it restarts at every new trading day
    param([array]$Series, [int]$GmtOffsetSec = 0)
    $n = $Series.Count
    $vwap = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $vwap[$i] = [double]::NaN }
    if ($n -eq 0) { return $vwap }

    $cumPv = 0.0
    $cumVol = 0.0
    $curDay = [long]::MinValue
    for ($i = 0; $i -lt $n; $i++) {
        $pt = $Series[$i]
        $day = Get-ExchangeDay -TsMs ([long]$pt.Ts) -GmtOffsetSec $GmtOffsetSec
        if ($day -ne $curDay) {
            $curDay = $day
            $cumPv = 0.0
            $cumVol = 0.0
        }
        $vol = [double]$pt.Volume
        # Extended-hours bars don't count (VWAP is a regular-session benchmark)
        if ($vol -gt 0 -and -not $pt.Ext) {
            $typical = ($pt.High + $pt.Low + $pt.Close) / 3.0
            $cumPv += ($typical * $vol)
            $cumVol += $vol
        }
        if ($cumVol -gt 0) {
            $vwap[$i] = $cumPv / $cumVol
        }
    }
    return $vwap
}

function Compute-Rsi {
    param([double[]]$Prices, [int]$Period = 14)
    $count = $Prices.Count
    $rsi = New-Object double[] $count
    for ($i = 0; $i -lt $count; $i++) { $rsi[$i] = [double]::NaN }
    if ($count -lt ($Period + 1) -or $Period -lt 2) { return $rsi }

    $gainSum = 0.0
    $lossSum = 0.0
    for ($i = 1; $i -le $Period; $i++) {
        $diff = $Prices[$i] - $Prices[$i - 1]
        if ($diff -ge 0) { $gainSum += $diff } else { $lossSum += [math]::Abs($diff) }
    }

    $avgGain = $gainSum / [double]$Period
    $avgLoss = $lossSum / [double]$Period
    $rsi[$Period] = if ($avgLoss -eq 0) { 100.0 } else { 100.0 - (100.0 / (1.0 + ($avgGain / $avgLoss))) }

    $smooth = [double]($Period - 1)
    for ($i = ($Period + 1); $i -lt $count; $i++) {
        $diff = $Prices[$i] - $Prices[$i - 1]
        $gain = if ($diff -gt 0) { $diff } else { 0.0 }
        $loss = if ($diff -lt 0) { [math]::Abs($diff) } else { 0.0 }
        $avgGain = (($avgGain * $smooth) + $gain) / [double]$Period
        $avgLoss = (($avgLoss * $smooth) + $loss) / [double]$Period
        $rsi[$i] = if ($avgLoss -eq 0) { 100.0 } else { 100.0 - (100.0 / (1.0 + ($avgGain / $avgLoss))) }
    }
    return $rsi
}

# v4.6: EMA / MACD, colour schemes, hotkeys, grid layouts, window snapping
function Compute-Ema {
    # Exponential moving average; starts with the SMA of the first Period values (NaN before)
    param([double[]]$Prices, [int]$Period)
    $n = @($Prices).Count
    $out = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $out[$i] = [double]::NaN }
    if ($Period -lt 1 -or $n -lt $Period) { return ,$out }
    $sum = 0.0
    for ($i = 0; $i -lt $Period; $i++) { $sum += $Prices[$i] }
    $out[$Period - 1] = $sum / $Period
    $k = 2.0 / ($Period + 1)
    for ($i = $Period; $i -lt $n; $i++) { $out[$i] = $Prices[$i] * $k + $out[$i - 1] * (1 - $k) }
    return ,$out
}

function Compute-Macd {
    # MACD line (EMA fast - EMA slow), signal (EMA of MACD), histogram
    param([double[]]$Prices, [int]$Fast = 12, [int]$Slow = 26, [int]$Signal = 9)
    $n = @($Prices).Count
    $ef = Compute-Ema -Prices $Prices -Period $Fast
    $es = Compute-Ema -Prices $Prices -Period $Slow
    $macd = New-Object double[] $n
    $sig = New-Object double[] $n
    $hist = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $macd[$i] = $ef[$i] - $es[$i]; $sig[$i] = [double]::NaN; $hist[$i] = [double]::NaN }
    $first = -1
    for ($i = 0; $i -lt $n; $i++) { if (-not [double]::IsNaN($macd[$i])) { $first = $i; break } }
    if ($first -ge 0 -and ($n - $first) -ge $Signal) {
        $tail = New-Object double[] ($n - $first)
        [Array]::Copy($macd, $first, $tail, 0, $n - $first)
        $se = Compute-Ema -Prices $tail -Period $Signal
        for ($i = 0; $i -lt $se.Count; $i++) {
            $sig[$first + $i] = $se[$i]
            if (-not [double]::IsNaN($se[$i])) { $hist[$first + $i] = $macd[$first + $i] - $se[$i] }
        }
    }
    return @{ Macd = $macd; Signal = $sig; Hist = $hist }
}

function ConvertTo-HeikinAshi {
    # Bars (Ts, Open, High, Low, Close, Volume) -> Heikin-Ashi bars:
    # close = (O+H+L+C)/4, open = (previous HA open + previous HA close)/2
    param($Bars)
    $out = New-Object System.Collections.Generic.List[object]
    $po = [double]::NaN; $pc = [double]::NaN
    foreach ($b in @($Bars)) {
        if ($null -eq $b) { continue }
        $o = [double]$b.Open; $h = [double]$b.High; $l = [double]$b.Low; $c = [double]$b.Close
        if ($o -le 0) { $o = $c }
        $hc = ($o + $h + $l + $c) / 4.0
        $ho = if ([double]::IsNaN($po)) { ($o + $c) / 2.0 } else { ($po + $pc) / 2.0 }
        $out.Add([PSCustomObject]@{ Ts = $b.Ts; Open = $ho; High = [math]::Max($h, [math]::Max($ho, $hc)); Low = [math]::Min($l, [math]::Min($ho, $hc)); Close = $hc; Volume = $b.Volume })
        $po = $ho; $pc = $hc
    }
    return $out.ToArray()
}

# v5.1: ticker analysis - technical signals, support / resistance, fundamentals
function ConvertFrom-YahooOhlc {
    # Yahoo chart JSON (interval 1d) -> daily bars without gaps
    param($Json)
    $o = [PSCustomObject]@{ Dates = @(); Open = @(); High = @(); Low = @(); Close = @(); Volume = @(); Currency = ""; Name = "" }
    $r = Get-ChartResult $Json
    if ($null -eq $r -or $null -eq $r.timestamp -or $null -eq $r.indicators) { return $null }
    $raw = [string]$r.meta.currency
    $unit = Normalize-CurrencyAndPrice -Price 1.0 -RawCurrency $raw
    $o.Currency = [string]$unit.Currency
    $o.Name = if ($r.meta.shortName) { [string]$r.meta.shortName } else { [string]$r.meta.symbol }
    $q = $r.indicators.quote[0]
    $ts = @($r.timestamp); $c = @($q.close); $op = @($q.open); $hi = @($q.high); $lo = @($q.low); $vo = @($q.volume)
    $d = New-Object System.Collections.Generic.List[string]
    $lO = New-Object System.Collections.Generic.List[double]; $lH = New-Object System.Collections.Generic.List[double]
    $lL = New-Object System.Collections.Generic.List[double]; $lC = New-Object System.Collections.Generic.List[double]
    $lV = New-Object System.Collections.Generic.List[double]
    $gmt = if ($null -ne $r.meta.gmtoffset) { [int]$r.meta.gmtoffset } else { 0 }
    for ($i = 0; $i -lt [math]::Min($ts.Count, $c.Count); $i++) {
        if ($null -eq $c[$i] -or [double]$c[$i] -le 0) { continue }
        $cc = [double]$c[$i] * $unit.Price
        $d.Add([DateTimeOffset]::FromUnixTimeSeconds([long]$ts[$i] + $gmt).UtcDateTime.ToString("yyyy-MM-dd"))
        $lC.Add($cc)
        $lO.Add($(if ($i -lt $op.Count -and $null -ne $op[$i]) { [double]$op[$i] * $unit.Price } else { $cc }))
        $lH.Add($(if ($i -lt $hi.Count -and $null -ne $hi[$i]) { [double]$hi[$i] * $unit.Price } else { $cc }))
        $lL.Add($(if ($i -lt $lo.Count -and $null -ne $lo[$i]) { [double]$lo[$i] * $unit.Price } else { $cc }))
        $lV.Add($(if ($i -lt $vo.Count -and $null -ne $vo[$i]) { [double]$vo[$i] } else { 0.0 }))
    }
    if ($lC.Count -eq 0) { return $null }
    $o.Dates = $d.ToArray(); $o.Open = $lO.ToArray(); $o.High = $lH.ToArray(); $o.Low = $lL.ToArray(); $o.Close = $lC.ToArray(); $o.Volume = $lV.ToArray()
    return $o
}

function Get-SupportResistance {
    # Swing highs / lows (Wing bars lower / higher on each side) of the last
    # Lookback bars, grouped when within TolPct of each other. Returns the
    # nearest group below the last close (support) and above (resistance).
    param([double[]]$Highs, [double[]]$Lows, [double[]]$Closes, [int]$Lookback = 250, [int]$Wing = 5, [double]$TolPct = 1.5)
    $n = @($Closes).Count
    $res = [PSCustomObject]@{ Support = [double]::NaN; SupportTouches = 0; Resistance = [double]::NaN; ResistanceTouches = 0; Levels = @() }
    if ($n -lt (2 * $Wing + 3)) { return $res }
    $from = [math]::Max($Wing, $n - $Lookback)
    $pts = New-Object System.Collections.Generic.List[double]
    for ($i = $from; $i -lt ($n - $Wing); $i++) {
        $isH = $true; $isL = $true
        for ($k = 1; $k -le $Wing; $k++) {
            if ($Highs[$i - $k] -gt $Highs[$i] -or $Highs[$i + $k] -gt $Highs[$i]) { $isH = $false }
            if ($Lows[$i - $k] -lt $Lows[$i] -or $Lows[$i + $k] -lt $Lows[$i]) { $isL = $false }
        }
        if ($isH) { $pts.Add([double]$Highs[$i]) }
        if ($isL) { $pts.Add([double]$Lows[$i]) }
    }
    if ($pts.Count -eq 0) { return $res }
    $sorted = @($pts.ToArray() | Sort-Object)
    $groups = New-Object System.Collections.Generic.List[PSObject]
    $cur = New-Object System.Collections.Generic.List[double]
    foreach ($p in $sorted) {
        if ($cur.Count -gt 0) {
            $avg = ($cur | Measure-Object -Average).Average
            if ([math]::Abs($p - $avg) / $avg * 100.0 -gt $TolPct) { $groups.Add([PSCustomObject]@{ Level = $avg; Touches = $cur.Count }); $cur = New-Object System.Collections.Generic.List[double] }
        }
        $cur.Add($p)
    }
    if ($cur.Count -gt 0) { $groups.Add([PSCustomObject]@{ Level = ($cur | Measure-Object -Average).Average; Touches = $cur.Count }) }
    $last = [double]$Closes[$n - 1]
    foreach ($g in $groups) {
        if ($g.Level -lt $last * 0.995) { if ([double]::IsNaN($res.Support) -or $g.Level -gt $res.Support) { $res.Support = [double]$g.Level; $res.SupportTouches = [int]$g.Touches } }
        elseif ($g.Level -gt $last * 1.005) { if ([double]::IsNaN($res.Resistance) -or $g.Level -lt $res.Resistance) { $res.Resistance = [double]$g.Level; $res.ResistanceTouches = [int]$g.Touches } }
    }
    $res.Levels = $groups.ToArray()
    return $res
}

function Get-TechnicalSignals {
    # Signal table for one ticker from daily bars. Score per row: +1 positive,
    # -1 negative, 0 neutral / information. Not advice - a summary of the
    # classic indicators.
    param([double[]]$Closes, [double[]]$Highs = $null, [double[]]$Lows = $null, [double[]]$Volumes = $null)
    $n = @($Closes).Count
    $rows = New-Object System.Collections.Generic.List[PSObject]
    $out = [PSCustomObject]@{ Rows = @(); Score = 0; Positive = 0; Negative = 0; Summary = ""; Support = $null }
    if ($n -lt 30) { $out.Summary = "Zu wenig Kursdaten"; return $out }
    if ($null -eq $Highs -or $Highs.Count -ne $n) { $Highs = $Closes }
    if ($null -eq $Lows -or $Lows.Count -ne $n) { $Lows = $Closes }
    $last = [double]$Closes[$n - 1]
    $add = { param([string]$K, [string]$Name, [string]$Val, [int]$Sc, [string]$Txt) $rows.Add([PSCustomObject]@{ Key = $K; Name = $Name; Value = $Val; Score = $Sc; Text = $Txt }) }
    $pctTo = { param([double]$x) if ($x -gt 0) { ($last / $x - 1.0) * 100.0 } else { [double]::NaN } }
    $s20 = Compute-Sma -Prices $Closes -Period 20
    $s50 = Compute-Sma -Prices $Closes -Period 50
    $s200 = Compute-Sma -Prices $Closes -Period 200
    foreach ($t in @(@(200, $s200, "Trend lang (SMA 200)"), @(50, $s50, "Trend mittel (SMA 50)"), @(20, $s20, "Trend kurz (SMA 20)"))) {
        $sv = [double]$t[1][$n - 1]
        if ([double]::IsNaN($sv)) { & $add ("SMA" + $t[0]) $t[2] "-" 0 "zu wenig Daten"; continue }
        $d = & $pctTo $sv
        & $add ("SMA" + $t[0]) $t[2] ("{0:N2} ({1:+0.0;-0.0}%)" -f $sv, $d) $(if ($d -ge 0) { 1 } else { -1 }) $(if ($d -ge 0) { "Kurs darüber" } else { "Kurs darunter" })
    }
    if (-not [double]::IsNaN([double]$s200[$n - 1])) {
        $gold = ([double]$s50[$n - 1] -gt [double]$s200[$n - 1])
        $since = 0
        for ($i = $n - 1; $i -ge 1; $i--) {
            if ([double]::IsNaN([double]$s200[$i - 1])) { break }
            if ((([double]$s50[$i - 1] -gt [double]$s200[$i - 1])) -ne $gold) { break }
            $since++
        }
        $txt = if ($gold) { "Golden Cross" } else { "Death Cross" }
        & $add "CROSS" "SMA 50 / SMA 200" ("{0} {1}" -f $since, "Tage") $(if ($gold) { 1 } else { -1 }) ("{0} seit {1} Handelstagen" -f $txt, $since)
    }
    $rsi = Compute-Rsi -Prices $Closes -Period 14
    $rv = [double]$rsi[$n - 1]
    if (-not [double]::IsNaN($rv)) {
        $rs = 0; $rt = "neutral"
        if ($rv -ge 70) { $rs = -1; $rt = "überkauft" } elseif ($rv -le 30) { $rs = 1; $rt = "überverkauft" } elseif ($rv -ge 50) { $rt = "neutral, eher stark" } else { $rt = "neutral, eher schwach" }
        & $add "RSI" "RSI 14" ("{0:N1}" -f $rv) $rs $rt
    }
    $m = Compute-Macd -Prices $Closes
    $mh = [double]$m.Hist[$n - 1]
    if (-not [double]::IsNaN($mh)) {
        $mh1 = [double]$m.Hist[$n - 2]
        $rising = (-not [double]::IsNaN($mh1)) -and $mh -gt $mh1
        & $add "MACD" "MACD (12/26/9)" ("{0:+0.000;-0.000}" -f $mh) $(if ($mh -ge 0) { 1 } else { -1 }) ("{0}, Histogramm {1}" -f $(if ($mh -ge 0) { "über der Signallinie" } else { "unter der Signallinie" }), $(if ($rising) { "steigt" } else { "fällt" }))
    }
    $bb = Compute-BollingerBands -Prices $Closes -Period 20 -Multiplier 2.0
    $bu = [double]$bb.Upper[$n - 1]; $bl = [double]$bb.Lower[$n - 1]
    if (-not [double]::IsNaN($bu) -and $bu -gt $bl) {
        $pb = ($last - $bl) / ($bu - $bl)
        $bs = 0; $bt = "innerhalb der Bänder"
        if ($pb -gt 1) { $bs = -1; $bt = "über dem oberen Band" } elseif ($pb -lt 0) { $bs = 1; $bt = "unter dem unteren Band" }
        & $add "BOLL" "Bollinger %B" ("{0:N2}" -f $pb) $bs $bt
    }
    foreach ($mm in @(@(63, "Momentum 3 Monate"), @(126, "Momentum 6 Monate"), @(252, "Momentum 12 Monate"))) {
        if ($n -gt $mm[0]) {
            $r = ($last / [double]$Closes[$n - 1 - $mm[0]] - 1.0) * 100.0
            & $add ("MOM" + $mm[0]) $mm[1] ("{0:+0.0;-0.0}%" -f $r) $(if ($r -ge 0) { 1 } else { -1 }) $(if ($r -ge 0) { "gestiegen" } else { "gefallen" })
        }
    }
    $w = [math]::Min(252, $n)
    $hi = ($Highs[($n - $w)..($n - 1)] | Measure-Object -Maximum).Maximum
    $lo = ($Lows[($n - $w)..($n - 1)] | Measure-Object -Minimum).Minimum
    if ($hi -gt $lo) {
        $pos = ($last - $lo) / ($hi - $lo) * 100.0
        & $add "RANGE" "52-Wochen-Spanne" ("{0:N0}%" -f $pos) 0 ("{0:+0.0;-0.0}% zum Hoch, {1:+0.0;-0.0}% zum Tief" -f (($last / $hi - 1) * 100.0), (($last / $lo - 1) * 100.0))
    }
    if ($n -ge 15) {
        $trs = New-Object double[] $n
        for ($i = 1; $i -lt $n; $i++) { $trs[$i] = [math]::Max([double]$Highs[$i] - [double]$Lows[$i], [math]::Max([math]::Abs([double]$Highs[$i] - [double]$Closes[$i - 1]), [math]::Abs([double]$Lows[$i] - [double]$Closes[$i - 1]))) }
        $atr = ($trs[($n - 14)..($n - 1)] | Measure-Object -Average).Average
        & $add "ATR" "Schwankung (ATR 14)" ("{0:N2} ({1:N1}%)" -f $atr, ($atr / $last * 100.0)) 0 "durchschnittliche Tagesspanne"
    }
    if ($null -ne $Volumes -and $Volumes.Count -eq $n -and $n -ge 60) {
        $v20 = ($Volumes[($n - 20)..($n - 1)] | Measure-Object -Average).Average
        $v60 = ($Volumes[($n - 60)..($n - 1)] | Measure-Object -Average).Average
        if ($v60 -gt 0) {
            $vr = $v20 / $v60
            & $add "VOL" "Volumen (20 zu 60 Tage)" ("{0:N2}x" -f $vr) 0 $(if ($vr -ge 1.2) { "mehr Umsatz als üblich" } elseif ($vr -le 0.8) { "weniger Umsatz als üblich" } else { "üblich" })
        }
    }
    $sr = Get-SupportResistance -Highs $Highs -Lows $Lows -Closes $Closes
    if (-not [double]::IsNaN($sr.Support)) { & $add "SUP" "Unterstützung" ("{0:N2} ({1:+0.0;-0.0}%)" -f $sr.Support, (($sr.Support / $last - 1) * 100.0)) 0 ("{0}x getestet" -f $sr.SupportTouches) }
    if (-not [double]::IsNaN($sr.Resistance)) { & $add "RES" "Widerstand" ("{0:N2} ({1:+0.0;-0.0}%)" -f $sr.Resistance, (($sr.Resistance / $last - 1) * 100.0)) 0 ("{0}x getestet" -f $sr.ResistanceTouches) }
    $out.Rows = $rows.ToArray()
    $out.Support = $sr
    foreach ($r in $rows) { $out.Score += $r.Score; if ($r.Score -gt 0) { $out.Positive++ } elseif ($r.Score -lt 0) { $out.Negative++ } }
    $out.Summary = if ($out.Score -ge 3) { "überwiegend positiv" } elseif ($out.Score -le -3) { "überwiegend negativ" } else { "gemischt" }
    return $out
}

function Get-FundamentalFields {
    # Key, label, kind (Ratio / Pct / Money / Plain), better (Low / High / ""), Yahoo module.field
    return @(
        @("MarketCap", "Börsenwert", "Money", "", "summaryDetail.marketCap"),
        @("TrailingPE", "KGV (12 Monate)", "Ratio", "Low", "summaryDetail.trailingPE"),
        @("ForwardPE", "KGV erwartet", "Ratio", "Low", "summaryDetail.forwardPE"),
        @("PEG", "PEG", "Ratio", "Low", "defaultKeyStatistics.pegRatio"),
        @("PriceToSales", "KUV", "Ratio", "Low", "summaryDetail.priceToSalesTrailing12Months"),
        @("PriceToBook", "KBV", "Ratio", "Low", "defaultKeyStatistics.priceToBook"),
        @("EvEbitda", "EV / EBITDA", "Ratio", "Low", "defaultKeyStatistics.enterpriseToEbitda"),
        @("DivYield", "Dividendenrendite", "Pct", "High", "summaryDetail.dividendYield"),
        @("Payout", "Ausschüttungsquote", "Pct", "", "summaryDetail.payoutRatio"),
        @("GrossMargin", "Bruttomarge", "Pct", "High", "financialData.grossMargins"),
        @("OpMargin", "Operative Marge", "Pct", "High", "financialData.operatingMargins"),
        @("ProfitMargin", "Nettomarge", "Pct", "High", "financialData.profitMargins"),
        @("ROE", "Eigenkapitalrendite", "Pct", "High", "financialData.returnOnEquity"),
        @("RevenueGrowth", "Umsatzwachstum", "Pct", "High", "financialData.revenueGrowth"),
        @("EarningsGrowth", "Gewinnwachstum", "Pct", "High", "financialData.earningsGrowth"),
        @("DebtToEquity", "Verschuldung (FK/EK)", "Plain", "Low", "financialData.debtToEquity"),
        @("CurrentRatio", "Liquidität (Current Ratio)", "Ratio", "High", "financialData.currentRatio"),
        @("FreeCashflow", "Free Cashflow", "Money", "", "financialData.freeCashflow"),
        @("Beta", "Beta", "Ratio", "", "summaryDetail.beta")
    )
}

function ConvertFrom-YahooFundamentals {
    param($Summary)
    $r = $null
    try { $r = $Summary.quoteSummary.result[0] } catch { $r = $null }
    if ($null -eq $r) { return $null }
    $o = [ordered]@{}
    $any = $false
    foreach ($f in (Get-FundamentalFields)) {
        $parts = $f[4].Split('.')
        $v = $r.($parts[0])
        if ($null -ne $v) { $v = $v.($parts[1]) }
        $x = [double]::NaN
        if ($null -ne $v) {
            if ($v -is [ValueType]) { $x = [double]$v } elseif ($null -ne $v.raw) { $x = [double]$v.raw }
        }
        if (-not [double]::IsNaN($x)) { $any = $true }
        $o[$f[0]] = $x
    }
    if ([double]::IsNaN([double]$o["ForwardPE"]) -and $null -ne $r.defaultKeyStatistics -and $null -ne $r.defaultKeyStatistics.forwardPE) {
        $fp = $r.defaultKeyStatistics.forwardPE
        if ($null -ne $fp.raw) { $o["ForwardPE"] = [double]$fp.raw; $any = $true }
    }
    $o["Currency"] = if ($null -ne $r.financialData -and $r.financialData.financialCurrency) { [string]$r.financialData.financialCurrency } elseif ($null -ne $r.summaryDetail -and $r.summaryDetail.currency) { [string]$r.summaryDetail.currency } else { "" }
    if (-not $any) { return $null }
    return [PSCustomObject]$o
}

function Get-Median {
    param([double[]]$Values)
    $v = @($Values | Where-Object { -not [double]::IsNaN([double]$_) } | Sort-Object)
    if ($v.Count -eq 0) { return [double]::NaN }
    if ($v.Count % 2 -eq 1) { return [double]$v[[int][math]::Floor($v.Count / 2)] }
    return ([double]$v[$v.Count / 2 - 1] + [double]$v[$v.Count / 2]) / 2.0
}

function Format-FundamentalValue {
    param([double]$X, [string]$Kind, [string]$Currency = "")
    if ([double]::IsNaN($X)) { return "-" }
    switch ($Kind) {
        "Pct"   { return ("{0:N1}%" -f ($X * 100.0)) }
        "Money" {
            $a = [math]::Abs($X)
            $t = if ($a -ge 1e12) { "{0:N2} Bio." -f ($X / 1e12) } elseif ($a -ge 1e9) { "{0:N1} Mrd." -f ($X / 1e9) } elseif ($a -ge 1e6) { "{0:N1} Mio." -f ($X / 1e6) } else { "{0:N0}" -f $X }
            return ("{0} {1}" -f $t, $Currency).Trim()
        }
        "Plain" { return ("{0:N0}%" -f $X) }
        default { return ("{0:N2}" -f $X) }
    }
}

function Get-FundamentalRows {
    # Rows for the ticker analysis: own value, median of the peers (your other
    # tickers in the same sector) and a rough classification (+1 / 0 / -1)
    param($Fund, [array]$Peers = @())
    $rows = @()
    if ($null -eq $Fund) { return $rows }
    $cur = [string]$Fund.Currency
    $num = {
        param($O, [string]$K)
        $pp = $O.PSObject.Properties[$K]
        if ($null -eq $pp -or $null -eq $pp.Value -or [string]$pp.Value -eq "") { return [double]::NaN }
        $d = 0.0
        if ([double]::TryParse([string]$pp.Value, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
        try { return [double]$pp.Value } catch { return [double]::NaN }
    }
    foreach ($f in (Get-FundamentalFields)) {
        $k = $f[0]; $kind = $f[2]; $better = $f[3]
        $x = & $num $Fund $k
        $pv = @(@($Peers) | Where-Object { $null -ne $_ } | ForEach-Object { & $num $_ $k } | Where-Object { -not [double]::IsNaN($_) })
        $med = if ($pv.Count -ge 2) { Get-Median -Values ([double[]]$pv) } else { [double]::NaN }
        $sc = 0; $note = ""
        if (-not [double]::IsNaN($x)) {
            if (-not [double]::IsNaN($med) -and $better -and [math]::Abs($med) -gt 1e-12) {
                $rel = $x / $med
                $neg = ($k -in @("TrailingPE", "ForwardPE", "PEG", "EvEbitda") -and $x -le 0)
                if ($neg) { $sc = -1; $note = "negativ (Verlust)" }
                elseif ($better -eq "Low") { if ($rel -le 0.85) { $sc = 1; $note = "niedriger als Vergleich" } elseif ($rel -ge 1.15) { $sc = -1; $note = "höher als Vergleich" } else { $note = "ähnlich" } }
                else { if ($x -ge $med * 1.15 -or ($med -lt 0 -and $x -gt $med)) { $sc = 1; $note = "besser als Vergleich" } elseif ($x -le $med * 0.85) { $sc = -1; $note = "schwächer als Vergleich" } else { $note = "ähnlich" } }
            } else {
                switch ($k) {
                    "PEG"           { if ($x -gt 0 -and $x -lt 1) { $sc = 1; $note = "unter 1" } elseif ($x -gt 2) { $sc = -1; $note = "über 2" } }
                    "TrailingPE"    { if ($x -le 0) { $sc = -1; $note = "Verlust" } }
                    "DebtToEquity"  { if ($x -gt 200) { $sc = -1; $note = "hoch verschuldet" } elseif ($x -lt 50) { $sc = 1; $note = "wenig Schulden" } }
                    "CurrentRatio"  { if ($x -lt 1) { $sc = -1; $note = "unter 1" } elseif ($x -ge 1.5) { $sc = 1; $note = "solide" } }
                    "RevenueGrowth" { if ($x -gt 0.05) { $sc = 1; $note = "wächst" } elseif ($x -lt 0) { $sc = -1; $note = "schrumpft" } }
                    "EarningsGrowth" { if ($x -gt 0.05) { $sc = 1; $note = "wächst" } elseif ($x -lt 0) { $sc = -1; $note = "schrumpft" } }
                    "ProfitMargin"  { if ($x -lt 0) { $sc = -1; $note = "Verlust" } }
                    "Payout"        { if ($x -gt 1) { $sc = -1; $note = "mehr als der Gewinn" } }
                }
            }
        }
        $rows += [PSCustomObject]@{ Key = $k; Name = $f[1]; Value = (Format-FundamentalValue -X $x -Kind $kind -Currency $cur); Peer = (Format-FundamentalValue -X $med -Kind $kind -Currency $cur); PeerCount = $pv.Count; Score = $sc; Note = $note; X = $x; PeerValues = @($pv) }
    }
    return $rows
}

function ConvertTo-SectorKey {
    # "Financial Services" / "financial_services" -> "financialservices"
    param([string]$Name)
    return ((([string]$Name).ToLowerInvariant()) -replace '[^a-z]', '')
}

function ConvertFrom-YahooSectorWeights {
    # v5.1: quoteSummary topHoldings.sectorWeightings of an ETF -> sector key -> percent
    param($Summary)
    $out = @{}
    $r = $null
    try { $r = $Summary.quoteSummary.result[0] } catch { $r = $null }
    if ($null -eq $r -or $null -eq $r.topHoldings -or $null -eq $r.topHoldings.sectorWeightings) { return $out }
    foreach ($item in @($r.topHoldings.sectorWeightings)) {
        if ($null -eq $item) { continue }
        foreach ($pp in $item.PSObject.Properties) {
            $v = $pp.Value
            $x = [double]::NaN
            if ($v -is [ValueType]) { $x = [double]$v } elseif ($null -ne $v -and $null -ne $v.raw) { $x = [double]$v.raw }
            if (-not [double]::IsNaN($x)) { $out[(ConvertTo-SectorKey $pp.Name)] = $x * 100.0 }
        }
    }
    return $out
}

function Get-SectorComparison {
    # Depot groups (Key = sector name, Pct) against reference weights (key -> %)
    param([array]$Groups, [hashtable]$Reference)
    $names = @{
        "technology" = "Technology"; "financialservices" = "Financial Services"; "healthcare" = "Healthcare"
        "consumercyclical" = "Consumer Cyclical"; "industrials" = "Industrials"; "communicationservices" = "Communication Services"
        "consumerdefensive" = "Consumer Defensive"; "energy" = "Energy"; "basicmaterials" = "Basic Materials"
        "realestate" = "Real Estate"; "utilities" = "Utilities"
    }
    $dep = @{}
    $other = 0.0
    foreach ($g in @($Groups)) {
        if ($null -eq $g) { continue }
        $k = ConvertTo-SectorKey ([string]$g.Key)
        if ($names.ContainsKey($k)) { $dep[$k] = [double]$dep[$k] + [double]$g.Pct } else { $other += [double]$g.Pct }
    }
    $rows = @()
    foreach ($k in $names.Keys) {
        $d = if ($dep.ContainsKey($k)) { [double]$dep[$k] } else { 0.0 }
        $rf = if ($null -ne $Reference -and $Reference.ContainsKey($k)) { [double]$Reference[$k] } else { [double]::NaN }
        if ($d -eq 0 -and ([double]::IsNaN($rf) -or $rf -eq 0)) { continue }
        $rows += [PSCustomObject]@{ Sector = $names[$k]; Depot = $d; Ref = $rf; Diff = $(if ([double]::IsNaN($rf)) { [double]::NaN } else { $d - $rf }) }
    }
    $rows = @($rows | Sort-Object -Property @{ Expression = { [double]$_.Depot }; Descending = $true }, @{ Expression = { $(if ([double]::IsNaN([double]$_.Ref)) { 0.0 } else { [double]$_.Ref }) }; Descending = $true }, @{ Expression = { [string]$_.Sector }; Descending = $false })
    if ($other -gt 0) { $rows += [PSCustomObject]@{ Sector = "Andere / ETF / unbekannt"; Depot = $other; Ref = [double]::NaN; Diff = [double]::NaN } }
    return $rows
}

function Get-AlignedIndex {
    # v5.1: close series rebased to 100 on the target dates (last close on or
    # before each date); NaN before the first close
    param([string[]]$Target, [string[]]$Dates, [double[]]$Closes)
    $n = @($Target).Count
    $out = New-Object double[] $n
    $j = -1; $base = [double]::NaN
    for ($i = 0; $i -lt $n; $i++) {
        while (($j + 1) -lt @($Dates).Count -and [string]::CompareOrdinal([string]$Dates[$j + 1], [string]$Target[$i]) -le 0) { $j++ }
        if ($j -lt 0 -or [double]$Closes[$j] -le 0) { $out[$i] = [double]::NaN; continue }
        if ([double]::IsNaN($base)) { $base = [double]$Closes[$j] }
        $out[$i] = [double]$Closes[$j] / $base * 100.0
    }
    return ,$out
}

function Format-SignalCell {
    # watchlist column: "+4" / "-2" / "0" with a sign for the colour
    param($Entry)
    if ($null -eq $Entry -or @($Entry.Close).Count -lt 30) { return [PSCustomObject]@{ Text = "-"; Sign = 0; Tip = "" } }
    $s = [int]$Entry.Score
    $t = if ($s -gt 0) { "+$s" } else { "$s" }
    $tip = "{0} ({1} positiv, {2} negativ) - Stand {3}" -f [string]$Entry.Summary, [int]$Entry.Positive, [int]$Entry.Negative, [string]$Entry.Day
    return [PSCustomObject]@{ Text = $t; Sign = [math]::Sign($s); Tip = $tip }
}

# v5.7: analysis without new providers - weekly signals, signal changes, peer
# groups, valuation vs. own history, RSS news, provider layer
function ConvertTo-WeeklyBars {
    # daily bars -> weekly (week = Monday..Sunday): last close, highest high,
    # lowest low, summed volume; Dates = the last trading day of each week
    param([string[]]$Dates, [double[]]$Close, [double[]]$High = $null, [double[]]$Low = $null, [double[]]$Volume = $null)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $o = [PSCustomObject]@{ Dates = @(); Close = @(); High = @(); Low = @(); Volume = @() }
    $n = [math]::Min(@($Dates).Count, @($Close).Count)
    if ($n -eq 0) { return $o }
    $d = New-Object System.Collections.Generic.List[string]; $c = New-Object System.Collections.Generic.List[double]
    $h = New-Object System.Collections.Generic.List[double]; $l = New-Object System.Collections.Generic.List[double]; $v = New-Object System.Collections.Generic.List[double]
    $curKey = ""
    for ($i = 0; $i -lt $n; $i++) {
        $dt = [DateTime]::ParseExact([string]$Dates[$i], "yyyy-MM-dd", $inv)
        $dow = ([int]$dt.DayOfWeek + 6) % 7
        $key = $dt.AddDays(-$dow).ToString("yyyy-MM-dd", $inv)
        $hi = if ($null -ne $High -and $i -lt $High.Count) { [double]$High[$i] } else { [double]$Close[$i] }
        $lo = if ($null -ne $Low -and $i -lt $Low.Count) { [double]$Low[$i] } else { [double]$Close[$i] }
        $vo = if ($null -ne $Volume -and $i -lt $Volume.Count) { [double]$Volume[$i] } else { 0.0 }
        if ($key -ne $curKey) {
            $curKey = $key
            $d.Add([string]$Dates[$i]); $c.Add([double]$Close[$i]); $h.Add($hi); $l.Add($lo); $v.Add($vo)
        } else {
            $k = $d.Count - 1
            $d[$k] = [string]$Dates[$i]; $c[$k] = [double]$Close[$i]
            if ($hi -gt $h[$k]) { $h[$k] = $hi }
            if ($lo -lt $l[$k]) { $l[$k] = $lo }
            $v[$k] += $vo
        }
    }
    $o.Dates = $d.ToArray(); $o.Close = $c.ToArray(); $o.High = $h.ToArray(); $o.Low = $l.ToArray(); $o.Volume = $v.ToArray()
    return $o
}

function Get-SignalTone {
    # score -> +1 (überwiegend positiv) / -1 (überwiegend negativ) / 0
    param([int]$Score)
    if ($Score -ge 3) { return 1 }
    if ($Score -le -3) { return -1 }
    return 0
}

function Get-TimeframeVerdict {
    # daily and weekly signal score -> one plain-language sentence
    param([int]$Daily, [int]$Weekly, [bool]$HasWeekly = $true)
    $d = Get-SignalTone $Daily; $w = Get-SignalTone $Weekly
    if (-not $HasWeekly) { return [PSCustomObject]@{ Tone = $d; Text = "Zu wenig Wochendaten für die mittelfristige Sicht." } }
    $t = switch ("$d|$w") {
        "1|1"   { "Tages- und Wochensignale sind positiv: Aufwärtstrend auf beiden Zeitebenen." }
        "-1|-1" { "Tages- und Wochensignale sind negativ: Abwärtstrend auf beiden Zeitebenen." }
        "1|-1"  { "Kurzfristig positiv, mittelfristig negativ: eher eine Erholung im längeren Abwärtstrend." }
        "-1|1"  { "Kurzfristig negativ, mittelfristig positiv: eher ein Rücksetzer im längeren Aufwärtstrend." }
        "1|0"   { "Kurzfristig positiv, mittelfristig gemischt: der Aufwärtsimpuls ist auf Wochensicht noch nicht bestätigt." }
        "-1|0"  { "Kurzfristig negativ, mittelfristig gemischt: Schwäche, aber auf Wochensicht noch kein klarer Abwärtstrend." }
        "0|1"   { "Kurzfristig gemischt, mittelfristig positiv: der längere Aufwärtstrend ist intakt, kurzfristig ohne Richtung." }
        "0|-1"  { "Kurzfristig gemischt, mittelfristig negativ: der längere Abwärtstrend ist nicht gebrochen." }
        default { "Kein klares Bild auf beiden Zeitebenen." }
    }
    $tone = if ($d -eq $w) { $d } else { 0 }
    return [PSCustomObject]@{ Tone = $tone; Text = $t }
}

function Get-SignalChanges {
    # yesterday's vs. today's cache entry -> what changed (for alerts):
    # signal tone up / down, price crossing yesterday's support / resistance
    param($Old, $New)
    $out = @()
    if ($null -eq $Old -or $null -eq $New -or @($New.Close).Count -lt 2 -or [string]$Old.Day -eq [string]$New.Day) { return $out }
    $t0 = Get-SignalTone ([int]$Old.Score); $t1 = Get-SignalTone ([int]$New.Score)
    if ($t1 -ne $t0) {
        $lab = @{ "1" = "überwiegend positiv"; "-1" = "überwiegend negativ"; "0" = "gemischt" }
        $out += [PSCustomObject]@{ Kind = $(if ($t1 -gt $t0) { "Up" } else { "Down" }); Text = ("Signal jetzt {0} (vorher {1}, Score {2:+0;-0;0})" -f $lab["$t1"], $lab["$t0"], [int]$New.Score) }
    }
    $last = [double]@($New.Close)[-1]
    $prevClose = [double]@($Old.Close)[-1]
    if ($null -ne $Old.Support -and [double]$Old.Support -gt 0 -and $prevClose -ge [double]$Old.Support -and $last -lt [double]$Old.Support) {
        $out += [PSCustomObject]@{ Kind = "BelowSupport"; Text = ("Kurs unter die Unterstützung {0:N2} gefallen" -f [double]$Old.Support) }
    }
    if ($null -ne $Old.Resistance -and [double]$Old.Resistance -gt 0 -and $prevClose -le [double]$Old.Resistance -and $last -gt [double]$Old.Resistance) {
        $out += [PSCustomObject]@{ Kind = "AboveResistance"; Text = ("Kurs über den Widerstand {0:N2} gestiegen" -f [double]$Old.Resistance) }
    }
    return $out
}

function Get-MaCrossMarkers {
    # days where the fast average crosses the slow one (Golden / Death cross)
    param([double[]]$Closes, [string[]]$Dates, [int]$Fast = 50, [int]$Slow = 200)
    $out = @()
    $n = [math]::Min(@($Closes).Count, @($Dates).Count)
    if ($n -le $Slow) { return $out }
    $f = Compute-Sma -Prices $Closes -Period $Fast
    $s = Compute-Sma -Prices $Closes -Period $Slow
    for ($i = $Slow; $i -lt $n; $i++) {
        if ([double]::IsNaN($f[$i - 1]) -or [double]::IsNaN($s[$i - 1])) { continue }
        $a = $f[$i - 1] - $s[$i - 1]; $b = $f[$i] - $s[$i]
        if ($a -le 0 -and $b -gt 0) { $out += [PSCustomObject]@{ Date = [string]$Dates[$i]; Kind = "Golden" } }
        elseif ($a -ge 0 -and $b -lt 0) { $out += [PSCustomObject]@{ Date = [string]$Dates[$i]; Kind = "Death" } }
    }
    return $out
}

function ConvertTo-PeerList {
    # "AMD, intc  TSM;AMD" -> @("AMD", "INTC", "TSM") without the ticker itself, max 15
    param([string]$Text, [string]$Self = "")
    $me = ([string]$Self).Trim().ToUpperInvariant()
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($p in (([string]$Text) -split '[\s,;]+')) {
        $u = $p.Trim().ToUpperInvariant()
        if (-not $u -or $u -eq $me -or $out.Contains($u) -or $u -notmatch '^[A-Z0-9\^][A-Z0-9\.\-=\^]{0,19}$') { continue }
        $out.Add($u)
        if ($out.Count -ge 15) { break }
    }
    return @($out)
}

function Get-ValuationKeys {
    return @(@("TrailingPE", "KGV (12 Monate)"), @("ForwardPE", "KGV erwartet"), @("PriceToSales", "KUV"), @("PriceToBook", "KBV"), @("EvEbitda", "EV / EBITDA"), @("DivYield", "Dividendenrendite"))
}

function Add-FundSnapshot {
    # one valuation snapshot per day (newest last, at most Max days)
    param($History, $Fund, [string]$Day, [int]$Max = 500)
    $list = @(@($History) | Where-Object { $null -ne $_ -and [string]$_.D -ne $Day })
    if ($null -eq $Fund) { return $list }
    $snap = [ordered]@{ D = $Day }
    $any = $false
    foreach ($k in (Get-ValuationKeys)) {
        $pp = $Fund.PSObject.Properties[$k[0]]
        $v = $null
        if ($null -ne $pp -and $null -ne $pp.Value -and [string]$pp.Value -ne "") { try { $x = [double]$pp.Value; if (-not [double]::IsNaN($x) -and -not [double]::IsInfinity($x)) { $v = [math]::Round($x, 4); $any = $true } } catch { } }
        $snap[$k[0]] = $v
    }
    if ($any) { $list += [PSCustomObject]$snap }
    $list = @($list | Sort-Object -Property { [string]$_.D })
    if ($list.Count -gt $Max) { $list = @($list | Select-Object -Last $Max) }
    return $list
}

function Get-ValuationVsHistory {
    # today's ratio vs. the snapshots collected so far: median, range, rank
    # Rows only for keys with at least MinDays values
    param($History, $Fund, [int]$MinDays = 20)
    $rows = @()
    $hist = @(@($History) | Where-Object { $null -ne $_ })
    foreach ($k in (Get-ValuationKeys)) {
        $vals = @($hist | ForEach-Object { $_.PSObject.Properties[$k[0]] } | Where-Object { $null -ne $_ -and $null -ne $_.Value } | ForEach-Object { [double]$_.Value })
        if ($vals.Count -lt $MinDays) { continue }
        $now = [double]::NaN
        if ($null -ne $Fund -and $null -ne $Fund.PSObject.Properties[$k[0]] -and $null -ne $Fund.($k[0])) { try { $now = [double]$Fund.($k[0]) } catch { } }
        if ([double]::IsNaN($now)) { $now = $vals[-1] }
        $sorted = @($vals | Sort-Object)
        $med = Get-Median $sorted
        # mid-rank: equal values count half (flat history -> 50)
        $below = @($sorted | Where-Object { $_ -lt $now }).Count
        $equal = @($sorted | Where-Object { $_ -eq $now }).Count
        $rank = [math]::Round(100.0 * ($below + 0.5 * $equal) / $sorted.Count)
        $note = if ($k[0] -eq "DivYield") {
            if ($rank -ge 80) { "Rendite hoch gegenüber der eigenen Historie (eher günstig)" } elseif ($rank -le 20) { "Rendite niedrig gegenüber der eigenen Historie (eher teuer)" } else { "im üblichen Bereich" }
        } else {
            if ($rank -ge 80) { "teuer gegenüber der eigenen Historie" } elseif ($rank -le 20) { "günstig gegenüber der eigenen Historie" } else { "im üblichen Bereich" }
        }
        $rows += [PSCustomObject]@{ Key = $k[0]; Label = $k[1]; Now = $now; Median = $med; Min = $sorted[0]; Max = $sorted[-1]; Count = $sorted.Count; Rank = $rank; Note = $note; Since = [string]$hist[0].D }
    }
    return $rows
}

function Get-CombinedTrend {
    # Portfolio value over a short period. Series @{EndValue; Values}: each
    # price line is scaled so its last point equals today's position value
    # (independent of price units), stretched to $Points and added up.
    param($Series, [int]$Points = 60)
    $sum = New-Object double[] $Points
    $used = 0
    foreach ($s in @($Series)) {
        $v = [double[]]@($s.Values)
        if ($v.Count -lt 2 -or $v[$v.Count - 1] -le 0) { continue }
        $f = [double]$s.EndValue / $v[$v.Count - 1]
        for ($i = 0; $i -lt $Points; $i++) {
            $pos = $i * ($v.Count - 1) / [double]($Points - 1)
            $lo = [int][math]::Floor($pos); $hi = [math]::Min($v.Count - 1, $lo + 1)
            $sum[$i] += ($v[$lo] + ($v[$hi] - $v[$lo]) * ($pos - $lo)) * $f
        }
        $used++
    }
    if ($used -eq 0) { return @() }
    return $sum
}
