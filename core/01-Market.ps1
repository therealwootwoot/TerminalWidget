# ==============================================================================
# core\01-Market.ps1
# Market hours, exchange time zones (DST-aware), holiday calendars
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

# Market hours (from meta.currentTradingPeriod, all timestamps in unix seconds)
function Get-TodSec {
    # Seconds since exchange-local midnight
    param([long]$TsSec, [int]$Off)
    $x = ($TsSec + $Off) % 86400
    if ($x -lt 0) { $x += 86400 }
    return [int]$x
}

# Exchange time zones: DST-aware session math (v2.8). Yahoo only reports the
# CURRENT gmtoffset; cached bars from before a DST switch (US and EU switch on
# different dates!) were classified one hour off.
$script:TzCache = @{}

$script:IanaToWindowsTz = @{
    "America/New_York"    = "Eastern Standard Time"
    "America/Toronto"     = "Eastern Standard Time"
    "America/Chicago"     = "Central Standard Time"
    "America/Los_Angeles" = "Pacific Standard Time"
    "America/Sao_Paulo"   = "E. South America Standard Time"
    "Europe/London"       = "GMT Standard Time"
    "Europe/Dublin"       = "GMT Standard Time"
    "Europe/Lisbon"       = "GMT Standard Time"
    "Europe/Zurich"       = "W. Europe Standard Time"
    "Europe/Berlin"       = "W. Europe Standard Time"
    "Europe/Amsterdam"    = "W. Europe Standard Time"
    "Europe/Rome"         = "W. Europe Standard Time"
    "Europe/Milan"        = "W. Europe Standard Time"
    "Europe/Stockholm"    = "W. Europe Standard Time"
    "Europe/Oslo"         = "W. Europe Standard Time"
    "Europe/Vienna"       = "W. Europe Standard Time"
    "Europe/Paris"        = "Romance Standard Time"
    "Europe/Brussels"     = "Romance Standard Time"
    "Europe/Madrid"       = "Romance Standard Time"
    "Europe/Copenhagen"   = "Romance Standard Time"
    "Europe/Helsinki"     = "FLE Standard Time"
    "Europe/Warsaw"       = "Central European Standard Time"
    "Asia/Tokyo"          = "Tokyo Standard Time"
    "Asia/Hong_Kong"      = "China Standard Time"
    "Asia/Shanghai"       = "China Standard Time"
    "Asia/Singapore"      = "Singapore Standard Time"
    "Asia/Kolkata"        = "India Standard Time"
    "Asia/Seoul"          = "Korea Standard Time"
    "Australia/Sydney"    = "AUS Eastern Standard Time"
}

function Get-ExchangeTimeZone {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $null }
    if ($script:TzCache.ContainsKey($Name)) { return $script:TzCache[$Name] }
    $tz = $null
    # Windows id from the map first (works in 5.1 and 7 on Windows); the IANA id
    # directly only for zones not in the map (.NET 6+ knows them). v4.0.1: the
    # other order made 5.1 throw - caught, but logged as an error at every start.
    $ids = @()
    if ($script:IanaToWindowsTz.ContainsKey($Name)) { $ids += $script:IanaToWindowsTz[$Name] }
    $ids += $Name
    foreach ($id in $ids) {
        try { $tz = [System.TimeZoneInfo]::FindSystemTimeZoneById($id) }
        catch {
            # an unknown id is expected here: keep it out of $Error / widget.log
            $tz = $null
            if ($Error.Count -gt 0) { $Error.RemoveAt(0) }
        }
        if ($null -ne $tz) { break }
    }
    $script:TzCache[$Name] = $tz
    return $tz
}

function Get-TpOffsetAt {
    # UTC offset (seconds) of the exchange at a given moment
    param($Tp, [long]$TsSec)
    if ($null -ne $Tp.Tz) {
        try { return [int]$Tp.Tz.GetUtcOffset([DateTimeOffset]::FromUnixTimeSeconds($TsSec)).TotalSeconds } catch { }
    }
    return [int]$Tp.GmtOffset
}

function Get-TradingPeriodInfo {
    param($Meta)
    if ($null -eq $Meta) { return $null }
    $ctp = $Meta.currentTradingPeriod
    if ($null -eq $ctp -or $null -eq $ctp.regular -or $null -eq $ctp.regular.start -or $null -eq $ctp.regular.end) { return $null }
    $off = if ($null -ne $Meta.gmtoffset) { [int]$Meta.gmtoffset } elseif ($null -ne $ctp.regular.gmtoffset) { [int]$ctp.regular.gmtoffset } else { 0 }
    $regS  = [long]$ctp.regular.start
    $regE  = [long]$ctp.regular.end
    $preS  = if ($null -ne $ctp.pre -and $null -ne $ctp.pre.start -and [long]$ctp.pre.start -gt 0) { [long]$ctp.pre.start } else { $regS }
    $postE = if ($null -ne $ctp.post -and $null -ne $ctp.post.end -and [long]$ctp.post.end -gt 0) { [long]$ctp.post.end } else { $regE }
    $exch  = if ($Meta.fullExchangeName) { [string]$Meta.fullExchangeName } elseif ($Meta.exchangeName) { [string]$Meta.exchangeName } else { "" }
    $is247 = (($regE - $regS) -ge 86000) -or ([string]$Meta.instrumentType -eq "CRYPTOCURRENCY")
    $tzName = [string]$Meta.exchangeTimezoneName
    $tp = @{
        RegStart    = $regS
        RegEnd      = $regE
        PreStart    = $preS
        PostEnd     = $postE
        HasPre      = ($preS -lt $regS)
        HasPost     = ($postE -gt $regE)
        GmtOffset   = $off
        Is247       = $is247
        Exchange    = $exch
        TzName      = $tzName
        Tz          = (Get-ExchangeTimeZone -Name $tzName)
        HolidayCal  = (Get-HolidayCalendarKey -ExchangeCode ([string]$Meta.exchangeName) -TzName $tzName)
    }
    # Local opening/closing time, using the offset valid AT that moment
    $tp.RegStartTod = Get-TodSec -TsSec $regS -Off (Get-TpOffsetAt -Tp $tp -TsSec $regS)
    $tp.RegEndTod   = Get-TodSec -TsSec $regE -Off (Get-TpOffsetAt -Tp $tp -TsSec $regE)
    return $tp
}

function Get-BarSession {
    # "R" = regular session, "PRE" / "POST" = extended hours
    param([long]$TsSec, $Tp)
    if ($null -eq $Tp -or $Tp.Is247 -or -not ($Tp.HasPre -or $Tp.HasPost) -or $Tp.RegStartTod -ge $Tp.RegEndTod) { return "R" }
    $off = if ($null -ne $Tp.Tz) { Get-TpOffsetAt -Tp $Tp -TsSec $TsSec } else { $Tp.GmtOffset }
    $tod = ($TsSec + $off) % 86400
    if ($tod -lt 0) { $tod += 86400 }
    if ($tod -lt $Tp.RegStartTod) { return "PRE" }
    if ($tod -ge $Tp.RegEndTod) { return "POST" }
    return "R"
}

function Test-ExchangeWeekend {
    param([long]$TsSec, [int]$Off)
    $dow = [DateTimeOffset]::FromUnixTimeSeconds($TsSec + $Off).DayOfWeek
    return ($dow -eq [DayOfWeek]::Saturday -or $dow -eq [DayOfWeek]::Sunday)
}

function Get-NextRegularOpen {
    # Same LOCAL opening time on the next trading day (weekends and the known
    # exchange holidays skipped). Stepping by 86400 s alone drifted by an hour
    # across DST switches.
    param($Tp, [long]$NowSec)
    $t = [long]$Tp.RegStart
    $guard = 0
    while (($t -le $NowSec -or (Test-ExchangeWeekend -TsSec $t -Off (Get-TpOffsetAt -Tp $Tp -TsSec $t)) -or (Get-ExchangeHoliday -Tp $Tp -TsSec $t)) -and $guard -lt 21) {
        $offBefore = Get-TpOffsetAt -Tp $Tp -TsSec $t
        $t += 86400
        $t += $offBefore - (Get-TpOffsetAt -Tp $Tp -TsSec $t)
        $guard++
    }
    return $t
}

# Exchange holiday calendars (v2.9). Rule based (incl. Easter), so they work for
# every year: NYSE/Nasdaq (US), Xetra/Frankfurt (DE), SIX (CH), LSE (UK) and
# Wiener Boerse (AT). Only full closures; early closes come from Yahoo's
# trading period of the day. Weekend dates are irrelevant and not listed.
$script:HolidayCache = @{}

function Get-EasterSunday {
    # Anonymous Gregorian algorithm (Meeus/Jones/Butcher)
    param([int]$Year)
    $a = $Year % 19
    $b = [math]::Floor($Year / 100)
    $c = $Year % 100
    $d = [math]::Floor($b / 4)
    $e = $b % 4
    $f = [math]::Floor(($b + 8) / 25)
    $g = [math]::Floor(($b - $f + 1) / 3)
    $h = (19 * $a + $b - $d - $g + 15) % 30
    $i = [math]::Floor($c / 4)
    $k = $c % 4
    $l = (32 + 2 * $e + 2 * $i - $h - $k) % 7
    $m = [math]::Floor(($a + 11 * $h + 22 * $l) / 451)
    $month = [math]::Floor(($h + $l - 7 * $m + 114) / 31)
    $day = (($h + $l - 7 * $m + 114) % 31) + 1
    return (New-Object DateTime($Year, [int]$month, [int]$day))
}

function Get-NthWeekday {
    # N-th weekday of a month (N = -1: last one)
    param([int]$Year, [int]$Month, [DayOfWeek]$Day, [int]$N)
    if ($N -gt 0) {
        $d = New-Object DateTime($Year, $Month, 1)
        while ($d.DayOfWeek -ne $Day) { $d = $d.AddDays(1) }
        return $d.AddDays(7 * ($N - 1))
    }
    $d = (New-Object DateTime($Year, $Month, 1)).AddMonths(1).AddDays(-1)
    while ($d.DayOfWeek -ne $Day) { $d = $d.AddDays(-1) }
    return $d
}

function Get-UsObserved {
    # NYSE rule: Saturday -> Friday before, Sunday -> Monday after
    param([DateTime]$D)
    if ($D.DayOfWeek -eq [DayOfWeek]::Saturday) { return $D.AddDays(-1) }
    if ($D.DayOfWeek -eq [DayOfWeek]::Sunday) { return $D.AddDays(1) }
    return $D
}

function Get-HolidayCalendarKey {
    param([string]$ExchangeCode, [string]$TzName)
    $code = ([string]$ExchangeCode).ToUpper()
    if ($code -in @("NMS", "NYQ", "NGM", "NCM", "ASE", "PCX", "BTS", "NAS", "NYS", "PNK", "OQX", "OQB", "CBO")) { return "US" }
    if ($code -in @("GER", "FRA", "STU", "DUS", "MUN", "HAM", "BER", "HAN", "ETR")) { return "DE" }
    if ($code -in @("EBS", "VTX", "SWX")) { return "CH" }
    if ($code -in @("LSE", "IOB")) { return "UK" }
    if ($code -in @("VIE")) { return "AT" }
    switch ([string]$TzName) {
        "America/New_York" { return "US" }
        "Europe/Berlin"    { return "DE" }
        "Europe/Zurich"    { return "CH" }
        "Europe/London"    { return "UK" }
        "Europe/Vienna"    { return "AT" }
    }
    return ""
}

function Get-HolidayMap {
    # yyyy-MM-dd -> name, for one calendar and year (cached)
    param([string]$Cal, [int]$Year)
    $ck = "$Cal|$Year"
    if ($script:HolidayCache.ContainsKey($ck)) { return $script:HolidayCache[$ck] }
    $h = @{}
    $add = { param([DateTime]$D, [string]$Name) if ($D.DayOfWeek -ne [DayOfWeek]::Saturday -and $D.DayOfWeek -ne [DayOfWeek]::Sunday) { $h[$D.ToString("yyyy-MM-dd")] = $Name } }
    $easter = Get-EasterSunday -Year $Year
    $mk = { param([int]$M, [int]$D) New-Object DateTime($Year, $M, $D) }
    switch ($Cal) {
        "US" {
            # New Year on a Saturday is NOT moved to the Friday before (NYSE rule)
            $ny = & $mk 1 1
            if ($ny.DayOfWeek -eq [DayOfWeek]::Sunday) { $ny = $ny.AddDays(1) }
            & $add $ny "Neujahr"
            & $add (Get-NthWeekday $Year 1 ([DayOfWeek]::Monday) 3) "Martin Luther King Day"
            & $add (Get-NthWeekday $Year 2 ([DayOfWeek]::Monday) 3) "Presidents Day"
            & $add $easter.AddDays(-2) "Karfreitag"
            & $add (Get-NthWeekday $Year 5 ([DayOfWeek]::Monday) -1) "Memorial Day"
            if ($Year -ge 2022) { & $add (Get-UsObserved (& $mk 6 19)) "Juneteenth" }
            & $add (Get-UsObserved (& $mk 7 4)) "Independence Day"
            & $add (Get-NthWeekday $Year 9 ([DayOfWeek]::Monday) 1) "Labor Day"
            & $add (Get-NthWeekday $Year 11 ([DayOfWeek]::Thursday) 4) "Thanksgiving"
            & $add (Get-UsObserved (& $mk 12 25)) "Weihnachten"
        }
        "DE" {
            & $add (& $mk 1 1) "Neujahr"
            & $add $easter.AddDays(-2) "Karfreitag"
            & $add $easter.AddDays(1) "Ostermontag"
            & $add (& $mk 5 1) "Tag der Arbeit"
            & $add (& $mk 12 24) "Heiligabend"
            & $add (& $mk 12 25) "1. Weihnachtstag"
            & $add (& $mk 12 26) "2. Weihnachtstag"
            & $add (& $mk 12 31) "Silvester"
        }
        "CH" {
            & $add (& $mk 1 1) "Neujahr"
            & $add (& $mk 1 2) "Berchtoldstag"
            & $add $easter.AddDays(-2) "Karfreitag"
            & $add $easter.AddDays(1) "Ostermontag"
            & $add (& $mk 5 1) "Tag der Arbeit"
            & $add $easter.AddDays(39) "Auffahrt"
            & $add $easter.AddDays(50) "Pfingstmontag"
            & $add (& $mk 8 1) "Bundesfeier"
            & $add (& $mk 12 24) "Heiligabend"
            & $add (& $mk 12 25) "Weihnachten"
            & $add (& $mk 12 26) "Stephanstag"
            & $add (& $mk 12 31) "Silvester"
        }
        "UK" {
            $ny = & $mk 1 1
            if ($ny.DayOfWeek -eq [DayOfWeek]::Saturday) { $ny = $ny.AddDays(2) } elseif ($ny.DayOfWeek -eq [DayOfWeek]::Sunday) { $ny = $ny.AddDays(1) }
            & $add $ny "New Year's Day"
            & $add $easter.AddDays(-2) "Good Friday"
            & $add $easter.AddDays(1) "Easter Monday"
            & $add (Get-NthWeekday $Year 5 ([DayOfWeek]::Monday) 1) "Early May Bank Holiday"
            & $add (Get-NthWeekday $Year 5 ([DayOfWeek]::Monday) -1) "Spring Bank Holiday"
            & $add (Get-NthWeekday $Year 8 ([DayOfWeek]::Monday) -1) "Summer Bank Holiday"
            # Christmas / Boxing Day with substitute days
            $x = & $mk 12 25
            switch ($x.DayOfWeek) {
                ([DayOfWeek]::Friday)   { & $add $x "Christmas Day"; & $add (& $mk 12 28) "Boxing Day (Ersatz)" }
                ([DayOfWeek]::Saturday) { & $add (& $mk 12 27) "Christmas Day (Ersatz)"; & $add (& $mk 12 28) "Boxing Day (Ersatz)" }
                ([DayOfWeek]::Sunday)   { & $add (& $mk 12 26) "Boxing Day"; & $add (& $mk 12 27) "Christmas Day (Ersatz)" }
                default                 { & $add $x "Christmas Day"; & $add (& $mk 12 26) "Boxing Day" }
            }
        }
        "AT" {
            & $add (& $mk 1 1) "Neujahr"
            & $add $easter.AddDays(-2) "Karfreitag"
            & $add $easter.AddDays(1) "Ostermontag"
            & $add (& $mk 5 1) "Staatsfeiertag"
            & $add $easter.AddDays(50) "Pfingstmontag"
            & $add (& $mk 12 24) "Heiligabend"
            & $add (& $mk 12 25) "Christtag"
            & $add (& $mk 12 26) "Stefanitag"
            & $add (& $mk 12 31) "Silvester"
        }
    }
    $script:HolidayCache[$ck] = $h
    return $h
}

function Get-ExchangeLocalDate {
    param($Tp, [long]$TsSec)
    $off = Get-TpOffsetAt -Tp $Tp -TsSec $TsSec
    return [DateTimeOffset]::FromUnixTimeSeconds($TsSec + $off).UtcDateTime.Date
}

function Get-ExchangeHoliday {
    # Name of the holiday at that moment (exchange-local date) or ""
    param($Tp, [long]$TsSec)
    if ($null -eq $Tp -or [string]::IsNullOrEmpty([string]$Tp.HolidayCal)) { return "" }
    $d = Get-ExchangeLocalDate -Tp $Tp -TsSec $TsSec
    $map = Get-HolidayMap -Cal ([string]$Tp.HolidayCal) -Year $d.Year
    $k = $d.ToString("yyyy-MM-dd")
    if ($map.ContainsKey($k)) { return [string]$map[$k] }
    return ""
}

function Get-UpcomingHolidays {
    param($Tp, [long]$NowSec, [int]$Count = 3)
    $out = @()
    if ($null -eq $Tp -or [string]::IsNullOrEmpty([string]$Tp.HolidayCal)) { return $out }
    $today = Get-ExchangeLocalDate -Tp $Tp -TsSec $NowSec
    foreach ($y in @($today.Year, ($today.Year + 1))) {
        $map = Get-HolidayMap -Cal ([string]$Tp.HolidayCal) -Year $y
        foreach ($k in ($map.Keys | Sort-Object)) {
            $d = [DateTime]::ParseExact($k, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
            if ($d -ge $today) { $out += [PSCustomObject]@{ Date = $d; Name = [string]$map[$k] } }
            if ($out.Count -ge $Count) { return $out }
        }
    }
    return $out
}

function Get-MarketState {
    param($Tp, [long]$NowSec)
    if ($null -eq $Tp) { return $null }
    if ($Tp.Is247) { return @{ State = "OPEN24"; Short = "24/7"; NextSec = 0L; Holiday = "" } }
    # Exchange holiday today: closed all day, whatever the trading period says
    $hol = Get-ExchangeHoliday -Tp $Tp -TsSec $NowSec
    if ($hol) {
        return @{ State = "CLOSED"; Short = "Feiertag"; NextSec = (Get-NextRegularOpen -Tp $Tp -NowSec $NowSec); Holiday = $hol }
    }
    if ($NowSec -ge $Tp.RegStart -and $NowSec -lt $Tp.RegEnd) {
        return @{ State = "REGULAR"; Short = "Offen"; NextSec = [long]$Tp.RegEnd; Holiday = "" }
    }
    if ($Tp.HasPre -and $NowSec -ge $Tp.PreStart -and $NowSec -lt $Tp.RegStart) {
        return @{ State = "PRE"; Short = "Pre"; NextSec = [long]$Tp.RegStart; Holiday = "" }
    }
    if ($Tp.HasPost -and $NowSec -ge $Tp.RegEnd -and $NowSec -lt $Tp.PostEnd) {
        return @{ State = "POST"; Short = "Post"; NextSec = [long]$Tp.PostEnd; Holiday = "" }
    }
    $open = if ($NowSec -lt $Tp.RegStart -and -not (Get-ExchangeHoliday -Tp $Tp -TsSec $Tp.RegStart)) { [long]$Tp.RegStart } else { Get-NextRegularOpen -Tp $Tp -NowSec $NowSec }
    return @{ State = "CLOSED"; Short = "Zu"; NextSec = $open; Holiday = "" }
}

function Get-MarketCountdownText {
    # 20.12: short countdown for the tray tooltip: "schließt 2h 05m" (open) or "öffnet 14h 30m" (closed, Pre, Post)
    param($State, [long]$NowSec)
    if ($null -eq $State -or $State.State -eq "OPEN24" -or [long]$State.NextSec -le 0) { return "" }
    $left = [long]$State.NextSec - $NowSec
    if ($left -le 0) { return "" }
    $verb = switch ([string]$State.State) { "REGULAR" { "schließt" } "PRE" { "öffnet" } "POST" { "" } default { "öffnet" } }
    if (-not $verb) { return "" }
    return ("{0} {1}" -f $verb, (Format-Duration -Sec $left))
}

function Format-Duration {
    param([long]$Sec)
    if ($Sec -lt 0) { $Sec = 0 }
    $d = [math]::Floor($Sec / 86400)
    $h = [math]::Floor(($Sec % 86400) / 3600)
    $m = [math]::Floor(($Sec % 3600) / 60)
    if ($d -gt 0) { return ("{0}d {1}h" -f $d, $h) }
    if ($h -gt 0) { return ("{0}h {1:00}m" -f $h, $m) }
    if ($m -gt 0) { return ("{0}m {1:00}s" -f $m, ($Sec % 60)) }
    return ("{0}s" -f $Sec)
}

function Format-LocalTime {
    param([long]$TsSec)
    $dt = [DateTimeOffset]::FromUnixTimeSeconds($TsSec).ToLocalTime()
    if ($dt.Date -ne (Get-Date).Date) { return $dt.ToString("ddd HH:mm") }
    return $dt.ToString("HH:mm")
}

function Get-MarketHoursTooltip {
    param($Tp)
    if ($null -eq $Tp) { return "" }
    $hm = { param($s) [DateTimeOffset]::FromUnixTimeSeconds([long]$s).ToLocalTime().ToString("HH:mm") }
    $lines = New-Object System.Collections.Generic.List[string]
    $title = if ($Tp.Exchange) { $Tp.Exchange } else { "Börse" }
    if ($Tp.TzName) { $title += " ($($Tp.TzName))" }
    $lines.Add($title)
    if ($Tp.Is247) {
        $lines.Add("Handel rund um die Uhr")
    } else {
        if ($Tp.HasPre)  { $lines.Add(("Vorbörse:   {0} - {1}" -f (& $hm $Tp.PreStart), (& $hm $Tp.RegStart))) }
        $lines.Add(("Handel:      {0} - {1}" -f (& $hm $Tp.RegStart), (& $hm $Tp.RegEnd)))
        if ($Tp.HasPost) { $lines.Add(("Nachbörse:  {0} - {1}" -f (& $hm $Tp.RegEnd), (& $hm $Tp.PostEnd))) }
        $nowS = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $up = @(Get-UpcomingHolidays -Tp $Tp -NowSec $nowS -Count 3)
        if ($up.Count -gt 0) {
            $lines.Add("Nächste Feiertage ($($Tp.HolidayCal)):")
            foreach ($u in $up) { $lines.Add(("  {0}  {1}" -f $u.Date.ToString("ddd dd.MM.yyyy"), $u.Name)) }
            $lines.Add("(Ortszeit; verkürzte Handelstage nur, wenn Yahoo sie meldet)")
        } else {
            $lines.Add("(Ortszeit; kein Feiertagskalender für diese Börse)")
        }
    }
    return ($lines -join "`r`n")
}

function Get-ExchangeDay {
    # Day number in the exchange's local time (gmtoffset in seconds)
    param([long]$TsMs, [int]$GmtOffsetSec)
    return [long][math]::Floor((($TsMs / 1000.0) + $GmtOffsetSec) / 86400.0)
}

function Get-SessionPrevClose {
    # Previous session close derived from intraday bars: the last valid close
    # whose exchange-local date is before the date of the most recent bar.
    # (meta.chartPreviousClose is the close BEFORE THE REQUESTED RANGE, so for
    #  range=5d it would yield a 5-day change instead of a day change.)
    # Only regular-session bars count (pre/post bars are skipped when $Tp is given).
    param($Result, $Tp = $null)
    if ($null -eq $Result -or $null -eq $Result.timestamp) { return $null }
    if ($null -eq $Result.indicators -or $null -eq $Result.indicators.quote -or @($Result.indicators.quote).Count -eq 0) { return $null }
    $ts  = @($Result.timestamp)
    $cls = @($Result.indicators.quote[0].close)
    if ($ts.Count -lt 2) { return $null }
    $off = if ($null -ne $Result.meta.gmtoffset) { [int]$Result.meta.gmtoffset } else { 0 }

    $lastIdx = -1
    for ($k = $ts.Count - 1; $k -ge 0; $k--) {
        if ($k -lt $cls.Count -and $null -ne $cls[$k] -and (Get-BarSession -TsSec ([long]$ts[$k]) -Tp $Tp) -eq "R") { $lastIdx = $k; break }
    }
    if ($lastIdx -lt 1) { return $null }
    $lastDay = Get-ExchangeDay -TsMs (([long]$ts[$lastIdx]) * 1000) -GmtOffsetSec $off
    for ($k = $lastIdx - 1; $k -ge 0; $k--) {
        if ($null -ne $cls[$k] -and [double]$cls[$k] -gt 0 -and (Get-BarSession -TsSec ([long]$ts[$k]) -Tp $Tp) -eq "R") {
            $d = Get-ExchangeDay -TsMs (([long]$ts[$k]) * 1000) -GmtOffsetSec $off
            if ($d -lt $lastDay) { return [double]$cls[$k] }
        }
    }
    return $null
}
