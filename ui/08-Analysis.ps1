# TerminalWidget UI part 08 (Analysis) - dot-sourced by TerminalWidget.ps1 in order, same scope as the main script.
# Keep UTF-8 with BOM. Part of the former single-file script (split in V7.0).

function Get-AnalysisFxUrls {
    param([string[]]$Currencies, [string]$From, [long]$P1, [long]$P2, [bool]$Force = $false)
    $u = @{}
    foreach ($c0 in @($Currencies)) {
        $c = Get-NormalizedCurrencyCode ([string]$c0)
        if (-not $c -or $c -eq "EUR" -or $u.ContainsKey($c)) { continue }
        if ($Force -or -not (Test-FxHistFresh -Cur $c -From $From)) {
            $u[$c] = "https://query1.finance.yahoo.com/v8/finance/chart/EUR${c}=X?interval=1d&period1=$P1&period2=$P2"
        }
    }
    return $u
}

function Save-FxHistResults {
    param($Box, [hashtable]$FxUrls, [string]$From)
    foreach ($c in @($FxUrls.Keys)) {
        $h = ConvertFrom-YahooFxHistory -Json $Box.Results[$FxUrls[$c]]
        if ($null -ne $h) { $script:FxHistCache[$c] = @{ Hist = $h; ToYear = (Get-Date).Year; FromDate = $From } }
        else { Write-WidgetLog "FX history for $c not available" "WARN" }
    }
}

function Start-AnalysisLoad {
    param([bool]$Force = $false)
    $ac = $script:AnaCtl
    if ($null -eq $ac) { return }
    $txs = $script:Transactions.ToArray()
    $first = Get-EarliestBookingDate -Transactions @($txs | Where-Object { [string]$_.Type -in @("Kauf", "Verkauf", "Dividende") })
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $fromD = if ($first) { [DateTime]::ParseExact($first, "yyyy-MM-dd", $inv).AddDays(-10) } else { (Get-Date).Date.AddYears(-1) }
    $from = $fromD.ToString("yyyy-MM-dd")
    $p1 = ([DateTimeOffset]$fromD).ToUnixTimeSeconds()
    $p2 = ([DateTimeOffset]((Get-Date).AddDays(1))).ToUnixTimeSeconds()
    $base = Get-AnalysisBase
    $bench = [string]$script:Config.AnalysisBenchmark
    $syms = @(Get-AnalysisSymbols)
    if ($bench -and $syms -notcontains $bench) { $syms += $bench }
    foreach ($cs in (Get-CompareSymbols)) { if ($syms -notcontains $cs) { $syms += $cs } }

    $urls = @{}
    foreach ($s in $syms) {
        $h = $script:AnaHist[$s]
        $fresh = ($null -ne $h -and ((Get-Date) - $h.At).TotalMinutes -lt 30 -and [string]::CompareOrdinal([string]$h.From, $from) -le 0)
        if ($Force -or -not $fresh) {
            $urls[$s] = "https://query1.finance.yahoo.com/v8/finance/chart/{0}?interval=1d&period1={1}&period2={2}&events=div%7Csplit" -f [Uri]::EscapeDataString($s), $p1, $p2
        }
    }
    # currencies known now; price currencies seen for the first time follow in step 2
    $curs = New-Object System.Collections.Generic.HashSet[string]
    foreach ($t in $txs) { $c = Get-NormalizedCurrencyCode ([string]$t.Currency); if ($c) { [void]$curs.Add($c) } }
    [void]$curs.Add($base)
    foreach ($k in $script:Portfolio.Keys) { $c = Get-InstrumentCurrency ([string]$k); if ($c) { [void]$curs.Add($c) } }
    $fxUrls = Get-AnalysisFxUrls -Currencies @($curs) -From $from -P1 $p1 -P2 $p2 -Force $Force

    if (($urls.Count + $fxUrls.Count) -eq 0) {
        Update-AnalysisModel
    } else {
        $ac.Status.ForeColor = $script:Pal.Muted
        $ac.Status.Text = "Lade Kursverläufe ({0}) und Wechselkurse ({1}) seit {2} ..." -f $urls.Count, $fxUrls.Count, $fromD.ToString("dd.MM.yyyy")
        $ac.Reload.Enabled = $false
        Start-FetchJob -Urls (@($urls.Values) + @($fxUrls.Values)) -MaxConcurrency 4 -Context @{ Urls = $urls; Fx = $fxUrls; From = $from; P1 = $p1; P2 = $p2 } -OnComplete {
            param($Box, $Ctx)
            $failed = @()
            foreach ($s in @($Ctx.Urls.Keys)) {
                $h = ConvertFrom-YahooDailyHistory -Json $Box.Results[$Ctx.Urls[$s]]
                if ($null -ne $h) {
                    $script:AnaHist[$s] = @{ Hist = $h; At = (Get-Date); From = $Ctx.From }
                    $old = $script:SplitCache[$s]
                    if ($null -eq $old -or -not [bool]$old.Full) { $script:SplitCache[$s] = @{ Splits = @($h.Splits); ToYear = (Get-Date).Year } }
                } else {
                    $failed += $s
                }
            }
            Save-FxHistResults -Box $Box -FxUrls $Ctx.Fx -From $Ctx.From
            if ($null -eq $script:AnaCtl) { return }
            $script:AnaCtl.Failed = $failed
            $curs2 = @()
            foreach ($s in @($script:AnaHist.Keys)) { $curs2 += [string]$script:AnaHist[$s].Hist.Currency }
            $more = Get-AnalysisFxUrls -Currencies $curs2 -From $Ctx.From -P1 $Ctx.P1 -P2 $Ctx.P2
            if ($more.Count -eq 0) { Update-AnalysisModel; return }
            Start-FetchJob -Urls @($more.Values) -MaxConcurrency 3 -Context @{ Fx = $more; From = $Ctx.From } -OnComplete {
                param($Box2, $Ctx2)
                Save-FxHistResults -Box $Box2 -FxUrls $Ctx2.Fx -From $Ctx2.From
                if ($null -ne $script:AnaCtl) { Update-AnalysisModel }
            }
        }
    }

    # Profiles (sector / country) at most every 30 days; the same request also
    # brings the earnings / dividend dates (v4.2), those are kept for a day
    $pSyms = @($script:Portfolio.Keys | ForEach-Object { ([string]$_).ToUpper() })
    $stale = @($pSyms | Where-Object { $Force -or (Test-ProfileStale -Entry $script:Profiles[$_]) })
    $evStale = @($pSyms | Where-Object { $Force -or (Test-EventsStale -Entry $script:Events[$_]) })
    $after = { if ($null -ne $script:AnaCtl) { Update-AnalysisAllocation; Update-AnalysisDividends } }
    if ($stale.Count -gt 0) {
        Start-ProfileJob -Symbols (@($stale) + @($evStale)) -OnComplete $after
    } elseif ($evStale.Count -gt 0 -and -not $script:WorkerShared.CrumbFailed) {
        Start-ProfileJob -Symbols $evStale -EventsOnly $true -OnComplete $after
    }
    Start-DividendLoad -Force $Force
}

function Update-AnalysisModel {
    $ac = $script:AnaCtl
    if ($null -eq $ac) { return }
    $ac.Reload.Enabled = $true
    $base = Get-AnalysisBase
    $txs = $script:Transactions.ToArray()
    $hist = Get-FxHistoryMap
    $fb = @{}
    foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
    $splits = Get-SplitMap
    $bsym = [string]$script:Config.AnalysisBenchmark
    $prices = @{}
    foreach ($s in @($script:AnaHist.Keys)) { if ($s -ne $bsym -or $script:Portfolio.ContainsKey($s)) { $prices[$s] = $script:AnaHist[$s].Hist } }
    $bench = if ($bsym -and $null -ne $script:AnaHist[$bsym]) { $script:AnaHist[$bsym].Hist } else { $null }

    $ledger = Get-PortfolioLedger -Transactions $txs -Base $base -History $hist -FallbackFromEur $fb -Splits $splits
    $series = $null
    try { $series = Get-PortfolioValueSeries -Transactions $txs -Prices $prices -Base $base -History $hist -FallbackFromEur $fb -Benchmark $bench }
    catch { Write-WidgetLog "Value history failed: $($_.Exception.Message)" "ERROR" }
    $uncovered = @(Get-UncoveredPositions -Portfolio $script:Portfolio -Ledger $ledger)
    $today = (Get-Date).ToString("yyyy-MM-dd")
    $inv = [System.Globalization.CultureInfo]::InvariantCulture

    $rows = New-Object System.Collections.Generic.List[PSObject]
    $allD = New-Object System.Collections.Generic.List[string]
    $allA = New-Object System.Collections.Generic.List[double]
    $benchD = New-Object System.Collections.Generic.List[string]
    $benchA = New-Object System.Collections.Generic.List[double]
    $tot = @{ Value = 0.0; Cost = 0.0; Unreal = 0.0; Real = 0.0; Div = 0.0; Bought = 0.0; Booked = 0.0 }
    $symSet = New-Object System.Collections.Generic.HashSet[string]
    foreach ($k in $ledger.Keys) { [void]$symSet.Add($k) }
    foreach ($k in $script:Portfolio.Keys) { [void]$symSet.Add(([string]$k).ToUpper()) }
    foreach ($sym in @($symSet | Sort-Object)) {
        $L = $ledger[$sym]
        $pf = $script:Portfolio[$sym]
        $pfSh = if ($null -ne $pf) { [double]$pf.Shares } else { 0.0 }
        $px = Get-AnalysisPriceNow -Sym $sym -Base $base
        $hasPx = -not [double]::IsNaN($px)
        $value = if ($hasPx) { $pfSh * $px } else { 0.0 }
        $r = [PSCustomObject]@{ Ticker = $sym; Since = ""; Shares = $pfSh; Value = $value; Cost = 0.0; Unreal = 0.0; Real = 0.0; Div = 0.0; Total = 0.0; Pct = [double]::NaN; Xirr = [double]::NaN; NoPrice = (-not $hasPx); NoBookings = ($null -eq $L); BookedShares = $(if ($null -ne $L) { [double]$L.Shares } else { [double]::NaN }); DiscOpen = $(if ($null -ne $L) { [double]$L.Discount } else { 0.0 }); DiscAll = $(if ($null -ne $L) { [double]$L.DiscountAll } else { 0.0 }) }
        if ($null -ne $L) {
            $bookedVal = if ($hasPx) { $L.Shares * $px } else { 0.0 }
            $r.Since = $L.FirstDate
            $r.Cost = $L.Cost
            $r.Unreal = if ($L.Shares -gt 0 -and $hasPx) { $bookedVal - $L.Cost } else { 0.0 }
            $r.Real = $L.Realized
            $r.Div = $L.Dividends
            $r.Total = $r.Unreal + $r.Real + $r.Div
            if ($L.Bought -gt 0) { $r.Pct = $r.Total / $L.Bought * 100.0 }
            $cd = @($L.CfDates); $ca = @($L.CfAmounts); $ck = @($L.CfKinds)
            for ($i = 0; $i -lt $cd.Count; $i++) {
                $allD.Add($cd[$i]); $allA.Add($ca[$i])
                if ($ck[$i] -ne "D") { $benchD.Add($cd[$i]); $benchA.Add($ca[$i]) }
            }
            if ($bookedVal -gt 0) { $cd += $today; $ca += $bookedVal }
            $span = ([DateTime]::ParseExact($today, "yyyy-MM-dd", $inv) - [DateTime]::ParseExact($L.FirstDate, "yyyy-MM-dd", $inv)).TotalDays
            if ($span -ge 30) { $r.Xirr = Get-Xirr -Dates ([string[]]$cd) -Amounts ([double[]]$ca) }
            $tot.Bought += $L.Bought
            $tot.Booked += $bookedVal
        } elseif ($null -ne $pf) {
            # no bookings: cost from the portfolio editor at today's FX
            $r.Cost = Convert-CurrencyValue -Amount ($pfSh * [double]$pf.AvgPrice) -FromCurrency ([string]$pf.Currency) -ToCurrency $base
            $r.Unreal = if ($hasPx) { $value - $r.Cost } else { 0.0 }
            $r.Total = $r.Unreal
            if ($r.Cost -gt 0) { $r.Pct = $r.Total / $r.Cost * 100.0 }
        }
        $tot.Value += $r.Value; $tot.Cost += $r.Cost; $tot.Unreal += $r.Unreal; $tot.Real += $r.Real; $tot.Div += $r.Div
        $rows.Add($r)
    }
    $totXirr = [double]::NaN
    if ($allD.Count -gt 0 -and $tot.Booked -gt 0) {
        $d = @($allD.ToArray()) + $today
        $a = @($allA.ToArray()) + $tot.Booked
        $minD = ($d | Sort-Object)[0]
        if (([DateTime]::ParseExact($today, "yyyy-MM-dd", $inv) - [DateTime]::ParseExact($minD, "yyyy-MM-dd", $inv)).TotalDays -ge 30) {
            $totXirr = Get-Xirr -Dates ([string[]]$d) -Amounts ([double[]]$a)
        }
    }
    $firstFlow = if ($allD.Count -gt 0 -and $tot.Booked -gt 0) { Get-EarliestDate -Dates ([string[]]$allD.ToArray()) } else { "" }
    $xirrNote = Get-XirrNote -Xirr $totXirr -FirstDate $firstFlow -Today $today
    $benchXirr = [double]::NaN
    $benchVal = [double]::NaN
    if ($null -ne $series -and $null -ne $series.Bench -and $benchD.Count -gt 0) {
        $last = $series.Dates.Count - 1
        $benchVal = $series.Bench[$last]
        $d = @($benchD.ToArray()) + $series.Dates[$last]
        $a = @($benchA.ToArray()) + $benchVal
        $minD = ($d | Sort-Object)[0]
        if ($benchVal -gt 0 -and ([DateTime]::ParseExact($series.Dates[$last], "yyyy-MM-dd", $inv) - [DateTime]::ParseExact($minD, "yyyy-MM-dd", $inv)).TotalDays -ge 30) {
            $benchXirr = Get-Xirr -Dates ([string[]]$d) -Amounts ([double[]]$a)
        }
    }
    $tot.Total = $tot.Unreal + $tot.Real + $tot.Div
    $tot.Pct = if ($tot.Bought -gt 0) { $tot.Total / $tot.Bought * 100.0 } else { [double]::NaN }
    $ac.Model = [PSCustomObject]@{
        Base = $base; Series = $series; Rows = $rows.ToArray(); Total = $tot; TotalXirr = $totXirr; XirrNote = $xirrNote
        BenchXirr = $benchXirr; BenchValue = $benchVal; Uncovered = $uncovered
    }
    Update-AnalysisPerf
    Update-AnalysisReturns
    Update-AnalysisAllocation
    Update-AnalysisDividends
    Update-AnalysisRisk
    Update-AnalysisMonths
    Update-AnalysisTrades
    Update-AnalysisTarget
    Update-AnalysisHeat
    Update-AnalysisContrib
    if ([string]$ac.Page -eq "Bench") { Update-AnalysisBench }
}

function Format-Signed {
    param([double]$V, [string]$Fmt = "N2")
    if ([double]::IsNaN($V)) { return "-" }
    $s = $V.ToString($Fmt)
    if ($V -gt 0) { return "+" + $s }
    return $s
}

function Update-AnalysisPerf {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.Model) { return }
    $m = $ac.Model
    $b = $m.Base
    $notes = New-Object System.Collections.Generic.List[string]
    if (@($m.Uncovered).Count -gt 0) {
        $notes.Add("Ohne (vollständige) Buchungen, nicht in der Kurve: " + ((@($m.Uncovered) | ForEach-Object { "{0} ({1:N4} von {2:N4} Stk)" -f $_.Ticker, $_.Missing, $_.Shares }) -join ", ") + " - Käufe über 'Transaktion...' buchen.")
    }
    if (@($ac.Failed).Count -gt 0) { $notes.Add("Kein Kursverlauf von Yahoo: " + (@($ac.Failed) -join ", ")) }
    $sr = $m.Series
    if ($null -eq $sr) {
        $ac.Sum.Text = if ($script:Transactions.Count -eq 0) { "Noch keine Buchungen. Die Wertentwicklung wird aus deinen Käufen und Verkäufen berechnet: Portfolio > 'Transaktion...'." } else { "Keine Kursverläufe für die gebuchten Ticker verfügbar." }
        $ac.Sum.ForeColor = $script:Pal.Muted
        $ac.Kpi = @()
    } else {
        $last = $sr.Dates.Count - 1
        $v = $sr.Value[$last]; $i = $sr.Invested[$last]; $d = $sr.Dividends[$last]
        $res = $v + $d - $i
        $i0 = Get-SeriesWindowStart -Dates $sr.Dates -Range ([string]$script:Config.AnalysisRange)
        $win = ($sr.Value[$last] - $sr.Value[$i0]) - ($sr.Invested[$last] - $sr.Invested[$i0]) + ($sr.Dividends[$last] - $sr.Dividends[$i0])
        $ld = [DateTime]::ParseExact($sr.Dates[$last], "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture).ToString("dd.MM.yyyy")
        # v7.3: the figures are in the tiles; the text below only adds what they do not show
        $bl = @()
        if (-not [double]::IsNaN($m.BenchValue)) {
            $diff = ($m.TotalXirr - $m.BenchXirr) * 100
            $verdict = if ([double]::IsNaN($diff)) { "" } elseif ($diff -ge 0) { "   -> Depot {0:N1} Prozentpunkte p.a. besser" -f $diff } else { "   -> Depot {0:N1} Prozentpunkte p.a. schlechter" -f (-$diff) }
            $xt = if ([double]::IsNaN($m.BenchXirr)) { "" } else { ", XIRR {0} %" -f (Format-Signed ($m.BenchXirr * 100) "N1") }
            $bl += ("Benchmark {0}: gleiche Käufe/Verkäufe wären {1:N2} {2} wert{3}{4}" -f $script:Config.AnalysisBenchmark, $m.BenchValue, $b, $xt, $verdict)
        }
        $dateNote = "Stand der Werte: Tagesschlusskurse und Wechselkurs-Verlauf bis {0}. Das Hauptfenster rechnet mit aktuellen Kursen und kann abweichen." -f $ld
        try {
            $ac.Kpi = @(Get-AnalysisKpiTiles -Value ([double]$v) -Invested ([double]$i) -Dividends ([double]$d) -Xirr ([double]$m.TotalXirr) -Base ([string]$b) -WindowResult ([double]$win) -RangeLabel (Get-RangeLabel ([string]$script:Config.AnalysisRange)) -XirrNote ([string]$m.XirrNote))
            $ac.Kpi = @($ac.Kpi) + @(Get-AnalysisMoreTiles -Model $m -Base ([string]$b))
            $ac.Kpi = @(Select-KpiTiles (Protect-KpiTiles $ac.Kpi ([bool]$script:Config.PrivacyMode)))
            foreach ($tl in $ac.Kpi) { $tl.Label = Tr-Status (Tr ([string]$tl.Label)); $tl.Sub = Tr-Status ([string]$tl.Sub) }
        } catch { $ac.Kpi = @(); Write-WidgetLog "Analysis tiles failed: $($_.Exception.Message)" "WARN" }
        $ac.Sum.Text = (@(@($bl) + $dateNote | ForEach-Object { Tr-Status $_ }) -join "`r`n")
        $ac.Sum.ForeColor = $script:Pal.Muted
        if ($sr.Approx) { $notes.Add("Teilweise mit aktuellem statt historischem Wechselkurs gerechnet (Verlauf fehlte).") }
    }
    $ac.Status.Text = Tr-Status $(if ($notes.Count -gt 0) { $notes -join "  |  " } else { "Stand {0}. Gebuchte Positionen, Basiswährung {1}." -f (Get-Date).ToString("HH:mm"), $b })
    $ac.Status.ForeColor = if ($notes.Count -gt 0) { $script:Pal.Warn } else { $script:Pal.Muted }
    Set-DynTip $ac.Status ($ac.Status.Text)
    $ac.Chart.Invalidate()
    if ($null -ne $ac.KpiPanel) { Set-KpiLayout; $ac.KpiPanel.Invalidate() }
}

function Get-AnalysisMoreTiles {
    # v11.0: figures that need the value history, the bookings or the single positions
    param($Model, [string]$Base)
    $sr = $Model.Series
    $range = [string]$script:Config.AnalysisRange
    $dates = [string[]]$sr.Dates
    $st = Get-SeriesWindowStart -Dates $dates -Range $range
    $cut = { param($a) $arr = @($a); return [double[]]@($arr[$st..($arr.Count - 1)]) }
    $stats = $null
    if ($dates.Count - $st -ge 10) {
        $ret = [double[]]@(Get-FlowAdjustedReturns -Value (& $cut $sr.Value) -Invested (& $cut $sr.Invested) -Dividends (& $cut $sr.Dividends))
        $stats = Get-ReturnStats -Returns $ret -PeriodsPerYear (Get-PeriodsPerYear -Dates ([string[]]@($dates[$st..($dates.Count - 1)]))) -RiskFreePct ([double]$script:Config.RiskFreePct)
    }
    $nan = [double]::NaN
    # v16.8: yearly figures (volatility, Sharpe) need at least 3 months of history, as on the risk page
    $shortH = ($dates.Count -gt 0 -and $st -lt $dates.Count -and (Test-ShortHistory -From $dates[$st] -To $dates[$dates.Count - 1]))
    if ($shortH -and $null -ne $stats) { $stats = [PSCustomObject]@{ Vol = $nan; MaxDd = [double]$stats.MaxDd; Sharpe = $nan } }
    $year = (Get-Date).Year
    $fb = @{}
    foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
    $fees = 0.0
    foreach ($y in @(Get-FeeOverview -Transactions $script:Transactions.ToArray() -CashEntries @($script:Cash.Entries.ToArray()) -Base $Base -History (Get-FxHistoryMap) -FallbackFromEur $fb)) { $fees += $y.OrderFees + $y.AccountFees }
    $diff = if ([double]::IsNaN([double]$Model.TotalXirr) -or [double]::IsNaN([double]$Model.BenchXirr)) { $nan } else { ($Model.TotalXirr - $Model.BenchXirr) * 100.0 }
    return @(Get-AnalysisExtraTiles -Base $Base -Unreal ([double]$Model.Total.Unreal) -Realized ([double]$Model.Total.Real) `
        -DividendsYear (Get-DividendsSince -Dates $dates -Cumulative ([double[]]@($sr.Dividends)) -From "$year-01-01") -Year $year -Fees $fees `
        -Vol $(if ($stats) { [double]$stats.Vol } else { $nan }) -MaxDrawdown $(if ($stats) { [double]$stats.MaxDd } else { $nan }) -Sharpe $(if ($stats) { [double]$stats.Sharpe } else { $nan }) `
        -BenchDiff $diff -Positions @($Model.Rows | Where-Object { $_.Shares -gt 0 -and -not $_.NoPrice }) -RangeLabel (Get-RangeLabel $range))
}

function Get-KpiTileTicker {
    # the position a tile is about ("" = none)
    param($Tile)
    if ($null -eq $Tile -or [string]$Tile.Id -notin @("Best", "Worst")) { return "" }
    $first = @(([string]$Tile.Text) -split '\s+')[0]
    if ($first -eq "-") { return "" }
    return $first
}

function Get-KpiTilePage {
    # the analysis page that shows the details behind a tile ("" = stay here)
    param([string]$Id)
    switch ($Id) {
        { $_ -in @("Result", "Unreal", "Real", "Xirr", "Best", "Worst", "Value") } { return "Ret" }
        { $_ -in @("Div", "DivYear") } { return "Div" }
        { $_ -in @("Vola", "Drawdown", "Sharpe") } { return "Risk" }
        "Bench" { return "Bench" }
    }
    return ""
}

function Set-KpiLayout {
    # the tile area grows by rows; the chart above gives up the same height
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.KpiPanel) { return }
    $kp = $ac.KpiPanel
    $grid = Get-TileGrid -Count @($ac.Kpi).Count -Width $kp.Width -RowHeight (S 56) -Gap (S 8)
    $delta = $grid.Height - $kp.Height
    if ($delta -eq 0 -or $ac.Chart.Height - $delta -lt (S 120)) { return }
    $ac.Chart.Height = $ac.Chart.Height - $delta
    $kp.SetBounds($kp.Left, ($kp.Top - $delta), $kp.Width, $grid.Height)
}

function Get-KpiTileAt {
    param([System.Drawing.Point]$At)
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.KpiPanel) { return $null }
    $tiles = @($ac.Kpi)
    $grid = Get-TileGrid -Count $tiles.Count -Width $ac.KpiPanel.Width -RowHeight (S 56) -Gap (S 8)
    for ($i = 0; $i -lt @($grid.Rects).Count; $i++) {
        $r = @($grid.Rects)[$i]
        if ($At.X -ge $r.X -and $At.X -lt $r.X + $r.W -and $At.Y -ge $r.Y -and $At.Y -lt $r.Y + $r.H) { return $tiles[$i] }
    }
    return $null
}

function Get-RangeLabel {
    param([string]$R)
    switch ($R) { "6M" { "6 Monate" } "1Y" { "1 Jahr" } "3Y" { "3 Jahre" } default { "gesamt" } }
}

function Update-AnalysisReturns {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.Model) { return }
    $m = $ac.Model
    $g = $ac.RetGrid
    $g.SuspendLayout()
    $g.Rows.Clear()
    $sign = { param($Cell, [double]$V) if (-not [double]::IsNaN($V) -and [math]::Abs($V) -gt 0.004) { $Cell.Style.ForeColor = $(if ($V -ge 0) { $colGreen } else { $colRed }) } }
    $sepD = [bool]$script:Config.DiscountSeparate
    $anyD = @($m.Rows | Where-Object { [double]$_.DiscAll -gt 0 }).Count -gt 0
    $g.Columns["Disc"].Visible = $anyD
    if ($null -ne $ac.DiscChk) { $ac.DiscChk.Visible = $anyD }
    $tD = @{ Cost = 0.0; Unreal = 0.0; Real = 0.0; Disc = 0.0 }
    foreach ($r in @($m.Rows | Sort-Object -Property @{ Expression = { $_.Value }; Descending = $true }, Ticker)) {
        $sp = Split-DiscountResult -Cost ([double]$r.Cost) -Unreal ([double]$r.Unreal) -Real ([double]$r.Real) -DiscOpen ([double]$r.DiscOpen) -DiscAll ([double]$r.DiscAll) -Separate $sepD
        $tD.Cost += $sp.Cost; $tD.Unreal += $sp.Unreal; $tD.Real += $sp.Real; $tD.Disc += $sp.Disc
        $r = $r.PSObject.Copy(); $r.Cost = $sp.Cost; $r.Unreal = $sp.Unreal; $r.Real = $sp.Real
        $since = if ($r.Since) { [DateTime]::ParseExact($r.Since, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture).ToString("dd.MM.yy") } elseif ($r.NoBookings) { "ohne Buch." } else { "" }
        $ri = $g.Rows.Add($r.Ticker, $since, $(if ($r.Shares -gt 0) { "{0:N4}" -f $r.Shares } else { "-" }), $(if ($r.NoPrice) { "kein Kurs" } else { "{0:N2}" -f $r.Value }),
            ("{0:N2}" -f $r.Cost), (Format-Signed $r.Unreal), (Format-Signed $r.Real), (Format-Signed $r.Div), (Format-Signed $r.Total),
            $(if ([double]::IsNaN($r.Pct)) { "-" } else { (Format-Signed $r.Pct "N1") + " %" }), $(if ([double]::IsNaN($r.Xirr)) { "-" } else { (Format-Signed ($r.Xirr * 100) "N1") + " %" }))
        $row = $g.Rows[$ri]
        foreach ($cn in @("Unreal", "Real", "Div", "Total")) { & $sign $row.Cells[$cn] ([double]$r.$cn) }
        & $sign $row.Cells["Pct"] ([double]$r.Pct)
        & $sign $row.Cells["Xirr"] ([double]$r.Xirr)
        if ([double]$r.DiscAll -gt 0) {
            $row.Cells["Disc"].Value = Format-Signed ([double]$r.DiscAll)
            if ($sepD) { & $sign $row.Cells["Disc"] ([double]$r.DiscAll) } else { $row.Cells["Disc"].Style.ForeColor = $script:Pal.Muted }
        }
        if ($r.NoBookings) { $row.Cells["Since"].ToolTipText = "Keine Kauf-Buchungen: Einstand aus dem Portfolio-Editor (EK x Stück, heutiger Wechselkurs), kein XIRR" }
        # v15.1: portfolio and bookings disagree -> say so in the row instead of mixing silently
        if (-not $r.NoBookings -and -not [double]::IsNaN([double]$r.BookedShares) -and [math]::Abs([double]$r.BookedShares - [double]$r.Shares) -gt (0.0001 * [math]::Max(1.0, [double]$r.Shares))) {
            $row.Cells[2].Value = "{0:N4} ({1} {2:N4})" -f [double]$r.Shares, (Tr "Buch."), [double]$r.BookedShares
            $row.Cells[2].Style.ForeColor = $script:Pal.Warn
            foreach ($c in $row.Cells) { $c.ToolTipText = Tr "Portfolio und Buchungen ergeben verschiedene Stückzahlen. Wert rechnet mit dem Portfolio, Einstand und G/V mit den Buchungen. Bitte in der Buchungsprüfung ansehen." }
        }
        if ($r.Shares -le 0) { $row.DefaultCellStyle.ForeColor = $script:Pal.Muted }
    }
    $t = $m.Total
    if ($anyD) { $t = $t.Clone(); $t.Cost = $tD.Cost; $t.Unreal = $tD.Unreal; $t.Real = $tD.Real }
    $ri = $g.Rows.Add("Summe", "", "", ("{0:N2}" -f $t.Value), ("{0:N2}" -f $t.Cost), (Format-Signed $t.Unreal), (Format-Signed $t.Real), (Format-Signed $t.Div), (Format-Signed $t.Total),
        $(if ([double]::IsNaN($t.Pct)) { "-" } else { (Format-Signed $t.Pct "N1") + " %" }), $(if ([double]::IsNaN($m.TotalXirr)) { "-" } else { (Format-Signed ($m.TotalXirr * 100) "N1") + " %" }))
    $row = $g.Rows[$ri]
    $row.DefaultCellStyle.Font = $fontBadge
    $row.DefaultCellStyle.BackColor = $script:Pal.Input
    if ($anyD) { $row.Cells["Disc"].Value = Format-Signed $tD.Disc }
    foreach ($cn in @("Unreal", "Real", "Div", "Total")) { & $sign $row.Cells[$cn] ([double]$t.$cn) }
    & $sign $row.Cells["Xirr"] ([double]$m.TotalXirr)
    $g.ResumeLayout()
    $g.ClearSelection()
    Set-ReturnsNote
    Update-AnalysisReturnsView
}

$script:AnaWantFx = $false
$script:AnaWantView = -1
$script:AnaPresetBusy = $false
function Update-AnalysisReturnsView {
    # the returns page: 0 result per position, 1 currency effect (v12.6), 2 holdings on a day, 3 period (v13.0)
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.FxGrid -or $null -eq $ac.PerGrid) { return }
    $view = [int]$ac.RetShow.SelectedIndex
    $ac.RetGrid.Visible = ($view -le 0)
    if ($null -ne $ac.DiscChk -and $view -gt 0) { $ac.DiscChk.Visible = $false }
    $ac.FxGrid.Visible = ($view -eq 1)
    $ac.AtGrid.Visible = ($view -eq 2)
    $ac.PerGrid.Visible = ($view -eq 3)
    $ac.PerPreset.Visible = ($view -eq 3)
    $ac.DateDash.Visible = ($view -eq 3)
    $ac.DateA.Visible = ($view -eq 3)
    $ac.DateB.Visible = ($view -eq 3)
    $ac.DateDay.Visible = ($view -eq 2)
    $left = switch ($view) { 2 { S 402 } 3 { S 690 } default { S 284 } }
    $ac.FxInfo.SetBounds($left, $ac.FxInfo.Top, [math]::Max((S 100), $ac.FxInfo.Parent.ClientSize.Width - $left), $ac.FxInfo.Height)
    if ($null -eq $ac.Model) { return }
    switch ($view) {
        1 { Update-AnalysisFxEffect }
        2 { Update-AnalysisAsOf }
        3 { Update-AnalysisPeriod }
        default { $ac.FxInfo.Text = ""; Set-ReturnsNote }
    }
}

function Set-AnalysisPeriodPreset {
    $ac = $script:AnaCtl
    if ($null -eq $ac) { return }
    $i = [int]$ac.PerPreset.SelectedIndex
    if ($i -lt 0 -or $i -gt 3) { return }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $p = Get-PeriodPreset -Index $i
    $script:AnaPresetBusy = $true
    try {
        $ac.DateA.Value = [DateTime]::ParseExact($p[0], "yyyy-MM-dd", $inv)
        $ac.DateB.Value = [DateTime]::ParseExact($p[1], "yyyy-MM-dd", $inv)
    } finally { $script:AnaPresetBusy = $false }
    Update-AnalysisReturnsView
}

function Get-AnalysisPriceMap {
    $m = @{}
    foreach ($s in @($script:AnaHist.Keys)) { $m[$s] = $script:AnaHist[$s].Hist }
    return $m
}

function Get-AnalysisFallbackFx {
    $fb = @{}
    foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
    return $fb
}

function Add-SignedColor {
    param($Cell, [double]$V)
    if (-not [double]::IsNaN($V) -and [math]::Abs($V) -gt 0.004) { $Cell.Style.ForeColor = $(if ($V -ge 0) { $script:colGreen } else { $script:colRed }) }
}

function Update-AnalysisAsOf {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.AtGrid -or $null -eq $ac.Model) { return }
    $base = [string]$ac.Model.Base
    $date = $ac.DateDay.Value.ToString("yyyy-MM-dd")
    $r = Get-HoldingsAsOf -Transactions $script:Transactions.ToArray() -Prices (Get-AnalysisPriceMap) -Base $base -History (Get-FxHistoryMap) -FallbackFromEur (Get-AnalysisFallbackFx) -Splits (Get-SplitMap) -Date $date
    $g = $ac.AtGrid
    $g.Rows.Clear()
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $pct = { param([double]$v) if ([double]::IsNaN($v)) { "-" } else { "{0:+0.0;-0.0;0.0} %" -f $v } }
    foreach ($x in $r.Rows) {
        $pd = [DateTime]::ParseExact($x.PriceDate, "yyyy-MM-dd", $inv).ToString("dd.MM.yyyy")
        $i = $g.Rows.Add($x.Ticker, ("{0:#,##0.####}" -f $x.Shares), ("{0:N2}" -f $x.Price), $x.Currency, $pd, ("{0:N2}" -f $x.Value), ("{0:N2}" -f $x.Cost), (Format-Signed $x.Unreal), (& $pct $x.Pct), ("{0:N1} %" -f $x.Weight))
        Add-SignedColor $g.Rows[$i].Cells["Unreal"] $x.Unreal
        Add-SignedColor $g.Rows[$i].Cells["Pct"] $x.Pct
    }
    if (@($r.Rows).Count -gt 0) {
        $tp = if ($r.Cost -gt 0) { $r.Unreal / $r.Cost * 100.0 } else { [double]::NaN }
        $i = $g.Rows.Add((Tr "Summe"), "", "", "", "", ("{0:N2}" -f $r.Value), ("{0:N2}" -f $r.Cost), (Format-Signed $r.Unreal), (& $pct $tp), "")
        $row = $g.Rows[$i]
        $row.DefaultCellStyle.Font = $fontBadge
        $row.DefaultCellStyle.BackColor = $script:Pal.Input
        Add-SignedColor $row.Cells["Unreal"] $r.Unreal
        Add-SignedColor $row.Cells["Pct"] $tp
        $ac.FxInfo.Text = (Tr "{0} Positionen am Abend des {1}") -f @($r.Rows).Count, $ac.DateDay.Value.ToString("dd.MM.yyyy")
    } else {
        $ac.FxInfo.Text = Tr "An diesem Tag gab es laut Buchungen keine bewertbare Position."
    }
    $g.ClearSelection()
    $note = (Tr "Beträge in {0} mit Schlusskursen und Wechselkursen dieses Tages (heute: letzter geladener Kurs). Stück und Kurs in den Einheiten von damals (vor späteren Splits). Nur Bestände aus Buchungen.") -f $base
    if ($r.Approx) { $note = (Tr "Teilweise mit heutigem Wechselkurs gerechnet.") + " " + $note }
    if (@($r.Missing).Count -gt 0) { $note = (Tr "Ohne Kurs, nicht in der Summe:") + " " + (@($r.Missing) -join ", ") + ". " + $note }
    $ac.RetNote.Text = $note
}

function Update-AnalysisPeriod {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.PerGrid -or $null -eq $ac.Model) { return }
    $base = [string]$ac.Model.Base
    $g = $ac.PerGrid
    $g.Rows.Clear()
    $from = $ac.DateA.Value.ToString("yyyy-MM-dd")
    $to = $ac.DateB.Value.ToString("yyyy-MM-dd")
    if ([string]::CompareOrdinal($from, $to) -ge 0) { $ac.FxInfo.Text = Tr "Das Startdatum muss vor dem Enddatum liegen."; return }
    $r = Get-PeriodResult -Transactions $script:Transactions.ToArray() -Prices (Get-AnalysisPriceMap) -Base $base -History (Get-FxHistoryMap) -FallbackFromEur (Get-AnalysisFallbackFx) -Splits (Get-SplitMap) -From $from -To $to
    $pct = { param([double]$v) if ([double]::IsNaN($v)) { "-" } else { "{0:+0.0;-0.0;0.0} %" -f $v } }
    foreach ($x in $r.Rows) {
        $i = $g.Rows.Add($x.Ticker, ("{0:#,##0.####}" -f $x.SharesStart), ("{0:#,##0.####}" -f $x.SharesEnd), ("{0:N2}" -f $x.Start), ("{0:N2}" -f $x.Buys), ("{0:N2}" -f $x.Sells), ("{0:N2}" -f $x.Divs), ("{0:N2}" -f $x.End), (Format-Signed $x.Result), (& $pct $x.Pct))
        Add-SignedColor $g.Rows[$i].Cells["Result"] $x.Result
        Add-SignedColor $g.Rows[$i].Cells["Pct"] $x.Pct
    }
    if (@($r.Rows).Count -gt 0) {
        $i = $g.Rows.Add((Tr "Summe"), "", "", ("{0:N2}" -f $r.Start), ("{0:N2}" -f $r.Buys), ("{0:N2}" -f $r.Sells), ("{0:N2}" -f $r.Divs), ("{0:N2}" -f $r.End), (Format-Signed $r.Result), (& $pct $r.Pct))
        $row = $g.Rows[$i]
        $row.DefaultCellStyle.Font = $fontBadge
        $row.DefaultCellStyle.BackColor = $script:Pal.Input
        Add-SignedColor $row.Cells["Result"] $r.Result
        Add-SignedColor $row.Cells["Pct"] $r.Pct
        $ac.FxInfo.Text = (Tr "Ergebnis im Zeitraum: {0}") -f (& $pct $r.Pct)
    } else {
        $ac.FxInfo.Text = Tr "In diesem Zeitraum gibt es keine bewertbare Position."
    }
    $g.ClearSelection()
    $note = (Tr "Beträge in {0}. Ergebnis = Wert Ende - Wert Anfang - Käufe + Verkäufe + Dividenden; es zählt jeweils der Stand am Tagesende. G/V % bezieht sich auf Wert Anfang plus Käufe (keine zeitgewichtete Rendite, dafür: Seite Monate).") -f $base
    if ($r.Approx) { $note = (Tr "Teilweise mit heutigem Wechselkurs gerechnet.") + " " + $note }
    if (@($r.Missing).Count -gt 0) { $note = (Tr "Ohne Kurs, nicht in der Summe:") + " " + (@($r.Missing) -join ", ") + ". " + $note }
    $ac.RetNote.Text = $note
}

function Set-ReturnsNote {
    $ac = $script:AnaCtl
    $ac.RetNote.Text = (Tr "Beträge in {0}. Einstand = gleitender Durchschnitt zum Wechselkurs am Kauftag (inkl. Kaufgebühren), Splits berücksichtigt. Gesamt % bezieht sich auf alle Käufe. XIRR ab 30 Tagen Haltedauer.") -f $ac.Model.Base
}

function Update-AnalysisFxEffect {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.FxGrid -or $null -eq $ac.Model) { return }
    $g = $ac.FxGrid
    $g.Rows.Clear()
    $base = [string]$ac.Model.Base
    $fb = @{}
    foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
    $ledger = Get-PortfolioLedger -Transactions $script:Transactions.ToArray() -Base $base -History (Get-FxHistoryMap) -FallbackFromEur $fb -Splits (Get-SplitMap)
    $list = New-Object System.Collections.Generic.List[object]
    $left = New-Object System.Collections.Generic.List[string]
    foreach ($sym in @($ledger.Keys | Sort-Object)) {
        $L = $ledger[$sym]
        if ($L.Shares -le 0.000001) { continue }
        $px = Get-AnalysisPriceNow -Sym $sym -Base $base
        $fxNow = if ($L.Currency -eq $base) { 1.0 } else { [double](Convert-CurrencyValue -Amount 1.0 -FromCurrency $L.Currency -ToCurrency $base) }
        # a rate of exactly 1 between two different currencies means: no rate loaded yet
        if ([double]::IsNaN($px) -or $L.Mixed -or $fxNow -le 0 -or ($L.Currency -ne $base -and $fxNow -eq 1.0)) { $left.Add($sym); continue }
        $e = Get-FxEffect -CostBase $L.Cost -CostNative $L.CostNative -ValueNative ($L.Shares * $px / $fxNow) -FxNow $fxNow
        if ($null -eq $e) { $left.Add($sym); continue }
        $list.Add([PSCustomObject]@{ Ticker = $sym; Cur = $L.Currency; E = $e; FxNow = $fxNow; Cost = $L.Cost; Approx = $L.Approx })
    }
    $pct = { param([double]$v) "{0:+0.0;-0.0;0.0} %" -f $v }
    $paint = { param($cell, [double]$v) if ([math]::Abs($v) -gt 0.004) { $cell.Style.ForeColor = $(if ($v -ge 0) { $script:colGreen } else { $script:colRed }) } }
    $sum = @{ Cost = 0.0; Value = 0.0; Total = 0.0; Market = 0.0; Cur = 0.0 }
    foreach ($r in @($list | Sort-Object -Property @{ Expression = { $_.E.Value }; Descending = $true }, Ticker)) {
        $e = $r.E
        $foreign = ($r.Cur -ne $base)
        $mark = if ($r.Approx) { "~" } else { "" }
        $i = $g.Rows.Add($r.Ticker, $r.Cur, $(if ($foreign) { $mark + ("{0:N4}" -f $e.FxBuy) } else { "-" }), $(if ($foreign) { "{0:N4}" -f $r.FxNow } else { "-" }),
            $(if ($foreign) { & $pct $e.FxChangePct } else { "-" }), ("{0:N2}" -f $r.Cost), ("{0:N2}" -f $e.Value), (Format-Signed $e.Total),
            (Format-Signed $e.Market), $(if ($foreign) { $mark + (Format-Signed $e.Currency) } else { "-" }), (& $pct $e.MarketPct), $(if ($foreign) { & $pct $e.CurrencyPct } else { "-" }))
        $row = $g.Rows[$i]
        foreach ($pair in @(@("Total", $e.Total), @("Market", $e.Market), @("CurGain", $e.Currency), @("MarketPct", $e.Market), @("CurPct", $e.Currency), @("FxChg", $e.FxChangePct))) { & $paint $row.Cells[$pair[0]] ([double]$pair[1]) }
        $sum.Cost += $r.Cost; $sum.Value += $e.Value; $sum.Total += $e.Total; $sum.Market += $e.Market; $sum.Cur += $e.Currency
    }
    if ($list.Count -gt 0) {
        $i = $g.Rows.Add((Tr "Summe"), "", "", "", "", ("{0:N2}" -f $sum.Cost), ("{0:N2}" -f $sum.Value), (Format-Signed $sum.Total), (Format-Signed $sum.Market), (Format-Signed $sum.Cur),
            (& $pct ($sum.Market / $sum.Cost * 100.0)), (& $pct ($sum.Cur / $sum.Cost * 100.0)))
        $row = $g.Rows[$i]
        $row.DefaultCellStyle.Font = $fontBadge
        $row.DefaultCellStyle.BackColor = $script:Pal.Input
        foreach ($pair in @(@("Total", $sum.Total), @("Market", $sum.Market), @("CurGain", $sum.Cur), @("MarketPct", $sum.Market), @("CurPct", $sum.Cur))) { & $paint $row.Cells[$pair[0]] ([double]$pair[1]) }
        $ac.FxInfo.Text = (Tr "Offene Positionen in {0}: Kurs {1}, Währung {2} auf den Einstand.") -f $base, (& $pct ($sum.Market / $sum.Cost * 100.0)), (& $pct ($sum.Cur / $sum.Cost * 100.0))
    } else {
        $ac.FxInfo.Text = Tr "Keine offenen Positionen mit Buchungen, Kurs und Wechselkurs."
    }
    $g.ClearSelection()
    $note = Tr "Kursgewinn: Kursänderung zum durchschnittlichen Wechselkurs deiner Käufe. Währungsgewinn: Änderung des Wechselkurses auf den heutigen Wert. Zusammen ergeben sie den unrealisierten Gewinn. Stück laut Buchungen; FX = Basiswährung je 1 Einheit."
    if ($left.Count -gt 0) { $note = (Tr "Nicht enthalten:") + " " + ($left -join ", ") + ". " + $note }
    $ac.RetNote.Text = $note
}

function Get-AllocationItems {
    # Current positions (value > 0) keyed by the chosen dimension
    $ac = $script:AnaCtl
    $out = @()
    if ($null -eq $ac -or $null -eq $ac.Model) { return $out }
    foreach ($r in @($ac.Model.Rows)) {
        if ($r.Shares -le 0 -or $r.Value -le 0) { continue }
        $prof = Get-EffectiveProfile $script:Profiles[$r.Ticker]
        $key = switch ([string]$ac.Dim) {
            "Currency" { Get-InstrumentCurrency $r.Ticker }
            "Sector"   { $prof.Sector }
            "Country"  { $prof.Country }
            default    { $r.Ticker }
        }
        $out += [PSCustomObject]@{ Key = $key; Value = $r.Value }
    }
    # v5.0: cash account as its own slice (position / currency view)
    if ([string]$ac.Dim -in @("", "Position", "Currency")) {
        $ci = Get-CashInfo -Currency ([string]$ac.Model.Base)
        if ($null -ne $ci -and $ci.Display -gt 0) { $out += [PSCustomObject]@{ Key = $(if ([string]$ac.Dim -eq "Currency") { $ci.Currency } else { "Cash" }); Value = $ci.Display } }
    }
    return $out
}

function Update-AnalysisAllocation {
    $ac = $script:AnaCtl
    if ($null -eq $ac) { return }
    $ac.Groups = @(Get-AllocationBreakdown -Items @(Get-AllocationItems))
    $thr = [double]$script:Config.ConcentrationWarnPct
    $warn = @(Get-ConcentrationWarnings -Groups $ac.Groups -ThresholdPct $thr)
    $dimName = switch ([string]$ac.Dim) { "Currency" { "Währung" } "Sector" { "Sektor" } "Country" { "Land" } default { "Position" } }
    if ($warn.Count -gt 0) {
        $ac.AllocWarn.ForeColor = $script:Pal.Warn
        $ac.AllocWarn.Text = "Klumpenrisiko ({0} über {1:N0} %): {2}" -f $dimName, $thr, ((@($warn) | ForEach-Object { "{0} {1:N1} %" -f $_.Key, $_.Pct }) -join ", ")
    } else {
        $ac.AllocWarn.ForeColor = $script:Pal.Muted
        $ac.AllocWarn.Text = if (@($ac.Groups).Count -gt 0) { "Keine {0} über {1:N0} % des Depots." -f $dimName, $thr } else { "Keine Positionen mit Kurs." }
    }
    foreach ($k in $ac.DimButtons.Keys) {
        $bt = $ac.DimButtons[$k]
        if ($k -eq $ac.Dim) { Style-FlatButton -Btn $bt -BgColor $script:Pal.Accent -FgColor $script:Pal.OnAccent -BorderColor $script:Pal.Accent }
        else { Style-FlatButton -Btn $bt -BgColor $script:Pal.Card -FgColor $script:Pal.Text -BorderColor $script:Pal.Border }
    }
    $ac.Bars.Invalidate()

    # profile grid (skipped while a cell is being edited)
    $pg = $ac.ProfGrid
    if ($pg.IsCurrentCellInEditMode) { return }
    $pg.Rows.Clear()
    foreach ($r in @($ac.Model.Rows | Where-Object { $_.Shares -gt 0 } | Sort-Object -Property Ticker)) {
        $en = $script:Profiles[$r.Ticker]
        $ef = Get-EffectiveProfile $en
        $name = if ($null -ne $en -and $en.Name) { [string]$en.Name } else { "" }
        $src = "{0} / {1}" -f $(if ($ef.SectorSource) { $ef.SectorSource } else { "-" }), $(if ($ef.CountrySource) { $ef.CountrySource } else { "-" })
        $ri = $pg.Rows.Add($r.Ticker, $name, $ef.Sector, $ef.Country, $src)
        if ($ef.SectorSource -eq "manuell") { $pg.Rows[$ri].Cells["Sector"].Style.ForeColor = $script:Pal.Accent }
        if ($ef.CountrySource -eq "manuell") { $pg.Rows[$ri].Cells["Country"].Style.ForeColor = $script:Pal.Accent }
    }
    $pg.ClearSelection()
}

function Draw-AnalysisChart {
    param([System.Drawing.Graphics]$g, [int]$W, [int]$H)
    $ac = $script:AnaCtl
    $p = $script:Pal
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear($p.Card)
    $brMuted = New-Object System.Drawing.SolidBrush($p.Muted)
    $brText = New-Object System.Drawing.SolidBrush($p.Text)
    $amber = $script:Pal.Warn
    try {
        $m = if ($null -ne $ac) { $ac.Model } else { $null }
        if ($null -eq $m -or $null -eq $m.Series) {
            $msg = if ($null -eq $m) { "Lade Daten ..." } else { "Keine Wertentwicklung verfügbar (siehe unten)." }
            $sz = $g.MeasureString($msg, $fontUi)
            $g.DrawString($msg, $fontUi, $brMuted, [float](($W - $sz.Width) / 2), [float](($H - $sz.Height) / 2))
            if ($null -ne $ac) { $ac.Geom = $null }
            return
        }
        $sr = $m.Series
        $i1 = $sr.Dates.Count - 1
        $i0 = Get-SeriesWindowStart -Dates $sr.Dates -Range ([string]$script:Config.AnalysisRange)
        if (($i1 - $i0) -lt 1) { $i0 = [math]::Max(0, $i1 - 1) }
        $lines = @(@{ V = $sr.Value; C = $p.Accent; W = 2.0; Dash = $false; N = (Tr "Depotwert") })
        if ([bool]$script:Config.AnalysisShowInvested) { $lines += @{ V = $sr.Invested; C = $p.Muted; W = 1.3; Dash = $true; N = (Tr "Netto investiert") } }
        if ([bool]$script:Config.AnalysisShowBench -and $null -ne $sr.Bench) { $lines += @{ V = $sr.Bench; C = $amber; W = 1.4; Dash = $false; N = ("Benchmark " + $script:Config.AnalysisBenchmark) } }
        $min = [double]::MaxValue; $max = [double]::MinValue
        foreach ($ln in $lines) { for ($i = $i0; $i -le $i1; $i++) { $v = $ln.V[$i]; if ($v -lt $min) { $min = $v }; if ($v -gt $max) { $max = $v } } }
        if (($max - $min) -lt 1e-6) { $max += 1; $min -= 1 }
        $pad = ($max - $min) * 0.06
        $min = [math]::Max(0, $min - $pad); $max += $pad
        $L = S 74; $R = $W - (S 12); $T = S 24; $B = $H - (S 24)
        if (($R - $L) -lt 50 -or ($B - $T) -lt 40) { return }
        $toX = { param([int]$I) $L + ($R - $L) * (($I - $i0) / [double]($i1 - $i0)) }
        $toY = { param([double]$V) $B - ($B - $T) * (($V - $min) / ($max - $min)) }
        $gridPen = New-Object System.Drawing.Pen($p.Grid, 1)
        try {
            for ($k = 0; $k -le 4; $k++) {
                $v = $min + ($max - $min) * $k / 4.0
                $y = [float](& $toY $v)
                $g.DrawLine($gridPen, [float]$L, $y, [float]$R, $y)
                $lbl = if ([bool]$script:Config.PrivacyMode) { [string][char]0x2022 * 3 } else { "{0:N0}" -f $v }
                $sz = $g.MeasureString($lbl, $fontAxis)
                $g.DrawString($lbl, $fontAxis, $brMuted, [float]($L - $sz.Width - (S 4)), [float]($y - $sz.Height / 2))
            }
            $inv = [System.Globalization.CultureInfo]::InvariantCulture
            $nx = [math]::Min(6, $i1 - $i0 + 1)
            for ($k = 0; $k -lt $nx; $k++) {
                $ix = [int][math]::Round($i0 + ($i1 - $i0) * $k / [math]::Max(1, $nx - 1))
                $x = [float](& $toX $ix)
                $lbl = [DateTime]::ParseExact($sr.Dates[$ix], "yyyy-MM-dd", $inv).ToString("dd.MM.yy")
                $sz = $g.MeasureString($lbl, $fontAxis)
                $lx = [math]::Max([float]$L, [math]::Min([float]($R - $sz.Width), [float]($x - $sz.Width / 2)))
                $g.DrawString($lbl, $fontAxis, $brMuted, [float]$lx, [float]($B + (S 5)))
            }
        } finally { $gridPen.Dispose() }

        $g.DrawString([string]$m.Base, $fontAxis, $brMuted, [float](S 8), [float](S 4))   # v7.3: currency of the value axis
        $lx = [float]$L
        foreach ($ln in $lines) {
            $pen = New-Object System.Drawing.Pen($ln.C, [float]($ln.W * $script:DpiScale))
            try {
                if ($ln.Dash) { $pen.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash }
                $pts = New-Object System.Drawing.PointF[] ($i1 - $i0 + 1)
                for ($i = $i0; $i -le $i1; $i++) { $pts[$i - $i0] = New-Object System.Drawing.PointF([float](& $toX $i), [float](& $toY $ln.V[$i])) }
                if ($pts.Count -ge 2) { $g.DrawLines($pen, $pts) }
                $g.DrawLine($pen, $lx, [float](S 11), [float]($lx + (S 16)), [float](S 11))
                $g.DrawString($ln.N, $fontAxis, $brText, [float]($lx + (S 20)), [float](S 4))
                $lx += (S 28) + $g.MeasureString($ln.N, $fontAxis).Width
            } finally { $pen.Dispose() }
        }
        $ac.Geom = @{ L = $L; R = $R; T = $T; B = $B; I0 = $i0; I1 = $i1 }

        # hover: vertical line + values box
        $hi = [int]$ac.HoverIdx
        if ($hi -ge $i0 -and $hi -le $i1) {
            $x = [float](& $toX $hi)
            $hp = New-Object System.Drawing.Pen($p.Muted, 1)
            $hp.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dot
            $g.DrawLine($hp, $x, [float]$T, $x, [float]$B)
            $hp.Dispose()
            $txt = @([DateTime]::ParseExact($sr.Dates[$hi], "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture).ToString("ddd dd.MM.yyyy"))
            $pv = [bool]$script:Config.PrivacyMode
            foreach ($ln in $lines) { $txt += $(if ($pv) { "{0}: {1}" -f $ln.N, ([string][char]0x2022 * 3) } else { "{0}: {1:N2}" -f $ln.N, $ln.V[$hi] }) }
            $txt += ((Tr "Ergebnis") + (": {0}" -f $(if ($pv) { [string][char]0x2022 * 3 } else { Format-Signed ($sr.Value[$hi] + $sr.Dividends[$hi] - $sr.Invested[$hi]) })))
            $body = $txt -join "`n"
            $sz = $g.MeasureString($body, $fontAxis)
            $bx = if (($x + (S 10) + $sz.Width) -lt $R) { $x + (S 10) } else { $x - (S 10) - $sz.Width }
            $by = [float]($T + (S 4))
            $bg = New-Object System.Drawing.SolidBrush($p.Input)
            $g.FillRectangle($bg, [float]($bx - 4), [float]($by - 3), [float]($sz.Width + 8), [float]($sz.Height + 6))
            $bg.Dispose()
            $g.DrawString($body, $fontAxis, $brText, [float]$bx, $by)
        }
    } finally {
        $brMuted.Dispose(); $brText.Dispose()
    }
}

function Draw-AllocationBars {
    param([System.Drawing.Graphics]$g, [int]$W, [int]$H)
    $ac = $script:AnaCtl
    $p = $script:Pal
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear($p.Card)
    $brT = New-Object System.Drawing.SolidBrush($p.Text)
    $brM = New-Object System.Drawing.SolidBrush($p.Muted)
    $brA = New-Object System.Drawing.SolidBrush($p.Accent)
    $brW = New-Object System.Drawing.SolidBrush($script:Pal.Warn)
    try {
        $groups = if ($null -ne $ac) { @($ac.Groups) } else { @() }
        if ($groups.Count -eq 0) {
            $g.DrawString("Keine Daten.", $fontUi, $brM, [float](S 10), [float](S 10))
            return
        }
        $thr = [double]$script:Config.ConcentrationWarnPct
        $rowH = S 24
        $labW = S 150
        $pctW = S 120
        $x0 = $labW + (S 8)
        $x1 = $W - $pctW
        # V7.1: donut on the right when there is room (slices = the same groups, small ones merged into "Rest")
        $donutW = 0
        if ($W -ge (S 620) -and $H -ge (S 150)) {
            $donutW = [math]::Min((S 230), $H - (S 8))
            $x1 = $W - $pctW - $donutW - (S 12)
            $slices = @(Get-DonutSlices -Items @($groups | ForEach-Object { [PSCustomObject]@{ Name = [string]$_.Key; Value = [double]$_.Pct } }) -MinPct 3 -MaxSlices 8)
            if ($slices.Count -gt 0) {
                $pal8 = @(Get-SeriesPalette -Count 8)
                $dx = $W - $donutW - (S 8); $dy = [int](($H - ($donutW - (S 24))) / 2); $dd = $donutW - (S 24)
                $rect = New-Object System.Drawing.RectangleF([float]$dx, [float]$dy, [float]$dd, [float]$dd)
                $ci = 0
                foreach ($sl in $slices) {
                    $col = $pal8[$ci % 8]; $ci++
                    $sb = New-Object System.Drawing.SolidBrush($col)
                    $sw = [float][math]::Max(0.5, $sl.Sweep - 1.2)
                    $g.FillPie($sb, [int]$rect.X, [int]$rect.Y, [int]$rect.Width, [int]$rect.Height, [float]($sl.Start - 90 + 0.6), $sw)
                    $sb.Dispose()
                }
                # hole
                $hb = New-Object System.Drawing.SolidBrush($p.Card)
                $hole = [int]($dd * 0.58)
                $g.FillEllipse($hb, [int]($dx + ($dd - $hole) / 2), [int]($dy + ($dd - $hole) / 2), $hole, $hole)
                $hb.Dispose()
                $cap = [string]$slices[0].Name; if ($cap.Length -gt 14) { $cap = $cap.Substring(0, 13) + "…" }
                $sf = New-Object System.Drawing.StringFormat; $sf.Alignment = [System.Drawing.StringAlignment]::Center; $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
                $cr = New-Object System.Drawing.RectangleF([float]($dx + ($dd - $hole) / 2), [float]($dy + ($dd - $hole) / 2), [float]$hole, [float]$hole)
                $g.DrawString(("{0:N0} %`n{1}" -f $slices[0].Pct, $cap), $fontUi, $brT, $cr, $sf)
                $sf.Dispose()
            }
        }
        $maxPct = [math]::Max(1.0, (@($groups | ForEach-Object { [double]$_.Pct }) | Sort-Object -Descending)[0])
        $y = S 8
        foreach ($gr in $groups) {
            if (($y + $rowH) -gt $H) {
                $g.DrawString(("... und {0} weitere" -f ($groups.Count - [array]::IndexOf($groups, $gr))), $fontUi, $brM, [float](S 8), [float]$y)
                break
            }
            $lbl = [string]$gr.Key
            if ($lbl.Length -gt 22) { $lbl = $lbl.Substring(0, 21) + "…" }
            $g.DrawString($lbl, $fontUi, $brT, [float](S 8), [float]($y + (S 4)))
            $bw = [math]::Max(2.0, ($x1 - $x0) * ([double]$gr.Pct / $maxPct))
            $br = if ([double]$gr.Pct -gt $thr) { $brW } else { $brA }
            $g.FillRectangle($br, [float]$x0, [float]($y + (S 4)), [float]$bw, [float]($rowH - (S 9)))
            $g.DrawString($(if ([bool]$script:Config.PrivacyMode) { "{0,5:N1} %" -f $gr.Pct } else { "{0,5:N1} %  {1:N0}" -f $gr.Pct, $gr.Value }), $fontAxis, $brM, [float]($x1 + (S 6)), [float]($y + (S 5)))
            $y += $rowH
        }
        # threshold marker
        if ($thr -le $maxPct) {
            $tx = [float]($x0 + ($x1 - $x0) * ($thr / $maxPct))
            $pen = New-Object System.Drawing.Pen($script:Pal.Warn, 1)
            $pen.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash
            $g.DrawLine($pen, $tx, [float](S 4), $tx, [float]([math]::Min($H - 2, $y)))
            $pen.Dispose()
        }
    } finally {
        $brT.Dispose(); $brM.Dispose(); $brA.Dispose(); $brW.Dispose()
    }
}

# ------------------------------------------------------------------------------
# Dividends page (v4.2): history per share from the chart events (5 years,
# monthly bars), dates from quoteSummary where available, otherwise estimated
# ------------------------------------------------------------------------------
$script:DivHist = @{}     # symbol -> @{ Divs; Currency; At; Failed }

function Start-DividendLoad {
    param([bool]$Force = $false, $Positions = $null)
    if ($null -eq $Positions) { $Positions = $script:Portfolio }
    $urls = @{}
    foreach ($k in @($Positions.Keys)) {
        $u = ([string]$k).ToUpper()
        if ([double]$Positions[$k].Shares -le 0) { continue }
        $h = $script:DivHist[$u]
        $fresh = ($null -ne $h -and ((Get-Date) - $h.At).TotalHours -lt $(if ($h.Failed) { 0.5 } else { 6 }))
        if ($Force -or -not $fresh) {
            $urls[$u] = "https://query1.finance.yahoo.com/v8/finance/chart/{0}?interval=1mo&range=5y&events=div" -f [Uri]::EscapeDataString($u)
        }
    }
    if ($urls.Count -eq 0) { Update-AnalysisDividends; return }
    Start-FetchJob -Urls @($urls.Values) -MaxConcurrency 4 -Context @{ Urls = $urls } -OnComplete {
        param($Box, $Ctx)
        foreach ($s in @($Ctx.Urls.Keys)) {
            $h = ConvertFrom-YahooDailyHistory -Json $Box.Results[$Ctx.Urls[$s]]
            if ($null -ne $h) { $script:DivHist[$s] = @{ Divs = @($h.Dividends); Currency = [string]$h.Currency; At = (Get-Date); Failed = $false } }
            else { $script:DivHist[$s] = @{ Divs = @(); Currency = ""; At = (Get-Date); Failed = $true } }
        }
        if ($null -ne $script:AnaCtl) { Update-AnalysisDividends }
    }
}

function Update-AnalysisDividends {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.DivGrid) { return }
    $base = Get-AnalysisBase
    $today = (Get-Date).ToString("yyyy-MM-dd")
    $amber = $script:Pal.Warn
    $g = $ac.DivGrid
    $g.Rows.Clear()
    $items = New-Object System.Collections.Generic.List[PSObject]
    $tot = @{ Income = 0.0; Value = 0.0; Cost = 0.0; Loading = 0; Payers = 0 }
    foreach ($sym in @($script:Portfolio.Keys | ForEach-Object { ([string]$_).ToUpper() } | Sort-Object)) {
        $pf = $script:Portfolio[$sym]
        $sh = [double]$pf.Shares
        if ($sh -le 0) { continue }
        $dh = $script:DivHist[$sym]
        $ev = $script:Events[$sym]
        $cur = if ($null -ne $dh -and $dh.Currency) { [string]$dh.Currency } else { Get-InstrumentCurrency $sym }
        if (-not $cur) { $cur = [string]$pf.Currency }
        $pxB = Get-AnalysisPriceNow -Sym $sym -Base $base
        if (-not [double]::IsNaN($pxB)) { $tot.Value += $sh * $pxB }
        $tot.Cost += Convert-CurrencyValue -Amount ($sh * [double]$pf.AvgPrice) -FromCurrency ([string]$pf.Currency) -ToCurrency $base

        $st = $null; $proj = @()
        if ($null -ne $dh -and -not $dh.Failed) {
            $st = Get-DividendStats -Dividends $dh.Divs -AsOf $today
            if ($null -ne $st) { $proj = @(Get-DividendProjection -Dividends $dh.Divs -AsOf $today -Stats $st) }
        }
        if ($null -eq $dh) { $tot.Loading++ }
        $incB = 0.0
        foreach ($pj in $proj) {
            $v = Convert-CurrencyValue -Amount ([double]$pj.Amount * $sh) -FromCurrency $cur -ToCurrency $base
            $incB += $v
            $items.Add([PSCustomObject]@{ Date = $pj.Date; Value = $v })
        }
        $tot.Income += $incB
        if ($incB -gt 0) { $tot.Payers++ }

        $annual = if ($null -ne $st) { [double]$st.Annual } else { 0.0 }
        $pxI = Get-AnalysisPriceNow -Sym $sym -Base $cur
        $avgI = Convert-CurrencyValue -Amount ([double]$pf.AvgPrice) -FromCurrency ([string]$pf.Currency) -ToCurrency $cur
        $yld = if ($annual -gt 0 -and -not [double]::IsNaN($pxI) -and $pxI -gt 0) { "{0:N2}%" -f ($annual / $pxI * 100.0) } else { "-" }
        $yoc = if ($annual -gt 0 -and $avgI -gt 0) { "{0:N2}%" -f ($annual / $avgI * 100.0) } else { "-" }
        $rhythm = if ($null -eq $dh) { "lädt ..." } elseif ($dh.Failed) { "n/v" } elseif ($null -eq $st) { "keine" } elseif ($st.Stopped) { "ausgesetzt?" } else { [string]$st.FrequencyLabel }
        $lastTxt = if ($null -ne $st) { "{0:N4} {1}" -f $st.Last, $cur } else { "-" }
        $annTxt = if ($annual -gt 0) { "{0:N4} {1}" -f $annual, $cur } else { "-" }
        $incTxt = if ($incB -gt 0) { "{0:N2} {1}" -f $incB, $base } else { "-" }
        $exTxt = "-"; $exExact = $false
        if ($null -ne $ev -and $ev.ExDividendDate -and [string]::CompareOrdinal([string]$ev.ExDividendDate, $today) -ge 0) { $exTxt = Format-IsoDateDe $ev.ExDividendDate; $exExact = $true }
        elseif ($null -ne $st -and $st.NextEx) { $exTxt = "~" + (Format-IsoDateDe $st.NextEx) }
        $payTxt = if ($null -ne $ev -and $ev.DividendDate -and [string]::CompareOrdinal([string]$ev.DividendDate, $today) -ge 0) { Format-IsoDateDe $ev.DividendDate } else { "-" }
        $earnTxt = "-"
        if ($null -ne $ev -and $ev.EarningsDate -and [string]::CompareOrdinal([string]$ev.EarningsDate, $today) -ge 0) {
            $earnTxt = Format-IsoDateDe $ev.EarningsDate
            if ($ev.EarningsEnd -and $ev.EarningsEnd -ne $ev.EarningsDate) { $earnTxt += " - " + (Format-IsoDateDe $ev.EarningsEnd) }
        }
        $ri = $g.Rows.Add($sym, $rhythm, $lastTxt, $annTxt, $yld, $yoc, $incTxt, $exTxt, $payTxt, $earnTxt)
        $row = $g.Rows[$ri]
        if (-not $exExact -and $exTxt -ne "-") { $row.Cells["Ex"].Style.ForeColor = $script:Pal.Muted; $row.Cells["Ex"].ToolTipText = "Geschätzt aus dem bisherigen Rhythmus (~). Genaues Datum kommt von Yahoo, sobald angekündigt." }
        if ($null -ne $st -and $st.Stopped) { $row.Cells["Freq"].Style.ForeColor = $amber; $row.Cells["Freq"].ToolTipText = "Seit {0} keine Zahlung mehr - gekürzt oder ausgesetzt? Nicht in der Prognose." -f (Format-IsoDateDe $st.LastDate) }
        if ($null -ne $st) { $row.Cells["Last"].ToolTipText = "Letzte Dividende am {0} (Ex-Tag), {1} Zahlungen in 12 Monaten" -f (Format-IsoDateDe $st.LastDate), $st.Count12 }
        $eb = Get-TickerEarningsBadge $sym
        if ($null -ne $eb) { $row.Cells["Earn"].Style.ForeColor = $amber; $row.Cells["Earn"].ToolTipText = "Quartalszahlen {0}" -f $eb.Text }
    }
    $ac.DivBuckets = @(Get-MonthlyBuckets -Items $items.ToArray() -AsOf $today)
    $ac.DivBase = $base

    # received this year (bookings, gross, in base)
    $recv = [double]::NaN
    try {
        $fb = @{}
        foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
        $rep = Get-RealizedReport -Transactions $script:Transactions.ToArray() -Year (Get-Date).Year -Base $base -History (Get-FxHistoryMap) -FallbackFromEur $fb -Splits (Get-SplitMap)
        $recv = [double]$rep.Totals.DividendsGross   # 20.14: was $rep.DividendsGross (always 0)
    } catch { Write-WidgetLog "Dividends received: $($_.Exception.Message)" "WARN" }

    $ac.DivForecast = [double]$tot.Income
    $yP = if ($tot.Value -gt 0) { "{0:N2} %" -f ($tot.Income / $tot.Value * 100.0) } else { "-" }
    $yC = if ($tot.Cost -gt 0) { "{0:N2} %" -f ($tot.Income / $tot.Cost * 100.0) } else { "-" }
    $rTxt = if ([double]::IsNaN($recv)) { "-" } else { "{0:N2} {1}" -f $recv, $base }
    $ac.DivSum.Text = ("Erwartet nächste 12 Monate: {0:N2} {1}  (≈ {2:N2} {1} / Monat)   Rendite: {3}   auf Einstand: {4}`r`nErhalten {5} (gebucht): {6}   Zahler: {7} von {8} Positionen{9}" -f
        $tot.Income, $base, ($tot.Income / 12.0), $yP, $yC, (Get-Date).Year, $rTxt, $tot.Payers, $g.Rows.Count, $(if ($tot.Loading -gt 0) { "   (lade Dividenden ...)" } else { "" }))
    $ac.DivBars.Invalidate()
}

function Draw-DividendBars {
    param([System.Drawing.Graphics]$g, [int]$W, [int]$H)
    $ac = $script:AnaCtl
    $p = $script:Pal
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear($p.Card)
    $brT = New-Object System.Drawing.SolidBrush($p.Text)
    $brM = New-Object System.Drawing.SolidBrush($p.Muted)
    $brA = New-Object System.Drawing.SolidBrush($p.Accent)
    $sfC = New-Object System.Drawing.StringFormat
    $sfC.Alignment = [System.Drawing.StringAlignment]::Center
    try {
        $bk = if ($null -ne $ac) { @($ac.DivBuckets) } else { @() }
        $g.DrawString(("Erwartete Dividenden je Monat (nach Ex-Tag, brutto, {0})" -f $ac.DivBase), $fontUi, $brM, [float](S 8), [float](S 6))
        if ($bk.Count -eq 0) { return }
        $max = 0.0
        foreach ($b in $bk) { if ([double]$b.Value -gt $max) { $max = [double]$b.Value } }
        if ($max -le 0) { $g.DrawString("Keine Dividenden erwartet.", $fontUi, $brM, [float](S 8), [float](S 30)); return }
        $top = S 44; $bot = $H - (S 24)
        $slot = ($W - (S 16)) / [double]$bk.Count
        for ($i = 0; $i -lt $bk.Count; $i++) {
            $v = [double]$bk[$i].Value
            $x = (S 8) + $i * $slot
            $bh = if ($max -gt 0) { ($bot - $top) * $v / $max } else { 0 }
            if ($v -gt 0) {
                $g.FillRectangle($brA, [float]($x + $slot * 0.18), [float]($bot - $bh), [float]($slot * 0.64), [float][math]::Max(1, $bh))
                $g.DrawString((Protect-Amount ("{0:N0}" -f $v) ([bool]$script:Config.PrivacyMode)), $fontUi, $brT, (New-Object System.Drawing.RectangleF([float]$x, [float]($bot - $bh - (S 18)), [float]$slot, [float](S 18))), $sfC)
            }
            $g.DrawString([string]$bk[$i].Label, $fontUi, $brM, (New-Object System.Drawing.RectangleF([float]$x, [float]($bot + (S 4)), [float]$slot, [float](S 18))), $sfC)
        }
    } finally {
        $brT.Dispose(); $brM.Dispose(); $brA.Dispose(); $sfC.Dispose()
    }
}

# ==============================================================================
# v5.0: Analyse pages Risiko / Zielgewichte / Heatmap
# ==============================================================================
function Get-DepotKey { if ([string]$script:Config.ActiveDepot) { return [string]$script:Config.ActiveDepot } return "main" }

function Get-TargetWeights {
    $h = @{}
    $all = $script:Config.TargetWeights
    if ($null -eq $all) { return $h }
    $k = Get-DepotKey
    $mine = $all.PSObject.Properties[$k]
    if ($null -eq $mine -or $null -eq $mine.Value) { return $h }
    foreach ($pp in $mine.Value.PSObject.Properties) { $h[([string]$pp.Name).ToUpper()] = [double]$pp.Value }
    return $h
}

function Set-TargetWeights {
    param([hashtable]$Weights)
    if ($null -eq $script:Config.TargetWeights) { $script:Config.TargetWeights = [PSCustomObject]@{} }
    $o = [ordered]@{}
    foreach ($k in @($Weights.Keys | Sort-Object)) { $o[$k] = [double]$Weights[$k] }
    $script:Config.TargetWeights | Add-Member -NotePropertyName (Get-DepotKey) -NotePropertyValue ([PSCustomObject]$o) -Force
    Save-JsonState -Path $script:ConfigPath -Data $script:Config
}

function Get-AnalysisReportSections {
    # v12.0: every part of the analysis as report sections (privacy mode applies like on screen)
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.Model) { return }
    $m = $ac.Model
    $priv = [bool]$script:Config.PrivacyMode
    $base = [string]$m.Base
    $sec = { param([string]$T, $H = @(), $R = @(), [string]$N = "", [string]$Html = "") [PSCustomObject]@{ Title = (Tr $T); Headers = @($H); Rows = @($R); Note = $N; Html = $Html } }
    $fromGrid = {
        param([string]$T, $Grid, [string]$N = "")
        if ($null -eq $Grid -or $Grid.Rows.Count -eq 0 -or $Grid.Columns.Count -eq 0) { return }
        $d = Get-GridExportData $Grid
        [PSCustomObject]@{ Title = (Tr $T); Headers = $d.Headers; Rows = $d.Rows; Note = $N; Html = "" }
    }

    $warn = @()
    if (@($m.Uncovered).Count -gt 0) { $warn += (Tr "Ohne vollständige Buchungen und daher nicht im Verlauf:") + " " + ((@($m.Uncovered) | ForEach-Object { $_.Ticker }) -join ", ") }
    if (@($ac.Failed).Count -gt 0) { $warn += (Tr "Ohne Kursverlauf:") + " " + (@($ac.Failed) -join ", ") }

    $sr = $m.Series
    if ($null -ne $sr -and @($sr.Dates).Count -gt 1) {
        $last = @($sr.Dates).Count - 1
        $i0 = Get-SeriesWindowStart -Dates $sr.Dates -Range ([string]$script:Config.AnalysisRange)
        $win = ($sr.Value[$last] - $sr.Value[$i0]) - ($sr.Invested[$last] - $sr.Invested[$i0]) + ($sr.Dividends[$last] - $sr.Dividends[$i0])
        $tiles = @(Get-AnalysisKpiTiles -Value ([double]$sr.Value[$last]) -Invested ([double]$sr.Invested[$last]) -Dividends ([double]$sr.Dividends[$last]) -Xirr ([double]$m.TotalXirr) -Base $base -WindowResult ([double]$win) -RangeLabel (Get-RangeLabel ([string]$script:Config.AnalysisRange)) -XirrNote ([string]$m.XirrNote))
        $tiles = @($tiles) + @(Get-AnalysisMoreTiles -Model $m -Base $base)
        $tiles = @(Protect-KpiTiles $tiles $priv)
        $rows = @(foreach ($t in $tiles) { ,@((Tr-Status (Tr ([string]$t.Label))), [string]$t.Text, (Tr-Status ([string]$t.Sub))) })
        & $sec "Kennzahlen" @((Tr "Kennzahl"), (Tr "Wert"), "") $rows ($warn -join "  |  ")

        $lines = @(
            @{ Name = (Tr "Depotwert"); Values = $sr.Value; Color = "#0969da"; Dashed = $false }
            @{ Name = (Tr "Netto investiert"); Values = $sr.Invested; Color = "#656d76"; Dashed = $true }
        )
        if ($null -ne $sr.Bench -and @($sr.Bench | Where-Object { $_ -gt 0 }).Count -gt 10) { $lines += @{ Name = [string]$script:Config.AnalysisBenchmark; Values = $sr.Bench; Color = "#bf8700"; Dashed = $false } }
        $svg = ConvertTo-SvgLineChart -Dates ([string[]]$sr.Dates) -Lines $lines -HideValues:$priv
        & $sec "Wertentwicklung" @() @() ((Tr "Werte in {0}") -f $base) $svg
    } elseif ($warn.Count -gt 0) { & $sec "Hinweise" @() @() ($warn -join "  |  ") }

    & $fromGrid "Rendite je Position" $ac.RetGrid
    # only when there is something to say: a position in a foreign currency
    if ($null -ne $ac.FxGrid) {
        Update-AnalysisFxEffect
        if (@($ac.FxGrid.Rows | Where-Object { $_.Cells["Cur"].Value -and [string]$_.Cells["Cur"].Value -ne $base }).Count -gt 0) {
            & $fromGrid "Währungseffekt" $ac.FxGrid ([string]$ac.RetNote.Text)
        }
        Update-AnalysisReturnsView
    }

    $keepDim = [string]$ac.Dim
    try {
        foreach ($dim in @(@("Position", "Aufteilung nach Position"), @("Currency", "Aufteilung nach Währung"), @("Sector", "Aufteilung nach Sektor"), @("Country", "Aufteilung nach Land"))) {
            $ac.Dim = $dim[0]
            $groups = @(Get-AllocationBreakdown -Items @(Get-AllocationItems))
            if ($groups.Count -eq 0) { continue }
            $rows = @(foreach ($grp in $groups) { ,@((Tr ([string]$grp.Key)), (Protect-Amount ("{0:N2} {1}" -f $grp.Value, $base) $priv), ("{0:N1} %" -f $grp.Pct)) })
            & $sec $dim[1] @((Tr "Gruppe"), (Tr "Wert"), (Tr "Anteil")) $rows
        }
    } finally { $ac.Dim = $keepDim }

    # the months page may be switched to benchmark or gap: the report always shows the depot
    $keepMode = $ac.MonShow.SelectedIndex
    try {
        $ac.MonShow.SelectedIndex = 0
        & $fromGrid "Rendite je Monat (zeitgewichtet)" $ac.MonGrid ([string]$ac.MonInfo.Text)
    } finally { $ac.MonShow.SelectedIndex = $keepMode }
    # the report always lists every year, newest first
    if ($null -ne $ac.TrGrid) {
        $keepY = $ac.TrYear.SelectedIndex; $keepS = $ac.TrSort.SelectedIndex
        try {
            $ac.TrYear.SelectedIndex = 0; $ac.TrSort.SelectedIndex = 0; Update-AnalysisTrades
            & $fromGrid "Abgeschlossene Trades" $ac.TrGrid ((Hide-TradeInfo $ac.TrInfo.Text) -replace "\r?\n", "  |  ")
        } finally { $ac.TrYear.SelectedIndex = $keepY; $ac.TrSort.SelectedIndex = $keepS; Update-AnalysisTrades }
    }
    & $fromGrid "Risiko" $ac.RiskGrid ([string]$ac.RiskRange.Text)
    & $fromGrid "Beitrag je Position" $ac.CGrid
    Update-AnalysisIncome
    & $fromGrid "Erhaltene Dividenden" $ac.IGrid
    & $fromGrid "Erwartete Dividenden" $ac.DivGrid
}

function Export-AnalysisReport {
    # v12.0: the whole analysis as one self-contained HTML file
    param([string]$Path = "")
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.Model) { Set-TransientStatus (Tr "Die Analyse lädt noch - bitte kurz warten.") 4; return "" }
    $title = "{0} - {1}" -f (Tr "Depotbericht"), (Get-DepotName ([string]$script:Config.ActiveDepot))
    if (-not $Path) {
        $sfd = New-Object System.Windows.Forms.SaveFileDialog
        $sfd.Filter = (Tr "HTML-Bericht (*.html)") + "|*.html"
        $sfd.FileName = "{0}_{1}.html" -f (($title -replace '[^\w\-]+', '_').Trim('_')), (Get-Date -Format "yyyyMMdd")
        if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $Path = $sfd.FileName }
        $sfd.Dispose()
        if (-not $Path) { return "" }
    }
    try {
        $sections = @(Get-AnalysisReportSections)
        $foot = "{0} {1} - {2}{3}" -f $script:AppTitle, (Get-Date -Format "dd.MM.yyyy HH:mm"), (Tr "keine Anlageberatung"), $(if ([bool]$script:Config.PrivacyMode) { " - " + (Tr "Privat-Modus: Beträge ausgeblendet") } else { "" })
        [IO.File]::WriteAllText($Path, (ConvertTo-HtmlReport -Title $title -Sections $sections -Footer $foot), (New-Object System.Text.UTF8Encoding($false)))
        Write-WidgetLog "Full report exported: $Path"
        Set-TransientStatus ((Tr "Exportiert:") + " " + [IO.Path]::GetFileName($Path)) 4
        return $Path
    } catch {
        Write-WidgetLog "Full report: $($_.Exception.Message)" "WARN"
        Show-InfoBox -Text ((Tr "Export fehlgeschlagen:") + " " + $_.Exception.Message) -Title "Export"
        return ""
    }
}

function Update-AnalysisMonths {
    # v11.8: returns per month and year (always the whole history, independent of the range buttons)
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.MonGrid) { return }
    $g = $ac.MonGrid
    $g.Rows.Clear()
    $sr = if ($null -ne $ac.Model) { $ac.Model.Series } else { $null }
    if ($null -eq $sr -or @($sr.Dates).Count -lt 2) {
        $ac.MonInfo.Text = Tr "Zu wenig Verlauf - erst ein paar Wochen Buchungen / Kurse"
        return
    }
    $dates = [string[]]$sr.Dates
    $mine = @(Get-MonthlyReturns -Dates $dates -Value $sr.Value -Invested $sr.Invested -Dividends $sr.Dividends)
    $hasB = ($null -ne $sr.Bench -and @($sr.Bench | Where-Object { $_ -gt 0 }).Count -gt 10)
    $bench = if ($hasB) { @(Get-MonthlyReturns -Dates $dates -Value $sr.Bench -Invested $sr.Invested) } else { @() }
    $mode = [int]$ac.MonShow.SelectedIndex
    $shown = $mine
    if ($mode -eq 1) { $shown = $bench }
    elseif ($mode -eq 2) {
        $bk = @{}
        foreach ($b in $bench) { $bk[$b.Key] = [double]$b.Pct }
        $shown = @($mine | Where-Object { $bk.ContainsKey($_.Key) } | ForEach-Object { [PSCustomObject]@{ Key = $_.Key; Year = $_.Year; Month = $_.Month; Pct = $_.Pct - $bk[$_.Key]; Days = $_.Days } })
    }
    if ($mode -ne 0 -and -not $hasB) { $ac.MonInfo.Text = Tr "Keine Benchmark-Daten - oben ein Symbol eintragen."; return }
    $st = Get-MonthStats -Returns $shown
    if ($null -eq $st) { $ac.MonInfo.Text = Tr "Zu wenig Verlauf - erst ein paar Wochen Buchungen / Kurse"; return }
    $lbl = { param($r) "{0:00}.{1} {2:+0.0;-0.0}%" -f $r.Month, $r.Year, $r.Pct }
    $sumText = "Positive Monate: {0} von {1}   |   Schnitt {2:+0.0;-0.0}%   |   Bester {3}   |   Schwächster {4}"
    if ($mode -eq 2) {
        # the gap is a difference of two returns: percentage points, not percent
        $sumText = "Vor der Benchmark: {0} von {1} Monaten   |   Schnitt {2:+0.0;-0.0} Punkte   |   Bester {3}   |   Schwächster {4}"
        $lbl = { param($r) (Tr "{0:00}.{1} {2:+0.0;-0.0} Punkte") -f $r.Month, $r.Year, $r.Pct }
    }
    $ac.MonInfo.Text = (Tr $sumText) -f $st.Positive, $st.Count, $st.Average, (& $lbl $st.Best), (& $lbl $st.Worst)

    # a yearly difference is the difference of the two yearly returns, not a chain of monthly differences
    $table = @(Get-MonthTable -Returns $shown)
    if ($mode -eq 2) {
        $common = @{}
        foreach ($r in $shown) { $common[$r.Key] = $true }
        $a = @{}; foreach ($t in @(Get-MonthTable -Returns @($mine | Where-Object { $common.ContainsKey($_.Key) }))) { $a[$t.Year] = $t.Total }
        $b = @{}; foreach ($t in @(Get-MonthTable -Returns @($bench | Where-Object { $common.ContainsKey($_.Key) }))) { $b[$t.Year] = $t.Total }
        foreach ($t in $table) { $t.Total = $a[$t.Year] - $b[$t.Year] }
    }
    $fmt = if ($mode -eq 2) { "{0:+0.0;-0.0;0.0}" } else { "{0:+0.0;-0.0;0.0}%" }
    $paint = {
        param($cell, [double]$v, [double]$full)
        $col = if ($v -ge 0) { $script:colGreen } else { $script:colRed }
        $t = [math]::Min(1.0, [math]::Abs($v) / $full) * 0.38
        $back = Get-MixColor -A $col -B $script:Pal.Card -T $t
        $cell.Style.BackColor = $back
        $cell.Style.SelectionBackColor = $back
    }
    foreach ($t in $table) {
        $i = $g.Rows.Add()
        $g.Rows[$i].Cells["Year"].Value = [string]$t.Year
        for ($m = 0; $m -lt 12; $m++) {
            $v = [double]$t.Months[$m]
            if ([double]::IsNaN($v)) { continue }
            $cell = $g.Rows[$i].Cells["M$($m + 1)"]
            $cell.Value = $fmt -f $v
            & $paint $cell $v 8.0
        }
        $g.Rows[$i].Cells["Total"].Value = $fmt -f $t.Total
        & $paint $g.Rows[$i].Cells["Total"] ([double]$t.Total) 25.0
    }
    $g.ClearSelection()
}

function Hide-TradeInfo {
    # the summary above the trades table, safe for the report in privacy mode
    param([string]$Text)
    if (-not [bool]$script:Config.PrivacyMode) { return $Text }
    return (Hide-AmountsInText $Text)
}

function Update-AnalysisTrades {
    # v12.4: every sale of all years with statistics (independent of the range buttons)
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.TrGrid -or $null -eq $ac.Model) { return }
    $g = $ac.TrGrid
    $g.Rows.Clear()
    $base = [string]$ac.Model.Base
    $fb = @{}
    foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
    $all = @(Get-ClosedTrades -Transactions $script:Transactions.ToArray() -Base $base -History (Get-FxHistoryMap) -FallbackFromEur $fb -Splits (Get-SplitMap))
    $years = @($all | ForEach-Object { ([string]$_.Date).Substring(0, 4) } | Sort-Object -Unique -Descending)
    $want = if ($ac.TrYear.SelectedIndex -gt 0) { [string]$ac.TrYear.SelectedItem } else { "" }
    if (($ac.TrYear.Items.Count - 1) -ne $years.Count) {
        $ac.TrYear.Items.Clear()
        [void]$ac.TrYear.Items.Add((Tr "Alle Jahre"))
        foreach ($y in $years) { [void]$ac.TrYear.Items.Add($y) }
        $ac.TrYear.SelectedIndex = [math]::Max(0, $ac.TrYear.Items.IndexOf($want))
        $want = if ($ac.TrYear.SelectedIndex -gt 0) { [string]$ac.TrYear.SelectedItem } else { "" }
    }
    $rows = @($all | Where-Object { -not $want -or ([string]$_.Date).StartsWith($want) })
    if ($rows.Count -eq 0) { $ac.TrInfo.Text = Tr "Noch keine Verkäufe gebucht. Hier erscheint jeder Verkauf mit Ergebnis und Haltedauer."; return }
    $rows = @(switch ([int]$ac.TrSort.SelectedIndex) {
        1       { $rows | Sort-Object -Property @{ Expression = { [double]$_.Result }; Descending = $true } }
        2       { $rows | Sort-Object -Property @{ Expression = { [double]$_.Result } } }
        3       { $rows | Sort-Object -Property @{ Expression = { [int]$_.HeldDays }; Descending = $true } }
        default { $rows | Sort-Object -Property @{ Expression = { [string]$_.Date }; Descending = $true }, @{ Expression = { [string]$_.Ticker } } }
    })
    foreach ($r in $rows) {
        # today's price against the sale price, both in the trade currency
        $since = ""
        $now = [double]::NaN; $nowCur = ""
        $q = $script:QuoteStore[$r.Ticker]
        if ($null -ne $q -and [double]$q.Price -gt 0) { $now = [double]$q.Price; $nowCur = Get-NormalizedCurrencyCode ([string]$q.Currency) }
        else {
            $h = $script:AnaHist[$r.Ticker]
            if ($null -ne $h -and $null -ne $h.Hist -and $h.Hist.Closes.Count -gt 0) { $now = [double]$h.Hist.Closes[$h.Hist.Closes.Count - 1]; $nowCur = [string]$h.Hist.Currency }
        }
        if (-not [double]::IsNaN($now) -and $nowCur -eq $r.Currency -and [double]$r.SalePrice -gt 0) { $since = "{0:+0.0;-0.0;0.0} %" -f (($now / [double]$r.SalePrice - 1.0) * 100.0) }
        $mark = if ($r.Approx) { "~" } else { "" }
        $i = $g.Rows.Add((Format-IsoDateDe $r.Date), $r.Ticker, ("{0:N4}" -f [double]$r.Shares),
            $(if ($r.FirstBuy) { Format-IsoDateDe $r.FirstBuy } else { "" }), $(if ([int]$r.HeldDays -ge 0) { [string][int]$r.HeldDays } else { "" }),
            ("{0:N2} {1}" -f ([double]$r.Amount / [double]$r.Shares), $r.Currency), ($mark + ("{0:N2}" -f [double]$r.Proceeds)), ($mark + ("{0:N2}" -f [double]$r.Cost)),
            ($mark + ("{0:+0.00;-0.00;0.00}" -f [double]$r.Result)), $(if ([double]::IsNaN($r.Pct)) { "" } else { "{0:+0.0;-0.0;0.0} %" -f [double]$r.Pct }), $since)
        $col = if ([double]$r.Result -ge 0) { $script:colGreen } else { $script:colRed }
        $g.Rows[$i].Cells["Result"].Style.ForeColor = $col
        $g.Rows[$i].Cells["Pct"].Style.ForeColor = $col
    }
    $g.ClearSelection()
    $st = Get-TradeStats -Trades $rows
    $priv = [bool]$script:Config.PrivacyMode
    $money = { param([double]$v) if ([double]::IsNaN($v)) { "-" } else { Protect-Amount ("{0:+#,0.00;-#,0.00;0.00} {1}" -f $v, $base) $priv } }
    $days = { param([double]$v) if ([double]::IsNaN($v)) { "-" } else { "{0:N0}" -f $v } }
    $pf = if ([double]::IsNaN($st.ProfitFactor)) { "-" } else { "{0:N2}" -f $st.ProfitFactor }
    $one = { param($r) "{0} {1} ({2})" -f $r.Ticker, $(if ([double]::IsNaN($r.Pct)) { "" } else { "{0:+0.0;-0.0;0.0} %" -f [double]$r.Pct }), (Format-IsoDateDe $r.Date) }
    $lines = @(
        ((Tr "Verkäufe: {0}   |   Trefferquote {1:N0} % ({2} mit Gewinn, {3} mit Verlust)   |   Summe {4}") -f $st.Count, $st.WinRate, $st.Wins, $st.Losses, (& $money $st.Net)),
        ((Tr "Ø Gewinn {0}   |   Ø Verlust {1}   |   Profitfaktor {2}   |   Ø Haltedauer: Gewinner {3} Tage, Verlierer {4} Tage") -f (& $money $st.AvgWin), (& $money $st.AvgLoss), $pf, (& $days $st.DaysWin), (& $days $st.DaysLoss)),
        ((Tr "Bester: {0}   |   Schwächster: {1}") -f (& $one $st.Best), (& $one $st.Worst))
    )
    $ac.TrInfo.Text = $lines -join "`r`n"
}

function Update-AnalysisRisk {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.RiskGrid) { return }
    $g = $ac.RiskGrid
    $g.Rows.Clear()
    $sr = if ($null -ne $ac.Model) { $ac.Model.Series } else { $null }
    if ($null -eq $sr -or @($sr.Dates).Count -lt 10) {
        [void]$g.Rows.Add((Tr "Zu wenig Verlauf - erst ein paar Wochen Buchungen / Kurse"), "", "")
        $ac.CorrGrid.Columns.Clear()
        return
    }
    $dates = [string[]]$sr.Dates
    $st = Get-SeriesWindowStart -Dates $dates -Range ([string]$script:Config.AnalysisRange)
    $sub = { param($a) if ($null -eq $a) { return $null }; $arr = @($a); return [double[]]@($arr[$st..($arr.Count - 1)]) }
    $v = & $sub $sr.Value; $inv = & $sub $sr.Invested; $dv = & $sub $sr.Dividends; $bn = & $sub $sr.Bench
    $dd = [string[]]@($dates[$st..($dates.Count - 1)])
    $ppy = Get-PeriodsPerYear -Dates $dd
    $rf = [double]$script:Config.RiskFreePct
    $rP = [double[]]@(Get-FlowAdjustedReturns -Value $v -Invested $inv -Dividends $dv)
    $sP = Get-ReturnStats -Returns $rP -PeriodsPerYear $ppy -RiskFreePct $rf
    $hasB = ($null -ne $bn -and @($bn | Where-Object { $_ -gt 0 }).Count -gt 10)
    $rB = if ($hasB) { [double[]]@(Get-FlowAdjustedReturns -Value $bn -Invested $inv) } else { [double[]]@() }
    $sB = if ($hasB) { Get-ReturnStats -Returns $rB -PeriodsPerYear $ppy -RiskFreePct $rf } else { $null }
    $ac.RiskRange.Text = "{0} {1} - {2} ({3} {4}), Benchmark {5}" -f (Tr "Zeitraum"), $dd[0], $dd[$dd.Count - 1], $rP.Count, (Tr "Werte"), $(if ($hasB) { [string]$script:Config.AnalysisBenchmark } else { "-" })
    $fmtP = { param($x, [string]$f = "{0:+0.00;-0.00}%") if ($null -eq $x -or [double]::IsNaN([double]$x)) { "-" } else { $f -f [double]$x } }
    # v15.1: yearly values from a few days (e.g. -31 % p.a. from 10 days) mislead -> "zu kurz" under 3 months
    $short = Test-ShortHistory -From $dd[0] -To $dd[$dd.Count - 1]
    $fmtA = { param($x, [string]$f = "{0:+0.00;-0.00}%") if ($short) { Tr "zu kurz" } else { & $fmtP $x $f } }
    if ($short) { $ac.RiskRange.Text += "  ·  " + (Tr "Noch zu wenig Verlauf für Jahreswerte (unter 3 Monaten): diese Zeilen sind ausgeblendet.") }
    $dateAt = { param([int]$i) if ($i -ge 0 -and ($i + 1) -lt $dd.Count) { $dd[$i + 1] } else { "" } }
    $add = {
        param([string]$K, [string]$A, [string]$B, $ColorA = $null)
        $i = $g.Rows.Add((Tr $K), $A, $B)
        if ($null -ne $ColorA) { $g.Rows[$i].Cells["Depot"].Style.ForeColor = $ColorA }
    }
    & $add "Rendite p.a. (zeitgewichtet)" (& $fmtA $sP.AnnReturn) $(if ($hasB) { & $fmtA $sB.AnnReturn } else { "-" }) $(if ($short) { $script:Pal.Muted } else { Get-SignColor ([double]$sP.AnnReturn) })
    & $add "Rendite im Zeitraum" (& $fmtP $sP.Total) $(if ($hasB) { & $fmtP $sB.Total } else { "-" })
    & $add "Volatilität p.a." (& $fmtA $sP.Vol "{0:0.00}%") $(if ($hasB) { & $fmtA $sB.Vol "{0:0.00}%" } else { "-" })
    & $add "Sharpe" (& $fmtA $sP.Sharpe "{0:0.00}") $(if ($hasB) { & $fmtA $sB.Sharpe "{0:0.00}" } else { "-" })
    # v8.0: Sortino and historic Value-at-Risk
    $so = Get-SortinoRatio -Returns $rP -AnnReturn ([double]$sP.AnnReturn) -PeriodsPerYear $ppy -RiskFreePct $rf
    $soB = if ($hasB) { Get-SortinoRatio -Returns $rB -AnnReturn ([double]$sB.AnnReturn) -PeriodsPerYear $ppy -RiskFreePct $rf } else { [double]::NaN }
    & $add "Sortino" (& $fmtA $so "{0:0.00}") (& $fmtA $soB "{0:0.00}")
    $var = Get-HistoricVaR -Returns $rP -Level 95
    $varB = if ($hasB) { Get-HistoricVaR -Returns $rB -Level 95 } else { [double]::NaN }
    $varKey = if ($ppy -gt 150) { "Value-at-Risk 95% (1 Tag, historisch)" } else { "Value-at-Risk 95% (1 Zeitschritt, historisch)" }
    & $add $varKey (& $fmtP $var "{0:0.00}%") (& $fmtP $varB "{0:0.00}%")
    $g.Rows[$g.Rows.Count - 1].Cells[0].ToolTipText = Tr "In 95 von 100 Zeitschritten war der Verlust kleiner als dieser Wert (aus dem gewählten Zeitraum, keine Garantie)."
    $ddTxt = & $fmtP $sP.MaxDd "{0:0.00}%"
    if ($sP.DdTrough -ge 0) { $ddTxt += "  ({0} > {1})" -f $(if ($sP.DdPeak -ge 0) { & $dateAt $sP.DdPeak } else { $dd[0] }), (& $dateAt $sP.DdTrough) }
    & $add "Max. Drawdown" $ddTxt $(if ($hasB) { & $fmtP $sB.MaxDd "{0:0.00}%" } else { "-" }) $colRed
    if ($hasB -and [math]::Min($rP.Count, $rB.Count) -ge 3) {
        $n = [math]::Min($rP.Count, $rB.Count)
        $beta = Get-Beta -R ([double[]]@($rP[0..($n - 1)])) -B ([double[]]@($rB[0..($n - 1)]))
        $corr = Get-Correlation -A ([double[]]@($rP[0..($n - 1)])) -B ([double[]]@($rB[0..($n - 1)]))
        & $add "Beta zur Benchmark" (& $fmtP $beta "{0:0.00}") ("{0:0.00}" -f 1.0)
        & $add "Korrelation zur Benchmark" (& $fmtP $corr "{0:0.00}") ("{0:0.00}" -f 1.0)
    }
    & $add "Bester Tag" ("{0}  {1}" -f (& $fmtP $sP.Best), (& $dateAt $sP.BestIdx)) $(if ($hasB) { & $fmtP $sB.Best } else { "-" }) $colGreen
    & $add "Schlechtester Tag" ("{0}  {1}" -f (& $fmtP $sP.Worst), (& $dateAt $sP.WorstIdx)) $(if ($hasB) { & $fmtP $sB.Worst } else { "-" }) $colRed

    # correlation of the held positions, last 12 months
    $from = (Get-Date).AddYears(-1).ToString("yyyy-MM-dd")
    $by = @{}
    foreach ($r in @($ac.Model.Rows | Where-Object { $_.Shares -gt 0 } | Sort-Object Value -Descending | Select-Object -First 12)) {
        $hh = $script:AnaHist[$r.Ticker]
        if ($null -eq $hh -or $null -eq $hh.Hist) { continue }
        $by[$r.Ticker] = Get-DailyReturnsByDate -Dates ([string[]]$hh.Hist.Dates) -Closes ([double[]]$hh.Hist.Closes) -FromDate $from
    }
    $cg = $ac.CorrGrid
    $cg.Rows.Clear(); $cg.Columns.Clear()
    if ($by.Count -lt 2) { return }
    $cm = Get-CorrelationMatrix -BySym $by -MinCommon 20
    foreach ($sy in $cm.Syms) { $ci = $cg.Columns.Add($sy, $sy); $cg.Columns[$ci].DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleCenter; $cg.Columns[$ci].SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable }
    for ($i = 0; $i -lt $cm.Syms.Count; $i++) {
        $vals = @(for ($j = 0; $j -lt $cm.Syms.Count; $j++) { $x = $cm.M[$i, $j]; if ([double]::IsNaN($x)) { "-" } else { "{0:0.00}" -f $x } })
        $ri = $cg.Rows.Add([object[]]$vals)
        $cg.Rows[$ri].HeaderCell.Value = $cm.Syms[$i]
        for ($j = 0; $j -lt $cm.Syms.Count; $j++) {
            $x = $cm.M[$i, $j]
            if ($i -eq $j -or [double]::IsNaN($x)) { $cg.Rows[$ri].Cells[$j].Style.ForeColor = $script:Pal.Muted; continue }
            $tint = if ($x -ge 0) { $colRed } else { $script:Pal.Blue }
            $cg.Rows[$ri].Cells[$j].Style.BackColor = Get-BlendColor -A $tint -B $script:Pal.Card -T ([math]::Min(0.6, [math]::Abs($x) * 0.6))
            $cnts = $cm.Counts
            $nCommon = $cnts[$i, $j]
            $cg.Rows[$ri].Cells[$j].ToolTipText = "{0} / {1}: {2:0.00} ({3} {4})" -f $cm.Syms[$i], $cm.Syms[$j], $x, $nCommon, (Tr "gemeinsame Tage")
        }
    }
    $cg.RowHeadersDefaultCellStyle.BackColor = $script:Pal.Input
    $cg.RowHeadersDefaultCellStyle.ForeColor = $script:Pal.Accent
    # v15.1: fixed column width (2 tickers no longer stretch over the page), no selection arrow
    foreach ($col in $cg.Columns) { $col.Width = S 96 }
    $cg.RowHeadersDefaultCellStyle.SelectionBackColor = $script:Pal.Input
    $cg.RowHeadersDefaultCellStyle.SelectionForeColor = $script:Pal.Accent
    $cg.CurrentCell = $null
    $cg.ClearSelection()
}

function Update-AnalysisTarget {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.TGrid) { return }
    $g = $ac.TGrid
    if ($g.IsCurrentCellInEditMode) { return }
    $g.Rows.Clear()
    if ($null -eq $ac.Model) { return }
    $base = [string]$ac.Model.Base
    $tw = Get-TargetWeights
    $pos = @()
    foreach ($r in @($ac.Model.Rows | Where-Object { $_.Shares -gt 0 -and $_.Value -gt 0 } | Sort-Object Value -Descending)) {
        $pos += [PSCustomObject]@{ Sym = $r.Ticker; Value = [double]$r.Value; Price = [double]$r.Value / [double]$r.Shares }
    }
    $money = [math]::Max(0.0, (Parse-DecimalInput ([string]$ac.TMoney.Text)))
    $ci = Get-CashInfo -Currency $base
    $ac.TCash.Enabled = ($null -ne $ci)
    if ($null -ne $ci -and $ac.TCash.Checked -and $ci.Display -gt 0) { $money += $ci.Display }
    $plan = Get-RebalancePlan -Positions $pos -Targets $tw -Money $money -BuyOnly ([bool]$ac.TBuyOnly.Checked)
    $sumAll = 0.0; foreach ($x in $pos) { $sumAll += $x.Value }
    $priv = [bool]$script:Config.PrivacyMode
    foreach ($x in $pos) {
        $pr = @($plan.Rows | Where-Object { $_.Sym -eq $x.Sym })[0]
        $ist = if ($sumAll -gt 0) { $x.Value / $sumAll * 100.0 } else { 0.0 }
        if ($null -eq $pr) {
            $i = $g.Rows.Add($x.Sym, (Protect-Amount ("{0:N2}" -f $x.Value) $priv), ("{0:N1}%" -f $ist), "", "", "", "", "")
            $g.Rows[$i].DefaultCellStyle.ForeColor = $script:Pal.Muted
            $g.Rows[$i].Cells["Ziel"].Style.ForeColor = $script:Pal.Accent
            continue
        }
        # share of all positions after the trades
        $totAfter = $sumAll + $plan.Invest
        $after = if ($totAfter -gt 0) { $pr.After / $totAfter * 100.0 } else { 0.0 }
        $tradeTxt = if ([math]::Abs($pr.Trade) -lt 0.005) { "-" } else { "{0}{1:N2} {2}" -f $(if ($pr.Trade -gt 0) { (Tr "Kauf") + " " } else { (Tr "Verkauf") + " " }), [math]::Abs($pr.Trade), $base }
        $shTxt = if ([math]::Abs($pr.Shares) -lt 0.0001) { "-" } else { "{0:N2}" -f [math]::Abs($pr.Shares) }
        $i = $g.Rows.Add($x.Sym, (Protect-Amount ("{0:N2}" -f $x.Value) $priv), ("{0:N1}%" -f $ist), ("{0:0.##}" -f $pr.Target), ("{0:+0.0;-0.0;0.0} %-Pkt." -f $pr.Drift), $tradeTxt, $shTxt, ("{0:N1}%" -f $after))
        $g.Rows[$i].Cells["Abweichung"].Style.ForeColor = if ([math]::Abs($pr.Drift) -ge 5) { $script:Pal.Warn } else { $script:Pal.Muted }
        if ($pr.Trade -gt 0.005) { $g.Rows[$i].Cells["KaufVerkauf"].Style.ForeColor = $colGreen } elseif ($pr.Trade -lt -0.005) { $g.Rows[$i].Cells["KaufVerkauf"].Style.ForeColor = $colRed }
    }
    $p = $script:Pal
    if (@($plan.Rows).Count -eq 0) {
        $ac.TSum.Text = Tr "Noch keine Ziele: in der Spalte 'Ziel %' Anteile eintragen (Enter) oder 'Gleich verteilen'. Positionen ohne Ziel bleiben unverändert."
        $ac.TSum.ForeColor = $p.Muted
        return
    }
    $warn = if ([math]::Abs($plan.TargetSum - 100) -gt 0.05) { "  " + ("Achtung: Ziele ergeben {0:0.#} % - der Rest bleibt Geld." -f $plan.TargetSum) } else { "" }
    $ac.TSum.Text = "{0}: {1:N2} {2} | {3}: {4:N2} {2} | {5}: {6:N2} {2}{7}`r`n{8}" -f (Tr "Basis (Positionen mit Ziel + Geld)"), $plan.Base, $base, (Tr "netto investiert"), $plan.Invest, (Tr "übrig"), $plan.Left, $warn, (Tr "Vorschlag ohne Gebühren und Steuern, Stückzahlen gerundet auf 2 Stellen. Keine Anlageberatung.")
    if ($priv) { $ac.TSum.Text = Tr "Privat-Modus: Beträge ausgeblendet (F9)." }
    $ac.TSum.ForeColor = if ($warn) { $script:Pal.Warn } else { $p.Text }
}

function Update-AnalysisHeat {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.Heat) { return }
    foreach ($k in $ac.HeatBtns.Keys) {
        $bt = $ac.HeatBtns[$k]
        if ($k -eq $ac.HeatMode) { Style-FlatButton -Btn $bt -BgColor $script:Pal.Accent -FgColor $script:Pal.OnAccent -BorderColor $script:Pal.Accent }
        else { Style-FlatButton -Btn $bt -BgColor $script:Pal.Card -FgColor $script:Pal.Text -BorderColor $script:Pal.Border }
    }
    $ac.Heat.Invalidate()
}

function Draw-Heatmap {
    param([System.Drawing.Graphics]$g, [int]$W, [int]$H)
    $ac = $script:AnaCtl
    if ($null -eq $ac) { return }
    $items = @()
    if ($ac.HeatMode -eq "Watch") {
        foreach ($s in @($script:Config.Watchlist)) { $items += [PSCustomObject]@{ Sym = ([string]$s).ToUpper(); Value = 1.0 } }
    } else {
        foreach ($k in @($script:Portfolio.Keys)) {
            $pf = $script:Portfolio[$k]; $q = $script:QuoteStore[([string]$k).ToUpper()]
            if ($null -eq $q -or [double]$pf.Shares -le 0) { continue }
            $items += [PSCustomObject]@{ Sym = ([string]$k).ToUpper(); Value = [double]$pf.Shares * (Convert-CurrencyValue -Amount ([double]$q.Price) -FromCurrency ([string]$q.Currency) -ToCurrency ([string]$script:Config.Currency)) }
        }
    }
    $g.Clear($script:Pal.BodyBg)
    $ac.HeatRects = @()
    if ($items.Count -eq 0) {
        $br0 = New-Object System.Drawing.SolidBrush($script:Pal.Muted)
        $g.DrawString((Tr "Keine Positionen mit aktuellem Kurs."), $fontUi, $br0, 10, 10); $br0.Dispose()
        return
    }
    $tot = 0.0; foreach ($it in $items) { $tot += $it.Value }
    $rects = Get-TreemapRects -Values ([double[]]@($items | ForEach-Object { $_.Value })) -X 0 -Y 0 -W $W -H $H
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::None
    $fmt = New-Object System.Drawing.StringFormat
    $fmt.Alignment = [System.Drawing.StringAlignment]::Center; $fmt.LineAlignment = [System.Drawing.StringAlignment]::Center
    $txtBr = New-Object System.Drawing.SolidBrush($script:Pal.Text)
    $pen = New-Object System.Drawing.Pen($script:Pal.BodyBg, [float](S 2))
    $list = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $items.Count; $i++) {
        $r = $rects[$i]
        if ($r[2] -lt 1 -or $r[3] -lt 1) { continue }
        $sym = $items[$i].Sym
        $q = $script:QuoteStore[$sym]
        $pct = if ($null -ne $q -and -not [bool]$q.FromCache) { [double]$q.ChangePct } else { [double]::NaN }
        $base = if ([double]::IsNaN($pct)) { $script:Pal.Card } elseif ($pct -ge 0) { $colGreen } else { $colRed }
        $t = if ([double]::IsNaN($pct)) { 0.0 } else { 0.25 + [math]::Min(0.65, [math]::Abs($pct) / 3.0 * 0.65) }
        $col = Get-BlendColor -A $base -B $script:Pal.Card -T $t
        $br = New-Object System.Drawing.SolidBrush($col)
        $rf = New-Object System.Drawing.RectangleF([float]$r[0], [float]$r[1], [float]$r[2], [float]$r[3])
        # V7.0: rounded tiles with a small gap (the text below is drawn without smoothing as before)
        $ri = New-Object System.Drawing.RectangleF(([float]$r[0] + 1), ([float]$r[1] + 1), ([float]$r[2] - 2), ([float]$r[3] - 2))
        Fill-RoundedRect -g $g -Brush $br -Rect $ri -Radius ([float]$(if ($script:UiSpec.Fresh) { S 6 } else { S 2 }))
        $br.Dispose()
        $lines = @($sym)
        if (-not [double]::IsNaN($pct)) { $lines += ("{0:+0.00;-0.00}%" -f $pct) }
        if ($ac.HeatMode -ne "Watch" -and $tot -gt 0) { $lines += ("{0:N1}% {1}" -f ($items[$i].Value / $tot * 100.0), (Tr "Anteil")) }
        $txt = ($lines -join "`n")
        $sz = $g.MeasureString($txt, $fontUiBold)
        if ($sz.Width -le $r[2] - 4 -and $sz.Height -le $r[3] - 4) { $g.DrawString($txt, $fontUiBold, $txtBr, $rf, $fmt) }
        elseif ($g.MeasureString($sym, $fontUi).Width -le $r[2] - 2 -and $r[3] -ge 14) { $g.DrawString($sym, $fontUi, $txtBr, $rf, $fmt) }
        $list.Add([PSCustomObject]@{ Sym = $sym; R = $r })
    }
    $ac.HeatRects = $list.ToArray()
    $txtBr.Dispose(); $pen.Dispose(); $fmt.Dispose()
    # V7.0: colour scale legend (day change -3 % ... +3 %) at the bottom right
    try {
        $lw = S 120; $lh = S 8
        $lx = $W - $lw - (S 10); $ly = $H - $lh - (S 18)
        if ($lx -gt 0 -and $ly -gt 0) {
            $half = [int]($lw / 2)
            for ($k = 0; $k -lt $lw; $k++) {
                $fr = ($k - $half) / [double]$half
                $bc = if ($fr -ge 0) { $colGreen } else { $colRed }
                $cc = Get-BlendColor -A $bc -B $script:Pal.Card -T (0.25 + 0.65 * [math]::Min(1.0, [math]::Abs($fr)))
                $lb = New-Object System.Drawing.SolidBrush($cc)
                $g.FillRectangle($lb, ($lx + $k), $ly, 1, $lh); $lb.Dispose()
            }
            $mb = New-Object System.Drawing.SolidBrush($script:Pal.Muted)
            $g.DrawString("-3 %", $fontAxis, $mb, [float]$lx, [float]($ly + $lh + 1))
            $g.DrawString("+3 %", $fontAxis, $mb, [float]($lx + $lw - (S 24)), [float]($ly + $lh + 1))
            $mb.Dispose()
        }
    } catch { }
}

# ---- v5.1: Analyse pages "Beitrag" (attribution, dividends, scenario) and "Vergleich" (indices, rolling, sectors) ----
function Get-CompareSymbols {
    $raw = [string]$script:Config.AnalysisCompare
    return @($raw -split '[,;\s]+' | Where-Object { $_ } | ForEach-Object { $_.Trim().ToUpper() } | Select-Object -Unique -First 6)
}

function Set-AnalysisRange {
    param([string]$Range)
    $ac = $script:AnaCtl
    if ($null -eq $ac) { return }
    $script:Config.AnalysisRange = $Range
    Save-JsonState -Path $script:ConfigPath -Data $script:Config
    & $ac.StyleRange
    Update-AnalysisPerf
    Update-AnalysisRisk
    Update-AnalysisContrib
    Update-AnalysisBench
}

function Get-PositionBeta {
    # beta of a ticker vs. the benchmark (daily returns, last 12 months);
    # falls back to Yahoo's beta. Returns @{ Beta; Source }
    param([string]$Sym)
    $bs = [string]$script:Config.AnalysisBenchmark
    $h = $script:AnaHist[$Sym]; $hb = $script:AnaHist[$bs]
    if ($bs -and $null -ne $h -and $null -ne $hb) {
        $from = (Get-Date).AddYears(-1).ToString("yyyy-MM-dd")
        $ra = Get-DailyReturnsByDate -Dates ([string[]]$h.Hist.Dates) -Closes ([double[]]$h.Hist.Closes) -FromDate $from
        $rb = Get-DailyReturnsByDate -Dates ([string[]]$hb.Hist.Dates) -Closes ([double[]]$hb.Hist.Closes) -FromDate $from
        $a = New-Object System.Collections.Generic.List[double]; $b = New-Object System.Collections.Generic.List[double]
        foreach ($d in $ra.Keys) { if ($rb.ContainsKey($d)) { $a.Add([double]$ra[$d]); $b.Add([double]$rb[$d]) } }
        if ($a.Count -ge 60) { return [PSCustomObject]@{ Beta = (Get-Beta -R $a.ToArray() -B $b.ToArray()); Source = $bs } }
    }
    $ev = $script:Events[$Sym]
    if ($null -ne $ev -and $null -ne $ev.Fund -and $null -ne $ev.Fund.Beta) { return [PSCustomObject]@{ Beta = [double]$ev.Fund.Beta; Source = "Yahoo" } }
    return [PSCustomObject]@{ Beta = [double]::NaN; Source = "" }
}

function Update-AnalysisContrib {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.CGrid) { return }
    $g = $ac.CGrid
    $g.Rows.Clear()
    $priv = [bool]$script:Config.PrivacyMode
    $m = $ac.Model
    $sr = if ($null -ne $m) { $m.Series } else { $null }
    $base = if ($null -ne $m) { [string]$m.Base } else { Get-AnalysisBase }
    $money = { param([double]$v) if ($priv) { (Protect-Amount "0" $true) } else { "{0:N2}" -f $v } }
    if ($null -eq $sr -or $null -eq $sr.BySym -or @($sr.Dates).Count -lt 2) {
        [void]$g.Rows.Add((Tr "Noch kein Verlauf - Kurse werden geladen oder es fehlen Buchungen"), "", "", "", "", "", "", "", "")
    } else {
        $dates = [string[]]$sr.Dates
        $st = Get-SeriesWindowStart -Dates $dates -Range ([string]$script:Config.AnalysisRange)
        $cb = Get-Contributions -BySym $sr.BySym -Start $st -End ($dates.Count - 1)
        $maxAbs = 0.0; foreach ($r in $cb.Rows) { $maxAbs = [math]::Max($maxAbs, [math]::Abs([double]$r.Contribution)) }
        foreach ($r in $cb.Rows) {
            $i = $g.Rows.Add($r.Sym, (& $money $r.Start), (& $money $r.Buys), (& $money $r.Sells), (& $money $r.Divs), (& $money $r.End), $(if ($priv) { (Protect-Amount "0" $true) } else { Format-Signed $r.Contribution }), $(if ([double]::IsNaN([double]$r.Pct)) { "-" } else { "{0:+0.0;-0.0}%" -f $r.Pct }), $(if ([double]::IsNaN([double]$r.Share)) { "-" } else { "{0:+0;-0}%" -f $r.Share }))
            $col = Get-SignColor ([double]$r.Contribution)
            $g.Rows[$i].Cells["Contrib"].Style.ForeColor = $col
            $g.Rows[$i].Cells["Pct"].Style.ForeColor = $col
            if ($maxAbs -gt 0) { $g.Rows[$i].Cells["Contrib"].Style.BackColor = Get-BlendColor -A $col -B $script:Pal.Card -T ([math]::Min(0.45, [math]::Abs([double]$r.Contribution) / $maxAbs * 0.45)) }
        }
        $i = $g.Rows.Add((Tr "Summe"), "", "", "", "", "", $(if ($priv) { (Protect-Amount "0" $true) } else { Format-Signed $cb.Total }), "", "")
        $g.Rows[$i].DefaultCellStyle.Font = $fontUiBold
        $g.Rows[$i].Cells["Contrib"].Style.ForeColor = Get-SignColor ([double]$cb.Total)
        $ac.CInfo.Text = "{0} {1} - {2} ({3}), {4} {5}. {6}" -f (Tr "Zeitraum"), $dates[$st], $dates[$dates.Count - 1], (Get-RangeLabel ([string]$script:Config.AnalysisRange)), (Tr "Beträge in"), $base, (Tr "Beitrag = Endwert + Verkäufe + Dividenden - Anfangswert - Käufe")
    }
    # dividends of the next 12 months (projection from the Dividenden page)
    if ($null -ne $ac.DivForecast) {
        $ac.CDiv.Text = "{0}: {1} {2} ({3} {4} / {5})  -  {6}" -f (Tr "Dividenden nächste 12 Monate (Prognose)"), (& $money ([double]$ac.DivForecast)), $base, (Tr "ca."), (& $money ([double]$ac.DivForecast / 12.0)), (Tr "Monat"), (Tr "Monate und Ex-Tage: Seite Dividenden")
    } else { $ac.CDiv.Text = Tr "Dividenden-Prognose wird geladen ..." }
    Update-AnalysisScenario
}

function Update-AnalysisScenario {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.SGrid) { return }
    $g = $ac.SGrid
    $g.Rows.Clear()
    $priv = [bool]$script:Config.PrivacyMode
    if ($null -eq $ac.Model) { return }
    $mkt = [double]$ac.SNum.Value
    $pos = @()
    $src = @{}
    # v5.5: market (beta) or one sector / one currency
    $kind = [string]$ac.SKind.SelectedItem
    $grpKind = if ($kind -like "Sektor:*" -or $kind -like "Sector:*") { "Sector" } elseif ($kind -like "Währung:*" -or $kind -like "Currency:*") { "Currency" } else { "" }
    $grpName = if ($grpKind) { $kind.Substring($kind.IndexOf(":") + 1).Trim() } else { "" }
    foreach ($r in @($ac.Model.Rows | Where-Object { $_.Shares -gt 0 -and $_.Value -gt 0 })) {
        if ($grpKind) {
            $prof = Get-EffectiveProfile $script:Profiles[$r.Ticker]
            $grp = if ($grpKind -eq "Sector") { [string]$prof.Sector } else { [string](Get-InstrumentCurrency $r.Ticker) }
            $pos += [PSCustomObject]@{ Sym = $r.Ticker; Value = [double]$r.Value; Group = $grp }
            $src[$r.Ticker] = $grp
        } else {
            $b = Get-PositionBeta -Sym $r.Ticker
            $pos += [PSCustomObject]@{ Sym = $r.Ticker; Value = [double]$r.Value; Beta = [double]$b.Beta }
            $src[$r.Ticker] = $b.Source
        }
    }
    $g.Columns["Beta"].HeaderText = if ($grpKind) { Tr "Betroffen" } else { "Beta" }
    $g.Columns["Src"].HeaderText = if ($grpKind -eq "Sector") { Tr "Sektor" } elseif ($grpKind) { Tr "Währung" } else { Tr "Beta aus" }
    $sc = if ($grpKind) { Get-GroupScenarioImpact -Positions $pos -Group $grpName -Pct $mkt } else { Get-ScenarioImpact -Positions $pos -MarketPct $mkt }
    foreach ($r in $sc.Rows) {
        $i = $g.Rows.Add($r.Sym, $(if ($priv) { (Protect-Amount "0" $true) } else { "{0:N2}" -f $r.Value }), ("{0:N2}" -f $r.Beta), $(if ($r.BetaAssumed) { Tr "angenommen 1,0" } else { $src[$r.Sym] }), $(if ($priv) { (Protect-Amount "0" $true) } else { Format-Signed $r.Change }), ("{0:+0.0;-0.0}%" -f ($r.Beta * $mkt)))
        $g.Rows[$i].Cells["Chg"].Style.ForeColor = Get-SignColor ([double]$r.Change)
        if ($r.BetaAssumed -or ($grpKind -and [double]$r.Beta -eq 0)) { $g.Rows[$i].Cells["Src"].Style.ForeColor = $script:Pal.Muted }
    }
    $ac.SRes.ForeColor = Get-SignColor ([double]$sc.Change)
    $why = if ($grpKind -eq "Sector") { Tr "nur Positionen dieses Sektors, ohne Cash" } elseif ($grpKind) { Tr "nur Positionen in dieser Währung (Kursänderung in der Basiswährung), ohne Cash" } else { Tr "grobe Schätzung über das Beta, ohne Cash" }
    $ac.SRes.Text = "{0} {1} {2} ({3:+0.0;-0.0}%)  -  {4}" -f (Tr "Depot ca."), $(if ($priv) { (Protect-Amount "0" $true) } else { Format-Signed $sc.Change }), [string]$ac.Model.Base, $sc.Pct, $why
}

function Update-AnalysisIncome {
    # v5.5: received dividends per month and year (calendar)
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.IGrid) { return }
    $base = Get-AnalysisBase
    $priv = [bool]$script:Config.PrivacyMode
    $items = @(foreach ($t in $script:Transactions) {
        if ([string]$t.Type -ne "Dividende") { continue }
        [PSCustomObject]@{ Date = [string]$t.Date; Amount = (Convert-CurrencyValue -Amount ([double]$t.Realized) -FromCurrency ([string]$t.Currency) -ToCurrency $base) }
    })
    $tab = Get-DividendIncomeTable -Items $items
    $g = $ac.IGrid
    $g.Rows.Clear()
    $acc = $script:Pal.Accent; $card = $script:Pal.Card
    foreach ($r in $tab.Rows) {
        $vals = @([string]$r.Year)
        foreach ($v in $r.Months) { $vals += $(if ($v -eq 0) { "" } elseif ($priv) { [string][char]0x2022 * 3 } else { "{0:N0}" -f $v }) }
        $vals += $(if ($priv) { [string][char]0x2022 * 3 } else { "{0:N2}" -f $r.Total })
        $vals += $(if ([double]::IsNaN($r.ChangePct)) { "" } else { "{0:+0;-0}%" -f $r.ChangePct })
        $i = $g.Rows.Add($vals)
        for ($mi = 0; $mi -lt 12; $mi++) {
            $v = [double]$r.Months[$mi]
            if ($v -le 0 -or $tab.Max -le 0) { continue }
            # colour scale: stronger accent = more income in that month
            $a = [math]::Min(1.0, [math]::Sqrt($v / $tab.Max))
            $mix = { param($x, $y) [int]($x + ($y - $x) * (0.15 + 0.6 * $a)) }
            $g.Rows[$i].Cells[$mi + 1].Style.BackColor = [System.Drawing.Color]::FromArgb((& $mix $card.R $acc.R), (& $mix $card.G $acc.G), (& $mix $card.B $acc.B))
            $g.Rows[$i].Cells[$mi + 1].ToolTipText = "{0:N2} {1}" -f $v, $base
        }
        if (-not [double]::IsNaN($r.ChangePct)) { $g.Rows[$i].Cells["Chg"].Style.ForeColor = Get-SignColor ([double]$r.ChangePct) }
    }
    if ($tab.Rows.Count -eq 0) { $ac.ISum.Text = Tr "Noch keine Dividenden gebucht (Transaktion 'Dividende' oder Broker-CSV-Import)."; return }
    $y0 = $tab.Rows[0]
    $ac.ISum.Text = $(if ($priv) { "{0} {1}: {2}   {3}: {4}" -f (Tr "Dividenden"), $y0.Year, ([string][char]0x2022 * 3), (Tr "seit Beginn"), ([string][char]0x2022 * 3) } else {
        "{0} {1}: {2:N2} {3} ({4:N2} {3} {5})   {6}: {7:N2} {3}" -f (Tr "Dividenden"), $y0.Year, $y0.Total, $base, $y0.MonthlyAvg, (Tr "pro Monat"), (Tr "seit Beginn"), $tab.Total })
}

function Update-ScenarioChoices {
    # sectors and currencies of the current positions
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.SKind -or $null -eq $ac.Model) { return }
    $cur = [string]$ac.SKind.SelectedItem
    $sec = New-Object System.Collections.Generic.SortedSet[string]
    $ccy = New-Object System.Collections.Generic.SortedSet[string]
    foreach ($r in @($ac.Model.Rows | Where-Object { $_.Shares -gt 0 -and $_.Value -gt 0 })) {
        $prof = Get-EffectiveProfile $script:Profiles[$r.Ticker]
        if ([string]$prof.Sector) { [void]$sec.Add([string]$prof.Sector) }
        $c0 = [string](Get-InstrumentCurrency $r.Ticker); if ($c0) { [void]$ccy.Add($c0) }
    }
    $ac.SKind.BeginUpdate()
    $ac.SKind.Items.Clear()
    [void]$ac.SKind.Items.Add((Tr "Markt (Beta)"))
    foreach ($x in $sec) { [void]$ac.SKind.Items.Add(("{0}: {1}" -f (Tr "Sektor"), $x)) }
    foreach ($x in $ccy) { if ($x -ne [string]$ac.Model.Base) { [void]$ac.SKind.Items.Add(("{0}: {1}" -f (Tr "Währung"), $x)) } }
    $ac.SKind.EndUpdate()
    $ix = $ac.SKind.Items.IndexOf($cur)
    $ac.SKind.SelectedIndex = [math]::Max(0, $ix)
}

function Update-AnalysisBench {
    $ac = $script:AnaCtl
    if ($null -eq $ac -or $null -eq $ac.BGrid) { return }
    $g = $ac.BGrid
    $g.Rows.Clear()
    $ac.BLines = @()
    $m = $ac.Model
    $sr = if ($null -ne $m) { $m.Series } else { $null }
    if ($null -eq $sr -or @($sr.Dates).Count -lt 10) {
        [void]$g.Rows.Add((Tr "Zu wenig Verlauf"), "", "", "", "", "", "", "")
        $ac.BChart.Invalidate()
    } else {
        $base = [string]$m.Base
        $dates = [string[]]$sr.Dates
        $st = Get-SeriesWindowStart -Dates $dates -Range ([string]$script:Config.AnalysisRange)
        $dd = [string[]]@($dates[$st..($dates.Count - 1)])
        $ppy = Get-PeriodsPerYear -Dates $dd
        $hist = Get-FxHistoryMap
        $fb = @{}; foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
        $colors = @($script:Pal.Accent, $script:Pal.Warn, $script:Pal.Violet, $script:Pal.Pink, $script:Pal.Cyan, $script:Pal.Lime, $script:Pal.Neutral)
        $lines = @()
        $full = Get-TwrIndex -Value ([double[]]$sr.Value) -Invested ([double[]]$sr.Invested) -Dividends ([double[]]$sr.Dividends)
        $win = Get-TwrIndex -Value ([double[]]$sr.Value) -Invested ([double[]]$sr.Invested) -Dividends ([double[]]$sr.Dividends) -Start $st
        $lines += [PSCustomObject]@{ Name = (Tr "Depot"); Full = $full; Win = [double[]]@($win[$st..($win.Count - 1)]); Color = $colors[0] }
        $ci = 1
        foreach ($cs in (Get-CompareSymbols)) {
            $h = $script:AnaHist[$cs]
            if ($null -eq $h -or $null -eq $h.Hist -or @($h.Hist.Dates).Count -lt 2) { $lines += [PSCustomObject]@{ Name = $cs; Full = $null; Win = $null; Color = $colors[$ci % $colors.Count] }; $ci++; continue }
            $cl = Get-AlignedSeries -Target $dates -Dates $h.Hist.Dates -Values $h.Hist.Closes
            $fx = Get-AlignedFxToBase -Target $dates -Currency ([string]$h.Hist.Currency) -Base $base -History $hist -FallbackFromEur $fb
            $v = New-Object double[] $dates.Count
            for ($j = 0; $j -lt $dates.Count; $j++) { $v[$j] = $cl[$j] * $fx.Factor[$j] }
            $fi = Get-TwrIndex -Value $v
            $wi = Get-TwrIndex -Value $v -Start $st
            $lines += [PSCustomObject]@{ Name = $cs; Full = $fi; Win = [double[]]@($wi[$st..($wi.Count - 1)]); Color = $colors[$ci % $colors.Count] }
            $ci++
        }
        foreach ($ln in $lines) {
            if ($null -eq $ln.Win) { [void]$g.Rows.Add($ln.Name, (Tr "keine Kurse"), "", "", "", "", "", ""); continue }
            $rets = New-Object System.Collections.Generic.List[double]
            for ($j = 1; $j -lt $ln.Win.Count; $j++) { if ($ln.Win[$j - 1] -gt 0) { $rets.Add($ln.Win[$j] / $ln.Win[$j - 1] - 1.0) } }
            $stt = Get-ReturnStats -Returns $rets.ToArray() -PeriodsPerYear $ppy -RiskFreePct ([double]$script:Config.RiskFreePct)
            $roll = Get-RollingReturns -Dates $dates -Values $ln.Full -Days 365
            $rv = @($roll.Values)
            $fmt = { param($x, [string]$f = "{0:+0.0;-0.0}%") if ($null -eq $x -or [double]::IsNaN([double]$x)) { "-" } else { $f -f [double]$x } }
            $i = $g.Rows.Add($ln.Name, (& $fmt ($ln.Win[$ln.Win.Count - 1] - 100.0)), (& $fmt $stt.AnnReturn), (& $fmt $stt.Vol "{0:0.0}%"), (& $fmt $stt.MaxDd "{0:0.0}%"),
                $(if ($rv.Count -gt 0) { & $fmt $rv[$rv.Count - 1] } else { "-" }), $(if ($rv.Count -gt 0) { & $fmt (($rv | Measure-Object -Minimum).Minimum) } else { "-" }), $(if ($rv.Count -gt 0) { & $fmt (($rv | Measure-Object -Maximum).Maximum) } else { "-" }))
            $g.Rows[$i].Cells[0].Style.ForeColor = $ln.Color
            $g.Rows[$i].Cells[1].Style.ForeColor = Get-SignColor ([double]($ln.Win[$ln.Win.Count - 1] - 100.0))
        }
        $ac.BLines = $lines
        $ac.BDates = $dd
        $ac.BInfo.Text = "{0} {1} - {2}, {3} {4} {5}" -f (Tr "Zeitraum"), $dd[0], $dd[$dd.Count - 1], (Tr "alles in"), $base, (Tr "(Indizes umgerechnet, Depot zeitgewichtet ohne Ein- / Auszahlungen)")
        $ac.BChart.Invalidate()
    }
    # sectors vs. MSCI World (iShares URTH holdings, fetched once per session)
    $sg = $ac.SecGrid
    $sg.Rows.Clear()
    if ($null -eq $script:SectorRef -and -not $script:SectorRefLoading -and -not $script:WorkerShared.CrumbFailed -and -not $script:ProfileJobRunning) {
        $script:SectorRefLoading = $true
        Start-ProfileJob -Symbols @("URTH") -Modules "topHoldings" -OnRaw {
            param($Res)
            $script:SectorRefLoading = $false
            $rr = $Res["URTH"]
            if ($null -ne $rr -and $null -ne $rr.Summary) { $sw = ConvertFrom-YahooSectorWeights -Summary $rr.Summary; if ($sw.Count -gt 0) { $script:SectorRef = $sw } }
            if ($null -ne $script:AnaCtl) { Update-AnalysisBench }
        }
    }
    $savedDim = $ac.Dim
    $ac.Dim = "Sector"
    $groups = @(Get-AllocationBreakdown -Items @(Get-AllocationItems))
    $ac.Dim = $savedDim
    foreach ($r in @(Get-SectorComparison -Groups $groups -Reference $script:SectorRef)) {
        $i = $sg.Rows.Add((Tr $r.Sector), ("{0:N1}%" -f $r.Depot), $(if ([double]::IsNaN([double]$r.Ref)) { "-" } else { "{0:N1}%" -f $r.Ref }), $(if ([double]::IsNaN([double]$r.Diff)) { "-" } else { "{0:+0.0;-0.0}" -f $r.Diff }))
        if (-not [double]::IsNaN([double]$r.Diff) -and [math]::Abs([double]$r.Diff) -ge 5) { $sg.Rows[$i].Cells[3].Style.ForeColor = $(if ($r.Diff -gt 0) { $script:Pal.Warn } else { $script:Pal.Blue }) }
    }
    if ($null -eq $script:SectorRef) { $sg.Columns[2].HeaderText = $(if ($script:SectorRefLoading) { Tr "MSCI World (lädt)" } else { Tr "MSCI World (n/v)" }) } else { $sg.Columns[2].HeaderText = "MSCI World" }
}

function Draw-BenchChart {
    param($g, [int]$W, [int]$H)
    $ac = $script:AnaCtl
    $p = $script:Pal
    $g.Clear($p.Card)
    if ($null -eq $ac -or @($ac.BLines).Count -eq 0) { return }
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $mn = [double]::MaxValue; $mx = [double]::MinValue; $n = 0
    foreach ($ln in $ac.BLines) { if ($null -eq $ln.Win) { continue }; $n = [math]::Max($n, $ln.Win.Count); foreach ($v in $ln.Win) { if (-not [double]::IsNaN($v)) { if ($v -lt $mn) { $mn = $v }; if ($v -gt $mx) { $mx = $v } } } }
    if ($n -lt 2 -or $mx -le $mn) { return }
    $pad = ($mx - $mn) * 0.06; $mn -= $pad; $mx += $pad
    $l = S 8; $t = S 26; $r = $W - (S 56); $b = $H - (S 22)
    $toX = { param([int]$i) $l + $i / [double]($n - 1) * ($r - $l) }
    $toY = { param([double]$v) $b - ($v - $mn) / ($mx - $mn) * ($b - $t) }
    $gp = New-Object System.Drawing.Pen($p.Grid, [float]1)
    $tb = New-Object System.Drawing.SolidBrush($p.Muted)
    try {
        for ($k = 0; $k -le 4; $k++) {
            $v = $mn + ($mx - $mn) * $k / 4.0
            $y = & $toY $v
            $g.DrawLine($gp, [float]$l, [float]$y, [float]$r, [float]$y)
            $g.DrawString(("{0:+0;-0}%" -f ($v - 100.0)), $fontAxis, $tb, [float]($r + (S 4)), [float]($y - (S 7)))
        }
        $y100 = & $toY 100.0
        $zp = New-Object System.Drawing.Pen($p.Border, [float]1); $zp.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dot
        $g.DrawLine($zp, [float]$l, [float]$y100, [float]$r, [float]$y100); $zp.Dispose()
        $lx = $l
        $lines = @($ac.BLines)
        for ($li = $lines.Count - 1; $li -ge 0; $li--) {
            $ln = $lines[$li]
            if ($null -eq $ln.Win) { continue }
            $pts = New-Object System.Collections.Generic.List[System.Drawing.PointF]
            for ($i = 0; $i -lt $ln.Win.Count; $i++) { if (-not [double]::IsNaN($ln.Win[$i])) { $pts.Add((New-Object System.Drawing.PointF([float](& $toX $i), [float](& $toY $ln.Win[$i])))) } }
            if ($pts.Count -ge 2) { $pn = New-Object System.Drawing.Pen($ln.Color, $(if ($li -eq 0) { [float]2.2 } else { [float]1.4 })); $g.DrawLines($pn, $pts.ToArray()); $pn.Dispose() }
        }
        foreach ($ln in $lines) {
            $txt = if ($null -eq $ln.Win) { "{0} -" -f $ln.Name } else { "{0} {1:+0.0;-0.0}%" -f $ln.Name, ($ln.Win[$ln.Win.Count - 1] - 100.0) }
            $br = New-Object System.Drawing.SolidBrush($ln.Color)
            $g.FillRectangle($br, [float]$lx, [float](S 8), [float](S 10), [float](S 10))
            $g.DrawString($txt, $fontAxis, $tb, [float]($lx + (S 14)), [float](S 5))
            $lx += [int]$g.MeasureString($txt, $fontAxis).Width + (S 26)
            $br.Dispose()
        }
        if ($null -ne $ac.BDates -and @($ac.BDates).Count -gt 1) {
            $g.DrawString([string]$ac.BDates[0], $fontAxis, $tb, [float]$l, [float]($b + (S 4)))
            $ls = [string]$ac.BDates[@($ac.BDates).Count - 1]
            $g.DrawString($ls, $fontAxis, $tb, [float]($r - $g.MeasureString($ls, $fontAxis).Width), [float]($b + (S 4)))
        }
    } finally { $gp.Dispose(); $tb.Dispose() }
}

function Show-AnalysisPage {
    param([string]$Page)
    $ac = $script:AnaCtl
    if ($null -eq $ac) { return }
    $ac.Page = $Page
    $script:Config.AnalysisLastPage = $Page
    foreach ($k in $ac.Pages.Keys) { $ac.Pages[$k].Visible = ($k -eq $Page) }
    if ($null -ne $ac.FitTabs) { & $ac.FitTabs }
    if ($Page -eq "Heat") { Update-AnalysisHeat }
    if ($Page -eq "Bench") { Update-AnalysisBench }
    if ($Page -eq "Income") { Update-AnalysisIncome }
    foreach ($k in $ac.PageButtons.Keys) {
        $bt = $ac.PageButtons[$k]
        if ($k -eq $Page) { Style-FlatButton -Btn $bt -BgColor $script:Pal.Accent -FgColor $script:Pal.OnAccent -BorderColor $script:Pal.Accent }
        else { Style-FlatButton -Btn $bt -BgColor $script:Pal.Card -FgColor $script:Pal.Text -BorderColor $script:Pal.Border }
    }
}

