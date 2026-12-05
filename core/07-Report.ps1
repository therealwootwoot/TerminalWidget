# ==============================================================================
# core\07-Report.ps1
# Yearly report: FX history, closed trades, realized gains and dividends, SVG /
# HTML export
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

# Yearly report (v4.0): realized gains/losses and dividends of one year in a
# base currency, each booking converted at the FX rate of its own date. The
# cost basis is kept in the base currency as a moving average, so currency
# gains on the position are part of the result.
# History: currency -> @{ Dates = string[] (yyyy-MM-dd, ascending); Rates = double[] }
# with Rates = units of that currency per 1 EUR (Yahoo EURxxx=X).
function ConvertFrom-YahooFxHistory {
    param($Json)
    $r = Get-ChartResult $Json
    if ($null -eq $r -or $null -eq $r.timestamp -or $null -eq $r.indicators) { return $null }
    $off = if ($null -ne $r.meta -and $null -ne $r.meta.gmtoffset) { [int]$r.meta.gmtoffset } else { 0 }
    $ts = @($r.timestamp)
    $cl = @($r.indicators.quote[0].close)
    $map = New-Object 'System.Collections.Generic.SortedDictionary[string,double]' ([System.StringComparer]::Ordinal)
    $n = [math]::Min($ts.Count, $cl.Count)
    for ($i = 0; $i -lt $n; $i++) {
        if ($null -eq $cl[$i] -or [double]$cl[$i] -le 0) { continue }
        $d = [DateTimeOffset]::FromUnixTimeSeconds([long]$ts[$i] + $off).UtcDateTime.ToString("yyyy-MM-dd")
        $map[$d] = [double]$cl[$i]
    }
    if ($map.Count -eq 0) { return $null }
    $dates = New-Object string[] $map.Count
    $rates = New-Object double[] $map.Count
    $k = 0
    foreach ($kv in $map.GetEnumerator()) { $dates[$k] = $kv.Key; $rates[$k] = $kv.Value; $k++ }
    return @{ Dates = $dates; Rates = $rates }
}

function Get-FxRateOnDate {
    # EUR -> Currency rate valid on Date: the last rate on or before it
    # (weekends/holidays use the previous trading day), else the first one
    # after it. NaN when there is no history for the currency.
    param([hashtable]$History, [string]$Currency, [string]$Date)
    $c = Get-NormalizedCurrencyCode $Currency
    if ($c -eq "EUR") { return 1.0 }
    if ($null -eq $History -or -not $History.ContainsKey($c)) { return [double]::NaN }
    $h = $History[$c]
    # (no @() copy: this runs for every booking and every chart point)
    $dates = $h.Dates
    $rates = $h.Rates
    if ($null -eq $dates -or $dates.Count -eq 0) { return [double]::NaN }
    $lo = 0; $hi = $dates.Count - 1; $found = -1
    while ($lo -le $hi) {
        $mid = [int][math]::Floor(($lo + $hi) / 2)
        if ([string]::CompareOrdinal([string]$dates[$mid], $Date) -le 0) { $found = $mid; $lo = $mid + 1 } else { $hi = $mid - 1 }
    }
    if ($found -lt 0) { $found = 0 }
    return [double]$rates[$found]
}

function Convert-AmountOnDate {
    # Amount in From -> To at the rates of Date. Missing history: the
    # fallback rate (today's) is used and Approx is set.
    param([double]$Amount, [string]$From, [string]$To, [string]$Date, [hashtable]$History, [hashtable]$FallbackFromEur = @{})
    $approx = $false
    $rates = @()
    foreach ($c in @($From, $To)) {
        $r = Get-FxRateOnDate -History $History -Currency $c -Date $Date
        if ([double]::IsNaN($r)) {
            $approx = $true
            $nc = Get-NormalizedCurrencyCode $c
            $r = if ($null -ne $FallbackFromEur -and $FallbackFromEur.ContainsKey($nc) -and [double]$FallbackFromEur[$nc] -gt 0) { [double]$FallbackFromEur[$nc] } else { 1.0 }
        }
        $rates += $r
    }
    return @{ Value = (($Amount / $rates[0]) * $rates[1]); Approx = $approx }
}

function Get-FifoHeldDays {
    # takes Shares from the oldest lots (the list is changed) -> Days = share-weighted age on Date,
    # First = buy date of the oldest sold share; Days is -1 when no date could be read
    param([System.Collections.Generic.List[object]]$Lots, [double]$Shares, [string]$Date)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $left = $Shares; $sum = 0.0; $n = 0.0; $first = ""
    $end = [DateTime]::MinValue
    $okEnd = [DateTime]::TryParseExact($Date, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$end)
    while ($left -gt 0.000001 -and $Lots.Count -gt 0) {
        $lot = $Lots[0]
        $take = [math]::Min($left, [double]$lot.Shares)
        $start = [DateTime]::MinValue
        if ($okEnd -and [DateTime]::TryParseExact([string]$lot.Date, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$start)) {
            $sum += $take * ($end - $start).TotalDays
            $n += $take
            if (-not $first) { $first = [string]$lot.Date }
        }
        $lot.Shares -= $take
        $left -= $take
        if ($lot.Shares -le 0.000001) { $Lots.RemoveAt(0) }
    }
    $days = -1
    if ($n -gt 0) { $days = [int][math]::Round($sum / $n) }
    return @{ Days = $days; First = $first }
}

function Get-ClosedTrades {
    # every sale of all years (same numbers as the yearly report), oldest first
    param([array]$Transactions, [string]$Base = "EUR", [hashtable]$History = @{}, [hashtable]$FallbackFromEur = @{}, [hashtable]$Splits = @{})
    $years = @(@($Transactions) | Where-Object { $null -ne $_ -and [string]$_.Type -eq "Verkauf" -and [string]$_.Date -match '^\d{4}-' } | ForEach-Object { [int]([string]$_.Date).Substring(0, 4) } | Sort-Object -Unique)
    foreach ($y in $years) {
        $rep = Get-RealizedReport -Transactions $Transactions -Year $y -Base $Base -History $History -FallbackFromEur $FallbackFromEur -Splits $Splits
        foreach ($r in @($rep.Rows)) {
            if ($r.Type -ne "Verkauf") { continue }
            $pct = [double]::NaN
            if ([double]$r.Cost -gt 0) { $pct = [double]$r.Result / [double]$r.Cost * 100.0 }
            # sale price per share in today's shares (price histories are split-adjusted)
            $price = [double]$r.Amount / [double]$r.Shares
            $price = $price / (Get-SplitFactorAfter -Splits $Splits -Ticker $r.Ticker -Date $r.Date)
            $r | Add-Member -NotePropertyName Pct -NotePropertyValue $pct -Force
            $r | Add-Member -NotePropertyName SalePrice -NotePropertyValue $price -Force
            $r
        }
    }
}

function Get-TradeStats {
    # summary of sales (Result in one currency); $null without rows. A result of exactly 0 counts as no win.
    param($Trades)
    $rows = @(@($Trades) | Where-Object { $null -ne $_ })
    if ($rows.Count -eq 0) { return $null }
    $wins = @($rows | Where-Object { [double]$_.Result -gt 0.000001 })
    $losses = @($rows | Where-Object { [double]$_.Result -lt -0.000001 })
    $sumW = 0.0; foreach ($r in $wins) { $sumW += [double]$r.Result }
    $sumL = 0.0; foreach ($r in $losses) { $sumL += [double]$r.Result }
    $net = 0.0; foreach ($r in $rows) { $net += [double]$r.Result }
    $avgDays = { param($list) $d = @($list | Where-Object { [int]$_.HeldDays -ge 0 }); if ($d.Count -eq 0) { return [double]::NaN }; $s = 0.0; foreach ($x in $d) { $s += [int]$x.HeldDays }; return $s / $d.Count }
    $sorted = @($rows | Sort-Object -Property @{ Expression = { [double]$_.Result } })
    return [PSCustomObject]@{
        Count = $rows.Count; Wins = $wins.Count; Losses = $losses.Count
        WinRate = 100.0 * $wins.Count / $rows.Count
        Net = $net
        AvgWin = $(if ($wins.Count) { $sumW / $wins.Count } else { [double]::NaN })
        AvgLoss = $(if ($losses.Count) { $sumL / $losses.Count } else { [double]::NaN })
        ProfitFactor = $(if ($sumL -lt 0) { $sumW / - $sumL } else { [double]::NaN })
        DaysWin = (& $avgDays $wins); DaysLoss = (& $avgDays $losses)
        Best = $sorted[$sorted.Count - 1]; Worst = $sorted[0]
    }
}

function Get-RealizedReport {
    param(
        [array]$Transactions,
        [int]$Year,
        [string]$Base = "EUR",
        [hashtable]$History = @{},
        [hashtable]$FallbackFromEur = @{},
        [hashtable]$Splits = @{}
    )
    $base = Get-NormalizedCurrencyCode $Base
    if (-not $base) { $base = "EUR" }
    $yearEnd = "{0}-12-31" -f $Year
    $yearKey = [string]$Year
    $rows = New-Object System.Collections.Generic.List[PSObject]
    $warn = New-Object System.Collections.Generic.List[string]

    # Group by ticker, keep booking order for the same date
    $groups = @{}
    $i = 0
    foreach ($tx in @($Transactions)) {
        $i++
        if ($null -eq $tx -or -not $tx.Ticker) { continue }
        if ([string]$tx.Type -notin @("Kauf", "Verkauf", "Dividende")) { continue }
        $sym = ([string]$tx.Ticker).ToUpper()
        if (-not $groups.ContainsKey($sym)) { $groups[$sym] = New-Object System.Collections.Generic.List[PSObject] }
        $groups[$sym].Add([PSCustomObject]@{ Date = [string]$tx.Date; Idx = $i; Tx = $tx })
    }

    foreach ($sym in @($groups.Keys | Sort-Object)) {
        $ordered = @($groups[$sym] | Sort-Object -Property @{ Expression = { $_.Date } }, @{ Expression = { $_.Idx } })
        $sh = 0.0
        $cost = 0.0
        $posApprox = $false
        # v12.4: lots (oldest first) only to measure how long the sold shares were held
        $lots = New-Object System.Collections.Generic.List[object]
        # v4.1: stock splits multiply the holding (the cost stays the same)
        $spl = @(Get-SplitEvents -Splits $Splits -Ticker $sym)
        $k = 0
        foreach ($o in $ordered) {
            $tx = $o.Tx
            $date = [string]$tx.Date
            if ([string]::CompareOrdinal($date, $yearEnd) -gt 0) { break }
            while ($k -lt $spl.Count -and [string]::CompareOrdinal([string]$spl[$k].Date, $date) -le 0) {
                if ($sh -gt 0) { $sh *= [double]$spl[$k].Ratio }
                foreach ($lot in $lots) { $lot.Shares *= [double]$spl[$k].Ratio }
                $k++
            }
            $inYear = $date.StartsWith($yearKey)
            $cur = Get-NormalizedCurrencyCode ([string]$tx.Currency)
            if (-not $cur) { $cur = "EUR" }
            $q = [double]$tx.Shares
            $px = [double]$tx.Price
            $fee = [double]$tx.Fee
            switch ([string]$tx.Type) {
                "Kauf" {
                    if ($q -le 0 -or $px -le 0) { continue }
                    $cv = Convert-AmountOnDate -Amount (($q * $px) + $fee) -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur
                    $cost += $cv.Value
                    $sh += $q
                    $lots.Add(@{ Date = $date; Shares = $q })
                    if ($cv.Approx) { $posApprox = $true }
                }
                "Verkauf" {
                    if ($q -le 0 -or $px -le 0) { continue }
                    if ($q -gt ($sh + 0.000001)) {
                        if ($inYear) { $warn.Add(("{0} {1}: Verkauf von {2:N4} Stück, Bestand laut Buchungen nur {3:N4} - begrenzt" -f $date, $sym, $q, $sh)) }
                        $q = $sh
                    }
                    if ($q -le 0) { continue }
                    $avg = $cost / $sh
                    $costPart = $avg * $q
                    $pr = Convert-AmountOnDate -Amount ($q * $px) -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur
                    $fe = Convert-AmountOnDate -Amount $fee -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur
                    $res = $pr.Value - $costPart - $fe.Value
                    $held = Get-FifoHeldDays -Lots $lots -Shares $q -Date $date
                    $cost -= $costPart
                    $sh -= $q
                    if ($sh -le 0.000001) { $sh = 0.0; $cost = 0.0; $lots.Clear() }
                    if ($inYear) {
                        $rows.Add([PSCustomObject]@{
                            Date = $date; Ticker = $sym; Type = "Verkauf"; Shares = $q; Currency = $cur
                            Amount = ($q * $px); Proceeds = $pr.Value; Cost = $costPart; Fee = $fe.Value; Result = $res
                            Approx = ($pr.Approx -or $fe.Approx -or $posApprox)
                            HeldDays = $held.Days; FirstBuy = $held.First
                        })
                    }
                    if ($sh -eq 0.0) { $posApprox = $false }
                }
                "Dividende" {
                    if (-not $inYear -or $px -le 0) { continue }
                    $gr = Convert-AmountOnDate -Amount $px -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur
                    $fe = Convert-AmountOnDate -Amount $fee -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur
                    $rows.Add([PSCustomObject]@{
                        Date = $date; Ticker = $sym; Type = "Dividende"; Shares = $q; Currency = $cur
                        Amount = $px; Proceeds = $gr.Value; Cost = 0.0; Fee = $fe.Value; Result = ($gr.Value - $fe.Value)
                        Approx = ($gr.Approx -or $fe.Approx)
                    })
                }
            }
        }
    }

    $sorted = @($rows | Sort-Object -Property Date, Ticker)
    $gains = 0.0; $losses = 0.0; $divG = 0.0; $divF = 0.0; $sellF = 0.0; $approxN = 0
    foreach ($r in $sorted) {
        if ($r.Approx) { $approxN++ }
        if ($r.Type -eq "Verkauf") {
            if ($r.Result -ge 0) { $gains += $r.Result } else { $losses += $r.Result }
            $sellF += $r.Fee
        } else {
            $divG += $r.Proceeds
            $divF += $r.Fee
        }
    }
    if ($approxN -gt 0) { $warn.Add(("{0} Zeile(n) mit aktuellem statt historischem Wechselkurs (Kursverlauf fehlte) - mit ~ markiert" -f $approxN)) }
    return [PSCustomObject]@{
        Year     = $Year
        Base     = $base
        Rows     = $sorted
        Totals   = [PSCustomObject]@{
            Gains          = $gains
            Losses         = $losses
            SellNet        = ($gains + $losses)
            SellFees       = $sellF
            DividendsGross = $divG
            DividendFees   = $divF
            DividendsNet   = ($divG - $divF)
            Net            = ($gains + $losses + $divG - $divF)
        }
        Warnings = $warn.ToArray()
    }
}

function Get-KestEstimate {
    # 20.14: estimate of the Austrian capital gains tax (KESt) for one year from the realized report.
    # Not tax advice: a rough figure for the tax return (Beilage E1kv) of a foreign broker without KESt withholding.
    # - gains and losses on sales offset each other, and losses also offset dividends (same year, no carry forward)
    # - sale fees are not deductible in Austria (added back); buy fees stay in the cost here (the figure is a little low)
    # - foreign withholding tax is credited up to Treaty (15 %) of the gross dividend; the excess is reclaimed at the source
    param($Report, [double]$Rate = 0.275, [double]$Treaty = 0.15)
    $sales = @(@($Report.Rows) | Where-Object { $null -ne $_ -and $_.Type -eq "Verkauf" })
    $divs = @(@($Report.Rows) | Where-Object { $null -ne $_ -and $_.Type -eq "Dividende" })
    $gains = 0.0; $losses = 0.0; $saleFees = 0.0
    foreach ($s in $sales) {
        $r = [double]$s.Result + [double]$s.Fee
        if ($r -ge 0) { $gains += $r } else { $losses += $r }
        $saleFees += [double]$s.Fee
    }
    $divGross = 0.0; $wht = 0.0; $credit = 0.0; $excess = 0.0
    foreach ($d in $divs) {
        $g = [double]$d.Proceeds; $w = [double]$d.Fee
        $c = [math]::Min($w, $Treaty * $g)
        $divGross += $g; $wht += $w; $credit += $c; $excess += ($w - $c)
    }
    $saleNet = $gains + $losses
    $base = $saleNet + $divGross
    $taxGross = [math]::Max(0.0, $base) * $Rate
    $applied = [math]::Min($credit, $taxGross)
    # per instrument
    $by = @($sales | Group-Object -Property Ticker | Sort-Object Name | ForEach-Object {
        $sum = 0.0; foreach ($x in @($_.Group)) { $sum += ([double]$x.Result + [double]$x.Fee) }
        [PSCustomObject]@{ Ticker = $_.Name; Sales = @($_.Group).Count; Result = $sum } })
    return [PSCustomObject]@{
        Year = $Report.Year; Base = $Report.Base; Rate = $Rate; Treaty = $Treaty
        Gains = $gains; Losses = $losses; SaleNet = $saleNet; SaleFees = $saleFees
        DividendsGross = $divGross; WithholdingTax = $wht; CreditableTax = $credit; ExcessTax = $excess
        TaxableBase = $base; TaxGross = $taxGross; CreditApplied = $applied; TaxDue = ($taxGross - $applied)
        LossUnused = $(if ($base -lt 0) { -$base } else { 0.0 }); ByTicker = $by
    }
}

function Format-KestReport {
    param($Est)
    $c = $Est.Base
    $f = { param([double]$v) ("{0,12:N2} {1}" -f $v, $c) }
    $l = New-Object System.Collections.Generic.List[string]
    $l.Add(("STEUER-SCHÄTZUNG (KESt) {0}   Satz {1:0.0} %" -f $Est.Year, ($Est.Rate * 100)))
    $l.Add("Nur eine Schätzung, keine Steuerberatung. Für Depots ohne KESt-Abzug (z. B. IBKR): Zahlen für die Steuererklärung (Beilage E1kv).")
    $l.Add("")
    $l.Add("VERÄUSSERUNGEN")
    $l.Add(("  Gewinne                 " + (& $f $Est.Gains)))
    $l.Add(("  Verluste                " + (& $f $Est.Losses)))
    $l.Add(("  Saldo                   " + (& $f $Est.SaleNet)))
    if ($Est.SaleFees -gt 0) { $l.Add(("  (Verkaufsgebühren {0:N2} {1} sind nicht abzugsfähig und schon dazugerechnet)" -f $Est.SaleFees, $c)) }
    foreach ($t in @($Est.ByTicker)) { $l.Add(("    {0,-12} {1,2} Verkäufe {2}" -f $t.Ticker, $t.Sales, (& $f $t.Result))) }
    $l.Add("")
    $l.Add("DIVIDENDEN")
    $l.Add(("  Brutto                  " + (& $f $Est.DividendsGross)))
    $l.Add(("  Quellensteuer gezahlt   " + (& $f $Est.WithholdingTax)))
    $l.Add(("  davon anrechenbar (bis {0:0} %) " -f ($Est.Treaty * 100)) + (& $f $Est.CreditableTax))
    if ($Est.ExcessTax -gt 0.005) { $l.Add(("  Über {0:0} % hinaus: {1:N2} {2} beim Quellenstaat zurückfordern" -f ($Est.Treaty * 100), $Est.ExcessTax, $c)) }
    $l.Add("")
    $l.Add("ERGEBNIS")
    $l.Add(("  Steuerpflichtig (nach Verlustausgleich) " + (& $f $Est.TaxableBase)))
    $l.Add(("  KESt {0:0.0} %           " -f ($Est.Rate * 100)) + (& $f $Est.TaxGross))
    $l.Add(("  minus anrechenbare Quellensteuer " + (& $f $Est.CreditApplied)))
    $l.Add(("  GESCHÄTZTE NACHZAHLUNG  " + (& $f $Est.TaxDue)))
    if ($Est.LossUnused -gt 0.005) { $l.Add(("  Netto-Verlust {0:N2} {1}: kein Vortrag ins nächste Jahr, aber Verlustausgleich mit anderen Kapitalerträgen bei der Veranlagung." -f $Est.LossUnused, $c)) }
    $l.Add("")
    $l.Add("Rechenweg: Verkaufsergebnis laut Jahresreport (Durchschnittskosten, Wechselkurs am Buchungstag). Gebühren beim Kauf stecken noch im Einstand; die Schätzung liegt dadurch etwas zu niedrig.")
    return ($l -join "`r`n")
}

function Get-ReportCurrencies {
    # Currencies (other than EUR) whose FX history the report needs
    param([array]$Transactions, [int]$Year, [string]$Base = "EUR")
    $set = New-Object System.Collections.Generic.HashSet[string]
    $yearEnd = "{0}-12-31" -f $Year
    foreach ($tx in @($Transactions)) {
        if ($null -eq $tx -or [string]$tx.Type -notin @("Kauf", "Verkauf", "Dividende")) { continue }
        if ([string]::CompareOrdinal([string]$tx.Date, $yearEnd) -gt 0) { continue }
        $c = Get-NormalizedCurrencyCode ([string]$tx.Currency)
        if ($c -and $c -ne "EUR") { [void]$set.Add($c) }
    }
    $b = Get-NormalizedCurrencyCode $Base
    if ($b -and $b -ne "EUR") { [void]$set.Add($b) }
    return @($set | Sort-Object)
}

function Get-EarliestBookingDate {
    param([array]$Transactions)
    $min = ""
    foreach ($tx in @($Transactions)) {
        $d = [string]$tx.Date
        if ($d -match '^\d{4}-\d{2}-\d{2}' -and (-not $min -or [string]::CompareOrdinal($d, $min) -lt 0)) { $min = $d.Substring(0, 10) }
    }
    return $min
}

function ConvertTo-SvgLineChart {
    # v12.0: simple line chart for the HTML report. Lines: @{ Name; Values; Color; Dashed }.
    # Numbers are written culture-independent (SVG needs a decimal point). HideValues drops the axis amounts.
    param([string[]]$Dates, $Lines, [int]$Width = 900, [int]$Height = 300, [switch]$HideValues)
    $list = @($Lines | Where-Object { $null -ne $_ -and @($_.Values).Count -gt 1 })
    if ($null -eq $Dates -or $Dates.Count -lt 2 -or $list.Count -eq 0) { return "" }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $min = [double]::MaxValue; $max = [double]::MinValue
    foreach ($ln in $list) {
        foreach ($v in @($ln.Values)) {
            $d = [double]$v
            if ([double]::IsNaN($d)) { continue }
            if ($d -lt $min) { $min = $d }
            if ($d -gt $max) { $max = $d }
        }
    }
    if ($max -lt $min) { return "" }
    if ($max -eq $min) { $max += 1.0; $min -= 1.0 }
    $L = 70.0; $R = $Width - 10.0; $T = 26.0; $B = $Height - 24.0
    $num = { param([double]$x) $x.ToString("0.#", $inv) }
    $enc = { param($s) [System.Net.WebUtility]::HtmlEncode([string]$s) }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<svg viewBox=`"0 0 $Width $Height`" width=`"100%`" style=`"max-width:${Width}px`" xmlns=`"http://www.w3.org/2000/svg`" font-size=`"11`" fill=`"#656d76`">")
    for ($k = 0; $k -le 4; $k++) {
        $val = $min + ($max - $min) * $k / 4.0
        $y = & $num ($B - ($B - $T) * $k / 4.0)
        [void]$sb.Append("<line x1=`"$L`" x2=`"$R`" y1=`"$y`" y2=`"$y`" stroke=`"#d0d7de`"/>")
        if (-not $HideValues) { [void]$sb.Append("<text x=`"$($L - 6)`" y=`"$y`" text-anchor=`"end`" dominant-baseline=`"middle`">" + (& $enc $val.ToString("N0")) + "</text>") }
    }
    $lx = $L
    foreach ($ln in $list) {
        $vals = @($ln.Values)
        $n = [math]::Min($vals.Count, $Dates.Count)
        $pts = New-Object System.Text.StringBuilder
        for ($i = 0; $i -lt $n; $i++) {
            $d = [double]$vals[$i]
            if ([double]::IsNaN($d)) { continue }
            $x = $L + ($R - $L) * $i / [double]($Dates.Count - 1)
            $y = $B - ($B - $T) * ($d - $min) / ($max - $min)
            [void]$pts.Append((& $num $x) + "," + (& $num $y) + " ")
        }
        $dash = if ($ln.Dashed) { " stroke-dasharray=`"5 4`"" } else { "" }
        [void]$sb.Append("<polyline fill=`"none`" stroke=`"$(& $enc $ln.Color)`" stroke-width=`"1.6`"$dash points=`"$($pts.ToString().Trim())`"/>")
        [void]$sb.Append("<line x1=`"$(& $num $lx)`" x2=`"$(& $num ($lx + 18))`" y1=`"12`" y2=`"12`" stroke=`"$(& $enc $ln.Color)`" stroke-width=`"2`"$dash/><text x=`"$(& $num ($lx + 24))`" y=`"16`">" + (& $enc $ln.Name) + "</text>")
        $lx += 44 + 7 * ([string]$ln.Name).Length
    }
    [void]$sb.Append("<text x=`"$L`" y=`"$($Height - 6)`">" + (& $enc $Dates[0]) + "</text><text x=`"$R`" y=`"$($Height - 6)`" text-anchor=`"end`">" + (& $enc $Dates[$Dates.Count - 1]) + "</text></svg>")
    return $sb.ToString()
}

function ConvertTo-HtmlReport {
    # Sections: @(@{ Title; Headers; Rows; Note }) -> one self-contained HTML page
    param([string]$Title, $Sections, [string]$Footer = "")
    $enc = { param($v) [System.Net.WebUtility]::HtmlEncode([string]$v) }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<!DOCTYPE html>`r`n<html lang=`"de`"><head><meta charset=`"utf-8`"><title>" + (& $enc $Title) + "</title>`r`n<style>")
    [void]$sb.Append("body{font-family:'Segoe UI',sans-serif;margin:24px;color:#1f2328}h1{font-size:20px}h2{font-size:15px;margin-top:24px}")
    [void]$sb.Append("table{border-collapse:collapse;font-size:13px}th,td{padding:4px 10px;border-bottom:1px solid #d0d7de;text-align:left}")
    [void]$sb.Append("td.n{text-align:right;font-family:Consolas,monospace}td.pos{color:#116329}td.neg{color:#a40e26}th{background:#f6f8fa}p.note,footer{color:#656d76;font-size:12px}</style></head><body>`r`n")
    [void]$sb.Append("<h1>" + (& $enc $Title) + "</h1>`r`n")
    foreach ($sec in @($Sections)) {
        if ($null -eq $sec) { continue }
        if ($sec.Title) { [void]$sb.Append("<h2>" + (& $enc $sec.Title) + "</h2>`r`n") }
        if ($sec.Note) { [void]$sb.Append("<p class=`"note`">" + (& $enc $sec.Note) + "</p>`r`n") }
        if ($sec.Html) { [void]$sb.Append([string]$sec.Html + "`r`n") }   # own markup only (the SVG chart)
        if (@($sec.Headers).Count -eq 0) { continue }
        [void]$sb.Append("<table><tr>")
        foreach ($h in @($sec.Headers)) { [void]$sb.Append("<th>" + (& $enc $h) + "</th>") }
        [void]$sb.Append("</tr>`r`n")
        foreach ($r in @($sec.Rows)) {
            if ($null -eq $r) { continue }
            [void]$sb.Append("<tr>")
            foreach ($v in @($r)) {
                $sv = [string]$v
                $cls = if ($sv -match '^[-+−]?[\d.,'' ]+\s?(%|[A-Z]{3})?$' -and $sv -match '\d') { " class=`"n`"" } else { "" }
                if ($cls -and $sv -match '^\+.*%$') { $cls = " class=`"n pos`"" }          # signed percentages in colour
                elseif ($cls -and $sv -match '^[-−].*%$') { $cls = " class=`"n neg`"" }
                [void]$sb.Append("<td$cls>" + (& $enc $sv) + "</td>")
            }
            [void]$sb.Append("</tr>`r`n")
        }
        [void]$sb.Append("</table>`r`n")
    }
    if ($Footer) { [void]$sb.Append("<footer><p>" + (& $enc $Footer) + "</p></footer>`r`n") }
    [void]$sb.Append("</body></html>`r`n")
    return $sb.ToString()
}
