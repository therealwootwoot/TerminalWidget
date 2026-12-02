# ==============================================================================
# v15.1 - v17.0: additions after the joint test of 15.0 (2026-11-30).
# Pure logic lives in core\*.ps1 (loaded by TerminalWidget.Core.ps1); this part holds UI glue.
# ==============================================================================

function Get-BookedShares {
    # share count of one ticker from its bookings (splits applied); NaN when there is no booking
    param([string]$Ticker)
    $sym = $Ticker.ToUpper()
    $txs = @($script:Transactions.ToArray() | Where-Object { $null -ne $_ -and ([string]$_.Ticker).ToUpper() -eq $sym })
    if ($txs.Count -eq 0) { return [double]::NaN }
    return (Get-BookedShareCount -Transactions $txs -Ticker $sym -Splits (Get-SplitMap))
}

function Test-ShareMismatchAfterBooking {
    # v15.1: after a buy / sell / editor save, say at once when portfolio and bookings disagree
    # (in 15.0 a buy booked twice doubled every period result without any visible hint)
    param([string]$Ticker)
    try {
        $sym = $Ticker.ToUpper()
        $bk = Get-BookedShares -Ticker $sym
        if ([double]::IsNaN($bk)) { return }
        $pf = if ($script:Portfolio.ContainsKey($sym)) { [double]$script:Portfolio[$sym].Shares } else { 0.0 }
        if ([math]::Abs($pf - $bk) -le (0.0001 * [math]::Max(1.0, [math]::Abs($pf)))) { return }
        $msg = (Tr "{0}: Portfolio {1:N4} Stück, Buchungen {2:N4} Stück. Bitte in der Buchungsprüfung ansehen (z. B. doppelte Buchung).") -f $sym, $pf, $bk
        Write-WidgetLog $msg "WARN"
        Show-Toast -Text $msg -Seconds 10
    } catch { Write-WidgetLog "Share check: $($_.Exception.Message)" "WARN" }
}

function Get-DashIssueCount {
    # errors and warnings of the booking check (hidden ones excluded) for the dashboard header
    $deep = if ($null -ne $script:Ov) { $script:Ov.Deep } else { $null }
    if ($null -eq $deep -or $null -eq $deep.Findings) { return 0 }
    return @($deep.Findings | Where-Object { $_.Level -in @("error", "warn") }).Count
}

# ---- v15.2: employee shares --------------------------------------------------
$script:DiscCache = @{ Key = ""; Map = @{} }
function Get-OpenDiscountMap {
    # symbol -> @{ Open (discount of the shares still held); All; Shares } in Base, only symbols with a discount
    param([string]$Base = "EUR")
    $txs = $script:Transactions.ToArray()
    $key = "{0}|{1}|{2}" -f $Base, $txs.Count, $(if ($txs.Count) { [string]$txs[$txs.Count - 1].Id } else { "" })
    $mpSum = 0.0; foreach ($t in $txs) { if ($null -ne $t -and $t.PSObject.Properties["MarketPrice"]) { $mpSum += [double]$t.MarketPrice } }
    $key += "|" + $mpSum
    if ($script:DiscCache.Key -eq $key) { return $script:DiscCache.Map }
    $map = @{}
    if ($mpSum -gt 0) {
        $fb = @{}; foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
        $led = Get-PortfolioLedger -Transactions $txs -Base $Base -History (Get-FxHistoryMap) -FallbackFromEur $fb -Splits (Get-SplitMap)
        foreach ($sym in @($led.Keys)) {
            $L = $led[$sym]
            if ([double]$L.DiscountAll -gt 0) { $map[$sym] = @{ Open = [double]$L.Discount; All = [double]$L.DiscountAll; Shares = [double]$L.Shares } }
        }
    }
    $script:DiscCache = @{ Key = $key; Map = $map }
    return $map
}

function Get-CloseOnDate {
    # close of a symbol on a day (or the last trading day before it, up to 7 days) from the loaded daily data; NaN if unknown
    param([string]$Ticker, [string]$Date)
    $sym = $Ticker.ToUpper()
    $sets = @()
    if ($null -ne $script:AnaHist -and $null -ne $script:AnaHist[$sym] -and $null -ne $script:AnaHist[$sym].Hist) { $sets += ,@([string[]]$script:AnaHist[$sym].Hist.Dates, [double[]]$script:AnaHist[$sym].Hist.Closes) }
    if ($null -ne $script:DailyCache -and $null -ne $script:DailyCache[$sym] -and $null -ne $script:DailyCache[$sym].Dates) { $sets += ,@([string[]]$script:DailyCache[$sym].Dates, [double[]]$script:DailyCache[$sym].Close) }
    foreach ($set in $sets) {
        $v = Get-CloseAtOrBefore -Dates $set[0] -Closes $set[1] -Date $Date -MaxDays 7
        if (-not [double]::IsNaN($v)) { return $v }
    }
    return [double]::NaN
}

# ---- v15.4: real daily depot values ---------------------------------------------
$script:Snap = @{ Path = ""; Currency = ""; Days = @{}; Saved = [DateTime]::MinValue }
function Get-SnapshotPath { return (Join-Path (Split-Path -Parent $script:TransactionsPath) "snapshots.json") }
function Read-DepotSnapshots {
    $path = Get-SnapshotPath
    if ($script:Snap.Path -eq $path) { return $script:Snap }
    $days = @{}; $cur = ""
    try {
        $raw = Load-JsonState -Path $path -DefaultValue $null
        if ($null -ne $raw) {
            $cur = [string]$raw.Currency
            if ($null -ne $raw.Days) { foreach ($pp in $raw.Days.PSObject.Properties) { $days[[string]$pp.Name] = [double]$pp.Value } }
        }
    } catch { Write-WidgetLog "Snapshots: $($_.Exception.Message)" "WARN" }
    $script:Snap = @{ Path = $path; Currency = $cur; Days = $days; Saved = [DateTime]::MinValue }
    return $script:Snap
}
function Save-DepotSnapshotNow {
    # stores today's depot value at most every 5 minutes, only when every position has a live price
    param([double]$Value, [string]$Currency)
    try {
        if ($env:TW_SMOKE_TEST -or $Value -le 0 -or $script:Portfolio.Count -eq 0) { return }
        foreach ($sym in $script:Portfolio.Keys) {
            $q = $script:QuoteStore[$sym]
            if ($null -eq $q -or [double]$q.Price -le 0 -or [bool]$q.FromCache) { return }
        }
        $sn = Read-DepotSnapshots
        if (((Get-Date) - $sn.Saved).TotalMinutes -lt 5) { return }
        if ($sn.Currency -and $sn.Currency -ne $Currency) { $sn.Days = @{} }   # base currency changed: start again
        $sn.Currency = $Currency
        $sn.Days = Set-DailySnapshot -Snapshots $sn.Days -Date (Get-Date).ToString("yyyy-MM-dd") -Value $Value
        $sn.Saved = Get-Date
        $obj = [ordered]@{}; foreach ($k in @($sn.Days.Keys | Sort-Object)) { $obj[$k] = $sn.Days[$k] }
        Save-JsonState -Path $sn.Path -Data ([PSCustomObject]@{ Currency = $Currency; Days = [PSCustomObject]$obj })
    } catch { Write-WidgetLog "Snapshot save: $($_.Exception.Message)" "WARN" }
}

# ---- v15.6: dashboard allocation dimension ------------------------------------
function Get-DashAllocKey {
    param([string]$Sym, [string]$Dim)
    switch ($Dim) {
        "Currency" { return (Get-InstrumentCurrency $Sym) }
        "Sector"   { return [string](Get-EffectiveProfile $script:Profiles[$Sym]).Sector }
        "Country"  { return [string](Get-EffectiveProfile $script:Profiles[$Sym]).Country }
        "Broker"   { return (Get-LastBroker -Transactions $script:Transactions.ToArray() -Ticker $Sym.ToUpper()) }
        default    { return $Sym }
    }
}

# ---- v15.6: calendar heatmap and dividend preview blocks ----------------------
function Write-DashCalendar {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal; $deep = $script:Ov.Deep
    Write-OvCard $G $R (Tr "Kalender (Tagesrenditen)") (Tr "grün = Plus, rot = Minus")
    $map = if ($null -ne $deep) { $deep.DayRet } else { $null }
    if ($null -eq $map -or $map.Count -eq 0) { Write-OvText $G (Get-DashWaitText) $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center"; return }
    $top = $R.Y + (S 44); $left = $R.X + (S 40)
    $cell = [math]::Max((S 8), [math]::Min((S 20), [int](($R.Bottom - (S 30) - $top) / 5) - (S 3)))
    $step = $cell + (S 3)
    $weeks = [math]::Max(4, [math]::Min(53, [int](($R.Right - (S 14) - $left) / $step)))
    $today = (Get-Date).Date
    $monday = $today.AddDays(-((([int]$today.DayOfWeek) + 6) % 7))
    $start = $monday.AddDays(-7 * ($weeks - 1))
    $maxAbs = 0.5
    foreach ($v in $map.Values) { $maxAbs = [math]::Max($maxAbs, [math]::Min(5.0, [math]::Abs([double]$v))) }
    foreach ($wd in @(@(0, "Mo"), @(2, "Mi"), @(4, "Fr"))) { Write-OvText $G (Tr $wd[1]) $fontUi $p.Muted $R.X ($top + $wd[0] * $step - 2) (S 36) $cell "Right" }
    $lastMonth = -1
    for ($w = 0; $w -lt $weeks; $w++) {
        $x = $left + $w * $step
        for ($dd = 0; $dd -lt 5; $dd++) {
            $day = $start.AddDays($w * 7 + $dd)
            if ($day -gt $today) { continue }
            $key = $day.ToString("yyyy-MM-dd")
            $col = Get-MixColor -A $p.Border -B $p.Card -T 0.5
            if ($map.ContainsKey($key)) {
                $v = [double]$map[$key]
                $t = [math]::Min(1.0, 0.25 + 0.75 * [math]::Abs($v) / $maxAbs)
                $col = Get-MixColor -A $(if ($v -ge 0) { $colGreen } else { $colRed }) -B $p.Card -T $t
            }
            $b = New-Object System.Drawing.SolidBrush($col)
            Fill-RoundedRect $G $b (New-Object System.Drawing.RectangleF([float]$x, [float]($top + $dd * $step), [float]$cell, [float]$cell)) ([float](S 3)) $null 0
            $b.Dispose()
            if ($map.ContainsKey($key)) { Add-OvHit $x ($top + $dd * $step) $cell $cell "CalDay" ("{0}: {1:+0.00;-0.00;0.00}%" -f $day.ToString("dd.MM.yy"), [double]$map[$key]) }
        }
        $wkStart = $start.AddDays($w * 7)
        if ($wkStart.Month -ne $lastMonth -and $wkStart.Day -le 7) {
            Write-OvText $G ($wkStart.ToString("MMM")) $fontUi $p.Muted $x ($top + 5 * $step) (S 40) (S 16)
            $lastMonth = $wkStart.Month
        }
    }
    # hovered day: value under the title
    $m = $script:Ov.Mouse
    foreach ($h in $script:Ov.Hits) { if ($h.Kind -eq "CalDay" -and $h.R.Contains($m)) { Write-OvText $G ([string]$h.Arg) $fontUiBold $p.Text ($R.X + (S 14)) ($R.Bottom - (S 22)) ($R.Width - (S 28)) (S 18) "Right"; break } }
}

$script:DivPlanCache = @{ Key = ""; Months = @() }
function Get-DashDividendPlan {
    # expected dividends per month (next 12 months) in the analysis base currency; cached per minute
    $base = Get-AnalysisBase
    $key = "{0}|{1}|{2}|{3}" -f $base, $script:Portfolio.Count, (Get-Date).ToString("yyyy-MM-dd HH:mm"), $script:DivHist.Count
    if ($script:DivPlanCache.Key -eq $key) { return $script:DivPlanCache }
    $today = (Get-Date).ToString("yyyy-MM-dd")
    $items = New-Object System.Collections.Generic.List[object]
    $loading = 0
    foreach ($sym in @($script:Portfolio.Keys | ForEach-Object { ([string]$_).ToUpper() })) {
        $sh = [double]$script:Portfolio[$sym].Shares
        if ($sh -le 0) { continue }
        $dh = $script:DivHist[$sym]
        if ($null -eq $dh) { $loading++; continue }
        if ($dh.Failed) { continue }
        $st = Get-DividendStats -Dividends $dh.Divs -AsOf $today
        if ($null -eq $st) { continue }
        $cur = if ($dh.Currency) { [string]$dh.Currency } else { Get-InstrumentCurrency $sym }
        foreach ($pj in @(Get-DividendProjection -Dividends $dh.Divs -AsOf $today -Stats $st)) {
            $items.Add([PSCustomObject]@{ Date = [string]$pj.Date; Value = (Convert-CurrencyValue -Amount ([double]$pj.Amount * $sh) -FromCurrency $cur -ToCurrency $base) })
        }
    }
    $script:DivPlanCache = @{ Key = $key; Months = @(Get-DividendMonths -Items $items.ToArray()); Base = $base; Loading = $loading }
    return $script:DivPlanCache
}

function Write-DashDivPlan {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal; $priv = [bool]$script:Config.PrivacyMode
    $pl = Get-DashDividendPlan
    $sum = 0.0; foreach ($m in $pl.Months) { $sum += [double]$m.Amount }
    Write-OvCard $G $R (Tr "Dividenden nächste 12 Monate") (Protect-Amount -Text ("{0:N0} {1}" -f $sum, $pl.Base) -On $priv)
    if ($sum -le 0) {
        $msg = if ($pl.Loading -gt 0) { Tr "Dividendendaten werden geladen ..." } else { Tr "Keine erwarteten Dividenden" }
        Write-OvText $G $msg $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center"; return
    }
    $max = 0.01; foreach ($m in $pl.Months) { $max = [math]::Max($max, [double]$m.Amount) }
    $top = $R.Y + (S 44); $bottom = $R.Bottom - (S 26)
    $slot = ($R.Width - (S 28)) / 12.0
    for ($i = 0; $i -lt 12; $i++) {
        $m = $pl.Months[$i]
        $sx = [int]($R.X + (S 14) + $i * $slot)
        $h = [int](($bottom - $top) * [double]$m.Amount / $max)
        if ([double]$m.Amount -gt 0) {
            $b = New-Object System.Drawing.SolidBrush((Get-MixColor -A $p.Accent -B $p.Card -T 0.8))
            $G.FillRectangle($b, ($sx + (S 2)), ($bottom - [math]::Max(2, $h)), [math]::Max(2, [int]$slot - (S 4)), [math]::Max(2, $h)); $b.Dispose()
            Add-OvHit $sx $top ([int]$slot) ($bottom - $top) "CalDay" ("{0}: {1}" -f ([DateTime]::ParseExact($m.Key + "-01", "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture).ToString("MMM yy")), (Protect-Amount -Text ("{0:N2} {1}" -f [double]$m.Amount, $pl.Base) -On $priv))
        }
        $lbl = ([DateTime]::ParseExact($m.Key + "-01", "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)).ToString("MMM").Substring(0, 1)
        Write-OvText $G $lbl $fontUi $p.Muted $sx ($R.Bottom - (S 22)) ([int]$slot) (S 16) "Center"
    }
    $mo = $script:Ov.Mouse
    foreach ($h in $script:Ov.Hits) { if ($h.Kind -eq "CalDay" -and $h.R.Contains($mo) -and $h.R.IntersectsWith($R)) { Write-OvText $G ([string]$h.Arg) $fontUiBold $p.Text ($R.X + (S 14)) ($R.Y + (S 26)) ($R.Width - (S 28)) (S 18) "Right"; break } }
}

# ---- v16.4: glance "Börsen und Währungen" block --------------------------------
function Get-GlanceMarkets {
    # one row per exchange of the depot positions (open / closed with countdown), then the exchange rates in use
    $out = @()
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $seen = @{}
    foreach ($sym in @($script:Portfolio.Keys)) {
        $q = $script:QuoteStore[$sym]
        if ($null -eq $q -or $null -eq $q.Tp) { continue }
        $ex = if ($q.PSObject.Properties["Exchange"] -and [string]$q.Exchange) { [string]$q.Exchange } else { [string]$q.Currency }
        if ($seen.ContainsKey($ex)) { continue }
        $seen[$ex] = $true
        $ms = Get-MarketState -Tp $q.Tp -NowSec $now
        if ($null -eq $ms) { continue }
        $open = $ms.State -in @("REGULAR", "OPEN24")
        $info = if ($ms.State -eq "OPEN24") { "" } elseif ($open) { (Tr "schließt in {0}") -f (Format-Duration ([long]$ms.NextSec - $now)) } elseif ([long]$ms.NextSec -gt 0) { (Tr "öffnet in {0}") -f (Format-Duration ([long]$ms.NextSec - $now)) } else { "" }
        $state = switch ($ms.State) { "REGULAR" { Tr "offen" } "OPEN24" { "24/7" } "PRE" { Tr "Vorbörse" } "POST" { Tr "Nachbörse" } default { $(if ($ms.Holiday) { Tr "Feiertag" } else { Tr "zu" }) } }
        $out += [PSCustomObject]@{ Name = $ex; Info = $info; State = $state; Open = $open }
    }
    foreach ($fx in @(Get-RelevantFxPairs | Select-Object -First 3)) {
        $out += [PSCustomObject]@{ Name = [string]$fx.Pair; Info = ""; State = ("{0:N4}" -f [double]$fx.Rate); Open = $false }
    }
    return $out
}

foreach ($pair in @(
    @('Block konnte nicht gezeichnet werden (Details im Log)', 'Block could not be drawn (details in the log)'),
    @('{0}: Portfolio {1:N4} Stück, Buchungen {2:N4} Stück. Bitte in der Buchungsprüfung ansehen (z. B. doppelte Buchung).', '{0}: portfolio {1:N4} shares, bookings {2:N4} shares. Please check the booking check (e.g. a booking entered twice).'),
    @('{0} Befund(e) in der Buchungsprüfung - Zahlen können falsch sein', '{0} finding(s) in the booking check - numbers may be wrong'),
    @('Buch.', 'booked'),
    @('Portfolio und Buchungen ergeben verschiedene Stückzahlen. Wert rechnet mit dem Portfolio, Einstand und G/V mit den Buchungen. Bitte in der Buchungsprüfung ansehen.', 'Portfolio and bookings give different share counts. Value uses the portfolio, cost and P/L use the bookings. Please check the booking check.'),
    @('zu kurz', 'too short'),
    @('Mitarbeiterkauf (Rabatt)', 'Employee purchase (discount)'),
    @('Marktkurs am Kauftag', 'Market price on the day'),
    @('Rabatt', 'Discount'),
    @('Börsen und Währungen', 'Exchanges and currencies'), @('schließt in {0}', 'closes in {0}'), @('öffnet in {0}', 'opens in {0}'), @('offen', 'open'), @('Vorbörse', 'pre-market'), @('Nachbörse', 'after hours'), @('Feiertag', 'holiday'), @('zu', 'closed'),
    @('Breite', 'Width'), @('Schmal', 'Narrow'), @('Breit', 'Wide'), @('Sehr breit', 'Very wide'), @('Inhalt', 'Content'), @('Depot und Watchlist', 'Depot and watchlist'), @('Nur Depot', 'Depot only'), @('Nur Watchlist', 'Watchlist only'),
    @('Termine: Depot zuerst', 'Dates: depot first'), @('Meldungen: nur Depot', 'News: depot only'), @('Fenster', 'Window'), @('Immer im Vordergrund', 'Always on top'), @('Öffnen, wenn die Maus auf dem Tray-Symbol ruht', 'Open when the pointer rests on the tray icon'), @('Deckkraft', 'Opacity'),
    @('Zeichnen', 'Draw'),
    @('Tageswert im Tray-Symbol', 'Day change in the tray icon'),
    @('Kalender (Tagesrenditen)', 'Calendar (daily returns)'), @('grün = Plus, rot = Minus', 'green = up, red = down'), @('Mo', 'Mon'), @('Mi', 'Wed'), @('Fr', 'Fri'),
    @('Dividenden nächste 12 Monate', 'Dividends next 12 months'), @('Dividendendaten werden geladen ...', 'Loading dividend data ...'), @('Keine erwarteten Dividenden', 'No expected dividends'),
    @('Pos.', 'Pos.'), @('Whg', 'Cur.'), @('Unbekannt', 'Unknown'), @('Währungen', 'Currencies'), @('Sektoren', 'Sectors'), @('Länder', 'Countries'),
    @('Klumpen: {0} ist {1:N0}% des Depots', 'Concentration: {0} is {1:N0}% of the depot'),
    @('5T', '5D'), @('1J', '1Y'), @('zeitgew.', 'time-w.'), @('teils nachgerechnet', 'partly rebuilt'),
    @('Buchgewinn', 'Book gain'),
    @('realisiert', 'realized'),
    @('davon Rabatt', 'incl. discount'),
    @('Index {0:+0.0;-0.0;0.0}%  ·  {1:+0.0;-0.0;0.0} Pkt.', 'Index {0:+0.0;-0.0;0.0}%  ·  {1:+0.0;-0.0;0.0} pts'),
    @('Ergebnis / Einsatz (kein Verlauf)', 'Result / money in (no history)'),
    @('Käufe / Verkäufe abbuchen', 'Debit buys / sells'),
    @('Als Mitarbeiterkauf markieren ...', 'Mark as employee purchase ...'),
    @('Nur ein Kauf kann ein Mitarbeiterkauf sein.', 'Only a buy can be an employee purchase.'),
    @('Marktkurs am {0} ({1}, bezahlt {2:0.####}); leer = normaler Kauf', 'Market price on {0} ({1}, paid {2:0.####}); empty = normal buy'),
    @('Rabatt getrennt zeigen', 'Show discount separately'),
    @('Mitarbeiterkauf: Kurs = bezahlter Preis, Marktkurs = Schlusskurs am Kauftag (wird eingesetzt, wenn bekannt). Der Unterschied ist der Rabatt.', 'Employee purchase: price = price paid, market price = close on the day (filled in when known). The difference is the discount.'),
    @('Marktkurs muss größer als der bezahlte Kurs sein.', 'The market price must be higher than the price paid.'),
    @('Rabatt (Mitarbeiterkauf): Marktkurs am Kauftag minus bezahlter Preis. Getrennt gezeigt: Einstand und Unrealisiert rechnen mit dem Marktkurs, der Rabatt steht in dieser Spalte. Sonst ist er im Ergebnis enthalten und hier nur zur Info.', 'Discount (employee purchase): market price on the day minus price paid. Shown separately: cost and unrealized use the market price and the discount is in this column. Otherwise it is part of the result and shown here for information only.'),
    @("Es gibt schon eine ähnliche Buchung: {0} {1} {2:N4} Stück am {3}.`r`n`r`nTrotzdem buchen?", "There is already a similar booking: {0} {1} {2:N4} shares on {3}.`r`n`r`nBook anyway?"),
    @('Doppelte Buchung?', 'Duplicate booking?'),
    @('Intraday (Lernen) ...', 'Intraday (learning) ...'),
    @('Handel (Lernen) ...', 'Trading (learning) ...'),
    @('Handel (Lernen)', 'Trading (learning)'),
    @('Intraday (Lernen)', 'Intraday (learning)'),
    @('Eigenes Fenster: Kursmarken, Risikorechner, Scanner mit Alarmen und Journal. Zum Lernen, ohne Orders und ohne Signale. Menü Extras oder Befehl INTRA.', 'Own window: price levels, risk calculator, scanner with alerts and journal. For learning, no orders and no signals. Extras menu or command INTRA.'),
    @('Noch zu wenig Verlauf für Jahreswerte (unter 3 Monaten): diese Zeilen sind ausgeblendet.', 'Not enough history for yearly values yet (under 3 months): these rows are hidden.')
)) { if (-not $script:EnText.ContainsKey($pair[0])) { $script:EnText[$pair[0]] = $pair[1] } }
