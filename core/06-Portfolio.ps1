# ==============================================================================
# core\06-Portfolio.ps1
# Transactions, ledger, XIRR / TWR, value history, allocation, cash, dividends,
# goals, savings plans, brokers and fees
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

# Transactions: average-cost method. All amounts in the POSITION currency,
# buy fees are capitalised into the cost basis, sell fees reduce the result.
function Get-BuyResult {
    param([double]$OldShares, [double]$OldAvg, [double]$Shares, [double]$Price, [double]$Fee)
    $newSh = $OldShares + $Shares
    if ($newSh -le 0) { return @{ Shares = 0.0; AvgPrice = 0.0 } }
    $avg = (($OldShares * $OldAvg) + ($Shares * $Price) + $Fee) / $newSh
    return @{ Shares = $newSh; AvgPrice = $avg }
}

function Get-SellResult {
    param([double]$OldShares, [double]$OldAvg, [double]$Shares, [double]$Price, [double]$Fee)
    $realized = (($Price - $OldAvg) * $Shares) - $Fee
    $left = $OldShares - $Shares
    if ($left -le 0.000001) { $left = 0.0 }
    $avg = if ($left -gt 0) { $OldAvg } else { 0.0 }
    return @{ Shares = $left; AvgPrice = $avg; Realized = $realized }
}

function Get-PositionFromTransactions {
    # Replays the buys/sells of one ticker in date order (same date: booking
    # order). Bookings in a different currency than the first one, or with
    # non-positive shares/price, are skipped and counted; a sell larger than
    # the holding is clamped. $null when there is nothing to replay.
    # v4.1: stock splits (Splits: ticker -> @(@{ Date; Ratio })) multiply the
    # holding and divide the average from their ex-date on.
    param([array]$Transactions, [string]$Ticker, [hashtable]$Splits = @{})
    $sym = ([string]$Ticker).Trim().ToUpper()
    $rows = New-Object System.Collections.Generic.List[PSObject]
    $i = 0
    foreach ($tx in @($Transactions)) {
        $i++
        if ($null -eq $tx) { continue }
        if (([string]$tx.Ticker).ToUpper() -ne $sym) { continue }
        if ([string]$tx.Type -notin @("Kauf", "Verkauf")) { continue }
        $rows.Add([PSCustomObject]@{ Date = [string]$tx.Date; Idx = $i; Tx = $tx })
    }
    if ($rows.Count -eq 0) { return $null }
    $ordered = @($rows | Sort-Object -Property @{ Expression = { $_.Date } }, @{ Expression = { $_.Idx } })

    $cur = ""
    $sh = 0.0; $avg = 0.0; $real = 0.0
    $used = 0; $skipped = 0; $clamped = $false
    $spl = @(Get-SplitEvents -Splits $Splits -Ticker $sym)
    $k = 0; $splitN = 0
    foreach ($r in $ordered) {
        $tx = $r.Tx
        while ($k -lt $spl.Count -and [string]::CompareOrdinal([string]$spl[$k].Date, [string]$tx.Date) -le 0) {
            if ($sh -gt 0) { $sh *= [double]$spl[$k].Ratio; $avg /= [double]$spl[$k].Ratio; $splitN++ }
            $k++
        }
        $c = Get-NormalizedCurrencyCode ([string]$tx.Currency)
        if (-not $c) { $c = "EUR" }
        if (-not $cur) { $cur = $c }
        if ($c -ne $cur) { $skipped++; continue }
        $q   = [double]$tx.Shares
        $px  = [double]$tx.Price
        $fee = [double]$tx.Fee
        if ($q -le 0 -or $px -le 0) { $skipped++; continue }
        if ([string]$tx.Type -eq "Kauf") {
            $b = Get-BuyResult -OldShares $sh -OldAvg $avg -Shares $q -Price $px -Fee $fee
            $sh = $b.Shares; $avg = $b.AvgPrice
        } else {
            if ($q -gt ($sh + 0.000001)) { $q = $sh; $clamped = $true }
            if ($q -le 0) { $skipped++; continue }
            $s = Get-SellResult -OldShares $sh -OldAvg $avg -Shares $q -Price $px -Fee $fee
            $sh = $s.Shares; $avg = $s.AvgPrice; $real += $s.Realized
        }
        $used++
    }
    # splits after the last booking change today's holding too
    while ($k -lt $spl.Count) {
        if ($sh -gt 0) { $sh *= [double]$spl[$k].Ratio; $avg /= [double]$spl[$k].Ratio; $splitN++ }
        $k++
    }
    return [PSCustomObject]@{
        Splits   = $splitN
        Ticker   = $sym
        Shares   = $sh
        AvgPrice = $avg
        Currency = $cur
        Realized = $real
        Used     = $used
        Skipped  = $skipped
        Clamped  = $clamped
    }
}

function Find-PositionCurrencyMismatch {
    # Positions whose currency matches NONE of the currencies of their own
    # buys/sells - the trace left by the v2.9 load bug (GBP position -> EUR).
    param([hashtable]$Portfolio, [array]$Transactions)
    $out = @()
    if ($null -eq $Portfolio) { return $out }
    foreach ($sym in @($Portfolio.Keys | Sort-Object)) {
        $u = ([string]$sym).ToUpper()
        $pc = Get-NormalizedCurrencyCode ([string]$Portfolio[$sym].Currency)
        $txc = @(@($Transactions) | Where-Object { $null -ne $_ -and ([string]$_.Ticker).ToUpper() -eq $u -and [string]$_.Type -in @("Kauf", "Verkauf") } |
            ForEach-Object { Get-NormalizedCurrencyCode ([string]$_.Currency) } | Where-Object { $_ } | Sort-Object -Unique)
        if ($txc.Count -gt 0 -and $txc -notcontains $pc) {
            $out += [PSCustomObject]@{ Ticker = $u; PositionCurrency = $pc; TransactionCurrencies = ($txc -join ",") }
        }
    }
    return $out
}

# Ledger: every ticker's bookings replayed in the base currency (moving
# average cost at the FX rate of each booking date, splits applied), plus the
# cash flows for the money-weighted return.
function Get-FxEffect {
    # splits an open result (base currency) into the part from the price and the part from the exchange rate.
    # CostBase = cost at the rates of the buy days, CostNative / ValueNative in the booking currency, FxNow = base per 1 unit today.
    #   market   = (ValueNative - CostNative) x average rate paid
    #   currency = ValueNative x (FxNow - average rate paid)      (the two add up exactly to value - cost)
    param([double]$CostBase, [double]$CostNative, [double]$ValueNative, [double]$FxNow)
    if ($CostBase -le 0 -or $CostNative -le 0 -or $FxNow -le 0) { return $null }
    $fxBuy = $CostBase / $CostNative
    $market = ($ValueNative - $CostNative) * $fxBuy
    $currency = $ValueNative * ($FxNow - $fxBuy)
    return [PSCustomObject]@{
        Value = $ValueNative * $FxNow; Total = $ValueNative * $FxNow - $CostBase
        Market = $market; Currency = $currency
        MarketPct = $market / $CostBase * 100.0; CurrencyPct = $currency / $CostBase * 100.0
        FxBuy = $fxBuy; FxChangePct = ($FxNow / $fxBuy - 1.0) * 100.0
    }
}

function Get-PortfolioLedger {
    param(
        [array]$Transactions,
        [string]$Base = "EUR",
        [hashtable]$History = @{},
        [hashtable]$FallbackFromEur = @{},
        [hashtable]$Splits = @{},
        [string]$AsOf = ""
    )
    $base = Get-NormalizedCurrencyCode $Base
    if (-not $base) { $base = "EUR" }
    $end = if ($AsOf) { $AsOf } else { (Get-Date).ToString("yyyy-MM-dd") }
    $groups = @{}
    $i = 0
    foreach ($tx in @($Transactions)) {
        $i++
        if ($null -eq $tx -or -not $tx.Ticker) { continue }
        if ([string]$tx.Type -notin @("Kauf", "Verkauf", "Dividende")) { continue }
        if ([string]::CompareOrdinal([string]$tx.Date, $end) -gt 0) { continue }
        $sym = ([string]$tx.Ticker).ToUpper()
        if (-not $groups.ContainsKey($sym)) { $groups[$sym] = New-Object System.Collections.Generic.List[PSObject] }
        $groups[$sym].Add([PSCustomObject]@{ Date = [string]$tx.Date; Idx = $i; Tx = $tx })
    }
    $out = @{}
    foreach ($sym in @($groups.Keys)) {
        $L = [PSCustomObject]@{
            Ticker = $sym; Currency = ""; Shares = 0.0; Cost = 0.0; Realized = 0.0; Dividends = 0.0; Fees = 0.0
            Bought = 0.0; FirstDate = ""; CfDates = (New-Object System.Collections.Generic.List[string])
            CfAmounts = (New-Object System.Collections.Generic.List[double])
            CfKinds = (New-Object System.Collections.Generic.List[string]); Approx = $false; Clamped = $false
            CostNative = 0.0; Mixed = $false     # v12.6: cost in the booking currency (currency effect)
            Discount = 0.0; DiscountAll = 0.0    # v15.2: employee discount (market price - price paid) of the open / all shares
        }
        $spl = @(Get-SplitEvents -Splits $Splits -Ticker $sym)
        $k = 0
        $ordered = @($groups[$sym] | Sort-Object -Property @{ Expression = { $_.Date } }, @{ Expression = { $_.Idx } })
        foreach ($o in $ordered) {
            $tx = $o.Tx
            $date = [string]$tx.Date
            while ($k -lt $spl.Count -and [string]::CompareOrdinal([string]$spl[$k].Date, $date) -le 0) {
                if ($L.Shares -gt 0) { $L.Shares *= [double]$spl[$k].Ratio }
                $k++
            }
            $cur = Get-NormalizedCurrencyCode ([string]$tx.Currency)
            if (-not $cur) { $cur = "EUR" }
            $q = [double]$tx.Shares; $px = [double]$tx.Price; $fee = [double]$tx.Fee
            switch ([string]$tx.Type) {
                "Kauf" {
                    if ($q -le 0 -or $px -le 0) { continue }
                    $cv = Convert-AmountOnDate -Amount (($q * $px) + $fee) -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur
                    $fv = Convert-AmountOnDate -Amount $fee -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur
                    $L.Cost += $cv.Value; $L.Bought += $cv.Value; $L.Shares += $q; $L.Fees += $fv.Value
                    if (-not $L.FirstDate) { $L.FirstDate = $date }
                    if (-not $L.Currency) { $L.Currency = $cur }
                    if ($cur -eq $L.Currency) { $L.CostNative += ($q * $px) + $fee } else { $L.Mixed = $true }
                    $L.CfDates.Add($date); $L.CfAmounts.Add(-$cv.Value); $L.CfKinds.Add("B")
                    if ($cv.Approx) { $L.Approx = $true }
                    $mp = if ($tx.PSObject.Properties["MarketPrice"]) { [double]$tx.MarketPrice } else { 0.0 }
                    if ($mp -gt $px) {
                        $dv = (Convert-AmountOnDate -Amount ($q * ($mp - $px)) -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur).Value
                        $L.Discount += $dv; $L.DiscountAll += $dv
                    }
                }
                "Verkauf" {
                    if ($q -le 0 -or $px -le 0) { continue }
                    if ($q -gt ($L.Shares + 0.000001)) { $q = $L.Shares; $L.Clamped = $true }
                    if ($q -le 0) { continue }
                    $costPart = ($L.Cost / $L.Shares) * $q
                    $L.CostNative -= ($L.CostNative / $L.Shares) * $q
                    $L.Discount -= ($L.Discount / $L.Shares) * $q
                    $pr = Convert-AmountOnDate -Amount ($q * $px) -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur
                    $fe = Convert-AmountOnDate -Amount $fee -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur
                    $L.Realized += ($pr.Value - $costPart - $fe.Value)
                    $L.Fees += $fe.Value
                    $L.Cost -= $costPart
                    $L.Shares -= $q
                    if ($L.Shares -le 0.000001) { $L.Shares = 0.0; $L.Cost = 0.0; $L.CostNative = 0.0; $L.Mixed = $false; $L.Discount = 0.0 }
                    $L.CfDates.Add($date); $L.CfAmounts.Add($pr.Value - $fe.Value); $L.CfKinds.Add("S")
                    if ($pr.Approx -or $fe.Approx) { $L.Approx = $true }
                }
                "Dividende" {
                    if ($px -le 0) { continue }
                    $gr = Convert-AmountOnDate -Amount ($px - $fee) -From $cur -To $base -Date $date -History $History -FallbackFromEur $FallbackFromEur
                    $L.Dividends += $gr.Value
                    $L.CfDates.Add($date); $L.CfAmounts.Add($gr.Value); $L.CfKinds.Add("D")
                    if ($gr.Approx) { $L.Approx = $true }
                }
            }
        }
        while ($k -lt $spl.Count -and [string]::CompareOrdinal([string]$spl[$k].Date, $end) -le 0) {
            if ($L.Shares -gt 0) { $L.Shares *= [double]$spl[$k].Ratio }
            $k++
        }
        $out[$sym] = $L
    }
    return $out
}

function Get-HoldingsAsOf {
    # v13.0: what was held at the end of Date, valued with that day's closes and exchange rates.
    # Prices: symbol -> daily history (Yahoo closes, adjusted for all later splits).
    # -> @{ Date; Rows; Missing (symbols without a usable close); Value; Cost; Unreal; Approx; Ledger }
    param([array]$Transactions, [hashtable]$Prices = @{}, [string]$Base = "EUR", [hashtable]$History = @{},
          [hashtable]$FallbackFromEur = @{}, [hashtable]$Splits = @{}, [string]$Date, [int]$MaxAgeDays = 10)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $ledger = Get-PortfolioLedger -Transactions $Transactions -Base $Base -History $History -FallbackFromEur $FallbackFromEur -Splits $Splits -AsOf $Date
    $oldest = [DateTime]::ParseExact($Date, "yyyy-MM-dd", $inv).AddDays(-$MaxAgeDays).ToString("yyyy-MM-dd")
    $rows = New-Object System.Collections.Generic.List[object]
    $missing = New-Object System.Collections.Generic.List[string]
    $value = 0.0; $cost = 0.0; $approx = $false
    foreach ($sym in @($ledger.Keys | Sort-Object)) {
        $L = $ledger[$sym]
        if ($L.Shares -le 0.000001) { continue }
        $h = if ($null -ne $Prices -and $Prices.ContainsKey($sym)) { $Prices[$sym] } else { $null }
        $priceDate = ""
        if ($null -ne $h -and $null -ne $h.Dates -and $h.Dates.Count -gt 0) {
            for ($i = $h.Dates.Count - 1; $i -ge 0; $i--) { if ([string]::CompareOrdinal([string]$h.Dates[$i], $Date) -le 0) { $priceDate = [string]$h.Dates[$i]; break } }
        }
        if (-not $priceDate -or [string]::CompareOrdinal($priceDate, $oldest) -lt 0) { $missing.Add($sym); continue }
        $close = Get-HistoryValueOnDate -Dates $h.Dates -Values $h.Closes -Date $Date
        # back to the share units of that day
        $then = $close * (Get-SplitFactorAfter -Splits $Splits -Ticker $sym -Date $Date)
        $cv = Convert-AmountOnDate -Amount ($L.Shares * $then) -From ([string]$h.Currency) -To $Base -Date $Date -History $History -FallbackFromEur $FallbackFromEur
        if ($cv.Approx -or $L.Approx) { $approx = $true }
        $rows.Add([PSCustomObject]@{ Ticker = $sym; Shares = $L.Shares; Price = $then; Currency = [string]$h.Currency; PriceDate = $priceDate
            Value = $cv.Value; Cost = $L.Cost; Unreal = $cv.Value - $L.Cost
            Pct = $(if ($L.Cost -gt 0) { ($cv.Value - $L.Cost) / $L.Cost * 100.0 } else { [double]::NaN }); Weight = 0.0 })
        $value += $cv.Value; $cost += $L.Cost
    }
    foreach ($r in $rows) { if ($value -gt 0) { $r.Weight = $r.Value / $value * 100.0 } }
    return [PSCustomObject]@{ Date = $Date; Rows = @($rows | Sort-Object -Property @{ Expression = { $_.Value }; Descending = $true }, Ticker)
        Missing = $missing.ToArray(); Value = $value; Cost = $cost; Unreal = $value - $cost; Approx = $approx; Ledger = $ledger }
}

function Get-PeriodResult {
    # v13.0: result between the end of From and the end of To, per symbol:
    #   result = value at the end - value at the start - buys + sales + dividends
    # A symbol without a close on one of the two days is left out completely (listed in Missing).
    param([array]$Transactions, [hashtable]$Prices = @{}, [string]$Base = "EUR", [hashtable]$History = @{},
          [hashtable]$FallbackFromEur = @{}, [hashtable]$Splits = @{}, [string]$From, [string]$To)
    $a = Get-HoldingsAsOf -Transactions $Transactions -Prices $Prices -Base $Base -History $History -FallbackFromEur $FallbackFromEur -Splits $Splits -Date $From
    $b = Get-HoldingsAsOf -Transactions $Transactions -Prices $Prices -Base $Base -History $History -FallbackFromEur $FallbackFromEur -Splits $Splits -Date $To
    $skip = @(@($a.Missing) + @($b.Missing) | Sort-Object -Unique)
    $rows = New-Object System.Collections.Generic.List[object]
    $tot = @{ Start = 0.0; Buys = 0.0; Sells = 0.0; Divs = 0.0; End = 0.0 }
    foreach ($sym in @($b.Ledger.Keys | Sort-Object)) {
        if ($skip -contains $sym) { continue }
        $L = $b.Ledger[$sym]
        $buys = 0.0; $sells = 0.0; $divs = 0.0
        for ($i = 0; $i -lt $L.CfDates.Count; $i++) {
            if ([string]::CompareOrdinal([string]$L.CfDates[$i], $From) -le 0) { continue }
            switch ([string]$L.CfKinds[$i]) {
                "B" { $buys -= $L.CfAmounts[$i] }
                "S" { $sells += $L.CfAmounts[$i] }
                "D" { $divs += $L.CfAmounts[$i] }
            }
        }
        $ra = @($a.Rows | Where-Object { $_.Ticker -eq $sym })
        $rb = @($b.Rows | Where-Object { $_.Ticker -eq $sym })
        $va = if ($ra.Count) { [double]$ra[0].Value } else { 0.0 }
        $vb = if ($rb.Count) { [double]$rb[0].Value } else { 0.0 }
        if ($ra.Count -eq 0 -and $rb.Count -eq 0 -and $buys -eq 0 -and $sells -eq 0 -and $divs -eq 0) { continue }
        $res = $vb - $va - $buys + $sells + $divs
        $rows.Add([PSCustomObject]@{ Ticker = $sym; SharesStart = $(if ($ra.Count) { [double]$ra[0].Shares } else { 0.0 }); SharesEnd = $(if ($rb.Count) { [double]$rb[0].Shares } else { 0.0 })
            Start = $va; Buys = $buys; Sells = $sells; Divs = $divs; End = $vb; Result = $res
            Pct = $(if (($va + $buys) -gt 0) { $res / ($va + $buys) * 100.0 } else { [double]::NaN }) })
        $tot.Start += $va; $tot.Buys += $buys; $tot.Sells += $sells; $tot.Divs += $divs; $tot.End += $vb
    }
    $res = $tot.End - $tot.Start - $tot.Buys + $tot.Sells + $tot.Divs
    return [PSCustomObject]@{ From = $From; To = $To; Rows = @($rows | Sort-Object -Property @{ Expression = { $_.Result }; Descending = $true }, Ticker)
        Missing = $skip; Start = $tot.Start; Buys = $tot.Buys; Sells = $tot.Sells; Divs = $tot.Divs; End = $tot.End; Result = $res
        Pct = $(if (($tot.Start + $tot.Buys) -gt 0) { $res / ($tot.Start + $tot.Buys) * 100.0 } else { [double]::NaN }); Approx = ($a.Approx -or $b.Approx) }
}

function Get-PeriodPreset {
    # 0 this year, 1 last year, 2 last 12 months, 3 last month -> @(from, to); "from" counts from the end of that day
    param([int]$Index, [DateTime]$Today = (Get-Date))
    $t = $Today.Date
    $first = New-Object DateTime($t.Year, $t.Month, 1)
    $pair = switch ($Index) {
        1 { @((New-Object DateTime(($t.Year - 2), 12, 31)), (New-Object DateTime(($t.Year - 1), 12, 31))) }
        2 { @($t.AddYears(-1), $t) }
        3 { @($first.AddMonths(-1).AddDays(-1), $first.AddDays(-1)) }
        default { @((New-Object DateTime(($t.Year - 1), 12, 31)), $t) }
    }
    return @($pair[0].ToString("yyyy-MM-dd"), $pair[1].ToString("yyyy-MM-dd"))
}

function Get-UncoveredPositions {
    # Positions whose share count is not (fully) explained by bookings: they
    # cannot be part of the rebuilt history
    param([hashtable]$Portfolio, [hashtable]$Ledger)
    $out = @()
    if ($null -eq $Portfolio) { return $out }
    foreach ($sym in @($Portfolio.Keys | Sort-Object)) {
        $pf = [double]$Portfolio[$sym].Shares
        $bk = if ($null -ne $Ledger -and $Ledger.ContainsKey(([string]$sym).ToUpper())) { [double]$Ledger[([string]$sym).ToUpper()].Shares } else { 0.0 }
        if ([math]::Abs($pf - $bk) -gt (0.0001 * [math]::Max(1.0, [math]::Abs($pf)))) {
            $out += [PSCustomObject]@{ Ticker = ([string]$sym).ToUpper(); Shares = $pf; Booked = $bk; Missing = ($pf - $bk) }
        }
    }
    return $out
}

# Money-weighted return (XIRR, annualized, days / 365)
function Get-XirrNpv {
    param([double[]]$T, [double[]]$A, [double]$Rate)
    $f = 0.0; $df = 0.0
    for ($i = 0; $i -lt $A.Count; $i++) {
        $v = [math]::Pow(1.0 + $Rate, $T[$i])
        $f += $A[$i] / $v
        $df += -$T[$i] * $A[$i] / ($v * (1.0 + $Rate))
    }
    return @($f, $df)
}

function Get-Xirr {
    # NaN when it cannot be computed (needs money in AND out, >= 2 dates)
    param([string[]]$Dates, [double[]]$Amounts)
    $n = [math]::Min(@($Dates).Count, @($Amounts).Count)
    if ($n -lt 2) { return [double]::NaN }
    $hasNeg = $false; $hasPos = $false
    $dt = New-Object DateTime[] $n
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    for ($i = 0; $i -lt $n; $i++) {
        if ($Amounts[$i] -lt 0) { $hasNeg = $true } elseif ($Amounts[$i] -gt 0) { $hasPos = $true }
        $dt[$i] = [DateTime]::ParseExact(([string]$Dates[$i]).Substring(0, 10), "yyyy-MM-dd", $inv)
    }
    if (-not ($hasNeg -and $hasPos)) { return [double]::NaN }
    # (no Measure-Object: Windows PowerShell 5.1 cannot take the minimum of dates)
    $d0 = $dt[0]
    for ($i = 1; $i -lt $n; $i++) { if ($dt[$i] -lt $d0) { $d0 = $dt[$i] } }
    $t = New-Object double[] $n
    $a = New-Object double[] $n
    $tMax = 0.0
    for ($i = 0; $i -lt $n; $i++) {
        $t[$i] = ($dt[$i] - $d0).TotalDays / 365.0
        $a[$i] = [double]$Amounts[$i]
        if ($t[$i] -gt $tMax) { $tMax = $t[$i] }
    }
    if ($tMax -le 0) { return [double]::NaN }

    # Newton from 10 %
    $r = 0.1
    for ($it = 0; $it -lt 60; $it++) {
        $fd = Get-XirrNpv -T $t -A $a -Rate $r
        if ([math]::Abs($fd[0]) -lt 1e-9) { return $r }
        if ($fd[1] -eq 0 -or [double]::IsNaN($fd[1])) { break }
        $next = $r - ($fd[0] / $fd[1])
        if ([double]::IsNaN($next) -or [double]::IsInfinity($next) -or $next -le -0.9999) { break }
        if ([math]::Abs($next - $r) -lt 1e-12) { return $next }
        $r = $next
    }
    # Bisection fallback
    $lo = -0.9999; $hi = 1.0
    $flo = (Get-XirrNpv -T $t -A $a -Rate $lo)[0]
    $fhi = (Get-XirrNpv -T $t -A $a -Rate $hi)[0]
    $g = 0
    while (($flo * $fhi) -gt 0 -and $g -lt 40) { $hi *= 2.0; $fhi = (Get-XirrNpv -T $t -A $a -Rate $hi)[0]; $g++ }
    if (($flo * $fhi) -gt 0) { return [double]::NaN }
    for ($it = 0; $it -lt 300; $it++) {
        $mid = ($lo + $hi) / 2.0
        $fm = (Get-XirrNpv -T $t -A $a -Rate $mid)[0]
        if ([math]::Abs($fm) -lt 1e-9 -or ($hi - $lo) -lt 1e-12) { return $mid }
        if (($flo * $fm) -lt 0) { $hi = $mid; $fhi = $fm } else { $lo = $mid; $flo = $fm }
    }
    return (($lo + $hi) / 2.0)
}

# Value history rebuilt from the bookings, and a benchmark "shadow" portfolio:
# every buy / sell of the real portfolio is done in the benchmark instead.
# Prices: ticker -> @{ Dates; Closes; Currency; Splits } (ConvertFrom-YahooDailyHistory)
function Get-PortfolioValueSeries {
    param(
        [array]$Transactions,
        [hashtable]$Prices,
        [string]$Base = "EUR",
        [hashtable]$History = @{},
        [hashtable]$FallbackFromEur = @{},
        $Benchmark = $null,
        [string]$EndDate = "",
        [int]$MaxPoints = 1500
    )
    $base = Get-NormalizedCurrencyCode $Base
    if (-not $base) { $base = "EUR" }
    $end = if ($EndDate) { $EndDate } else { (Get-Date).ToString("yyyy-MM-dd") }

    $bk = New-Object System.Collections.Generic.List[PSObject]
    $i = 0
    foreach ($tx in @($Transactions)) {
        $i++
        if ($null -eq $tx -or -not $tx.Ticker -or [string]$tx.Type -notin @("Kauf", "Verkauf", "Dividende")) { continue }
        if ([string]::CompareOrdinal([string]$tx.Date, $end) -gt 0) { continue }
        $bk.Add([PSCustomObject]@{ Date = [string]$tx.Date; Idx = $i; Tx = $tx; Sym = ([string]$tx.Ticker).ToUpper() })
    }
    if ($bk.Count -eq 0) { return $null }
    $books = @($bk | Sort-Object -Property @{ Expression = { $_.Date } }, @{ Expression = { $_.Idx } })
    $start = [string]$books[0].Date
    $syms = @($books | Where-Object { $_.Tx.Type -ne "Dividende" } | ForEach-Object { $_.Sym } | Sort-Object -Unique)

    # Date axis: every trading day of any held ticker between start and end
    $axisSet = New-Object 'System.Collections.Generic.SortedSet[string]' ([System.StringComparer]::Ordinal)
    $missing = @()
    foreach ($s in $syms) {
        if ($null -eq $Prices -or -not $Prices.ContainsKey($s) -or $null -eq $Prices[$s]) { $missing += $s; continue }
        foreach ($d in $Prices[$s].Dates) {
            if ([string]::CompareOrdinal($d, $start) -ge 0 -and [string]::CompareOrdinal($d, $end) -le 0) { [void]$axisSet.Add($d) }
        }
    }
    if ($axisSet.Count -eq 0) { return $null }
    $axisAll = New-Object string[] $axisSet.Count
    $axisSet.CopyTo($axisAll)
    if ($axisAll.Count -gt $MaxPoints) {
        $step = [math]::Ceiling($axisAll.Count / $MaxPoints)
        $keep = New-Object System.Collections.Generic.List[string]
        for ($j = 0; $j -lt $axisAll.Count; $j += $step) { $keep.Add($axisAll[$j]) }
        if ($keep[$keep.Count - 1] -ne $axisAll[$axisAll.Count - 1]) { $keep.Add($axisAll[$axisAll.Count - 1]) }
        $axis = $keep.ToArray()
    } else {
        $axis = $axisAll
    }
    $n = $axis.Count

    # Aligned price x FX per ticker
    $approx = $false
    $valBase = @{}
    $splitList = @{}
    $shares = @{}
    foreach ($s in $syms) {
        $shares[$s] = 0.0
        if ($missing -contains $s) { $splitList[$s] = @(); continue }
        $p = $Prices[$s]
        $cl = Get-AlignedSeries -Target $axis -Dates $p.Dates -Values $p.Closes
        $fx = Get-AlignedFxToBase -Target $axis -Currency ([string]$p.Currency) -Base $base -History $History -FallbackFromEur $FallbackFromEur
        if ($fx.Approx) { $approx = $true }
        $v = New-Object double[] $n
        for ($j = 0; $j -lt $n; $j++) { $v[$j] = $cl[$j] * $fx.Factor[$j] }
        $valBase[$s] = $v
        $splitList[$s] = @(@($p.Splits) | Where-Object { $null -ne $_ -and [double]$_.Ratio -gt 0 } | Sort-Object -Property @{ Expression = { [string]$_.Date } })
    }

    # Benchmark in the base currency (aligned) + lookups on booking dates
    $bench = $null
    $benchBase = $null
    if ($null -ne $Benchmark -and $null -ne $Benchmark.Dates -and $Benchmark.Dates.Count -gt 0) {
        $bcl = Get-AlignedSeries -Target $axis -Dates $Benchmark.Dates -Values $Benchmark.Closes
        $bfx = Get-AlignedFxToBase -Target $axis -Currency ([string]$Benchmark.Currency) -Base $base -History $History -FallbackFromEur $FallbackFromEur
        $benchBase = New-Object double[] $n
        for ($j = 0; $j -lt $n; $j++) { $benchBase[$j] = $bcl[$j] * $bfx.Factor[$j] }
        $bench = New-Object double[] $n
    }
    $benchOnDate = {
        param([string]$D)
        $px = Get-HistoryValueOnDate -Dates $Benchmark.Dates -Values $Benchmark.Closes -Date $D
        $cv = Convert-AmountOnDate -Amount $px -From ([string]$Benchmark.Currency) -To $base -Date $D -History $History -FallbackFromEur $FallbackFromEur
        return $cv.Value
    }

    # Yahoo's closes are adjusted for every split up to today, so booked shares
    # are converted to today's units: x every split AFTER the booking date
    # (a booking on the ex-date is already in post-split units)
    $laterSplitFactor = {
        param([string]$S, [string]$D)
        $f = 1.0
        foreach ($sp in @($splitList[$S])) { if ([string]::CompareOrdinal([string]$sp.Date, $D) -gt 0) { $f *= [double]$sp.Ratio } }
        return $f
    }

    # v5.1: per ticker value + cumulated buys / sales / dividends (attribution)
    $bySym = @{}
    $accB = @{}; $accS = @{}; $accD = @{}
    foreach ($o in $books) {
        if ($bySym.ContainsKey($o.Sym)) { continue }
        $bySym[$o.Sym] = [PSCustomObject]@{ Value = (New-Object double[] $n); Buys = (New-Object double[] $n); Sells = (New-Object double[] $n); Divs = (New-Object double[] $n) }
        $accB[$o.Sym] = 0.0; $accS[$o.Sym] = 0.0; $accD[$o.Sym] = 0.0
    }
    $value = New-Object double[] $n
    $invested = New-Object double[] $n
    $divCum = New-Object double[] $n
    $net = 0.0; $dv = 0.0; $units = 0.0; $clampedBench = $false
    $b = 0
    for ($j = 0; $j -lt $n; $j++) {
        $d = $axis[$j]
        while ($b -lt $books.Count -and [string]::CompareOrdinal([string]$books[$b].Date, $d) -le 0) {
            $o = $books[$b]; $tx = $o.Tx; $s = $o.Sym; $bd = [string]$o.Date
            $cur = Get-NormalizedCurrencyCode ([string]$tx.Currency)
            if (-not $cur) { $cur = "EUR" }
            $q = [double]$tx.Shares; $px = [double]$tx.Price; $fee = [double]$tx.Fee
            $sf = if ($shares.ContainsKey($s)) { & $laterSplitFactor $s $bd } else { 1.0 }
            switch ([string]$tx.Type) {
                "Kauf" {
                    if ($q -gt 0 -and $px -gt 0) {
                        $cv = Convert-AmountOnDate -Amount (($q * $px) + $fee) -From $cur -To $base -Date $bd -History $History -FallbackFromEur $FallbackFromEur
                        $shares[$s] = $shares[$s] + ($q * $sf)
                        $net += $cv.Value
                        $accB[$s] += $cv.Value
                        if ($null -ne $bench) { $bp = & $benchOnDate $bd; if ($bp -gt 0) { $units += $cv.Value / $bp } }
                    }
                }
                "Verkauf" {
                    if ($q -gt 0 -and $px -gt 0) {
                        # clamp in today's units, proceeds in the booked units
                        $qa = [math]::Min($q * $sf, $shares[$s])
                        $q = $qa / $sf
                        $pr = Convert-AmountOnDate -Amount (($q * $px) - $fee) -From $cur -To $base -Date $bd -History $History -FallbackFromEur $FallbackFromEur
                        $shares[$s] = $shares[$s] - $qa
                        $net -= $pr.Value
                        $accS[$s] += $pr.Value
                        if ($null -ne $bench) {
                            $bp = & $benchOnDate $bd
                            if ($bp -gt 0) { $units -= $pr.Value / $bp }
                            if ($units -lt 0) { $units = 0.0; $clampedBench = $true }
                        }
                    }
                }
                "Dividende" {
                    if ($px -gt 0) {
                        $gr = Convert-AmountOnDate -Amount ($px - $fee) -From $cur -To $base -Date $bd -History $History -FallbackFromEur $FallbackFromEur
                        $dv += $gr.Value
                        $accD[$s] += $gr.Value
                    }
                }
            }
            $b++
        }
        $tot = 0.0
        foreach ($s in $syms) {
            if ($shares[$s] -gt 0 -and $valBase.ContainsKey($s)) {
                $px = $valBase[$s][$j]
                if (-not [double]::IsNaN($px)) { $tot += $shares[$s] * $px; $bySym[$s].Value[$j] = $shares[$s] * $px }
            }
        }
        foreach ($s in $bySym.Keys) { $bySym[$s].Buys[$j] = $accB[$s]; $bySym[$s].Sells[$j] = $accS[$s]; $bySym[$s].Divs[$j] = $accD[$s] }
        $value[$j] = $tot
        $invested[$j] = $net
        $divCum[$j] = $dv
        if ($null -ne $bench) { $bench[$j] = $units * $benchBase[$j] }
    }
    return [PSCustomObject]@{
        Dates        = $axis
        Value        = $value
        Invested     = $invested
        Dividends    = $divCum
        Bench        = $bench
        Missing      = $missing
        Approx       = $approx
        BenchClamped = $clampedBench
        BySym        = $bySym
    }
}

function Get-SeriesWindowStart {
    # Index of the first point of a window (6M / 1Y / 3Y / Max) on a date axis
    param([string[]]$Dates, [string]$Range, [string]$EndDate = "")
    if ($null -eq $Dates -or $Dates.Count -eq 0) { return 0 }
    $last = if ($EndDate) { $EndDate } else { $Dates[$Dates.Count - 1] }
    $ld = [DateTime]::ParseExact($last, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
    $from = switch ($Range) {
        "6M" { $ld.AddMonths(-6) }
        "1Y" { $ld.AddYears(-1) }
        "3Y" { $ld.AddYears(-3) }
        default { $null }
    }
    if ($null -eq $from) { return 0 }
    $f = $from.ToString("yyyy-MM-dd")
    for ($i = 0; $i -lt $Dates.Count; $i++) { if ([string]::CompareOrdinal($Dates[$i], $f) -ge 0) { return $i } }
    return ($Dates.Count - 1)
}

function Get-Contributions {
    # v5.1: what each position added to the depot result between two points of
    # the value series: end value + sales + dividends - start value - buys.
    # Pct = modified Dietz return of the position (half the net flow counts).
    param($BySym, [int]$Start, [int]$End)
    $rows = New-Object System.Collections.Generic.List[PSObject]
    $total = 0.0
    foreach ($s in @($BySym.Keys | Sort-Object)) {
        $x = $BySym[$s]
        $n = @($x.Value).Count
        if ($n -eq 0) { continue }
        $a = [math]::Max(0, [math]::Min($Start, $n - 1)); $b = [math]::Max($a, [math]::Min($End, $n - 1))
        $v0 = [double]$x.Value[$a]; $v1 = [double]$x.Value[$b]
        $buy = [double]$x.Buys[$b] - [double]$x.Buys[$a]
        $sell = [double]$x.Sells[$b] - [double]$x.Sells[$a]
        $div = [double]$x.Divs[$b] - [double]$x.Divs[$a]
        if ($v0 -eq 0 -and $v1 -eq 0 -and $buy -eq 0 -and $sell -eq 0 -and $div -eq 0) { continue }
        $c = $v1 + $sell + $div - $v0 - $buy
        $den = $v0 + 0.5 * ($buy - $sell)
        $pct = if ($den -gt 0) { $c / $den * 100.0 } else { [double]::NaN }
        $rows.Add([PSCustomObject]@{ Sym = $s; Start = $v0; End = $v1; Buys = $buy; Sells = $sell; Divs = $div; Contribution = $c; Pct = $pct; Share = [double]::NaN })
        $total += $c
    }
    foreach ($r in $rows) { if ([math]::Abs($total) -gt 1e-9) { $r.Share = $r.Contribution / [math]::Abs($total) * 100.0 } }
    $sorted = @($rows | Sort-Object -Property @{ Expression = { [double]$_.Contribution }; Descending = $true }, @{ Expression = { [string]$_.Sym }; Descending = $false })
    return [PSCustomObject]@{ Rows = $sorted; Total = $total }
}

function Get-ScenarioImpact {
    # v5.1: rough what-if: market moves MarketPct, each position by beta x that.
    # Positions without a beta count with 1.0 (flagged).
    param([array]$Positions, [double]$MarketPct)
    $rows = @()
    $tot = 0.0; $val = 0.0
    foreach ($p in @($Positions)) {
        if ($null -eq $p) { continue }
        $b = [double]$p.Beta
        $est = [double]::IsNaN($b)
        if ($est) { $b = 1.0 }
        $chg = [double]$p.Value * $b * $MarketPct / 100.0
        $rows += [PSCustomObject]@{ Sym = [string]$p.Sym; Value = [double]$p.Value; Beta = $b; BetaAssumed = $est; Change = $chg }
        $tot += $chg; $val += [double]$p.Value
    }
    return [PSCustomObject]@{ Rows = @($rows | Sort-Object -Property @{ Expression = { [double]$_.Change }; Descending = $false }); Change = $tot; Value = $val; Pct = $(if ($val -gt 0) { $tot / $val * 100.0 } else { 0.0 }) }
}

function Get-RollingReturns {
    # v5.1: return over a window of Days calendar days, for every point that
    # has such a window behind it. Values = index series (e.g. TWR growth).
    param([string[]]$Dates, [double[]]$Values, [int]$Days = 365)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $outD = New-Object System.Collections.Generic.List[string]
    $outV = New-Object System.Collections.Generic.List[double]
    $n = @($Dates).Count
    if ($n -lt 2) { return [PSCustomObject]@{ Dates = @(); Values = @() } }
    $j = 0
    for ($i = 0; $i -lt $n; $i++) {
        $from = [DateTime]::ParseExact($Dates[$i], "yyyy-MM-dd", $inv).AddDays(-$Days).ToString("yyyy-MM-dd")
        if ([string]::CompareOrdinal($Dates[0], $from) -gt 0) { continue }
        while (($j + 1) -lt $n -and [string]::CompareOrdinal($Dates[$j + 1], $from) -le 0) { $j++ }
        if ($Values[$j] -gt 0) { $outD.Add($Dates[$i]); $outV.Add(($Values[$i] / $Values[$j] - 1.0) * 100.0) }
    }
    return [PSCustomObject]@{ Dates = $outD.ToArray(); Values = $outV.ToArray() }
}

function Get-TwrIndex {
    # v5.1: time-weighted growth index (start 100) aligned with the value
    # series; buys / sales are taken out like in Get-FlowAdjustedReturns.
    # Without Invested it is simply Value rebased to 100 (benchmarks).
    param([double[]]$Value, [double[]]$Invested = $null, [double[]]$Dividends = $null, [int]$Start = 0)
    $n = @($Value).Count
    $out = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $out[$i] = [double]::NaN }
    if ($n -eq 0 -or $Start -ge $n) { return ,$out }
    $out[$Start] = 100.0
    for ($i = $Start + 1; $i -lt $n; $i++) {
        $v0 = [double]$Value[$i - 1]; $v1 = [double]$Value[$i]
        if ($v0 -le 0 -or [double]::IsNaN($v0) -or [double]::IsNaN($v1)) { $out[$i] = $out[$i - 1]; continue }
        $dI = if ($null -ne $Invested -and $Invested.Count -gt $i) { [double]$Invested[$i] - [double]$Invested[$i - 1] } else { 0.0 }
        $dD = if ($null -ne $Dividends -and $Dividends.Count -gt $i) { [double]$Dividends[$i] - [double]$Dividends[$i - 1] } else { 0.0 }
        $out[$i] = $out[$i - 1] * (($v1 + $dD - $dI) / $v0)
    }
    return ,$out
}

# Breakdown (allocation) and concentration
function Get-AllocationBreakdown {
    # Items: objects with Key and Value -> groups sorted by value, with Pct
    param([array]$Items)
    $sum = @{}
    $total = 0.0
    foreach ($it in @($Items)) {
        if ($null -eq $it) { continue }
        $v = [double]$it.Value
        if ($v -le 0 -or [double]::IsNaN($v)) { continue }
        $k = if ([string]::IsNullOrWhiteSpace([string]$it.Key)) { "Unbekannt" } else { [string]$it.Key }
        if (-not $sum.ContainsKey($k)) { $sum[$k] = 0.0 }
        $sum[$k] += $v
        $total += $v
    }
    $out = @()
    foreach ($k in $sum.Keys) {
        $out += [PSCustomObject]@{ Key = $k; Value = $sum[$k]; Pct = $(if ($total -gt 0) { $sum[$k] / $total * 100.0 } else { 0.0 }) }
    }
    return @($out | Sort-Object -Property @{ Expression = { $_.Value }; Descending = $true }, @{ Expression = { $_.Key } })
}

function Get-ConcentrationWarnings {
    param([array]$Groups, [double]$ThresholdPct = 20)
    return @(@($Groups) | Where-Object { $null -ne $_ -and [double]$_.Pct -gt $ThresholdPct })
}

# v4.2 additions: buy dates, dividends, earnings

# Buy date of positions without bookings -> opening booking
function ConvertTo-IsoDate {
    # "24.11.2025", "24.11.25", "2025-11-24", "24/11/2025" -> "2025-11-24"; "" if invalid
    param([string]$Text)
    $t = ([string]$Text).Trim()
    if (-not $t) { return "" }
    $formats = [string[]]@("dd.MM.yyyy", "d.M.yyyy", "dd.MM.yy", "d.M.yy", "yyyy-MM-dd", "dd/MM/yyyy", "d/M/yyyy", "yyyyMMdd", "yyyy/MM/dd", "dd-MM-yyyy")
    $d = [DateTime]::MinValue
    if ([DateTime]::TryParseExact($t, $formats, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$d)) {
        return $d.ToString("yyyy-MM-dd")
    }
    return ""
}

function Get-OpeningBooking {
    # Buy that explains the shares a position has beyond its bookings. The
    # price keeps the position's average as the editor shows it:
    # (all shares x EK - booked shares x booked average) / missing shares.
    # $null when nothing is missing.
    param([double]$Shares, [double]$AvgPrice, [double]$BookedShares = 0, [double]$BookedAvg = 0)
    $miss = $Shares - $BookedShares
    if ($miss -le 0.000001) { return $null }
    $px = (($Shares * $AvgPrice) - ($BookedShares * $BookedAvg)) / $miss
    if ([double]::IsNaN($px) -or [double]::IsInfinity($px) -or $px -le 0) { $px = $AvgPrice }
    return [PSCustomObject]@{ Shares = $miss; Price = $px }
}

# Dividends: frequency, trailing 12 months, projection for the next 12 months
# Dividends = @(@{ Date = "yyyy-MM-dd"; Amount = per share }) (from the chart events)
function Get-DividendStats {
    param([array]$Dividends, [string]$AsOf = "")
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $now = if ($AsOf) { [DateTime]::ParseExact($AsOf, "yyyy-MM-dd", $inv) } else { (Get-Date).Date }
    $ev = @(@($Dividends) | Where-Object { $null -ne $_ -and [double]$_.Amount -gt 0 -and [string]::CompareOrdinal([string]$_.Date, $now.ToString("yyyy-MM-dd")) -le 0 } |
        Sort-Object -Property @{ Expression = { [string]$_.Date } })
    if ($ev.Count -eq 0) { return $null }
    $dates = @($ev | ForEach-Object { [DateTime]::ParseExact([string]$_.Date, "yyyy-MM-dd", $inv) })
    $last = $ev[$ev.Count - 1]
    $lastD = $dates[$dates.Count - 1]

    # frequency from the median gap of the last (up to) 8 payments
    $freq = 1
    $gaps = @()
    $from = [math]::Max(1, $dates.Count - 8)
    for ($i = $from; $i -lt $dates.Count; $i++) { $gaps += ($dates[$i] - $dates[$i - 1]).TotalDays }
    if ($gaps.Count -gt 0) {
        $sg = @($gaps | Sort-Object)
        $med = $sg[[int][math]::Floor(($sg.Count - 1) / 2)]
        $freq = if ($med -lt 45) { 12 } elseif ($med -lt 135) { 4 } elseif ($med -lt 250) { 2 } else { 1 }
    }
    $label = switch ($freq) { 12 { "monatlich" } 4 { "quartalsweise" } 2 { "halbjährlich" } default { "jährlich" } }

    $yearAgo = $now.AddDays(-365)
    $t12 = 0.0; $n12 = 0
    for ($i = 0; $i -lt $ev.Count; $i++) { if ($dates[$i] -gt $yearAgo) { $t12 += [double]$ev[$i].Amount; $n12++ } }
    # no payment for 1.5 cycles + a month: probably cut or suspended
    $stopped = (($now - $lastD).TotalDays -gt ((365.0 / $freq) * 1.5 + 30))
    $annual = if ($stopped) { 0.0 } elseif ($n12 -ge $freq) { $t12 } else { [double]$last.Amount * $freq }
    $next = $lastD.AddMonths([int](12 / $freq))
    $guard = 0
    while ($next -le $now -and $guard -lt 48) { $next = $next.AddMonths([int](12 / $freq)); $guard++ }
    return [PSCustomObject]@{
        Frequency = $freq; FrequencyLabel = $label
        Last = [double]$last.Amount; LastDate = [string]$last.Date
        Trailing12 = $t12; Count12 = $n12; Annual = $annual
        NextEx = $(if ($stopped) { "" } else { $next.ToString("yyyy-MM-dd") })
        Stopped = $stopped
    }
}

function Get-DividendProjection {
    # Expected payments per share in the next 12 months (by ex-date): last
    # year's payments moved forward by one year; when there were fewer than
    # the usual number, the latest amount is continued at its frequency.
    param([array]$Dividends, [string]$AsOf = "", $Stats = $null)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $now = if ($AsOf) { [DateTime]::ParseExact($AsOf, "yyyy-MM-dd", $inv) } else { (Get-Date).Date }
    $st = if ($null -ne $Stats) { $Stats } else { Get-DividendStats -Dividends $Dividends -AsOf $now.ToString("yyyy-MM-dd") }
    if ($null -eq $st -or $st.Stopped) { return @() }
    $end = $now.AddDays(365)
    $out = New-Object System.Collections.Generic.List[PSObject]
    foreach ($e in @($Dividends)) {
        if ($null -eq $e -or [double]$e.Amount -le 0) { continue }
        $d = [DateTime]::ParseExact([string]$e.Date, "yyyy-MM-dd", $inv)
        if ($d -le $now -and $d -gt $now.AddDays(-365)) {
            $pd = $d.AddYears(1)
            if ($pd -gt $now -and $pd -le $end) { $out.Add([PSCustomObject]@{ Date = $pd.ToString("yyyy-MM-dd"); Amount = [double]$e.Amount }) }
        }
    }
    if ($out.Count -lt $st.Frequency) {
        $step = [int](12 / $st.Frequency)
        $d = [DateTime]::ParseExact($st.LastDate, "yyyy-MM-dd", $inv).AddMonths($step)
        $guard = 0
        while ($d -le $end -and $guard -lt 60) {
            if ($d -gt $now) {
                $dup = $false
                foreach ($o in $out) { if ([math]::Abs(([DateTime]::ParseExact($o.Date, "yyyy-MM-dd", $inv) - $d).TotalDays) -lt 20) { $dup = $true; break } }
                if (-not $dup) { $out.Add([PSCustomObject]@{ Date = $d.ToString("yyyy-MM-dd"); Amount = $st.Last }) }
            }
            $d = $d.AddMonths($step)
            $guard++
        }
    }
    return @($out | Sort-Object -Property @{ Expression = { [string]$_.Date } })
}

function Get-MonthlyBuckets {
    # Items with Date and Value -> 12 calendar months from the month of AsOf
    param([array]$Items, [string]$AsOf = "", [int]$Months = 12)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $now = if ($AsOf) { [DateTime]::ParseExact($AsOf, "yyyy-MM-dd", $inv) } else { (Get-Date).Date }
    $names = @("Jan", "Feb", "Mär", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez")
    $first = New-Object DateTime($now.Year, $now.Month, 1)
    $out = @()
    $idx = @{}
    for ($i = 0; $i -lt $Months; $i++) {
        $m = $first.AddMonths($i)
        $key = $m.ToString("yyyy-MM")
        $idx[$key] = $i
        $out += [PSCustomObject]@{ Month = $key; Label = ("{0} {1}" -f $names[$m.Month - 1], $m.ToString("yy")); Value = 0.0 }
    }
    foreach ($it in @($Items)) {
        if ($null -eq $it -or -not $it.Date) { continue }
        $k = ([string]$it.Date).Substring(0, 7)
        if ($idx.ContainsKey($k)) { $out[$idx[$k]].Value += [double]$it.Value }
    }
    return $out
}

# v5.0 Stage A: cash, risk, rebalancing, savings plans, heatmap
function Get-CashMovements {
    # Trades booked after cash tracking started (Id not in ExcludeIds) plus the
    # cash ledger -> @(@{ Date; Kind; Ticker; Amount (signed); Currency; Source; Id }) oldest first.
    # Buy = -(shares x price + fee), sell = +(shares x price - fee), dividend = +(amount - fee).
    param($Transactions, $Entries, [string[]]$ExcludeIds = @())
    $skip = New-Object System.Collections.Generic.HashSet[string]
    foreach ($i in @($ExcludeIds)) { if ($i) { [void]$skip.Add([string]$i) } }
    $out = @()
    foreach ($t in @($Transactions)) {
        if ($null -eq $t -or $skip.Contains([string]$t.Id)) { continue }
        $sh = [double]$t.Shares; $px = [double]$t.Price; $fee = [double]$t.Fee
        $amt = switch ([string]$t.Type) {
            "Kauf"      { -($sh * $px + $fee) }
            "Verkauf"   { $sh * $px - $fee }
            "Dividende" { $px - $fee }
            default     { $null }
        }
        if ($null -eq $amt) { continue }
        $out += [PSCustomObject]@{ Date = [string]$t.Date; Kind = [string]$t.Type; Ticker = ([string]$t.Ticker).ToUpper(); Amount = [double]$amt; Currency = ([string]$t.Currency).ToUpper(); Source = "Trade"; Id = [string]$t.Id }
    }
    foreach ($e in @($Entries)) {
        if ($null -eq $e) { continue }
        $out += [PSCustomObject]@{ Date = [string]$e.Date; Kind = [string]$e.Kind; Ticker = ""; Amount = [double]$e.Amount; Currency = ([string]$e.Currency).ToUpper(); Source = "Cash"; Id = [string]$e.Id }
    }
    return @($out | Sort-Object -Property @{ Expression = { $_.Date } }, @{ Expression = { $_.Source -eq "Trade" } })
}

function Get-CashBalance {
    # Sum of movements in Currency; Rates: other currency -> factor into Currency.
    # Currencies without a rate are left out and listed in Missing.
    param($Movements, [string]$Currency, [hashtable]$Rates = @{})
    $cc = ([string]$Currency).ToUpper()
    $sum = 0.0
    $missing = New-Object System.Collections.Generic.List[string]
    foreach ($m in @($Movements)) {
        if ($null -eq $m) { continue }
        $mc = ([string]$m.Currency).ToUpper()
        if (-not $mc -or $mc -eq $cc) { $sum += [double]$m.Amount; continue }
        $f = $Rates[$mc]
        if ($null -eq $f -or [double]::IsNaN([double]$f) -or [double]$f -le 0) { if (-not $missing.Contains($mc)) { $missing.Add($mc) }; continue }
        $sum += [double]$m.Amount * [double]$f
    }
    return [PSCustomObject]@{ Balance = $sum; Missing = @($missing) }
}

function Get-FlowAdjustedReturns {
    # Value history with deposits / withdrawals -> period returns that ignore
    # the flows: (V_t + dDividends - dInvested) / V_(t-1) - 1
    param([double[]]$Value, [double[]]$Invested, [double[]]$Dividends = $null)
    $out = New-Object System.Collections.Generic.List[double]
    if ($null -eq $Value -or $Value.Count -lt 2) { return }
    for ($i = 1; $i -lt $Value.Count; $i++) {
        $v0 = [double]$Value[$i - 1]
        if ($v0 -le 0 -or [double]::IsNaN($v0) -or [double]::IsNaN([double]$Value[$i])) { continue }
        $dI = if ($null -ne $Invested -and $Invested.Count -gt $i) { [double]$Invested[$i] - [double]$Invested[$i - 1] } else { 0.0 }
        $dD = if ($null -ne $Dividends -and $Dividends.Count -gt $i) { [double]$Dividends[$i] - [double]$Dividends[$i - 1] } else { 0.0 }
        $out.Add((([double]$Value[$i] + $dD - $dI) / $v0) - 1.0)
    }
    return $out.ToArray()
}

function Get-MonthlyReturns {
    # v11.8: time-weighted return per calendar month, deposits and withdrawals taken out (same rule as
    # Get-FlowAdjustedReturns). A day's change belongs to the month of that day. Months without data are left out.
    # -> one entry per month, oldest first: Key "yyyy-MM", Year, Month, Pct, Days
    param([string[]]$Dates, [double[]]$Value, [double[]]$Invested, [double[]]$Dividends = $null)
    $out = New-Object System.Collections.Generic.List[PSObject]
    if ($null -eq $Dates -or $null -eq $Value -or $Value.Count -lt 2) { return }
    $n = [math]::Min($Dates.Count, $Value.Count)
    $cur = $null; $factor = 1.0; $days = 0
    $flush = {
        param($key, $f, $d)
        if ($null -ne $key -and $d -gt 0) { $out.Add([PSCustomObject]@{ Key = $key; Year = [int]$key.Substring(0, 4); Month = [int]$key.Substring(5, 2); Pct = ($f - 1.0) * 100.0; Days = $d }) }
    }
    for ($i = 1; $i -lt $n; $i++) {
        $v0 = [double]$Value[$i - 1]
        if ($v0 -le 0 -or [double]::IsNaN($v0) -or [double]::IsNaN([double]$Value[$i])) { continue }
        $key = ([string]$Dates[$i]).Substring(0, 7)
        if ($key -ne $cur) { & $flush $cur $factor $days; $cur = $key; $factor = 1.0; $days = 0 }
        $dI = if ($null -ne $Invested -and $Invested.Count -gt $i) { [double]$Invested[$i] - [double]$Invested[$i - 1] } else { 0.0 }
        $dD = if ($null -ne $Dividends -and $Dividends.Count -gt $i) { [double]$Dividends[$i] - [double]$Dividends[$i - 1] } else { 0.0 }
        # v15.1: a missing flow value (NaN) must not turn the whole month into NaN
        if ([double]::IsNaN($dI) -or [double]::IsInfinity($dI)) { $dI = 0.0 }
        if ([double]::IsNaN($dD) -or [double]::IsInfinity($dD)) { $dD = 0.0 }
        $step = ([double]$Value[$i] + $dD - $dI) / $v0
        if ([double]::IsNaN($step) -or [double]::IsInfinity($step) -or $step -le 0) { continue }
        $factor *= $step
        $days++
    }
    & $flush $cur $factor $days
    return $out.ToArray()
}

function Get-MonthTable {
    # one row per year (newest first): Months = 12 values (NaN = no data), Total = compounded over the months present
    param($Returns)
    $byYear = @{}
    foreach ($r in @($Returns)) {
        if ($null -eq $r) { continue }
        if (-not $byYear.ContainsKey($r.Year)) {
            $m = New-Object double[] 12
            for ($i = 0; $i -lt 12; $i++) { $m[$i] = [double]::NaN }
            $byYear[$r.Year] = $m
        }
        $byYear[$r.Year][$r.Month - 1] = [double]$r.Pct
    }
    foreach ($y in @($byYear.Keys | Sort-Object -Descending)) {
        $f = 1.0
        foreach ($v in $byYear[$y]) { if (-not [double]::IsNaN($v)) { $f *= 1.0 + $v / 100.0 } }
        [PSCustomObject]@{ Year = [int]$y; Months = $byYear[$y]; Total = ($f - 1.0) * 100.0 }
    }
}

function Get-MonthStats {
    # Count, Positive, Average, Best / Worst (entries of Get-MonthlyReturns)
    param($Returns)
    $list = @($Returns | Where-Object { $null -ne $_ })
    if ($list.Count -eq 0) { return $null }
    $best = $list[0]; $worst = $list[0]; $sum = 0.0; $pos = 0
    foreach ($r in $list) {
        if ($r.Pct -gt $best.Pct) { $best = $r }
        if ($r.Pct -lt $worst.Pct) { $worst = $r }
        $sum += $r.Pct
        if ($r.Pct -gt 0) { $pos++ }
    }
    return [PSCustomObject]@{ Count = $list.Count; Positive = $pos; Average = $sum / $list.Count; Best = $best; Worst = $worst }
}

function Get-PeriodsPerYear {
    # Data points per year from the date axis (daily trading data ~252)
    param([string[]]$Dates)
    if ($null -eq $Dates -or $Dates.Count -lt 2) { return 252.0 }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $a = [DateTime]::ParseExact([string]$Dates[0], "yyyy-MM-dd", $inv)
    $b = [DateTime]::ParseExact([string]$Dates[$Dates.Count - 1], "yyyy-MM-dd", $inv)
    $years = ($b - $a).TotalDays / 365.25
    if ($years -le 0.02) { return 252.0 }
    return [math]::Max(1.0, ($Dates.Count - 1) / $years)
}

function Get-ReturnStats {
    # Returns (fractions per period) -> annualized return / volatility in %,
    # Sharpe (risk-free in % p.a.), max drawdown in % with its peak/trough
    # period, best/worst period
    param([double[]]$Returns, [double]$PeriodsPerYear = 252, [double]$RiskFreePct = 0.0)
    $o = [PSCustomObject]@{ N = 0; AnnReturn = [double]::NaN; Vol = [double]::NaN; Sharpe = [double]::NaN; MaxDd = [double]::NaN
        DdPeak = -1; DdTrough = -1; Best = [double]::NaN; BestIdx = -1; Worst = [double]::NaN; WorstIdx = -1; Total = [double]::NaN }
    if ($null -eq $Returns -or $Returns.Count -lt 2) { return $o }
    $n = $Returns.Count
    $o.N = $n
    $mean = 0.0; foreach ($r in $Returns) { $mean += $r }; $mean /= $n
    $ss = 0.0; foreach ($r in $Returns) { $ss += ($r - $mean) * ($r - $mean) }
    $sd = [math]::Sqrt($ss / ($n - 1))
    $o.Vol = $sd * [math]::Sqrt($PeriodsPerYear) * 100.0
    $idx = 1.0; $peak = 1.0; $peakI = -1; $maxDd = 0.0
    for ($i = 0; $i -lt $n; $i++) {
        $r = $Returns[$i]
        $idx *= (1.0 + $r)
        if ($idx -gt $peak) { $peak = $idx; $peakI = $i }
        $dd = $idx / $peak - 1.0
        if ($dd -lt $maxDd) { $maxDd = $dd; $o.DdPeak = $peakI; $o.DdTrough = $i }
        if ($o.BestIdx -lt 0 -or $r -gt $o.Best) { $o.Best = $r; $o.BestIdx = $i }
        if ($o.WorstIdx -lt 0 -or $r -lt $o.Worst) { $o.Worst = $r; $o.WorstIdx = $i }
    }
    $o.Total = ($idx - 1.0) * 100.0
    $o.MaxDd = $maxDd * 100.0
    $o.Best *= 100.0; $o.Worst *= 100.0
    $years = $n / $PeriodsPerYear
    if ($idx -gt 0 -and $years -gt 0) { $o.AnnReturn = ([math]::Pow($idx, 1.0 / $years) - 1.0) * 100.0 }
    if ($o.Vol -gt 0) { $o.Sharpe = ($o.AnnReturn - $RiskFreePct) / $o.Vol }
    return $o
}

function Get-Correlation {
    # Pearson correlation of two equally long series (NaN below 3 points)
    param([double[]]$A, [double[]]$B)
    $n = [math]::Min(@($A).Count, @($B).Count)
    if ($n -lt 3) { return [double]::NaN }
    $ma = 0.0; $mb = 0.0
    for ($i = 0; $i -lt $n; $i++) { $ma += $A[$i]; $mb += $B[$i] }
    $ma /= $n; $mb /= $n
    $c = 0.0; $va = 0.0; $vb = 0.0
    for ($i = 0; $i -lt $n; $i++) { $da = $A[$i] - $ma; $db = $B[$i] - $mb; $c += $da * $db; $va += $da * $da; $vb += $db * $db }
    if ($va -le 0 -or $vb -le 0) { return [double]::NaN }
    return $c / [math]::Sqrt($va * $vb)
}

function Get-Beta {
    # Sensitivity of R to the benchmark B: cov(R, B) / var(B)
    param([double[]]$R, [double[]]$B)
    $n = [math]::Min(@($R).Count, @($B).Count)
    if ($n -lt 3) { return [double]::NaN }
    $mr = 0.0; $mb = 0.0
    for ($i = 0; $i -lt $n; $i++) { $mr += $R[$i]; $mb += $B[$i] }
    $mr /= $n; $mb /= $n
    $c = 0.0; $vb = 0.0
    for ($i = 0; $i -lt $n; $i++) { $c += ($R[$i] - $mr) * ($B[$i] - $mb); $vb += ($B[$i] - $mb) * ($B[$i] - $mb) }
    if ($vb -le 0) { return [double]::NaN }
    return $c / $vb
}

function Get-DailyReturnsByDate {
    # Closes on dates -> hashtable date -> return vs. the previous close
    param([string[]]$Dates, [double[]]$Closes, [string]$FromDate = "")
    $h = @{}
    if ($null -eq $Dates -or $null -eq $Closes) { return $h }
    $n = [math]::Min($Dates.Count, $Closes.Count)
    for ($i = 1; $i -lt $n; $i++) {
        $p0 = [double]$Closes[$i - 1]; $p1 = [double]$Closes[$i]
        if ($p0 -le 0 -or $p1 -le 0 -or [double]::IsNaN($p0) -or [double]::IsNaN($p1)) { continue }
        if ($FromDate -and [string]::CompareOrdinal([string]$Dates[$i], $FromDate) -lt 0) { continue }
        $h[[string]$Dates[$i]] = $p1 / $p0 - 1.0
    }
    return $h
}

function Get-CorrelationMatrix {
    # sym -> (date -> return) => @{ Syms; M = double[,]; Counts = int[,] } on common dates
    param([hashtable]$BySym, [int]$MinCommon = 20)
    $syms = @($BySym.Keys | Sort-Object)
    $n = $syms.Count
    $m = New-Object 'double[,]' $n, $n
    $cnt = New-Object 'int[,]' $n, $n
    for ($i = 0; $i -lt $n; $i++) {
        $m[$i, $i] = 1.0
        for ($j = $i + 1; $j -lt $n; $j++) {
            $a = $BySym[$syms[$i]]; $b = $BySym[$syms[$j]]
            $xa = New-Object System.Collections.Generic.List[double]; $xb = New-Object System.Collections.Generic.List[double]
            foreach ($d in $a.Keys) { if ($b.ContainsKey($d)) { $xa.Add([double]$a[$d]); $xb.Add([double]$b[$d]) } }
            $c = if ($xa.Count -ge $MinCommon) { Get-Correlation -A $xa.ToArray() -B $xb.ToArray() } else { [double]::NaN }
            $m[$i, $j] = $c; $m[$j, $i] = $c
            $cnt[$i, $j] = $xa.Count; $cnt[$j, $i] = $xa.Count
        }
    }
    return [PSCustomObject]@{ Syms = $syms; M = $m; Counts = $cnt }
}

function Get-RebalancePlan {
    # Positions: @(@{ Sym; Value; Price }) in one currency; Targets: sym -> % .
    # Only positions with a target take part; Money (cash + new money) can be
    # invested. BuyOnly: no sales, the money goes to the most underweight
    # positions. -> @{ Rows; Base; Invest; Left; TargetSum }
    param($Positions, [hashtable]$Targets, [double]$Money = 0.0, [bool]$BuyOnly = $false)
    $rows = @()
    $sumV = 0.0; $tSum = 0.0
    foreach ($p in @($Positions)) {
        if ($null -eq $p) { continue }
        $s = ([string]$p.Sym).ToUpper()
        if (-not $Targets.ContainsKey($s)) { continue }
        $t = [math]::Max(0.0, [double]$Targets[$s])
        $sumV += [double]$p.Value; $tSum += $t
        $rows += [PSCustomObject]@{ Sym = $s; Value = [double]$p.Value; Price = [double]$p.Price; Target = $t; Pct = 0.0; TargetValue = 0.0; Drift = 0.0; Trade = 0.0; Shares = 0.0; After = 0.0 }
    }
    $money = [math]::Max(0.0, $Money)
    $base = $sumV + $money
    $res = [PSCustomObject]@{ Rows = $rows; Base = $base; Invest = 0.0; Left = $money; TargetSum = $tSum }
    if ($rows.Count -eq 0 -or $base -le 0) { return $res }
    foreach ($r in $rows) {
        $r.Pct = if ($sumV -gt 0) { $r.Value / $sumV * 100.0 } else { 0.0 }
        $r.TargetValue = $base * $r.Target / 100.0
        $r.Drift = $r.Pct - $r.Target
        $r.Trade = $r.TargetValue - $r.Value
    }
    if ($BuyOnly) {
        $short = 0.0
        foreach ($r in $rows) { if ($r.Trade -gt 0) { $short += $r.Trade } else { $r.Trade = 0.0 } }
        $f = if ($short -gt $money -and $short -gt 0) { $money / $short } else { 1.0 }
        foreach ($r in $rows) { $r.Trade = $r.Trade * $f }
    }
    $net = 0.0
    foreach ($r in $rows) {
        if ([math]::Abs($r.Trade) -lt 0.005) { $r.Trade = 0.0 }
        $r.Shares = if ($r.Price -gt 0) { $r.Trade / $r.Price } else { 0.0 }
        $r.After = $r.Value + $r.Trade
        $net += $r.Trade
    }
    $res.Invest = $net
    $res.Left = $money - $net
    return $res
}

function Get-DueSavingsDates {
    # Savings plan (Day 1-28, Start, LastBooked as yyyy-MM-dd) -> booking
    # dates after LastBooked (or from Start) up to Today, at most 24
    param($Plan, [string]$Today)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $out = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Plan -or -not $Plan.Start) { return @($out) }
    $day = [math]::Max(1, [math]::Min(28, [int]$Plan.Day))
    $start = [DateTime]::ParseExact([string]$Plan.Start, "yyyy-MM-dd", $inv)
    $after = if ($Plan.LastBooked) { [DateTime]::ParseExact([string]$Plan.LastBooked, "yyyy-MM-dd", $inv) } else { $start.AddDays(-1) }
    $today = [DateTime]::ParseExact($Today, "yyyy-MM-dd", $inv)
    $m = New-Object DateTime($start.Year, $start.Month, 1)
    # v5.5: pause months (e.g. "7,8" or "Jul, Aug") are skipped, not caught up later
    $pause = @()
    if ($null -ne $Plan.PSObject.Properties["Pause"]) { $pause = @(ConvertTo-PauseMonths ([string]$Plan.Pause)) }
    while ($m -le $today -and $out.Count -lt 24) {
        $d = New-Object DateTime($m.Year, $m.Month, $day)
        if ($d -ge $start -and $d -gt $after -and $d -le $today -and $pause -notcontains $d.Month) { $out.Add($d.ToString("yyyy-MM-dd", $inv)) }
        $m = $m.AddMonths(1)
    }
    return @($out)
}

function Get-CloseOnOrBefore {
    # Last close on or before Date (weekend / holiday -> the trading day before)
    param([string[]]$Dates, [double[]]$Closes, [string]$Date)
    if ($null -eq $Dates -or $null -eq $Closes) { return $null }
    $best = -1
    for ($i = 0; $i -lt [math]::Min($Dates.Count, $Closes.Count); $i++) {
        if ([string]::CompareOrdinal([string]$Dates[$i], $Date) -le 0 -and [double]$Closes[$i] -gt 0) { $best = $i }
    }
    if ($best -lt 0) { return $null }
    return [PSCustomObject]@{ Date = [string]$Dates[$best]; Close = [double]$Closes[$best] }
}

function Get-EarliestDate {
    # v7.7: the earliest "yyyy-MM-dd" of a list, "" for an empty one. The @() matters:
    # with exactly one entry, ($list | Sort-Object)[0] is the first CHARACTER.
    param([string[]]$Dates = @())
    $s = @(@($Dates) | Where-Object { $_ } | Sort-Object)
    if ($s.Count -eq 0) { return "" }
    return [string]$s[0]
}

function Get-XirrNote {
    # v7.3: why the return p.a. shows "-" ("" when there is a value). Needs 30 days since the first booking.
    param([double]$Xirr, [string]$FirstDate = "", [string]$Today = "", [int]$MinDays = 30)
    if (-not [double]::IsNaN($Xirr)) { return "" }
    if (-not $FirstDate) { return "keine gebuchte Position" }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $end = if ($Today) { [DateTime]::ParseExact($Today, "yyyy-MM-dd", $inv) } else { (Get-Date).Date }
    $left = $MinDays - [int]($end - [DateTime]::ParseExact($FirstDate.Substring(0, 10), "yyyy-MM-dd", $inv)).TotalDays
    if ($left -eq 1) { return "ab $MinDays Tagen (noch 1 Tag)" }
    if ($left -gt 1) { return "ab $MinDays Tagen (noch $left Tage)" }
    return "nicht berechenbar"
}

# ---- one position in detail (v11.4) ------------------------------------------
function Get-PositionDetail {
    # Everything about one ticker, in Base: result, income, fees, per year, per broker.
    # PriceNow in Base (NaN = unknown). PortfolioShares (< 0 = use the booked shares)
    # is the share count of the portfolio editor, used for the value like in the analysis.
    param([array]$Transactions, [string]$Ticker, [string]$Base = "EUR", [hashtable]$History = @{}, [hashtable]$FallbackFromEur = @{},
          [hashtable]$Splits = @{}, [double]$PriceNow = [double]::NaN, [double]$PortfolioShares = -1.0, [string]$Today = "")
    $sym = ([string]$Ticker).Trim().ToUpper()
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    if (-not $Today) { $Today = (Get-Date).ToString("yyyy-MM-dd") }
    $own = @(@($Transactions) | Where-Object { $null -ne $_ -and ([string]$_.Ticker).ToUpper() -eq $sym })
    $ledger = Get-PortfolioLedger -Transactions $own -Base $Base -History $History -FallbackFromEur $FallbackFromEur -Splits $Splits -AsOf $Today
    $L = $ledger[$sym]
    $nan = [double]::NaN
    $d = [PSCustomObject]@{ Ticker = $sym; HasBookings = ($null -ne $L); Shares = 0.0; BookedShares = 0.0; Cost = 0.0; AvgCost = $nan; Value = $nan; Unreal = $nan; UnrealPct = $nan
        Real = 0.0; Div = 0.0; Div12 = 0.0; YieldOnCost = $nan; Total = $nan; Pct = $nan; Xirr = $nan; FirstDate = ""; HoldDays = 0; Fees = 0.0; Orders = 0; Approx = $false
        Years = @(); Brokers = @(); Bookings = @($own | Sort-Object -Property @{ Expression = { [string]$_.Date }; Descending = $true }) }
    if ($null -ne $L) { $d.BookedShares = $L.Shares }
    $d.Shares = if ($PortfolioShares -ge 0) { $PortfolioShares } else { $d.BookedShares }
    $hasPx = -not [double]::IsNaN($PriceNow)
    if ($hasPx) { $d.Value = $d.Shares * $PriceNow }
    if ($null -eq $L) { return $d }
    $d.Cost = $L.Cost; $d.Real = $L.Realized; $d.Div = $L.Dividends; $d.Approx = $L.Approx; $d.FirstDate = $L.FirstDate
    if ($L.Shares -gt 0) { $d.AvgCost = $L.Cost / $L.Shares }
    if ($hasPx -or $L.Shares -le 0) {
        $booked = if ($L.Shares -gt 0) { $L.Shares * $PriceNow } else { 0.0 }
        $d.Unreal = if ($L.Shares -gt 0) { $booked - $L.Cost } else { 0.0 }
        if ($L.Cost -gt 0) { $d.UnrealPct = $d.Unreal / $L.Cost * 100.0 }
        $d.Total = $d.Unreal + $d.Real + $d.Div
        if ($L.Bought -gt 0) { $d.Pct = $d.Total / $L.Bought * 100.0 }
    }
    if ($L.FirstDate) {
        $d.HoldDays = [int]([DateTime]::ParseExact($Today, "yyyy-MM-dd", $inv) - [DateTime]::ParseExact($L.FirstDate, "yyyy-MM-dd", $inv)).TotalDays
        if ($d.HoldDays -ge 30 -and ($hasPx -or $L.Shares -le 0)) {
            $cd = @($L.CfDates); $ca = @($L.CfAmounts)
            if ($L.Shares -gt 0) { $cd += $Today; $ca += ($L.Shares * $PriceNow) }
            $d.Xirr = Get-Xirr -Dates ([string[]]$cd) -Amounts ([double[]]$ca)
        }
    }
    # per year from the ledger's cash flows (already in Base)
    $years = @{}
    $yr = {
        param([string]$y)
        if (-not $years.ContainsKey($y)) { $years[$y] = [PSCustomObject]@{ Year = $y; Bought = 0.0; Sold = 0.0; Dividends = 0.0; Fees = 0.0 } }
        return $years[$y]
    }
    $from12 = [DateTime]::ParseExact($Today, "yyyy-MM-dd", $inv).AddYears(-1).ToString("yyyy-MM-dd")
    for ($i = 0; $i -lt $L.CfDates.Count; $i++) {
        $row = & $yr $L.CfDates[$i].Substring(0, 4)
        switch ($L.CfKinds[$i]) {
            "B" { $row.Bought -= $L.CfAmounts[$i] }
            "S" { $row.Sold += $L.CfAmounts[$i] }
            "D" { $row.Dividends += $L.CfAmounts[$i]; if ([string]::CompareOrdinal($L.CfDates[$i], $from12) -gt 0) { $d.Div12 += $L.CfAmounts[$i] } }
        }
    }
    if ($d.Cost -gt 0) { $d.YieldOnCost = $d.Div12 / $d.Cost * 100.0 }
    foreach ($f in @(Get-FeeOverview -Transactions @($own | Where-Object { [string]$_.Type -in @("Kauf", "Verkauf") }) -CashEntries @() -Base $Base -History $History -FallbackFromEur $FallbackFromEur)) {
        (& $yr $f.Year).Fees += $f.OrderFees
        $d.Fees += $f.OrderFees; $d.Orders += $f.Orders
    }
    $d.Years = @($years.Values | Sort-Object -Property @{ Expression = { $_.Year }; Descending = $true })
    # per broker: shares in today's units, orders, volume and fees over all years
    $brokers = @{}
    $br = {
        param([string]$name)
        $k = $name.ToLowerInvariant()
        if (-not $brokers.ContainsKey($k)) { $brokers[$k] = [PSCustomObject]@{ Broker = $name; Shares = 0.0; Orders = 0; Volume = 0.0; Fees = 0.0 } }
        return $brokers[$k]
    }
    foreach ($t in $own) {
        if ([string]$t.Type -notin @("Kauf", "Verkauf") -or [string]::CompareOrdinal([string]$t.Date, $Today) -gt 0) { continue }
        $units = [double]$t.Shares * (Get-SplitFactorAfter -Splits $Splits -Ticker $sym -Date ([string]$t.Date))
        $row = & $br (([string]$t.Broker).Trim())
        if ([string]$t.Type -eq "Kauf") { $row.Shares += $units } else { $row.Shares -= $units }
    }
    foreach ($o in @(Get-BrokerFeeOverview -Transactions $own -Base $Base -History $History -FallbackFromEur $FallbackFromEur)) {
        $row = & $br $o.Broker
        $row.Orders += $o.Orders; $row.Volume += $o.Volume; $row.Fees += $o.Fees
    }
    foreach ($row in $brokers.Values) { if ([math]::Abs($row.Shares) -lt 0.000001) { $row.Shares = 0.0 } }
    $d.Brokers = @($brokers.Values | Sort-Object -Property @{ Expression = { $_.Shares }; Descending = $true }, Broker)
    return $d
}

function Get-PositionTiles {
    # the key figures of one position as tiles; Share = % of the depot value (NaN = unknown)
    param($Detail, [string]$Base = "EUR", [double]$Share = [double]::NaN, [bool]$Privacy = $false)
    $nan = { param($x) [double]::IsNaN([double]$x) }
    $dots = [string]([char]0x2022) * 4
    $money = { param($x, [string]$f = "{0:N0}") if (& $nan $x) { "-" } elseif ($Privacy) { $dots } else { ($f -f [double]$x) + " " + $Base } }
    $signed = { param($x) & $money $x "{0:+#,##0.00;-#,##0.00;0.00}" }
    $pct = { param($x, [string]$tail = "") if (& $nan $x) { "" } else { ("{0:+0.0;-0.0;0.0} %" -f [double]$x) + $tail } }
    $kind = { param($x) if ((& $nan $x) -or [math]::Abs([double]$x) -lt 0.005) { "flat" } elseif ([double]$x -gt 0) { "up" } else { "down" } }
    $tile = { param($id, $label, $text, $sub, $k) [PSCustomObject]@{ Id = $id; Label = $label; Text = $text; Sub = $sub; Kind = $k } }
    $x = $Detail
    $sh = if ($Privacy) { $dots } else { "{0:0.####}" -f [double]$x.Shares }
    $avg = if (& $nan $x.AvgCost) { "" } elseif ($Privacy) { "je Stück " + $dots } else { "je Stück {0:N2}" -f [double]$x.AvgCost }
    $xt = if (& $nan $x.Xirr) { "-" } else { & $pct ($x.Xirr * 100.0) }
    return @(
        (& $tile "Value" "Wert" (& $money $x.Value "{0:N2}") "$sh Stück" "flat")
        (& $tile "Cost" "Einstand" (& $money $x.Cost "{0:N2}") $avg "flat")
        (& $tile "Unreal" "Buchgewinn" (& $signed $x.Unreal) (& $pct $x.UnrealPct " auf Einstand") (& $kind $x.Unreal))
        (& $tile "Total" "Gesamtergebnis" (& $signed $x.Total) (& $pct $x.Pct " auf alle Käufe") (& $kind $x.Total))
        (& $tile "Xirr" "Rendite p.a." $xt $(if ($x.HoldDays -lt 30) { "ab 30 Tagen" } else { "XIRR" }) (& $kind $(if (& $nan $x.Xirr) { [double]::NaN } else { $x.Xirr * 100.0 })))
        (& $tile "Real" "Realisiert" (& $signed $x.Real) "aus Verkäufen" (& $kind $x.Real))
        (& $tile "Div" "Dividenden" (& $money $x.Div "{0:N2}") $(if ($Privacy) { "12 Monate $dots" } else { "12 Monate {0:N2}" -f [double]$x.Div12 }) "flat")
        (& $tile "Yoc" "Dividende auf Einstand" $(if (& $nan $x.YieldOnCost) { "-" } else { "{0:0.00} %" -f [double]$x.YieldOnCost }) "letzte 12 Monate" "flat")
        (& $tile "Fees" "Gebühren" (& $money $x.Fees "{0:N2}") ("{0} Orders" -f $x.Orders) "flat")
        (& $tile "Share" "Anteil im Depot" $(if (& $nan $Share) { "-" } else { "{0:0.0} %" -f $Share }) "nach Wert" "flat")
    )
}

# ---- savings calculator (v11.6) ----------------------------------------------
# A calculation with the user's own assumptions (steady return), not a forecast.
function Get-Projection {
    # one entry per month 0..Months: Value, PaidIn, Real (value in today's purchasing power).
    # The monthly amount is paid at the end of each month and rises by IncreasePct after every full year.
    param([double]$Start, [double]$Monthly, [double]$ReturnPct, [int]$Months, [double]$IncreasePct = 0.0, [double]$InflationPct = 0.0)
    $Months = [math]::Max(0, [math]::Min(720, $Months))
    $rate = [math]::Pow(1.0 + [math]::Max(-99.0, $ReturnPct) / 100.0, 1.0 / 12.0) - 1.0
    $infl = [math]::Pow(1.0 + [math]::Max(-99.0, $InflationPct) / 100.0, 1.0 / 12.0)
    $out = New-Object System.Collections.Generic.List[PSObject]
    $v = $Start; $paid = $Start; $m = $Monthly; $deflate = 1.0
    $out.Add([PSCustomObject]@{ Month = 0; Value = $v; PaidIn = $paid; Real = $v })
    for ($i = 1; $i -le $Months; $i++) {
        if ($i -gt 1 -and (($i - 1) % 12) -eq 0) { $m *= (1.0 + $IncreasePct / 100.0) }
        $v = $v * (1.0 + $rate) + $m
        $paid += $m
        $deflate *= $infl
        $out.Add([PSCustomObject]@{ Month = $i; Value = $v; PaidIn = $paid; Real = $v / $deflate })
    }
    return $out.ToArray()
}

function Get-MonthsToGoal {
    # first month in which the value reaches the goal; -1 = not within the series
    param($Series, [double]$Goal)
    if ($Goal -le 0) { return -1 }
    foreach ($s in @($Series)) { if ([double]$s.Value -ge $Goal - 0.005) { return [int]$s.Month } }
    return -1
}

function Get-RequiredMonthly {
    # monthly amount needed to reach Goal after Months (0 = the start value is enough, NaN = no months)
    param([double]$Start, [double]$Goal, [double]$ReturnPct, [int]$Months, [double]$IncreasePct = 0.0)
    if ($Months -le 0 -or $Goal -le 0) { return [double]::NaN }
    # the end value rises in a straight line with the monthly amount
    $none = @(Get-Projection -Start $Start -Monthly 0 -ReturnPct $ReturnPct -Months $Months -IncreasePct $IncreasePct)[-1].Value
    if ($none -ge $Goal) { return 0.0 }
    $one = @(Get-Projection -Start $Start -Monthly 1 -ReturnPct $ReturnPct -Months $Months -IncreasePct $IncreasePct)[-1].Value
    return ($Goal - $none) / ($one - $none)
}

function Get-ProjectionRows {
    # yearly rows of the three scenarios (low / mid / high series of equal length)
    param($Low, $Mid, $High, [int]$StartYear)
    $rows = @()
    $n = @($Mid).Count
    for ($i = 12; $i -lt $n; $i += 12) {
        $rows += [PSCustomObject]@{ Years = [int]($i / 12); Year = $StartYear + [int]($i / 12); PaidIn = $Mid[$i].PaidIn; Low = $Low[$i].Value; Mid = $Mid[$i].Value; High = $High[$i].Value; Real = $Mid[$i].Real }
    }
    return $rows
}

function Get-ActivePlanAmounts {
    # what the active savings plans buy per month now -> @{ currency = amount }
    param($Plans, [string]$Today = "")
    if (-not $Today) { $Today = (Get-Date).ToString("yyyy-MM-dd") }
    $sum = @{}
    foreach ($p in @($Plans)) {
        if ($null -eq $p -or -not [bool]$p.Active) { continue }
        $cur = Get-NormalizedCurrencyCode ([string]$p.Currency)
        if (-not $cur) { $cur = "EUR" }
        $sum[$cur] = [double]$sum[$cur] + (Get-SavingsPlanAmount -Plan $p -Date $Today)
    }
    return $sum
}

function Get-DividendsSince {
    # cumulative dividend series -> what was added from $From (yyyy-MM-dd) on
    param([string[]]$Dates, [double[]]$Cumulative, [string]$From)
    $n = [math]::Min(@($Dates).Count, @($Cumulative).Count)
    if ($n -eq 0) { return [double]::NaN }
    $before = 0.0
    for ($i = 0; $i -lt $n; $i++) {
        if ([string]::CompareOrdinal($Dates[$i], $From) -ge 0) { break }
        $before = $Cumulative[$i]
    }
    return ($Cumulative[$n - 1] - $before)
}

# ---- v5.5: savings plans - yearly increase, pause months ----
function ConvertTo-PauseMonths {
    # "7, 8" / "Jul Aug" / "juli,dez" -> @(7, 8) / @(7, 12); unknown parts are ignored
    param([string]$Text)
    $names = @{ "jan" = 1; "feb" = 2; "mar" = 3; "mrz" = 3; "apr" = 4; "mai" = 5; "may" = 5; "jun" = 6; "jul" = 7; "aug" = 8; "sep" = 9; "okt" = 10; "oct" = 10; "nov" = 11; "dez" = 12; "dec" = 12 }
    $out = New-Object System.Collections.Generic.List[int]
    foreach ($part in (([string]$Text) -split '[\s,;/]+')) {
        $t = (ConvertTo-SearchKey $part).Trim('.')
        if (-not $t) { continue }
        $n = 0
        if ([int]::TryParse($t, [ref]$n)) { if ($n -ge 1 -and $n -le 12 -and -not $out.Contains($n)) { $out.Add($n) }; continue }
        if ($t.Length -ge 3 -and $names.ContainsKey($t.Substring(0, 3)) -and -not $out.Contains($names[$t.Substring(0, 3)])) { $out.Add($names[$t.Substring(0, 3)]) }
    }
    return @($out | Sort-Object)
}

function Format-PauseMonths {
    param([int[]]$Months)
    $n = @("", "Jan", "Feb", "Mär", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez")
    return (@(@($Months) | Where-Object { $_ -ge 1 -and $_ -le 12 } | Sort-Object -Unique | ForEach-Object { $n[$_] }) -join ", ")
}

function Get-SavingsPlanAmount {
    # amount for one booking date: + Increase % for every full year since Start
    param($Plan, [string]$Date)
    $amt = [double]$Plan.Amount
    $inc = if ($null -ne $Plan.PSObject.Properties["Increase"]) { [double]$Plan.Increase } else { 0.0 }
    if ($inc -eq 0 -or -not $Plan.Start -or -not $Date) { return $amt }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $st = [DateTime]::ParseExact([string]$Plan.Start, "yyyy-MM-dd", $inv)
    $d = [DateTime]::ParseExact($Date, "yyyy-MM-dd", $inv)
    $years = $d.Year - $st.Year
    if ($d.Month -lt $st.Month -or ($d.Month -eq $st.Month -and $d.Day -lt $st.Day)) { $years-- }
    if ($years -le 0) { return $amt }
    return [math]::Round($amt * [math]::Pow(1 + $inc / 100.0, $years), 2)
}

function Get-GroupScenarioImpact {
    # v5.5: what-if for one sector or one currency: positions of that group
    # move by Pct, the rest stays. Same shape as Get-ScenarioImpact
    # (Beta = 1 for the group, 0 otherwise).
    param([array]$Positions, [string]$Group, [double]$Pct)
    $rows = @()
    $tot = 0.0; $val = 0.0
    foreach ($p in @($Positions)) {
        if ($null -eq $p) { continue }
        $hit = ([string]$p.Group -eq $Group)
        $chg = if ($hit) { [double]$p.Value * $Pct / 100.0 } else { 0.0 }
        $rows += [PSCustomObject]@{ Sym = [string]$p.Sym; Value = [double]$p.Value; Beta = $(if ($hit) { 1.0 } else { 0.0 }); BetaAssumed = $false; Change = $chg; Group = [string]$p.Group }
        $tot += $chg; $val += [double]$p.Value
    }
    return [PSCustomObject]@{ Rows = @($rows | Sort-Object -Property @{ Expression = { [double]$_.Change }; Descending = $false }, @{ Expression = { [double]$_.Value }; Descending = $true }); Change = $tot; Value = $val; Pct = $(if ($val -gt 0) { $tot / $val * 100.0 } else { 0.0 }) }
}

function Get-DividendIncomeTable {
    # v5.5: received dividends (Items: @{ Date yyyy-MM-dd; Amount } in the base
    # currency) -> one row per year (newest first) with 12 months, total and
    # change to the year before; Max = largest month (for the colour scale)
    param($Items)
    $years = @{}
    foreach ($it in @($Items)) {
        if ($null -eq $it -or -not $it.Date -or [string]$it.Date -notmatch '^(\d{4})-(\d{2})') { continue }
        $y = [int]$Matches[1]; $m = [int]$Matches[2]
        if ($m -lt 1 -or $m -gt 12) { continue }
        if (-not $years.ContainsKey($y)) { $years[$y] = New-Object double[] 12 }
        $years[$y][$m - 1] += [double]$it.Amount
    }
    $rows = @(); $max = 0.0
    foreach ($y in @($years.Keys | Sort-Object -Descending)) {
        $ms = $years[$y]
        $tot = ($ms | Measure-Object -Sum).Sum
        foreach ($v in $ms) { if ($v -gt $max) { $max = $v } }
        $prev = if ($years.ContainsKey($y - 1)) { ($years[$y - 1] | Measure-Object -Sum).Sum } else { [double]::NaN }
        $chg = if (-not [double]::IsNaN($prev) -and $prev -gt 0) { ($tot / $prev - 1) * 100 } else { [double]::NaN }
        $rows += [PSCustomObject]@{ Year = $y; Months = [double[]]$ms; Total = [double]$tot; ChangePct = $chg; MonthlyAvg = [double]$tot / 12.0 }
    }
    return [PSCustomObject]@{ Rows = $rows; Max = $max; Total = [double](@($rows | ForEach-Object { $_.Total }) | Measure-Object -Sum).Sum }
}

# ---- fees and interest, goals ------------------------------------------------
function Get-FeeOverview {
    # One depot -> per year: order fees (bookings), account fees and interest
    # (cash account), converted to Base with the rate of the booking day.
    # Approx = some rate had to be taken from today.
    param($Transactions, $CashEntries, [string]$Base = "EUR", [hashtable]$History = @{}, [hashtable]$FallbackFromEur = @{})
    $years = @{}
    $row = {
        param([string]$y)
        if (-not $years.ContainsKey($y)) { $years[$y] = [PSCustomObject]@{ Year = $y; OrderFees = 0.0; AccountFees = 0.0; Interest = 0.0; Orders = 0; Approx = $false } }
        return $years[$y]
    }
    $add = {
        param($r, [string]$field, [double]$amount, [string]$cur, [string]$date)
        $c = Get-NormalizedCurrencyCode $cur
        if (-not $c) { $c = $Base }
        $cv = Convert-AmountOnDate -Amount $amount -From $c -To $Base -Date $date -History $History -FallbackFromEur $FallbackFromEur
        if ([bool]$cv.Approx -and $c -ne $Base) { $r.Approx = $true }
        $r.$field += [double]$cv.Value
    }
    foreach ($t in @($Transactions)) {
        if ($null -eq $t -or ([string]$t.Date).Length -lt 4) { continue }
        $fee = [double]$t.Fee
        $r = & $row ([string]$t.Date).Substring(0, 4)
        if ([string]$t.Type -in @("Kauf", "Verkauf")) { $r.Orders++ }
        if ($fee -ne 0) { & $add $r "OrderFees" $fee ([string]$t.Currency) ([string]$t.Date) }
    }
    foreach ($e in @($CashEntries)) {
        if ($null -eq $e -or ([string]$e.Date).Length -lt 4) { continue }
        $kind = [string]$e.Kind
        if ($kind -ne "Gebühr" -and $kind -ne "Zinsen") { continue }
        $r = & $row ([string]$e.Date).Substring(0, 4)
        # account fees are stored negative: shown as a positive cost
        if ($kind -eq "Gebühr") { & $add $r "AccountFees" (-[double]$e.Amount) ([string]$e.Currency) ([string]$e.Date) }
        else { & $add $r "Interest" ([double]$e.Amount) ([string]$e.Currency) ([string]$e.Date) }
    }
    return @($years.Values | Sort-Object -Property @{ Expression = { $_.Year }; Descending = $true })
}

# ---- broker per booking (v10.4) ----------------------------------------------
function Get-BrokerNames {
    # all brokers used in the bookings, once each (case does not matter), sorted
    param($Transactions)
    $seen = @{}
    foreach ($t in @($Transactions)) {
        if ($null -eq $t) { continue }
        $b = ([string]$t.Broker).Trim()
        if ($b -and -not $seen.ContainsKey($b)) { $seen[$b] = $b }
    }
    return @($seen.Values | Sort-Object)
}

function Get-LastBroker {
    # broker of the newest booking of this ticker; without one, of the newest booking at all
    param($Transactions, [string]$Ticker = "")
    $with = @(@($Transactions) | Where-Object { $null -ne $_ -and ([string]$_.Broker).Trim() })
    if ($with.Count -eq 0) { return "" }
    $own = @($with | Where-Object { [string]$_.Ticker -eq $Ticker })
    $pool = if ($own.Count -gt 0) { $own } else { $with }
    $best = $pool[0]
    foreach ($t in $pool) { if ([string]::CompareOrdinal([string]$t.Date, [string]$best.Date) -ge 0) { $best = $t } }
    return ([string]$best.Broker).Trim()
}

function Test-BookingMatch {
    # every word must occur in ticker, note, broker, type or date (ISO or German)
    param($Booking, [string]$Search = "")
    if (-not ([string]$Search).Trim()) { return $true }
    $d = [string]$Booking.Date
    $de = if ($d -match '^(\d{4})-(\d{2})-(\d{2})') { "{0}.{1}.{2}" -f $Matches[3], $Matches[2], $Matches[1] } else { "" }
    $hay = (@([string]$Booking.Ticker, [string]$Booking.Note, [string]$Booking.Broker, [string]$Booking.Type, $d, $de) -join " ").ToLowerInvariant()
    foreach ($w in @($Search.Trim().ToLowerInvariant() -split '\s+')) { if (-not $hay.Contains($w)) { return $false } }
    return $true
}

function Set-BookingBroker {
    # sets the broker of the bookings with these ids -> number of changed bookings
    param($Transactions, [string[]]$Ids, [string]$Broker = "")
    $want = @{}
    foreach ($i in @($Ids)) { if ($i) { $want[$i] = $true } }
    $name = ([string]$Broker).Trim()
    $n = 0
    foreach ($t in @($Transactions)) {
        if ($null -eq $t -or -not $want.ContainsKey([string]$t.Id)) { continue }
        if ([string]$t.Broker -cne $name) { $t.Broker = $name; $n++ }
    }
    return $n
}

function Get-BrokerFeeOverview {
    # buys and sells per year and broker: orders, volume, order fees, fee in
    # percent of the volume. Dividends are left out (their "fee" holds taxes).
    param($Transactions, [string]$Base = "EUR", [hashtable]$History = @{}, [hashtable]$FallbackFromEur = @{})
    $rows = @{}
    foreach ($t in @($Transactions)) {
        if ($null -eq $t -or ([string]$t.Date).Length -lt 4) { continue }
        if ([string]$t.Type -notin @("Kauf", "Verkauf")) { continue }
        $year = ([string]$t.Date).Substring(0, 4)
        $name = ([string]$t.Broker).Trim()
        $key = $year + "|" + $name.ToLowerInvariant()
        if (-not $rows.ContainsKey($key)) { $rows[$key] = [PSCustomObject]@{ Year = $year; Broker = $name; Orders = 0; Volume = 0.0; Fees = 0.0; PerOrder = 0.0; Pct = 0.0; Approx = $false } }
        $r = $rows[$key]
        $cur = Get-NormalizedCurrencyCode ([string]$t.Currency)
        if (-not $cur) { $cur = $Base }
        foreach ($part in @(@("Volume", [math]::Abs([double]$t.Shares * [double]$t.Price)), @("Fees", [double]$t.Fee))) {
            if ([double]$part[1] -eq 0) { continue }
            $cv = Convert-AmountOnDate -Amount ([double]$part[1]) -From $cur -To $Base -Date ([string]$t.Date) -History $History -FallbackFromEur $FallbackFromEur
            if ([bool]$cv.Approx -and $cur -ne $Base) { $r.Approx = $true }
            $r.($part[0]) += [double]$cv.Value
        }
        $r.Orders++
    }
    foreach ($r in $rows.Values) {
        $r.PerOrder = $r.Fees / $r.Orders
        if ($r.Volume -gt 0) { $r.Pct = $r.Fees / $r.Volume * 100.0 }
    }
    return @($rows.Values | Sort-Object -Property @{ Expression = { $_.Year }; Descending = $true }, @{ Expression = { $_.Broker }; Descending = $false })
}

# ---- goals per depot (v10.6) -------------------------------------------------
function Get-DepotGoal {
    # -> @{ Value; Dividend } of one depot ("" = main depot); 0 = no goal
    param($Goals, [string]$Id = "")
    foreach ($g in @($Goals)) {
        if ($null -ne $g -and [string]$g.Id -eq $Id) { return [PSCustomObject]@{ Value = [double]$g.Value; Dividend = [double]$g.Dividend } }
    }
    return [PSCustomObject]@{ Value = 0.0; Dividend = 0.0 }
}

function Set-DepotGoal {
    # new goal list with this depot set; without any goal the entry is dropped
    param($Goals, [string]$Id = "", [double]$Value = 0.0, [double]$Dividend = 0.0)
    $out = @(@($Goals) | Where-Object { $null -ne $_ -and [string]$_.Id -ne $Id })
    if ($Value -gt 0 -or $Dividend -gt 0) {
        $out += [PSCustomObject]@{ Id = $Id; Value = [math]::Max(0.0, $Value); Dividend = [math]::Max(0.0, $Dividend) }
    }
    return ,$out
}

function Get-GoalProgress {
    param([double]$Current, [double]$Target)
    if ($Target -le 0 -or [double]::IsNaN($Current)) { return $null }
    $pct = [math]::Max(0.0, $Current / $Target * 100.0)
    return [PSCustomObject]@{ Pct = $pct; BarPct = [math]::Min(100.0, $pct); Remaining = [math]::Max(0.0, $Target - $Current); Reached = ($Current -ge $Target) }
}

# ---- risk figures ------------------------------------------------------------
function Get-SortinoRatio {
    # (return p.a. - risk-free) / downside deviation p.a. Only periods below
    # the risk-free rate count as risk. Returns: fractions, AnnReturn: %.
    param([double[]]$Returns, [double]$AnnReturn, [double]$PeriodsPerYear = 252, [double]$RiskFreePct = 0.0)
    if ($null -eq $Returns -or $Returns.Count -lt 2 -or [double]::IsNaN($AnnReturn)) { return [double]::NaN }
    $mar = $RiskFreePct / 100.0 / $PeriodsPerYear
    $ss = 0.0
    foreach ($r in $Returns) { $d = [math]::Min(0.0, $r - $mar); $ss += $d * $d }
    $dd = [math]::Sqrt($ss / $Returns.Count) * [math]::Sqrt($PeriodsPerYear) * 100.0
    if ($dd -le 0) { return [double]::NaN }
    return (($AnnReturn - $RiskFreePct) / $dd)
}

function Get-HistoricVaR {
    # historic Value-at-Risk for one period: the loss (in %, positive number)
    # that was exceeded in only (100 - Level) % of the periods. 0 = even that
    # quantile was no loss. NaN with fewer than 20 returns.
    param([double[]]$Returns, [double]$Level = 95)
    if ($null -eq $Returns -or $Returns.Count -lt 20) { return [double]::NaN }
    $s = [double[]]@($Returns | Sort-Object)
    $pos = (1.0 - $Level / 100.0) * ($s.Count - 1)
    $lo = [int][math]::Floor($pos); $hi = [int][math]::Ceiling($pos)
    $q = $s[$lo] + ($s[$hi] - $s[$lo]) * ($pos - $lo)
    return [math]::Max(0.0, -$q * 100.0)
}

# ---- 10.0: overview ----------------------------------------------------------
function Get-AllocationSlices {
    # Items @{Name;Value} -> largest first with Pct; everything after
    # MaxSlices-1 is one "other" slice. Values <= 0 are left out.
    param($Items, [int]$MaxSlices = 6, [string]$OtherName = "Übrige")
    $list = @(@($Items) | Where-Object { $null -ne $_ -and [double]$_.Value -gt 0 } | ForEach-Object { [PSCustomObject]@{ Name = [string]$_.Name; Value = [double]$_.Value } } | Sort-Object Value -Descending)
    if ($list.Count -eq 0) { return @() }
    $sum = 0.0; foreach ($i in $list) { $sum += $i.Value }
    if ($list.Count -gt $MaxSlices) {
        $rest = 0.0; foreach ($i in @($list | Select-Object -Skip ($MaxSlices - 1))) { $rest += $i.Value }
        $list = @($list | Select-Object -First ($MaxSlices - 1)) + @([PSCustomObject]@{ Name = $OtherName; Value = $rest })
    }
    return @($list | ForEach-Object { [PSCustomObject]@{ Name = $_.Name; Value = $_.Value; Pct = $_.Value / $sum * 100.0 } })
}

function Get-ConcentrationStats {
    # how much hangs on a few positions. Effective = number of equally large
    # positions with the same concentration (1 / sum of squared weights)
    param([double[]]$Values)
    $v = @(@($Values) | Where-Object { $_ -gt 0 } | Sort-Object -Descending)
    if ($v.Count -eq 0) { return $null }
    $sum = 0.0; foreach ($x in $v) { $sum += $x }
    $sq = 0.0; foreach ($x in $v) { $sq += ($x / $sum) * ($x / $sum) }
    $top3 = 0.0; foreach ($x in @($v | Select-Object -First 3)) { $top3 += $x }
    return [PSCustomObject]@{ Count = $v.Count; Top1 = $v[0] / $sum * 100.0; Top3 = $top3 / $sum * 100.0; Effective = 1.0 / $sq }
}

function Get-DrawdownStats {
    # distance from the high, from a flow-free index (buying and selling is no gain or loss)
    param([string[]]$Dates, [double[]]$Value, [double[]]$Invested, [double[]]$Dividends = $null)
    if ($null -eq $Dates -or $null -eq $Value -or $Value.Count -lt 2) { return $null }
    $idx = 1.0; $peak = 1.0; $peakDate = [string]$Dates[0]
    $max = 0.0; $maxDate = ""; $days = 0
    for ($i = 1; $i -lt $Value.Count; $i++) {
        $v0 = [double]$Value[$i - 1]
        if ($v0 -le 0 -or [double]::IsNaN($v0) -or [double]::IsNaN([double]$Value[$i])) { continue }
        $dI = if ($null -ne $Invested) { [double]$Invested[$i] - [double]$Invested[$i - 1] } else { 0.0 }
        $dD = if ($null -ne $Dividends) { [double]$Dividends[$i] - [double]$Dividends[$i - 1] } else { 0.0 }
        $idx *= ([double]$Value[$i] + $dD - $dI) / $v0
        $days++
        if ($idx -ge $peak) { $peak = $idx; $peakDate = [string]$Dates[$i] }
        $dd = ($idx / $peak - 1.0) * 100.0
        if ($dd -lt $max) { $max = $dd; $maxDate = [string]$Dates[$i] }
    }
    if ($days -eq 0) { return $null }
    return [PSCustomObject]@{ Current = ($idx / $peak - 1.0) * 100.0; PeakDate = $peakDate; Max = $max; MaxDate = $maxDate; Days = $days }
}

function Get-DividendSums {
    # booked dividends (base currency, from the ledger) for the dashboard
    param([hashtable]$Ledger, [DateTime]$Today = (Get-Date))
    $t = $Today.Date
    $todayIso = $t.ToString("yyyy-MM-dd")
    $year = $t.ToString("yyyy"); $last = [string]($t.Year - 1)
    $sameDayLast = $t.AddYears(-1).ToString("yyyy-MM-dd")
    $from12 = $sameDayLast
    $res = @{ ThisYear = 0.0; LastYearToDate = 0.0; LastYear = 0.0; Last12 = 0.0; Months = (New-Object double[] 12) }
    $first = (New-Object DateTime($t.Year, $t.Month, 1)).AddMonths(-11)
    if ($null -ne $Ledger) {
        foreach ($L in @($Ledger.Values)) {
            for ($i = 0; $i -lt $L.CfDates.Count; $i++) {
                if ([string]$L.CfKinds[$i] -ne "D") { continue }
                $d = [string]$L.CfDates[$i]; $a = [double]$L.CfAmounts[$i]
                if ([string]::CompareOrdinal($d, $todayIso) -gt 0) { continue }
                if ($d.StartsWith($year)) { $res.ThisYear += $a }
                if ($d.StartsWith($last)) {
                    $res.LastYear += $a
                    if ([string]::CompareOrdinal($d, $sameDayLast) -le 0) { $res.LastYearToDate += $a }
                }
                if ([string]::CompareOrdinal($d, $from12) -gt 0) { $res.Last12 += $a }
                $m = ([int]$d.Substring(0, 4) - $first.Year) * 12 + [int]$d.Substring(5, 2) - $first.Month
                if ($m -ge 0 -and $m -lt 12) { $res.Months[$m] += $a }
            }
        }
    }
    return [PSCustomObject]$res
}

# ---- 14.4 / 14.6: comparison per period, records, saved dashboard views ----
function Get-TwrBetween {
    # time-weighted return in percent from the end of From to the end of To; NaN = no data
    param([string[]]$Dates, [double[]]$Value, [double[]]$Invested, [double[]]$Dividends = $null, [string]$From, [string]$To)
    $f = 1.0; $days = 0
    if ($null -eq $Dates -or $null -eq $Value) { return [double]::NaN }
    for ($i = 1; $i -lt $Value.Count; $i++) {
        $d = [string]$Dates[$i]
        if ([string]::CompareOrdinal($d, $From) -le 0 -or [string]::CompareOrdinal($d, $To) -gt 0) { continue }
        $v0 = [double]$Value[$i - 1]
        if ($v0 -le 0 -or [double]::IsNaN($v0) -or [double]::IsNaN([double]$Value[$i])) { continue }
        $dI = if ($null -ne $Invested) { [double]$Invested[$i] - [double]$Invested[$i - 1] } else { 0.0 }
        $dD = if ($null -ne $Dividends) { [double]$Dividends[$i] - [double]$Dividends[$i - 1] } else { 0.0 }
        $f *= ([double]$Value[$i] + $dD - $dI) / $v0
        $days++
    }
    if ($days -eq 0) { return [double]::NaN }
    return ($f - 1.0) * 100.0
}

function Get-ReturnRecords {
    # best and worst day / month, share of days up, and the running streak
    param([string[]]$Dates, [double[]]$Value, [double[]]$Invested, [double[]]$Dividends = $null)
    if ($null -eq $Dates -or $null -eq $Value -or $Value.Count -lt 2) { return $null }
    $best = $null; $worst = $null; $up = 0; $n = 0; $streak = 0
    for ($i = 1; $i -lt $Value.Count; $i++) {
        $v0 = [double]$Value[$i - 1]
        if ($v0 -le 0 -or [double]::IsNaN($v0) -or [double]::IsNaN([double]$Value[$i])) { continue }
        $dI = if ($null -ne $Invested) { [double]$Invested[$i] - [double]$Invested[$i - 1] } else { 0.0 }
        $dD = if ($null -ne $Dividends) { [double]$Dividends[$i] - [double]$Dividends[$i - 1] } else { 0.0 }
        $pct = ((([double]$Value[$i] + $dD - $dI) / $v0) - 1.0) * 100.0
        # weekends and holidays without any change are no trading days
        if ([math]::Abs($pct) -lt 0.00001) { continue }
        $n++
        if ($pct -gt 0) { $up++; $streak = if ($streak -gt 0) { $streak + 1 } else { 1 } }
        else { $streak = if ($streak -lt 0) { $streak - 1 } else { -1 } }
        if ($null -eq $best -or $pct -gt $best.Pct) { $best = [PSCustomObject]@{ Date = [string]$Dates[$i]; Pct = $pct } }
        if ($null -eq $worst -or $pct -lt $worst.Pct) { $worst = [PSCustomObject]@{ Date = [string]$Dates[$i]; Pct = $pct } }
    }
    if ($n -eq 0) { return $null }
    $months = @(Get-MonthlyReturns -Dates $Dates -Value $Value -Invested $Invested -Dividends $Dividends | Sort-Object Pct)
    return [PSCustomObject]@{ Days = $n; UpShare = $up / $n * 100.0; Streak = $streak; BestDay = $best; WorstDay = $worst
        BestMonth = $(if ($months.Count) { $months[$months.Count - 1] } else { $null }); WorstMonth = $(if ($months.Count) { $months[0] } else { $null }) }
}

# v15.1+: pure helpers for the versions after the 15.0 test
function Get-BookedShareCount {
    # share count of one ticker from its bookings (splits applied); NaN without a booking
    param([array]$Transactions, [string]$Ticker, [hashtable]$Splits = @{})
    $L = (Get-PortfolioLedger -Transactions $Transactions -Splits $Splits)[$Ticker.ToUpper()]
    if ($null -eq $L) { return [double]::NaN }
    return [double]$L.Shares
}

function Find-SimilarBooking {
    # v15.1: an existing booking of the same ticker and type with (almost) the same shares and price
    # within +-31 days -> the first match or $null (protects against entering a buy twice)
    param([array]$Transactions, [string]$Type, [string]$Ticker, [double]$Shares, [double]$Price, [string]$Date, [int]$Days = 31)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $d0 = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($Date, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d0)) { return $null }
    foreach ($tx in @($Transactions)) {
        if ($null -eq $tx -or ([string]$tx.Ticker).ToUpper() -ne $Ticker.ToUpper() -or [string]$tx.Type -ne $Type) { continue }
        if ([math]::Abs([double]$tx.Shares - $Shares) -gt (0.0001 * [math]::Max(1.0, $Shares))) { continue }
        if ($Price -gt 0 -and [double]$tx.Price -gt 0 -and [math]::Abs([double]$tx.Price / $Price - 1.0) -gt 0.03) { continue }
        $d1 = [DateTime]::MinValue
        if (-not [DateTime]::TryParseExact([string]$tx.Date, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d1)) { continue }
        if ([math]::Abs(($d1 - $d0).TotalDays) -le $Days) { return $tx }
    }
    return $null
}

function Get-CloseAtOrBefore {
    # v15.2: close on Date or the last one before it, at most MaxDays back; NaN otherwise
    param([string[]]$Dates, [double[]]$Closes, [string]$Date, [int]$MaxDays = 7)
    if ($null -eq $Dates -or $null -eq $Closes -or $Dates.Count -eq 0) { return [double]::NaN }
    $i = Get-DateIndex -Dates $Dates -Date $Date
    if ($i -lt 0 -or $i -ge $Closes.Count) { return [double]::NaN }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $a = [DateTime]::MinValue; $b = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact([string]$Dates[$i], "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$a)) { return [double]::NaN }
    if (-not [DateTime]::TryParseExact($Date, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$b)) { return [double]::NaN }
    if (($b - $a).TotalDays -gt $MaxDays) { return [double]::NaN }
    $v = [double]$Closes[$i]
    if ($v -le 0) { return [double]::NaN }
    return $v
}

function Split-DiscountResult {
    # v15.2: the same total, shown with the employee discount apart (Separate) or inside (default)
    # In: values on the price-paid basis. Out: Cost, Unreal, Real, Disc (column value)
    param([double]$Cost, [double]$Unreal, [double]$Real, [double]$DiscOpen, [double]$DiscAll, [bool]$Separate)
    if (-not $Separate -or $DiscAll -le 0) { return [PSCustomObject]@{ Cost = $Cost; Unreal = $Unreal; Real = $Real; Disc = $DiscAll } }
    return [PSCustomObject]@{ Cost = $Cost + $DiscOpen; Unreal = $Unreal - $DiscOpen; Real = $Real - ($DiscAll - $DiscOpen); Disc = $DiscAll }
}

function Get-ResultSplit {
    # v15.4: parts of the total result from the booking ledger (base currency):
    # realized, dividends, employee discount (open / all)
    param([hashtable]$Ledger)
    $o = [PSCustomObject]@{ Realized = 0.0; Dividends = 0.0; DiscOpen = 0.0; DiscAll = 0.0 }
    if ($null -eq $Ledger) { return $o }
    foreach ($L in $Ledger.Values) {
        $o.Realized += [double]$L.Realized; $o.Dividends += [double]$L.Dividends
        if ($L.PSObject.Properties["Discount"]) { $o.DiscOpen += [double]$L.Discount; $o.DiscAll += [double]$L.DiscountAll }
    }
    return $o
}

function Merge-DailySnapshots {
    # v15.4: stored daily depot values win over the rebuilt ones; days without a stored value keep the rebuilt value
    # (marked in Rebuilt). Snapshots: date -> value. -> @{ Dates; Value; Rebuilt (bool[]) }
    param([string[]]$Dates, [double[]]$Value, [hashtable]$Snapshots = @{})
    $n = if ($null -eq $Dates) { 0 } else { [math]::Min($Dates.Count, $Value.Count) }
    $v = New-Object double[] $n; $rb = New-Object bool[] $n
    for ($i = 0; $i -lt $n; $i++) {
        $d = [string]$Dates[$i]
        if ($null -ne $Snapshots -and $Snapshots.ContainsKey($d) -and [double]$Snapshots[$d] -gt 0) { $v[$i] = [double]$Snapshots[$d]; $rb[$i] = $false }
        else { $v[$i] = [double]$Value[$i]; $rb[$i] = $true }
    }
    return [PSCustomObject]@{ Dates = @($Dates | Select-Object -First $n); Value = $v; Rebuilt = $rb }
}

function Set-DailySnapshot {
    # v15.4: one value per day (the last one of the day wins); keeps at most MaxDays entries
    param([hashtable]$Snapshots, [string]$Date, [double]$Value, [int]$MaxDays = 3700)
    if ($null -eq $Snapshots) { $Snapshots = @{} }
    if ($Value -gt 0 -and $Date) { $Snapshots[$Date] = [math]::Round($Value, 2) }
    if ($Snapshots.Count -gt $MaxDays) {
        foreach ($k in @($Snapshots.Keys | Sort-Object | Select-Object -First ($Snapshots.Count - $MaxDays))) { $Snapshots.Remove($k) }
    }
    return $Snapshots
}

function Get-DailyReturnMap {
    # v15.6: date -> daily return in percent, deposits / withdrawals taken out (calendar heatmap)
    param([string[]]$Dates, [double[]]$Value, [double[]]$Invested, [double[]]$Dividends = $null)
    $out = @{}
    if ($null -eq $Dates -or $null -eq $Value) { return $out }
    for ($i = 1; $i -lt [math]::Min($Dates.Count, $Value.Count); $i++) {
        $v0 = [double]$Value[$i - 1]; $v1 = [double]$Value[$i]
        if ($v0 -le 0 -or [double]::IsNaN($v0) -or [double]::IsNaN($v1)) { continue }
        $dI = if ($null -ne $Invested -and $Invested.Count -gt $i) { [double]$Invested[$i] - [double]$Invested[$i - 1] } else { 0.0 }
        $dD = if ($null -ne $Dividends -and $Dividends.Count -gt $i) { [double]$Dividends[$i] - [double]$Dividends[$i - 1] } else { 0.0 }
        if ([double]::IsNaN($dI)) { $dI = 0.0 }; if ([double]::IsNaN($dD)) { $dD = 0.0 }
        $r = (($v1 + $dD - $dI) / $v0 - 1.0) * 100.0
        if (-not [double]::IsNaN($r) -and -not [double]::IsInfinity($r)) { $out[[string]$Dates[$i]] = $r }
    }
    return $out
}

function Move-TickerBetweenDepots {
    # 20.13: depot transfer. All bookings and the open position of one ticker move from the source depot
    # to the target depot; prices, dates and fees stay as booked, so cost basis and history are kept.
    # Portfolios are hashtables Ticker -> entry (Shares, AvgPrice, Currency, BuyAmount, TargetAvg).
    # Returns the new lists (the inputs are not changed) and what happened.
    param([array]$SourceTx, [hashtable]$SourcePort, [array]$TargetTx, [hashtable]$TargetPort, [string]$Ticker, [string]$FromName = "")
    $u = $Ticker.Trim().ToUpperInvariant()
    $srcKeep = @(); $moved = @()
    foreach ($t in @($SourceTx)) {
        if ($null -eq $t) { continue }
        if (([string]$t.Ticker).ToUpperInvariant() -eq $u) { $moved += $t } else { $srcKeep += $t }
    }
    $note = if ($FromName) { "Übertrag von $FromName" } else { "Übertrag" }
    $newMoved = @(foreach ($t in $moved) {
        $c = $t.PSObject.Copy()
        $old = if ($c.PSObject.Properties["Note"]) { [string]$c.Note } else { "" }
        $c | Add-Member -NotePropertyName Note -NotePropertyValue $(if ($old) { "$old ($note)" } else { $note }) -Force
        $c
    })
    $sp = @{}; foreach ($k in $SourcePort.Keys) { $sp[$k] = $SourcePort[$k] }
    $tp = @{}; foreach ($k in $TargetPort.Keys) { $tp[$k] = $TargetPort[$k] }
    $warn = ""
    $hadPos = $sp.ContainsKey($u)
    if ($hadPos) {
        $e = $sp[$u]; [void]$sp.Remove($u)
        if ($tp.ContainsKey($u)) {
            $x = $tp[$u]
            if ([string]$x.Currency -eq [string]$e.Currency) {
                $sh = [double]$x.Shares + [double]$e.Shares
                $avg = if ($sh -gt 0) { (([double]$x.Shares * [double]$x.AvgPrice) + ([double]$e.Shares * [double]$e.AvgPrice)) / $sh } else { [double]$x.AvgPrice }
                $m = $x.PSObject.Copy(); $m.Shares = $sh; $m.AvgPrice = $avg; $tp[$u] = $m
            } else { $warn = "Die Position $u hat im Zieldepot eine andere Währung: nur die Buchungen wurden übertragen, die Position bitte von Hand prüfen." }
        } else { $tp[$u] = $e }
    }
    return [PSCustomObject]@{
        SourceTx = @($srcKeep); TargetTx = @(@($TargetTx | Where-Object { $null -ne $_ }) + $newMoved)
        SourcePort = $sp; TargetPort = $tp; Moved = $moved.Count; HadPosition = $hadPos; Warning = $warn
    }
}

function Get-DividendMonths {
    # v15.6: expected dividends of the next 12 months grouped by month -> 12 entries @{ Key "yyyy-MM"; Amount }
    param([array]$Items, [DateTime]$Today = (Get-Date))
    $first = New-Object DateTime($Today.Year, $Today.Month, 1)
    $map = [ordered]@{}
    for ($m = 0; $m -lt 12; $m++) { $map[$first.AddMonths($m).ToString("yyyy-MM")] = 0.0 }
    foreach ($it in @($Items)) {
        if ($null -eq $it -or -not $it.Date) { continue }
        $k = ([string]$it.Date).Substring(0, 7)
        if ($map.Contains($k)) { $map[$k] = [double]$map[$k] + [double]$it.Value }
    }
    return @(foreach ($k in $map.Keys) { [PSCustomObject]@{ Key = $k; Amount = [double]$map[$k] } })
}
