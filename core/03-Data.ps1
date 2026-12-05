# ==============================================================================
# core\03-Data.ps1
# Yahoo responses, quote and daily caches, freshness, company profiles and
# dates, data providers (Twelve Data, Finnhub)
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

# Yahoo responses (moved here from the UI script so they can be unit-tested)
function Get-ChartResult {
    param($Json)
    if ($null -ne $Json -and $null -ne $Json.chart -and $null -ne $Json.chart.result -and @($Json.chart.result).Count -gt 0) {
        return $Json.chart.result[0]
    }
    return $null
}

function ConvertFrom-YahooSearch {
    param($Json)
    $items = @()
    if ($null -ne $Json -and $null -ne $Json.quotes) {
        foreach ($q in $Json.quotes) {
            if ($q.symbol -and ($q.quoteType -in @("EQUITY", "ETF", "INDEX", "CRYPTOCURRENCY", "CURRENCY", "MUTUALFUND", "FUTURE"))) {
                $name = if ($q.shortname) { $q.shortname } elseif ($q.longname) { $q.longname } else { $q.symbol }
                $exch = if ($q.exchDisp) { $q.exchDisp } else { $q.exchange }
                $items += [PSCustomObject]@{
                    Symbol    = [string]$q.symbol.ToUpper()
                    Name      = [string]$name
                    Exch      = [string]$exch
                    Display   = ("{0,-10} | {1} ({2})" -f $q.symbol.ToUpper(), $name, $exch)
                    # v4.1: profile data the search delivers without a crumb
                    QuoteType = [string]$q.quoteType
                    Sector    = $(if ($q.sectorDisp) { [string]$q.sectorDisp } else { [string]$q.sector })
                    Industry  = $(if ($q.industryDisp) { [string]$q.industryDisp } else { [string]$q.industry })
                }
            }
        }
    }
    return $items
}

function Select-ResolvedSymbol {
    # What a typed symbol resolves to: the input itself when Yahoo has a price
    # for it, otherwise the first search hit, otherwise the (cleaned) input.
    param([string]$Raw, $ProbeJson, [array]$SearchItems = @())
    $clean = ([string]$Raw).Trim().ToUpper()
    if (-not $clean) { return "" }
    $r = Get-ChartResult $ProbeJson
    if ($null -ne $r -and $null -ne $r.meta -and $null -ne $r.meta.regularMarketPrice -and [double]$r.meta.regularMarketPrice -gt 0) {
        return $clean
    }
    foreach ($h in @($SearchItems)) {
        if ($null -ne $h -and $h.Symbol) { return ([string]$h.Symbol).ToUpper() }
    }
    return $clean
}

# Data freshness
function Get-StalenessLevel {
    # "OK" / "WARN" (older than 2 refresh intervals, at least 45 s) /
    # "ERR" (offline, or older than 10 intervals, at least 5 min)
    param([double]$AgeSec, [int]$RefreshSec, [bool]$Offline = $false)
    if ($Offline -or [double]::IsNaN($AgeSec) -or $AgeSec -lt 0) { return "ERR" }
    $warn = [math]::Max(45, 2 * $RefreshSec)
    $err  = [math]::Max(300, 10 * $RefreshSec)
    if ($AgeSec -gt $err) { return "ERR" }
    if ($AgeSec -gt $warn) { return "WARN" }
    return "OK"
}

function Get-FlashAlpha {
    # v4.9.5: price flash strength: Max while holding, then linear to 0
    param([double]$ElapsedMs, [int]$HoldMs = 300, [int]$FadeMs = 600, [double]$Max = 0.35)
    if ($ElapsedMs -lt 0) { return $Max }
    if ($ElapsedMs -le $HoldMs) { return $Max }
    if ($FadeMs -le 0) { return 0.0 }
    $t = ($ElapsedMs - $HoldMs) / $FadeMs
    if ($t -ge 1) { return 0.0 }
    return [math]::Round($Max * (1 - $t), 4)
}

function Get-DirectionKey {
    # v4.9.5: "up" / "down" / "none" (flat within +-Flat %, or no value)
    param([double]$Pct, [double]$Flat = 0.005)
    if ([double]::IsNaN($Pct)) { return "none" }
    if ($Pct -gt $Flat) { return "up" }
    if ($Pct -lt -$Flat) { return "down" }
    return "none"
}

function Protect-Amount {
    # v4.9.5: privacy mode (F9): amounts become dots, percentages stay
    param([string]$Text, [bool]$On = $false)
    if (-not $On) { return $Text }
    return [string]([char]0x2022) * 4
}

function Get-DataHealth {
    # v4.9.5: colour of the status dot: "OK" / "WARN" / "ERR" ("" = no data yet).
    # While every market is closed the widget polls only every ClosedMinutes,
    # so older data is still fine then.
    param([double]$AgeSec, [int]$RefreshSec, [bool]$Offline = $false, [bool]$RateLimited = $false, [int]$ClosedMinutes = 0, [bool]$AllClosed = $false)
    if ($Offline) { return "ERR" }
    if ([double]::IsNaN($AgeSec)) { return "" }
    if ($RateLimited) { return "WARN" }
    $every = $RefreshSec
    if ($AllClosed -and $ClosedMinutes -gt 0) { $every = [math]::Max($RefreshSec, $ClosedMinutes * 60) }
    return (Get-StalenessLevel -AgeSec $AgeSec -RefreshSec $every)
}

function Test-ResumeGap {
    # A 1-second timer that did not tick for ThresholdSec means the PC slept
    # (or the process was frozen): the data is old, refresh right away.
    param([DateTime]$Last, [DateTime]$Now, [int]$ThresholdSec = 90)
    if ($Last -eq [DateTime]::MinValue) { return $false }
    return (($Now - $Last).TotalSeconds -ge $ThresholdSec)
}

# Quote cache (start with the last known quotes instead of an empty window).
# ConvertTo-Json writes NaN as a bare token that ConvertFrom-Json rejects, so
# numbers go through these helpers.
function ConvertTo-JsonSafeNumber {
    param($Value)
    if ($null -eq $Value) { return $null }
    $d = [double]$Value
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return $null }
    return $d
}

function ConvertFrom-JsonNumber {
    param($Value, [double]$Default = [double]::NaN)
    if ($null -eq $Value) { return $Default }
    try { return [double]$Value } catch { return $Default }
}

function New-MetaLite {
    # The parts of Yahoo's chart meta that Get-TradingPeriodInfo needs
    param($Meta)
    if ($null -eq $Meta) { return $null }
    $seg = {
        param($S)
        if ($null -eq $S) { return $null }
        return [PSCustomObject]@{ start = $S.start; end = $S.end; gmtoffset = $S.gmtoffset }
    }
    $ctp = $Meta.currentTradingPeriod
    $ctpLite = $null
    if ($null -ne $ctp) {
        $ctpLite = [PSCustomObject]@{ pre = (& $seg $ctp.pre); regular = (& $seg $ctp.regular); post = (& $seg $ctp.post) }
    }
    return [PSCustomObject]@{
        gmtoffset            = $Meta.gmtoffset
        exchangeName         = [string]$Meta.exchangeName
        fullExchangeName     = [string]$Meta.fullExchangeName
        exchangeTimezoneName = [string]$Meta.exchangeTimezoneName
        instrumentType       = [string]$Meta.instrumentType
        currentTradingPeriod = $ctpLite
    }
}

function ConvertTo-QuoteCacheEntry {
    param($Quote, $Spark = $null)
    if ($null -eq $Quote) { return $null }
    $sp = @()
    foreach ($v in @($Spark)) { $n = ConvertTo-JsonSafeNumber $v; if ($null -ne $n) { $sp += $n } }
    $upd = if ($Quote.UpdatedAt -is [DateTime]) { $Quote.UpdatedAt.ToString("o") } else { [string]$Quote.UpdatedAt }
    return [PSCustomObject]@{
        Ticker    = [string]$Quote.Ticker
        LongName  = [string]$Quote.LongName
        Price     = (ConvertTo-JsonSafeNumber $Quote.Price)
        PrevClose = (ConvertTo-JsonSafeNumber $Quote.PrevClose)
        ChangePct = (ConvertTo-JsonSafeNumber $Quote.ChangePct)
        Currency  = [string]$Quote.Currency
        High52    = (ConvertTo-JsonSafeNumber $Quote.High52)
        Low52     = (ConvertTo-JsonSafeNumber $Quote.Low52)
        Rsi14     = (ConvertTo-JsonSafeNumber $Quote.Rsi14)
        SmaFastH  = (ConvertTo-JsonSafeNumber $Quote.SmaFastH)
        Meta      = $Quote.Meta
        UpdatedAt = $upd
        Spark     = $sp
    }
}

function ConvertFrom-QuoteCacheEntry {
    # Cache entry -> QuoteStore object (FromCache = $true, no ext-hours quote)
    param($Entry)
    if ($null -eq $Entry -or -not $Entry.Ticker) { return $null }
    $price = ConvertFrom-JsonNumber $Entry.Price 0.0
    if ($price -le 0) { return $null }
    $upd = [DateTime]::MinValue
    [void][DateTime]::TryParse([string]$Entry.UpdatedAt, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$upd)
    $tp = $null
    try { $tp = Get-TradingPeriodInfo -Meta $Entry.Meta } catch { $tp = $null }
    return [PSCustomObject]@{
        Ticker     = ([string]$Entry.Ticker).ToUpper()
        LongName   = if ($Entry.LongName) { [string]$Entry.LongName } else { ([string]$Entry.Ticker).ToUpper() }
        Price      = $price
        PrevClose  = (ConvertFrom-JsonNumber $Entry.PrevClose 0.0)
        ChangePct  = (ConvertFrom-JsonNumber $Entry.ChangePct 0.0)
        Currency   = if ($Entry.Currency) { [string]$Entry.Currency } else { "USD" }
        High52     = (ConvertFrom-JsonNumber $Entry.High52 0.0)
        Low52      = (ConvertFrom-JsonNumber $Entry.Low52 0.0)
        Rsi14      = (ConvertFrom-JsonNumber $Entry.Rsi14)
        SmaFastH   = (ConvertFrom-JsonNumber $Entry.SmaFastH)
        ExtPrice   = 0.0
        ExtPct     = 0.0
        ExtSession = ""
        ExtTs      = 0L
        Tp         = $tp
        Meta       = $Entry.Meta
        UpdatedAt  = $upd
        FromCache  = $true
    }
}

function Get-DataMigrationAction {
    # v4.0 moved the data folder (NvidiaWidgetV2 -> TerminalWidget). The old
    # folder is only copied, never changed, so v3.0 keeps working on it.
    param([bool]$NewHasConfig, [bool]$OldHasConfig)
    if ($NewHasConfig) { return "None" }
    if ($OldHasConfig) { return "CopyFromOld" }
    return "Fresh"
}

function Get-DataFileNames {
    # v5.5: cash, savings plans, drawings and notes travel with export / import too
    return @("config.json", "portfolio.json", "alerts.json", "transactions.json", "intraday_cache.json", "quote_cache.json", "profiles.json", "events.json", "alert-log.json",
        "cash.json", "savingsplans.json", "drawings.json", "notes.json", "news.json", "intraday.json", "intraday-journal.json")
}

# v4.1 additions: portfolio analytics

# Daily history, splits, aligned series
function Get-SplitEvents {
    # Splits of one ticker, sorted by date: @(@{ Date = "yyyy-MM-dd"; Ratio = 10.0 })
    param([hashtable]$Splits, [string]$Ticker)
    if ($null -eq $Splits) { return @() }
    $u = ([string]$Ticker).ToUpper()
    if (-not $Splits.ContainsKey($u)) { return @() }
    return @(@($Splits[$u]) | Where-Object { $null -ne $_ -and [double]$_.Ratio -gt 0 } | Sort-Object -Property @{ Expression = { [string]$_.Date } })
}

function ConvertFrom-YahooDailyHistory {
    # Yahoo chart JSON (interval=1d, events=div|split) ->
    #   @{ Dates; Closes; Currency; Splits = @(@{Date;Ratio}); Dividends = @(@{Date;Amount}) }
    # Pence quotes (GBp/GBX, ZAc, ILA) are converted to the main unit. Closes
    # are split-adjusted by Yahoo; booked share counts are adjusted with Splits.
    param($Json)
    $r = Get-ChartResult $Json
    if ($null -eq $r -or $null -eq $r.timestamp -or $null -eq $r.indicators) { return $null }
    $off = if ($null -ne $r.meta -and $null -ne $r.meta.gmtoffset) { [int]$r.meta.gmtoffset } else { 0 }
    $raw = if ($null -ne $r.meta) { [string]$r.meta.currency } else { "" }
    $unit = Normalize-CurrencyAndPrice -Price 1.0 -RawCurrency $raw
    $factor = [double]$unit.Price
    $cur = Get-NormalizedCurrencyCode ([string]$unit.Currency)
    if (-not $cur) { $cur = "USD" }
    $toDate = { param($T) [DateTimeOffset]::FromUnixTimeSeconds([long]$T + $off).UtcDateTime.ToString("yyyy-MM-dd") }

    $ts = @($r.timestamp)
    $cl = @($r.indicators.quote[0].close)
    $map = New-Object 'System.Collections.Generic.SortedDictionary[string,double]' ([System.StringComparer]::Ordinal)
    $n = [math]::Min($ts.Count, $cl.Count)
    for ($i = 0; $i -lt $n; $i++) {
        if ($null -eq $cl[$i] -or [double]$cl[$i] -le 0) { continue }
        $map[(& $toDate $ts[$i])] = [double]$cl[$i] * $factor
    }
    if ($map.Count -eq 0) { return $null }
    $dates = New-Object string[] $map.Count
    $closes = New-Object double[] $map.Count
    $k = 0
    foreach ($kv in $map.GetEnumerator()) { $dates[$k] = $kv.Key; $closes[$k] = $kv.Value; $k++ }

    $splits = @()
    $divs = @()
    if ($null -ne $r.events) {
        if ($null -ne $r.events.splits) {
            foreach ($prop in $r.events.splits.PSObject.Properties) {
                $e = $prop.Value
                $num = [double]$e.numerator; $den = [double]$e.denominator
                if ($num -gt 0 -and $den -gt 0 -and $num -ne $den) {
                    $splits += [PSCustomObject]@{ Date = (& $toDate $e.date); Ratio = ($num / $den) }
                }
            }
        }
        if ($null -ne $r.events.dividends) {
            foreach ($prop in $r.events.dividends.PSObject.Properties) {
                $e = $prop.Value
                if ([double]$e.amount -gt 0) { $divs += [PSCustomObject]@{ Date = (& $toDate $e.date); Amount = ([double]$e.amount * $factor) } }
            }
        }
    }
    return @{
        Dates     = $dates
        Closes    = $closes
        Currency  = $cur
        Splits    = @($splits | Sort-Object -Property @{ Expression = { [string]$_.Date } })
        Dividends = @($divs | Sort-Object -Property @{ Expression = { [string]$_.Date } })
    }
}

function Get-HistoryValueOnDate {
    # Last value on or before Date (binary search), else the first one; NaN if empty
    param($Dates, $Values, [string]$Date)
    if ($null -eq $Dates -or $Dates.Count -eq 0) { return [double]::NaN }
    $lo = 0; $hi = $Dates.Count - 1; $found = -1
    while ($lo -le $hi) {
        $mid = [int][math]::Floor(($lo + $hi) / 2)
        if ([string]::CompareOrdinal([string]$Dates[$mid], $Date) -le 0) { $found = $mid; $lo = $mid + 1 } else { $hi = $mid - 1 }
    }
    if ($found -lt 0) { $found = 0 }
    return [double]$Values[$found]
}

function Get-AlignedSeries {
    # Values of a history aligned to the ascending date list Target: the last
    # value on or before each date (before the history starts: its first value).
    # One pass, no lookups. All NaN when there is no history.
    param([string[]]$Target, $Dates, $Values)
    $n = $Target.Count
    $out = New-Object double[] $n
    $cnt = if ($null -eq $Dates) { 0 } else { $Dates.Count }
    if ($cnt -eq 0) {
        for ($i = 0; $i -lt $n; $i++) { $out[$i] = [double]::NaN }
        return ,$out
    }
    $j = 0
    for ($i = 0; $i -lt $n; $i++) {
        while (($j + 1) -lt $cnt -and [string]::CompareOrdinal([string]$Dates[$j + 1], $Target[$i]) -le 0) { $j++ }
        $out[$i] = [double]$Values[$j]
    }
    return ,$out
}

function Get-AlignedFxToBase {
    # Factor that turns an amount in Currency into Base, per target date
    # (Rates are units per 1 EUR). Missing history: today's fallback rate.
    param([string[]]$Target, [string]$Currency, [string]$Base, [hashtable]$History, [hashtable]$FallbackFromEur = @{})
    $n = $Target.Count
    $out = New-Object double[] $n
    $approx = $false
    $legs = @()
    foreach ($c in @($Currency, $Base)) {
        $nc = Get-NormalizedCurrencyCode $c
        if ($nc -eq "EUR" -or -not $nc) {
            $a = New-Object double[] $n
            for ($i = 0; $i -lt $n; $i++) { $a[$i] = 1.0 }
        } elseif ($null -ne $History -and $History.ContainsKey($nc) -and $History[$nc].Dates.Count -gt 0) {
            $a = Get-AlignedSeries -Target $Target -Dates $History[$nc].Dates -Values $History[$nc].Rates
        } else {
            $approx = $true
            $fb = if ($null -ne $FallbackFromEur -and $FallbackFromEur.ContainsKey($nc) -and [double]$FallbackFromEur[$nc] -gt 0) { [double]$FallbackFromEur[$nc] } else { 1.0 }
            $a = New-Object double[] $n
            for ($i = 0; $i -lt $n; $i++) { $a[$i] = $fb }
        }
        $legs += ,$a
    }
    for ($i = 0; $i -lt $n; $i++) { $out[$i] = $legs[1][$i] / $legs[0][$i] }
    return @{ Factor = $out; Approx = $approx }
}

# Company profile (sector / country). Yahoo's quoteSummary needs a cookie +
# crumb; the search API delivers at least the sector without one.
function ConvertFrom-YahooProfile {
    param($Summary, $Search, [string]$Symbol)
    $o = [PSCustomObject]@{ Sector = ""; Industry = ""; Country = ""; QuoteType = ""; Name = "" }
    try {
        $r = $Summary.quoteSummary.result[0]
        if ($null -ne $r.assetProfile) {
            $o.Sector = [string]$r.assetProfile.sector
            $o.Industry = [string]$r.assetProfile.industry
            $o.Country = [string]$r.assetProfile.country
        }
        if ($null -ne $r.quoteType) {
            $o.QuoteType = [string]$r.quoteType.quoteType
            $o.Name = if ($r.quoteType.longName) { [string]$r.quoteType.longName } else { [string]$r.quoteType.shortName }
        }
    } catch { }
    if ($null -ne $Search -and $null -ne $Search.quotes) {
        $hit = $null
        foreach ($q in @($Search.quotes)) { if (([string]$q.symbol).ToUpper() -eq ([string]$Symbol).ToUpper()) { $hit = $q; break } }
        if ($null -ne $hit) {
            if (-not $o.Sector)    { $o.Sector = if ($hit.sectorDisp) { [string]$hit.sectorDisp } else { [string]$hit.sector } }
            if (-not $o.Industry)  { $o.Industry = if ($hit.industryDisp) { [string]$hit.industryDisp } else { [string]$hit.industry } }
            if (-not $o.QuoteType) { $o.QuoteType = [string]$hit.quoteType }
            if (-not $o.Name)      { $o.Name = if ($hit.longname) { [string]$hit.longname } else { [string]$hit.shortname } }
        }
    }
    return $o
}

function Get-SectorLabel {
    param([string]$Sector)
    $map = @{
        "Technology" = "Technologie"; "Financial Services" = "Finanzen"; "Healthcare" = "Gesundheit"
        "Consumer Cyclical" = "Zyklischer Konsum"; "Consumer Defensive" = "Basiskonsum"
        "Communication Services" = "Kommunikation"; "Industrials" = "Industrie"; "Energy" = "Energie"
        "Basic Materials" = "Grundstoffe"; "Real Estate" = "Immobilien"; "Utilities" = "Versorger"
    }
    if ($map.ContainsKey($Sector)) { return $map[$Sector] }
    return $Sector
}

function Get-CountryLabel {
    param([string]$Country)
    $map = @{
        "United States" = "USA"; "Germany" = "Deutschland"; "Switzerland" = "Schweiz"; "Austria" = "Österreich"
        "United Kingdom" = "Großbritannien"; "Netherlands" = "Niederlande"; "France" = "Frankreich"; "Ireland" = "Irland"
        "Italy" = "Italien"; "Spain" = "Spanien"; "Sweden" = "Schweden"; "Denmark" = "Dänemark"; "Norway" = "Norwegen"
        "Finland" = "Finnland"; "Belgium" = "Belgien"; "Canada" = "Kanada"; "Japan" = "Japan"; "China" = "China"
        "Taiwan" = "Taiwan"; "South Korea" = "Südkorea"; "Hong Kong" = "Hongkong"; "India" = "Indien"
        "Australia" = "Australien"; "Brazil" = "Brasilien"; "Luxembourg" = "Luxemburg"; "Israel" = "Israel"
    }
    if ($map.ContainsKey($Country)) { return $map[$Country] }
    return $Country
}

function Get-EffectiveProfile {
    # Manual value > Yahoo value > by instrument type > "Unbekannt"
    param($Entry)
    $qt = if ($null -ne $Entry) { ([string]$Entry.QuoteType).ToUpper() } else { "" }
    $byType = switch ($qt) {
        "ETF"            { @{ Sector = "ETF / Fonds"; Country = "Fonds (gemischt)" } }
        "MUTUALFUND"     { @{ Sector = "ETF / Fonds"; Country = "Fonds (gemischt)" } }
        "CRYPTOCURRENCY" { @{ Sector = "Krypto"; Country = "Ohne Land" } }
        "INDEX"          { @{ Sector = "Index"; Country = "Ohne Land" } }
        "CURRENCY"       { @{ Sector = "Devisen"; Country = "Ohne Land" } }
        "FUTURE"         { @{ Sector = "Rohstoffe / Futures"; Country = "Ohne Land" } }
        default          { @{ Sector = ""; Country = "" } }
    }
    $res = [PSCustomObject]@{ Sector = "Unbekannt"; Country = "Unbekannt"; SectorSource = ""; CountrySource = "" }
    if ($null -ne $Entry -and $Entry.ManualSector) { $res.Sector = [string]$Entry.ManualSector; $res.SectorSource = "manuell" }
    elseif ($null -ne $Entry -and $Entry.Sector) { $res.Sector = Get-SectorLabel ([string]$Entry.Sector); $res.SectorSource = "Yahoo" }
    elseif ($byType.Sector) { $res.Sector = $byType.Sector; $res.SectorSource = "Typ" }
    if ($null -ne $Entry -and $Entry.ManualCountry) { $res.Country = [string]$Entry.ManualCountry; $res.CountrySource = "manuell" }
    elseif ($null -ne $Entry -and $Entry.Country) { $res.Country = Get-CountryLabel ([string]$Entry.Country); $res.CountrySource = "Yahoo" }
    elseif ($byType.Country) { $res.Country = $byType.Country; $res.CountrySource = "Typ" }
    return $res
}

function Test-ProfileStale {
    # Fetched profile older than MaxDays (or never fetched)?
    param($Entry, [int]$MaxDays = 30, [DateTime]$Now = (Get-Date))
    if ($null -eq $Entry -or -not $Entry.FetchedAt) { return $true }
    $t = [DateTime]::MinValue
    if (-not [DateTime]::TryParse([string]$Entry.FetchedAt, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$t)) { return $true }
    return (($Now - $t).TotalDays -gt $MaxDays)
}

# Earnings / dividend dates from Yahoo quoteSummary (calendarEvents,
# summaryDetail) - needs the crumb; without it the dividend dates are estimated
function ConvertFrom-YahooCalendar {
    param($Summary, [string]$AsOf = "")
    $o = [PSCustomObject]@{
        EarningsDate = ""; EarningsEnd = ""; ExDividendDate = ""; DividendDate = ""
        DividendRate = [double]::NaN; DividendYield = [double]::NaN; TrailingRate = [double]::NaN
        # v4.9.5: analysts (module financialData)
        TargetMean = [double]::NaN; TargetHigh = [double]::NaN; TargetLow = [double]::NaN
        RecMean = [double]::NaN; RecKey = ""; Analysts = [double]::NaN
    }
    $r = $null
    try { $r = $Summary.quoteSummary.result[0] } catch { $r = $null }
    if ($null -eq $r) { return $o }
    $today = if ($AsOf) { $AsOf } else { (Get-Date).ToString("yyyy-MM-dd") }
    $num = {
        param($V)
        if ($null -eq $V) { return [double]::NaN }
        if ($V -is [ValueType]) { return [double]$V }
        if ($null -ne $V.raw) { return [double]$V.raw }
        return [double]::NaN
    }
    $date = {
        param($V)
        $n = & $num $V
        if ([double]::IsNaN($n) -or $n -le 0) { return "" }
        return [DateTimeOffset]::FromUnixTimeSeconds([long]$n).UtcDateTime.ToString("yyyy-MM-dd")
    }
    $ce = $r.calendarEvents
    if ($null -ne $ce) {
        if ($null -ne $ce.earnings -and $null -ne $ce.earnings.earningsDate) {
            $ed = @(@($ce.earnings.earningsDate) | ForEach-Object { & $date $_ } | Where-Object { $_ } | Sort-Object)
            $fut = @($ed | Where-Object { [string]::CompareOrdinal($_, $today) -ge 0 })
            if ($fut.Count -gt 0) { $o.EarningsDate = $fut[0]; if ($fut.Count -gt 1) { $o.EarningsEnd = $fut[$fut.Count - 1] } }
            elseif ($ed.Count -gt 0) { $o.EarningsDate = $ed[$ed.Count - 1] }
        }
        $o.ExDividendDate = & $date $ce.exDividendDate
        $o.DividendDate = & $date $ce.dividendDate
    }
    $sd = $r.summaryDetail
    if ($null -ne $sd) {
        $o.DividendRate = & $num $sd.dividendRate
        $o.DividendYield = & $num $sd.dividendYield
        $o.TrailingRate = & $num $sd.trailingAnnualDividendRate
        if (-not $o.ExDividendDate) { $o.ExDividendDate = & $date $sd.exDividendDate }
    }
    $fd = $r.financialData
    if ($null -ne $fd) {
        $o.TargetMean = & $num $fd.targetMeanPrice
        $o.TargetHigh = & $num $fd.targetHighPrice
        $o.TargetLow  = & $num $fd.targetLowPrice
        $o.RecMean    = & $num $fd.recommendationMean
        $o.Analysts   = & $num $fd.numberOfAnalystOpinions
        $rk = ([string]$fd.recommendationKey).Trim().ToLowerInvariant()
        if ($rk -and $rk -ne "none") { $o.RecKey = $rk }
    }
    return $o
}

function Get-ConsensusLabel {
    # v4.9.5: Yahoo recommendationKey -> short German label
    param([string]$Key, [switch]$Long)
    $map = @{
        "strong_buy"   = @("Kauf+", "Starker Kauf")
        "buy"          = @("Kauf", "Kaufen")
        "hold"         = @("Halten", "Halten")
        "underperform" = @("Schwach", "Untergewichten")
        "sell"         = @("Verkauf", "Verkaufen")
        "strong_sell"  = @("Verkauf+", "Starker Verkauf")
    }
    $k = ([string]$Key).Trim().ToLowerInvariant()
    if (-not $map.ContainsKey($k)) { return "" }
    if ($Long) { return $map[$k][1] }
    return $map[$k][0]
}

function Get-TargetUpside {
    # Analyst mean target vs. price in % (NaN when one is missing)
    param([double]$Target, [double]$Price)
    if ([double]::IsNaN($Target) -or [double]::IsNaN($Price) -or $Target -le 0 -or $Price -le 0) { return [double]::NaN }
    return ($Target / $Price - 1.0) * 100.0
}

function Get-RangePosition {
    # v4.9.5: where the price sits in the 52-week range: 0 = low, 1 = high
    # (clamped); NaN without a valid range
    param([double]$Price, [double]$Low, [double]$High)
    if ([double]::IsNaN($Price) -or $Low -le 0 -or $High -le 0 -or $High -le $Low -or $Price -le 0) { return [double]::NaN }
    $f = ($Price - $Low) / ($High - $Low)
    return [math]::Max(0.0, [math]::Min(1.0, $f))
}

function Get-EarningsBadge {
    # Quarterly figures within WindowDays: @{ Days; Text; Date }, else $null
    param([string]$EarningsDate, [string]$AsOf = "", [int]$WindowDays = 7)
    if (-not $EarningsDate) { return $null }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $now = if ($AsOf) { [DateTime]::ParseExact($AsOf, "yyyy-MM-dd", $inv) } else { (Get-Date).Date }
    $d = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($EarningsDate, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { return $null }
    $days = [int]($d - $now).TotalDays
    if ($days -lt 0 -or $days -gt $WindowDays) { return $null }
    $txt = if ($days -eq 0) { "heute" } elseif ($days -eq 1) { "morgen" } else { "in $days T" }
    return [PSCustomObject]@{ Days = $days; Text = $txt; Date = $EarningsDate }
}

function Test-EventsStale {
    # Earnings / dividend dates are refreshed about once a day
    param($Entry, [int]$MaxHours = 20, [DateTime]$Now = (Get-Date))
    if ($null -eq $Entry -or -not $Entry.FetchedAt) { return $true }
    $t = [DateTime]::MinValue
    if (-not [DateTime]::TryParse([string]$Entry.FetchedAt, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$t)) { return $true }
    return (($Now - $t).TotalHours -gt $MaxHours)
}

function Get-SplitFactorAfter {
    # Product of all split ratios AFTER Date: a booking on Date for N of
    # today's shares is N / factor shares at price x factor in its own time
    param([hashtable]$Splits, [string]$Ticker, [string]$Date)
    $f = 1.0
    foreach ($sp in @(Get-SplitEvents -Splits $Splits -Ticker $Ticker)) {
        if ([string]::CompareOrdinal([string]$sp.Date, $Date) -gt 0) { $f *= [double]$sp.Ratio }
    }
    return $f
}

function Get-EventCalendar {
    # Upcoming dates from the event store: @(@{ Date; Ticker; Kind; Days })
    param([hashtable]$Events, [string[]]$Symbols, [string]$AsOf = "", [int]$Days = 60)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $now = if ($AsOf) { [DateTime]::ParseExact($AsOf, "yyyy-MM-dd", $inv) } else { (Get-Date).Date }
    $end = $now.AddDays($Days)
    $out = @()
    foreach ($s in @($Symbols | Where-Object { $_ } | ForEach-Object { ([string]$_).ToUpperInvariant() } | Sort-Object -Unique)) {
        $e = $Events[$s]
        if ($null -eq $e) { continue }
        foreach ($pair in @(@("EarningsDate", "Quartalszahlen"), @("ExDividendDate", "Ex-Tag"), @("DividendDate", "Zahltag"))) {
            $v = [string]$e.($pair[0])
            if (-not $v) { continue }
            $d = [DateTime]::MinValue
            if (-not [DateTime]::TryParseExact($v, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { continue }
            if ($d -lt $now -or $d -gt $end) { continue }
            $out += [PSCustomObject]@{ Date = $v; Ticker = $s; Kind = $pair[1]; Days = [int]($d - $now).TotalDays }
        }
    }
    return @($out | Sort-Object -Property @{ Expression = { $_.Date } }, @{ Expression = { $_.Ticker } })
}

function Test-ClosedPollSkip {
    # Poll less while every market of interest is closed: $true = skip this poll
    param([string[]]$States, [DateTime]$LastData, [int]$ClosedMinutes, [DateTime]$Now = (Get-Date))
    if ($ClosedMinutes -le 0 -or @($States).Count -eq 0) { return $false }
    foreach ($s in @($States)) { if ($s -ne "CLOSED") { return $false } }
    return (($Now - $LastData).TotalMinutes -lt $ClosedMinutes)
}

function ConvertTo-DailyCacheEntry {
    # daily bars + signals of one ticker, as stored in daily_cache.json
    param($Bars, $Sig, [string]$Day)
    if ($null -eq $Bars) { return $null }
    $r2 = { param($a) @(@($a) | ForEach-Object { [math]::Round([double]$_, 4) }) }
    $sup = [double]::NaN; $res = [double]::NaN
    if ($null -ne $Sig -and $null -ne $Sig.Support) { $sup = [double]$Sig.Support.Support; $res = [double]$Sig.Support.Resistance }
    return [PSCustomObject]@{
        Day = $Day; Currency = [string]$Bars.Currency
        Dates = @($Bars.Dates); Close = (& $r2 $Bars.Close); High = (& $r2 $Bars.High); Low = (& $r2 $Bars.Low); Volume = @(@($Bars.Volume) | ForEach-Object { [math]::Round([double]$_) })
        Score = $(if ($null -ne $Sig) { [int]$Sig.Score } else { 0 }); Summary = $(if ($null -ne $Sig) { [string]$Sig.Summary } else { "" })
        Positive = $(if ($null -ne $Sig) { [int]$Sig.Positive } else { 0 }); Negative = $(if ($null -ne $Sig) { [int]$Sig.Negative } else { 0 })
        Support = $(if ([double]::IsNaN($sup)) { $null } else { [math]::Round($sup, 4) }); Resistance = $(if ([double]::IsNaN($res)) { $null } else { [math]::Round($res, 4) })
    }
}

function Test-DailyCacheFresh {
    param($Entry, [string]$Day)
    return ($null -ne $Entry -and [string]$Entry.Day -eq $Day -and @($Entry.Close).Count -ge 30)
}

# ---- provider layer (groundwork): every data request is built here ----
function Get-DataProviders { return @("Yahoo", "TwelveData", "Finnhub") }

function Get-ProviderUrl {
    # Kind: Chart (Range, Interval), Daily (1y daily bars), Search (news), Quote
    # Provider: Yahoo for now; V6 adds Twelve Data / Finnhub behind the same call
    param([string]$Kind, [string]$Symbol, [string]$Range = "1y", [string]$Interval = "1d", [int]$NewsCount = 10, [string]$Provider = "Yahoo")
    $s = [Uri]::EscapeDataString(([string]$Symbol).Trim())
    switch ($Kind) {
        "Daily"  { return "https://query1.finance.yahoo.com/v8/finance/chart/{0}?interval=1d&range={1}" -f $s, $Range }
        "Chart"  { return "https://query1.finance.yahoo.com/v8/finance/chart/{0}?interval={1}&range={2}" -f $s, $Interval, $Range }
        "Search" { return "https://query1.finance.yahoo.com/v1/finance/search?q={0}&quotesCount=0&newsCount={1}" -f $s, $NewsCount }
        default  { return "" }
    }
}

function Get-ProviderOfUrl {
    # host -> provider name for the request budget ("Yahoo", "RSS: derstandard.at", ...)
    param([string]$Url)
    $u = $null
    if (-not [Uri]::TryCreate([string]$Url, [UriKind]::Absolute, [ref]$u)) { return "?" }
    $h = $u.Host.ToLowerInvariant()
    if ($h -like "*finance.yahoo.com" -or $h -like "*yahoo.com") { return "Yahoo" }
    if ($h -like "*twelvedata.com") { return "TwelveData" }
    if ($h -like "*finnhub.io") { return "Finnhub" }
    return "RSS: " + ($h -replace '^www\.', '')
}

# V6.0: data providers (Twelve Data, Finnhub) and deeper ticker analysis
# Free tiers (checked 2026-11): Twelve Data Basic = 8 credits / min, 800 / day,
# US markets only, no earnings; Finnhub free = 60 calls / min, basic financials,
# earnings surprises (last 4 quarters), recommendation trends. Everything else
# is probed with the user's key (Test-Providers) and only used when it works.
function Get-ProviderLimits {
    # requests per minute / per day we allow ourselves (a little below the plan)
    return @{
        "TwelveData" = [PSCustomObject]@{ PerMin = 7; PerDay = 780 }
        "Finnhub"    = [PSCustomObject]@{ PerMin = 55; PerDay = 0 }
    }
}

function Test-UsSymbol {
    # Yahoo symbol without exchange suffix and not an index / FX pair -> US listing
    param([string]$Symbol)
    $s = ([string]$Symbol).Trim().ToUpperInvariant()
    return ($s -match '^[A-Z][A-Z0-9\-]{0,9}$')
}

function ConvertTo-ProviderSymbol {
    # Yahoo symbol -> provider symbol; "" when the free tier does not cover it
    param([string]$Symbol, [string]$Provider)
    $s = ([string]$Symbol).Trim().ToUpperInvariant()
    if (-not (Test-UsSymbol $s)) { return "" }
    if ($Provider -eq "TwelveData") { return ($s -replace '-', '.') }   # BRK-B -> BRK.B
    return ($s -replace '-', '.')
}

function Get-ProviderRequestUrl {
    # Twelve Data / Finnhub URLs (the key is a query parameter; log lines are redacted)
    param([string]$Provider, [string]$Kind, [string]$Symbol, [string]$Key, [string]$From = "", [string]$To = "")
    $k = [Uri]::EscapeDataString([string]$Key)
    $s = [Uri]::EscapeDataString([string]$Symbol)
    if ($Provider -eq "TwelveData") {
        switch ($Kind) {
            "Daily" { return "https://api.twelvedata.com/time_series?symbol={0}&interval=1day&outputsize=260&apikey={1}" -f $s, $k }
            "Quote" { return "https://api.twelvedata.com/quote?symbol={0}&apikey={1}" -f $s, $k }
        }
        return ""
    }
    switch ($Kind) {
        "Daily"    { return "https://finnhub.io/api/v1/stock/candle?symbol={0}&resolution=D&from={1}&to={2}&token={3}" -f $s, $From, $To, $k }
        "Quote"    { return "https://finnhub.io/api/v1/quote?symbol={0}&token={1}" -f $s, $k }
        "Metric"   { return "https://finnhub.io/api/v1/stock/metric?symbol={0}&metric=all&token={1}" -f $s, $k }
        "Earnings" { return "https://finnhub.io/api/v1/stock/earnings?symbol={0}&token={1}" -f $s, $k }
        "Calendar" { return "https://finnhub.io/api/v1/calendar/earnings?symbol={0}&from={1}&to={2}&token={3}" -f $s, $From, $To, $k }
        "Recommendation" { return "https://finnhub.io/api/v1/stock/recommendation?symbol={0}&token={1}" -f $s, $k }
        "PriceTarget"    { return "https://finnhub.io/api/v1/stock/price-target?symbol={0}&token={1}" -f $s, $k }
    }
    return ""
}

function Hide-ApiKeys {
    # log lines never contain keys: apikey=..., token=...
    param([string]$Text)
    return ([string]$Text -replace '(?i)\b(apikey|token|api_key)=[^&\s"'']+', '$1=***' -replace '(?i)([?&]t)=[^&\s"'']+', '$1=***')
}

function Get-ProviderError {
    # provider answer -> "" (fine) or an error text (Twelve Data sends errors with HTTP 200)
    param($Json)
    if ($null -eq $Json) { return "keine Antwort" }
    if ($Json -is [string]) { return "unerwartete Antwort" }
    if ($null -ne $Json.PSObject.Properties["status"] -and [string]$Json.status -eq "error") { return ("{0} {1}" -f [string]$Json.code, [string]$Json.message).Trim() }
    if ($null -ne $Json.PSObject.Properties["error"] -and [string]$Json.error) { return [string]$Json.error }
    if ($null -ne $Json.PSObject.Properties["s"] -and [string]$Json.s -eq "no_data") { return "keine Daten" }
    return ""
}

function ConvertFrom-TwelveDataSeries {
    # /time_series (1day) -> bars like ConvertFrom-YahooOhlc (oldest first)
    param($Json)
    if ((Get-ProviderError $Json) -or $null -eq $Json.values) { return $null }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $vals = @($Json.values)
    [array]::Reverse($vals)
    $o = [PSCustomObject]@{ Dates = @(); Open = @(); High = @(); Low = @(); Close = @(); Volume = @(); Currency = ""; Name = ""; Source = "TwelveData" }
    $num = { param($x) $d = 0.0; if ([double]::TryParse([string]$x, [System.Globalization.NumberStyles]::Float, $inv, [ref]$d)) { $d } else { [double]::NaN } }
    $aD = @(); $aO = @(); $aH = @(); $aL = @(); $aC = @(); $aV = @()
    foreach ($v in $vals) {
        $c0 = & $num $v.close
        if ([double]::IsNaN($c0) -or $c0 -le 0) { continue }
        $aD += ([string]$v.datetime).Substring(0, 10); $aC += $c0
        $o0 = & $num $v.open; $h0 = & $num $v.high; $l0 = & $num $v.low; $v0 = & $num $v.volume
        $aO += $(if ([double]::IsNaN($o0)) { $c0 } else { $o0 }); $aH += $(if ([double]::IsNaN($h0)) { $c0 } else { $h0 }); $aL += $(if ([double]::IsNaN($l0)) { $c0 } else { $l0 }); $aV += $(if ([double]::IsNaN($v0)) { 0.0 } else { $v0 })
    }
    if ($aC.Count -eq 0) { return $null }
    $o.Dates = $aD; $o.Open = [double[]]$aO; $o.High = [double[]]$aH; $o.Low = [double[]]$aL; $o.Close = [double[]]$aC; $o.Volume = [double[]]$aV
    if ($null -ne $Json.meta) { $o.Currency = [string]$Json.meta.currency; $o.Name = [string]$Json.meta.symbol }
    return $o
}

function ConvertFrom-FinnhubCandles {
    # /stock/candle -> bars (dates in UTC; daily bars have no time of day)
    param($Json, [string]$Currency = "USD")
    if ((Get-ProviderError $Json) -or $null -eq $Json.c -or $null -eq $Json.t) { return $null }
    $n = [math]::Min(@($Json.c).Count, @($Json.t).Count)
    if ($n -eq 0) { return $null }
    $o = [PSCustomObject]@{ Dates = @(); Open = @(); High = @(); Low = @(); Close = @(); Volume = @(); Currency = $Currency; Name = ""; Source = "Finnhub" }
    $aD = @(); $aC = @(); $aO = @(); $aH = @(); $aL = @(); $aV = @()
    for ($i = 0; $i -lt $n; $i++) {
        $c0 = [double]$Json.c[$i]
        if ($c0 -le 0) { continue }
        $aD += [DateTimeOffset]::FromUnixTimeSeconds([long]$Json.t[$i]).UtcDateTime.ToString("yyyy-MM-dd"); $aC += $c0
        $aO += $(if ($null -ne $Json.o) { [double]$Json.o[$i] } else { $c0 }); $aH += $(if ($null -ne $Json.h) { [double]$Json.h[$i] } else { $c0 })
        $aL += $(if ($null -ne $Json.l) { [double]$Json.l[$i] } else { $c0 }); $aV += $(if ($null -ne $Json.v) { [double]$Json.v[$i] } else { 0.0 })
    }
    $o.Dates = $aD; $o.Open = [double[]]$aO; $o.High = [double[]]$aH; $o.Low = [double[]]$aL; $o.Close = [double[]]$aC; $o.Volume = [double[]]$aV
    return $o
}

function Test-ProviderBudget {
    # may one more request go to this provider? Log = @(@{ T; P }), DayCount =
    # requests already sent today (kept across restarts)
    param($Log, [string]$Provider, [DateTime]$Now = (Get-Date), [int]$DayCount = 0)
    $lim = (Get-ProviderLimits)[$Provider]
    if ($null -eq $lim) { return [PSCustomObject]@{ Ok = $true; Reason = "" } }
    $lastMin = @(@($Log) | Where-Object { $null -ne $_ -and [string]$_.P -eq $Provider -and ($Now - [DateTime]$_.T).TotalSeconds -lt 60 }).Count
    if ($lim.PerDay -gt 0 -and $DayCount -ge $lim.PerDay) { return [PSCustomObject]@{ Ok = $false; Reason = ("{0}: Tageslimit erreicht ({1}) - wieder ab morgen" -f $Provider, $lim.PerDay) } }
    if ($lastMin -ge $lim.PerMin) { return [PSCustomObject]@{ Ok = $false; Reason = ("{0}: Minutenlimit erreicht ({1}) - kurz warten" -f $Provider, $lim.PerMin) } }
    return [PSCustomObject]@{ Ok = $true; Reason = "" }
}

function Format-ProviderReport {
    # probe results @(@{ Provider; Kind; Ok; Detail }) -> text for the user
    param($Results)
    $lab = @{ Daily = "Tageskurse (Verlauf)"; Quote = "Kurs"; Metric = "Kennzahlen + Verlauf"; Earnings = "Quartalszahlen (Überraschung)"; Calendar = "Termine der Quartalszahlen"; Recommendation = "Analysten-Empfehlungen"; PriceTarget = "Kursziele" }
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($grp in @(@($Results) | Group-Object -Property Provider)) {
        $lines.Add([string]$grp.Name)
        foreach ($r in $grp.Group) { $lines.Add(("  {0} {1,-32} {2}" -f $(if ($r.Ok) { "OK" } else { "--" }), $lab[[string]$r.Kind], [string]$r.Detail).TrimEnd()) }
        $lines.Add("")
    }
    return ($lines.ToArray() -join "`r`n").TrimEnd()
}

function ConvertFrom-FinnhubMetricSeries {
    # /stock/metric?metric=all -> @{ Annual = rows; Quarterly = valuation history }
    # Annual rows: @{ Key; Label; Points = @(@{ Year; Value }) } newest year last
    param($Json, [int]$Years = 5)
    $res = [PSCustomObject]@{ Annual = @(); Quarterly = @() }
    if ((Get-ProviderError $Json) -or $null -eq $Json.series) { return $res }
    $keys = @(@("pe", "KGV", "Ratio"), @("ps", "KUV", "Ratio"), @("pb", "KBV", "Ratio"), @("grossMargin", "Bruttomarge", "Pct"), @("operatingMargin", "Operative Marge", "Pct"),
              @("netMargin", "Nettomarge", "Pct"), @("roe", "Eigenkapitalrendite", "Pct"), @("eps", "Gewinn je Aktie", "Plain"), @("currentRatio", "Liquidität (Current Ratio)", "Ratio"), @("totalDebtToEquity", "Verschuldung (FK/EK)", "Ratio"))
    $an = $Json.series.annual
    if ($null -ne $an) {
        foreach ($k in $keys) {
            $pp = $an.PSObject.Properties[$k[0]]
            if ($null -eq $pp -or $null -eq $pp.Value) { continue }
            $pts = @(@($pp.Value) | Where-Object { $null -ne $_ -and $null -ne $_.v -and $_.period } | ForEach-Object { [PSCustomObject]@{ Year = ([string]$_.period).Substring(0, 4); Value = [double]$_.v } } | Sort-Object Year)
            if ($pts.Count -eq 0) { continue }
            # margins may come as fractions (0.25) or percent (25) - show percent
            if ($k[2] -eq "Pct" -and @($pts | Where-Object { [math]::Abs($_.Value) -gt 1.5 }).Count -eq 0) { foreach ($pt in $pts) { $pt.Value = $pt.Value * 100 } }
            $res.Annual += [PSCustomObject]@{ Key = $k[0]; Label = $k[1]; Kind = $k[2]; Points = @($pts | Select-Object -Last $Years) }
        }
    }
    # quarterly P/E, P/S, P/B as valuation history (same shape as fund_history)
    $q = $Json.series.quarterly
    if ($null -ne $q) {
        $byDate = @{}
        foreach ($m in @(@("pe", "TrailingPE"), @("ps", "PriceToSales"), @("pb", "PriceToBook"))) {
            $pp = $q.PSObject.Properties[$m[0]]
            if ($null -eq $pp) { continue }
            foreach ($x in @($pp.Value)) {
                if ($null -eq $x -or $null -eq $x.v -or -not $x.period) { continue }
                $d = [string]$x.period
                if (-not $byDate.ContainsKey($d)) { $byDate[$d] = [ordered]@{ D = $d } }
                $byDate[$d][$m[1]] = [double]$x.v
            }
        }
        $res.Quarterly = @($byDate.Keys | Sort-Object | ForEach-Object { [PSCustomObject]$byDate[$_] })
    }
    return $res
}

function Format-SeriesTrend {
    # "25,1 → 28,4 → 31,0 (2022–2024)"; Pct values are fractions? Finnhub sends margins in %
    param($Points, [string]$Kind = "Ratio")
    $p = @($Points)
    if ($p.Count -eq 0) { return "" }
    $fmt = if ($Kind -eq "Pct") { "{0:N1}%" } else { "{0:N1}" }
    $vals = @($p | ForEach-Object { $fmt -f [double]$_.Value }) -join (" " + [string][char]0x2192 + " ")
    return "{0} ({1}{2}{3})" -f $vals, $p[0].Year, [string][char]0x2013, $p[-1].Year
}

function Get-EarningsReaction {
    # price move around a report: last close before the report day ("amc" =
    # after the close: the report day itself counts as before) to the first
    # close after it. NaN when the prices do not cover the date.
    param([string[]]$Dates, [double[]]$Closes, [string]$ReportDate, [string]$Hour = "")
    $n = [math]::Min(@($Dates).Count, @($Closes).Count)
    if ($n -lt 2 -or -not $ReportDate) { return [double]::NaN }
    $amc = ([string]$Hour -eq "amc")
    $bi = -1; $ai = -1
    for ($i = 0; $i -lt $n; $i++) {
        $c = [string]::CompareOrdinal([string]$Dates[$i], $ReportDate)
        if ($c -lt 0 -or ($amc -and $c -eq 0)) { $bi = $i }
        elseif ($ai -lt 0 -and $bi -ge 0 -and ($c -gt 0 -or (-not $amc -and $c -eq 0))) { $ai = $i }
    }
    if ($bi -lt 0 -or $ai -lt 0 -or [double]$Closes[$bi] -le 0) { return [double]::NaN }
    return ([double]$Closes[$ai] / [double]$Closes[$bi] - 1) * 100
}

function ConvertFrom-FinnhubEarnings {
    # /stock/earnings + optional /calendar/earnings (report dates) + daily
    # prices -> @(@{ Period; Actual; Estimate; SurprisePct; Date; ReactionPct }) newest first
    param($Earnings, $Calendar = $null, [string[]]$Dates = @(), [double[]]$Closes = @())
    $out = @()
    if ($null -eq $Earnings -or (Get-ProviderError $Earnings)) { return $out }
    $cal = @()
    if ($null -ne $Calendar -and $null -ne $Calendar.earningsCalendar) { $cal = @($Calendar.earningsCalendar | Where-Object { $_.date } | Sort-Object { [string]$_.date }) }
    foreach ($e in @($Earnings | Sort-Object { [string]$_.period } -Descending)) {
        if ($null -eq $e -or -not $e.period) { continue }
        $act = if ($null -ne $e.actual) { [double]$e.actual } else { [double]::NaN }
        $est = if ($null -ne $e.estimate) { [double]$e.estimate } else { [double]::NaN }
        $sp = if ($null -ne $e.surprisePercent) { [double]$e.surprisePercent } elseif (-not [double]::IsNaN($est) -and $est -ne 0 -and -not [double]::IsNaN($act)) { ($act / $est - 1) * 100 } else { [double]::NaN }
        # report = first calendar date after the quarter end (within 100 days)
        $rep = @($cal | Where-Object { [string]::CompareOrdinal([string]$_.date, [string]$e.period) -gt 0 -and ([DateTime]$_.date - [DateTime]$e.period).TotalDays -le 100 })
        $rd = if ($rep.Count -gt 0) { [string]$rep[0].date } else { "" }
        $hr = if ($rep.Count -gt 0) { [string]$rep[0].hour } else { "" }
        $rx = if ($rd) { Get-EarningsReaction -Dates $Dates -Closes $Closes -ReportDate $rd -Hour $hr } else { [double]::NaN }
        $out += [PSCustomObject]@{ Period = [string]$e.period; Actual = $act; Estimate = $est; SurprisePct = $sp; Date = $rd; ReactionPct = $rx }
    }
    return $out
}

function Get-RecommendationTrend {
    # /stock/recommendation (monthly, newest first) -> counts now, 3 months ago,
    # mean score (1 = strong buy ... 5 = strong sell) and a short trend text
    param($Json)
    $rows = @(@($Json) | Where-Object { $null -ne $_ -and $_.period } | Sort-Object { [string]$_.period } -Descending)
    if ($rows.Count -eq 0 -or (Get-ProviderError $Json)) { return $null }
    $score = {
        param($r)
        $sb = [double]$r.strongBuy; $b = [double]$r.buy; $h = [double]$r.hold; $s = [double]$r.sell; $ss = [double]$r.strongSell
        $tot = $sb + $b + $h + $s + $ss
        if ($tot -le 0) { return [double]::NaN }
        return ($sb * 1 + $b * 2 + $h * 3 + $s * 4 + $ss * 5) / $tot
    }
    $now = $rows[0]
    $old = if ($rows.Count -ge 4) { $rows[3] } else { $rows[-1] }
    $s0 = & $score $now; $s1 = & $score $old
    $trend = if ([double]::IsNaN($s0) -or [double]::IsNaN($s1) -or $rows.Count -lt 2) { "" } elseif ($s0 -lt $s1 - 0.1) { "positiver" } elseif ($s0 -gt $s1 + 0.1) { "negativer" } else { "unverändert" }
    $cnt = { param($r) "{0} {1} / {2} {3} / {4} {5}" -f ([int]$r.strongBuy + [int]$r.buy), "Kauf", [int]$r.hold, "Halten", ([int]$r.sell + [int]$r.strongSell), "Verkauf" }
    return [PSCustomObject]@{ Now = (& $cnt $now); Before = (& $cnt $old); Score = $s0; ScoreBefore = $s1; Trend = $trend; Period = [string]$now.period; PeriodBefore = [string]$old.period }
}

function Test-ProviderCacheFresh {
    # provider_cache.json entries: @{ Day; Data } - refreshed once a day
    param($Entry, [string]$Day)
    return ($null -ne $Entry -and [string]$Entry.Day -eq $Day)
}

function Test-ShortHistory {
    # v15.1: yearly values (p.a., volatility, Sharpe, VaR) from fewer days than this are hidden
    param([string]$From, [string]$To, [int]$MinDays = 90)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $a = [DateTime]::MinValue; $b = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($From, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$a)) { return $true }
    if (-not [DateTime]::TryParseExact($To, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$b)) { return $true }
    return (($b - $a).TotalDays -lt $MinDays)
}

# ------------------------------------------------------------------------------
# 20.7: data-source status. Every answer of a request is counted per source
# (Yahoo prices, Twelve Data, Finnhub, each news host ...) so one view shows
# which source works, which fails and since when.
# ------------------------------------------------------------------------------
function Get-SourceName {
    # Url -> @{ Name; Kind } (Kind: Prices / Search / Profile / Provider / News / Other)
    param([string]$Url)
    $u = $null
    if (-not [Uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$u)) { return @{ Name = "?"; Kind = "Other" } }
    $h = $u.Host.ToLowerInvariant()
    $path = $u.AbsolutePath.ToLowerInvariant()
    if ($h -match '(^|\.)finance\.yahoo\.com$') {
        $hn = $h.Split(".")[0]
        if ($path -like "/v8/finance/chart*") { return @{ Name = "Yahoo Kurse ($hn)"; Kind = "Prices" } }
        if ($path -like "*/finance/search*") { return @{ Name = "Yahoo Suche"; Kind = "Search" } }
        if ($path -like "*/finance/quotesummary*" -or $path -like "*/getcrumb*") { return @{ Name = "Yahoo Profil und Termine"; Kind = "Profile" } }
        if ($path -like "*/rss*") { return @{ Name = "News: Yahoo"; Kind = "News" } }
        return @{ Name = "Yahoo ($hn)"; Kind = "Other" }
    }
    if ($h -eq "feeds.finance.yahoo.com") { return @{ Name = "News: Yahoo"; Kind = "News" } }
    if ($h -like "*twelvedata.com") { return @{ Name = "Twelve Data"; Kind = "Provider" } }
    if ($h -like "*finnhub.io") { return @{ Name = "Finnhub"; Kind = "Provider" } }
    if ($h -like "*ntfy.sh" -or $h -like "*telegram.org") { return @{ Name = "Handy-Push"; Kind = "Other" } }
    if ($h -like "*github*") { return @{ Name = "Update-Prüfung"; Kind = "Other" } }
    if ($h.StartsWith("www.")) { $h = $h.Substring(4) }
    if ($h -eq "news.google.com") {
        # several Google News searches (e.g. site:cash.ch) are different sources: name them by the search
        $q = [System.Text.RegularExpressions.Regex]::Match($u.Query, '[?&]q=([^&]*)')
        if ($q.Success) {
            $term = [uri]::UnescapeDataString($q.Groups[1].Value.Replace("+", " ")).Trim()
            $site = [System.Text.RegularExpressions.Regex]::Match($term, 'site:(\S+)')
            $label = if ($site.Success) { $site.Groups[1].Value } else { $term }
            if ($label.Length -gt 30) { $label = $label.Substring(0, 30) }
            if ($label) { return @{ Name = "News: Google ($label)"; Kind = "News" } }
        }
    }
    return @{ Name = "News: $h"; Kind = "News" }
}

function Get-SourceOutcome {
    # one answer -> @{ Ok; Text }. 404 (unknown symbol) and 304 (unchanged feed) are not a fault of the source.
    param([int]$Code, [string]$ErrorText = "", [bool]$HasResult = $true)
    if ($Code -eq 0) { return @{ Ok = $false; Text = $(if ($ErrorText) { $ErrorText } else { "keine Antwort" }) } }
    if ($Code -eq 304 -or $Code -eq 404) { return @{ Ok = $true; Text = "" } }
    if ($Code -ge 200 -and $Code -lt 300) {
        if (-not $HasResult) { return @{ Ok = $false; Text = "Antwort nicht lesbar" } }
        return @{ Ok = $true; Text = "" }
    }
    if ($Code -eq 429) { return @{ Ok = $false; Text = "HTTP 429: zu viele Anfragen" } }
    if ($Code -eq 401 -or $Code -eq 403) { return @{ Ok = $false; Text = "HTTP ${Code}: Zugriff verweigert" } }
    if ($Code -ge 500) { return @{ Ok = $false; Text = "HTTP ${Code}: Störung beim Anbieter" } }
    return @{ Ok = $false; Text = "HTTP $Code" }
}

function Add-SourceResult {
    # counts one answer in Stats (hashtable name -> entry); returns the entry
    param([hashtable]$Stats, [string]$Url, [int]$Code, [string]$ErrorText = "", [bool]$HasResult = $true, [datetime]$At = [datetime]::MinValue)
    if ($null -eq $Stats -or -not $Url) { return $null }
    if ($At -eq [datetime]::MinValue) { $At = Get-Date }
    $src = Get-SourceName $Url
    $e = $Stats[$src.Name]
    if ($null -eq $e) {
        $e = @{ Name = $src.Name; Kind = $src.Kind; Ok = 0; Fail = 0; Streak = 0; LastOk = $null; LastFail = $null; LastError = ""; LastCode = 0; FirstFail = $null }
        $Stats[$src.Name] = $e
    }
    $o = Get-SourceOutcome -Code $Code -ErrorText $ErrorText -HasResult $HasResult
    $e.LastCode = $Code
    if ($o.Ok) { $e.Ok++; $e.Streak = 0; $e.LastOk = $At; $e.FirstFail = $null }
    else {
        $e.Fail++; $e.Streak++; $e.LastFail = $At; $e.LastError = [string]$o.Text
        if ($null -eq $e.FirstFail) { $e.FirstFail = $At }
    }
    return $e
}

function Get-SourceState {
    # OK, WARN (last answer failed), ERR (3 or more failures in a row, nothing good since)
    param($Entry)
    if ($null -eq $Entry) { return "INFO" }
    if ([int]$Entry.Streak -ge 3) { return "ERR" }
    if ([int]$Entry.Streak -gt 0) { return "WARN" }
    return "OK"
}

function Format-SourceAge {
    param($At, [datetime]$Now)
    if ($null -eq $At) { return "-" }
    $m = ($Now - [datetime]$At).TotalMinutes
    if ($m -lt 1) { return "gerade" }
    if ($m -lt 90) { return ("vor {0:0} Min" -f $m) }
    if ($m -lt 48 * 60) { return ("vor {0:0} Std" -f ($m / 60)) }
    return ("vor {0:0} Tagen" -f ($m / 1440))
}

function Get-SourceRows {
    # entries sorted: faults first, then by kind and name
    param([hashtable]$Stats, [datetime]$Now)
    $order = @{ "ERR" = 0; "WARN" = 1; "OK" = 2; "INFO" = 3 }
    $kinds = @{ "Prices" = 0; "Provider" = 1; "Profile" = 2; "Search" = 3; "News" = 4; "Other" = 5 }
    $rows = foreach ($e in @($Stats.Values)) {
        $st = Get-SourceState $e
        [PSCustomObject]@{
            Name = [string]$e.Name; Kind = [string]$e.Kind; State = $st; Ok = [int]$e.Ok; Fail = [int]$e.Fail; Streak = [int]$e.Streak
            LastOk = (Format-SourceAge $e.LastOk $Now); LastFail = (Format-SourceAge $e.LastFail $Now); Error = [string]$e.LastError; LastCode = [int]$e.LastCode
            Since = $(if ($st -ne "OK" -and $null -ne $e.FirstFail) { Format-SourceAge $e.FirstFail $Now } else { "" })
        }
    }
    return @($rows | Sort-Object @{ Expression = { $order[$_.State] } }, @{ Expression = { $kinds[$_.Kind] } }, Name)
}

function Format-SourceReport {
    # text for the Datenquellen window and the diagnostics ZIP
    param([hashtable]$Stats, [datetime]$Now, [datetime]$Since = [datetime]::MinValue)
    $rows = @(Get-SourceRows -Stats $Stats -Now $Now)
    $lines = New-Object System.Collections.Generic.List[string]
    $bad = @($rows | Where-Object { $_.State -eq "ERR" }).Count; $warn = @($rows | Where-Object { $_.State -eq "WARN" }).Count
    $head = if ($rows.Count -eq 0) { "Datenquellen: noch keine Anfragen" } elseif ($bad -gt 0) { "Datenquellen: {0} gestört, {1} mit letztem Fehler" -f $bad, $warn } elseif ($warn -gt 0) { "Datenquellen: {0} mit letztem Fehler" -f $warn } else { "Datenquellen: alle in Ordnung" }
    $lines.Add($head)
    if ($Since -ne [datetime]::MinValue) { $lines.Add(("Gezählt seit {0:dd.MM.yyyy HH:mm} (Start des Widgets)" -f $Since)) }
    $lines.Add("")
    $sym = @{ "OK" = "OK  "; "WARN" = "!!  "; "ERR" = "XX  "; "INFO" = "    " }
    foreach ($r in $rows) {
        $lines.Add(("{0}{1,-34} {2,5} ok {3,4} Fehler   letzte Antwort ok: {4}" -f $sym[$r.State], $r.Name, $r.Ok, $r.Fail, $r.LastOk).TrimEnd())
        if ($r.State -ne "OK" -and $r.Error) {
            $tail = if ($r.Streak -gt 1) { " ({0}x hintereinander, seit {1})" -f $r.Streak, $r.Since } else { "" }
            $lines.Add(("      Fehler {0}: {1}{2}" -f $r.LastFail, $r.Error, $tail))
            if ($r.Kind -eq "News" -and ($r.LastCode -eq 401 -or $r.LastCode -eq 403) -and $r.Streak -ge 3) { $lines.Add("      Die Seite sperrt das Widget. Unter Einstellungen > News-Feeds verwalten kannst du die Quelle ausschalten.") }
            if ($r.LastCode -eq 429) { $lines.Add("      Der Anbieter bremst. Das Widget wartet automatisch länger zwischen den Anfragen.") }
        }
    }
    $lines.Add("")
    $lines.Add("OK = letzte Antwort in Ordnung, !! = letzte Antwort fehlerhaft, XX = 3 oder mehr Fehler hintereinander.")
    $lines.Add("Yahoo Kurse: fällt query1 aus, versucht das Widget query2 (und umgekehrt).")
    return ($lines -join "`r`n")
}

