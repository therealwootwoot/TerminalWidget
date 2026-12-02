# ==============================================================================
# core\09-Alerts.ps1
# Alerts: conditions, evaluation, quiet hours, expiry, combined alerts,
# templates, phone push, calendar export, summary
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

function Get-SnoozeUntil {
    # v4.9.5: "1h" / "4h" / "Tomorrow" (next day 08:00) -> DateTime; MinValue = no pause
    param([string]$Kind, [DateTime]$Now = (Get-Date))
    switch ($Kind) {
        "1h"       { return $Now.AddHours(1) }
        "4h"       { return $Now.AddHours(4) }
        "Tomorrow" { return $Now.Date.AddDays(1).AddHours(8) }
        "Week"     { return $Now.Date.AddDays(7).AddHours(8) }
        default    { return [DateTime]::MinValue }
    }
}

function Test-AlertSnoozed {
    # v4.9.5: an alert with SnoozeUntil in the future stays quiet
    param($Alert, [DateTime]$Now = (Get-Date))
    if ($null -eq $Alert -or $null -eq $Alert.PSObject.Properties["SnoozeUntil"]) { return $false }
    $v = [string]$Alert.SnoozeUntil
    if (-not $v) { return $false }
    $t = [DateTime]::MinValue
    if (-not [DateTime]::TryParse($v, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$t)) { return $false }
    return ($Now -lt $t)
}

# v4.3: more alert types, quiet hours, expiry, phone push

# Alert kinds by condition text (the order matters: "Depot Tag% >=" is a
# portfolio alert, "Tag% >=" a ticker alert)
function Get-AlertKind {
    param([string]$Condition)
    if ($Condition -like "Depot Tag%*") { return "PFPCT" }
    if ($Condition -like "Depot*")      { return "PFVAL" }
    if ($Condition -like "Tag%*")       { return "PCT" }
    if ($Condition -like "RSI*")        { return "RSI" }
    if ($Condition -like "*SMA")        { return "SMA" }
    if ($Condition -like "Trailing*")   { return "TRAIL" }
    if ($Condition -like "EK%*")        { return "EKPCT" }
    if ($Condition -eq "52W Hoch")      { return "HIGH52" }
    if ($Condition -eq "52W Tief")      { return "LOW52" }
    if ($Condition -like "Volumen*")    { return "VOL" }
    if ($Condition -like "Trend*")      { return "TREND" }   # v5.0: trend line from the chart
    return "PRICE"
}

function Get-AlertConditions {
    return @(">=", "<=", "Tag% >=", "Tag% <=", "RSI >=", "RSI <=", "> SMA", "< SMA",
             "Trailing %", "EK% >=", "EK% <=", "52W Hoch", "52W Tief", "Volumen x",
             "Depot >=", "Depot <=", "Depot Tag% >=", "Depot Tag% <=")
}

function Test-PortfolioAlertKind {
    param([string]$Kind)
    return ($Kind -eq "PFVAL" -or $Kind -eq "PFPCT")
}

function Get-AlertTargetHint {
    # What the number field means for a condition (placeholder / tooltip)
    param([string]$Condition)
    switch (Get-AlertKind $Condition) {
        "PCT"    { return "Tagesänderung in %, z. B. 5 oder -3" }
        "RSI"    { return "RSI-Wert 0-100, z. B. 70" }
        "SMA"    { return "keine Zahl nötig" }
        "TRAIL"  { return "Rückgang vom Höchstkurs in %, z. B. 8" }
        "EKPCT"  { return "Gewinn/Verlust zum Einstand in %, z. B. 20 oder -10" }
        "HIGH52" { return "Abstand zum 52W-Hoch in %, 0 = neues Hoch" }
        "LOW52"  { return "Abstand zum 52W-Tief in %, 0 = neues Tief" }
        "VOL"    { return "Vielfaches des normalen Volumens, z. B. 2" }
        "PFVAL"  { return "Depotwert in der Anzeigewährung" }
        "PFPCT"  { return "Tagesänderung des Depots in %" }
        default  { return "Kurs in der gewählten Währung" }
    }
}

function Get-AlertEvaluation {
    # Pure alert check. $Ctx (all optional, NaN = unknown):
    #   Price (in the alert currency), QuotePrice, High52, Low52 (quote currency),
    #   ChangePct, Rsi, Sma, AvgCost (alert currency), RelVol,
    #   PfValue (alert currency), PfDayPct, RsiPeriod, SmaPeriod
    # Returns @{ Ok; Value; Met; Text; Peak } - Peak = new trailing high
    param($Alert, [hashtable]$Ctx)
    $res = @{ Ok = $false; Value = [double]::NaN; Met = $false; Text = ""; Peak = [double]::NaN }
    $cond = [string]$Alert.Condition
    $t = [double]$Alert.TargetPrice
    $get = { param([string]$K) if ($Ctx.ContainsKey($K) -and $null -ne $Ctx[$K]) { return [double]$Ctx[$K] } return [double]::NaN }
    $cmp = {
        param([double]$V, [string]$Op)
        return (($Op -like "*>=*" -and $V -ge $t) -or ($Op -like "*<=*" -and $V -le $t))
    }
    $cur = [string]$Alert.Currency
    switch (Get-AlertKind $cond) {
        "TREND" {
            # v5.0: the target moves along a trend line (T1/P1, T2/P2 in ms / alert currency)
            $v = & $get "Price"; if ([double]::IsNaN($v)) { return $res }
            $nowMs = & $get "NowMs"
            if ([double]::IsNaN($nowMs)) { $nowMs = [double][DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
            $line = Get-TrendPriceAt -T1 ([long]$Alert.T1) -P1 ([double]$Alert.P1) -T2 ([long]$Alert.T2) -P2 ([double]$Alert.P2) -T ([long]$nowMs)
            if ([double]::IsNaN($line)) { return $res }
            $t = $line
            $res.Ok = $true; $res.Value = $v; $res.Met = & $cmp $v $cond
            $res.Text = "Kurs {0:N2} {1} vs. Trendlinie {2:N2} ({3})" -f $v, $cur, $line, $cond
        }
        "PCT" {
            $v = & $get "ChangePct"; if ([double]::IsNaN($v)) { return $res }
            $res.Ok = $true; $res.Value = $v; $res.Met = & $cmp $v $cond
            $res.Text = "Tagesänderung {0:+0.00;-0.00}% (Ziel {1} {2:N2}%)" -f $v, $cond.Substring(4).Trim(), $t
        }
        "RSI" {
            $v = & $get "Rsi"; if ([double]::IsNaN($v)) { return $res }
            $res.Ok = $true; $res.Value = $v; $res.Met = & $cmp $v $cond
            $res.Text = "RSI-{0} (1h) {1:N1} (Ziel {2} {3:N1})" -f [int](& $get "RsiPeriod"), $v, $cond.Substring(3).Trim(), $t
        }
        "SMA" {
            $sma = & $get "Sma"; $qp = & $get "QuotePrice"
            if ([double]::IsNaN($sma) -or $sma -le 0 -or [double]::IsNaN($qp)) { return $res }
            $dist = (($qp / $sma) - 1.0) * 100.0
            $res.Ok = $true; $res.Value = $dist
            $res.Met = if ($cond -like ">*") { $qp -gt $sma } else { $qp -lt $sma }
            $res.Text = "Kurs {0:N2} vs. SMA{1} (1h) {2:N2} ({3:+0.00;-0.00}%)" -f $qp, [int](& $get "SmaPeriod"), $sma, $dist
        }
        "TRAIL" {
            $px = & $get "Price"; if ([double]::IsNaN($px) -or $px -le 0 -or $t -le 0) { return $res }
            $peak = [double]$Alert.Peak
            if ([double]::IsNaN($peak) -or $peak -le 0 -or $px -gt $peak) { $peak = $px }
            $drop = (($px / $peak) - 1.0) * 100.0
            $stop = $peak * (1.0 - $t / 100.0)
            $res.Ok = $true; $res.Value = $drop; $res.Peak = $peak
            $res.Met = ($px -le $stop)
            $res.Text = "Kurs {0:N2} {1}, Hoch seit Start {2:N2} ({3:+0.00;-0.00}%), Stopp bei {4:N2}" -f $px, $cur, $peak, $drop, $stop
        }
        "EKPCT" {
            $px = & $get "Price"; $avg = & $get "AvgCost"
            if ([double]::IsNaN($px) -or [double]::IsNaN($avg) -or $avg -le 0) { return $res }
            $v = (($px / $avg) - 1.0) * 100.0
            $res.Ok = $true; $res.Value = $v; $res.Met = & $cmp $v $cond
            $res.Text = "Kurs {0:N2} {1} = {2:+0.00;-0.00}% zum EK {3:N2} (Ziel {4} {5:N1}%)" -f $px, $cur, $v, $avg, $cond.Substring(3).Trim(), $t
        }
        "HIGH52" {
            $qp = & $get "QuotePrice"; $h = & $get "High52"
            if ([double]::IsNaN($qp) -or [double]::IsNaN($h) -or $h -le 0) { return $res }
            $v = (($qp / $h) - 1.0) * 100.0
            $res.Ok = $true; $res.Value = $v
            $res.Met = ($qp -ge $h * (1.0 - [math]::Abs($t) / 100.0) - 1e-9)
            $res.Text = "Kurs {0:N2}, 52W-Hoch {1:N2} ({2:+0.00;-0.00}%)" -f $qp, $h, $v
        }
        "LOW52" {
            $qp = & $get "QuotePrice"; $l = & $get "Low52"
            if ([double]::IsNaN($qp) -or [double]::IsNaN($l) -or $l -le 0) { return $res }
            $v = (($qp / $l) - 1.0) * 100.0
            $res.Ok = $true; $res.Value = $v
            $res.Met = ($qp -le $l * (1.0 + [math]::Abs($t) / 100.0) + 1e-9)
            $res.Text = "Kurs {0:N2}, 52W-Tief {1:N2} ({2:+0.00;-0.00}%)" -f $qp, $l, $v
        }
        "VOL" {
            $rv = & $get "RelVol"; if ([double]::IsNaN($rv) -or $t -le 0) { return $res }
            $res.Ok = $true; $res.Value = $rv; $res.Met = ($rv -ge $t)
            $res.Text = "Volumen {0:N1}x so hoch wie üblich um diese Zeit (Ziel {1:N1}x)" -f $rv, $t
        }
        "PFVAL" {
            $v = & $get "PfValue"; if ([double]::IsNaN($v)) { return $res }
            $res.Ok = $true; $res.Value = $v; $res.Met = & $cmp $v $cond
            $res.Text = "Depotwert {0:N2} {1} (Ziel {2} {3:N2})" -f $v, $cur, $cond.Substring(5).Trim(), $t
        }
        "PFPCT" {
            $v = & $get "PfDayPct"; if ([double]::IsNaN($v)) { return $res }
            $res.Ok = $true; $res.Value = $v; $res.Met = & $cmp $v $cond
            $res.Text = "Depot heute {0:+0.00;-0.00}% (Ziel {1} {2:N2}%)" -f $v, $cond.Substring(10).Trim(), $t
        }
        default {
            $v = & $get "Price"; if ([double]::IsNaN($v)) { return $res }
            $res.Ok = $true; $res.Value = $v; $res.Met = & $cmp $v $cond
            $res.Text = "Kurs {0:N2} {1} (Ziel {2} {3:N2})" -f $v, $cur, $cond, $t
        }
    }
    return $res
}

# ---- alert overview and editing (v10.8) --------------------------------------
function Get-AlertDistance {
    # How far an alert is from firing, from the current value of its evaluation.
    # Gap is signed (the direction the value still has to move). Score is only
    # for sorting: roughly "percent to go". Unit: "%" price move, "P" points, "x".
    param([string]$Condition, [double]$Target, [double]$Value, [bool]$Met = $false)
    $res = [PSCustomObject]@{ Ok = $false; Gap = 0.0; Unit = "%"; Score = [double]::MaxValue }
    if ($Met) { $res.Ok = $true; $res.Score = 0.0; return $res }
    if ([double]::IsNaN($Value)) { return $res }
    switch (Get-AlertKind $Condition) {
        "TREND"  { return $res }   # the target moves with the line
        "SMA"    { $res.Gap = -$Value }
        "TRAIL"  { $res.Gap = -[math]::Abs($Target) - $Value }
        "HIGH52" { $res.Gap = -[math]::Abs($Target) - $Value }
        "LOW52"  { $res.Gap = [math]::Abs($Target) - $Value }
        "PCT"    { $res.Gap = $Target - $Value }
        "PFPCT"  { $res.Gap = $Target - $Value }
        "EKPCT"  {
            if ($Value -le -100) { return $res }
            $res.Gap = ((1.0 + $Target / 100.0) / (1.0 + $Value / 100.0) - 1.0) * 100.0
        }
        "RSI"    { $res.Gap = $Target - $Value; $res.Unit = "P" }
        "VOL"    { $res.Gap = $Target - $Value; $res.Unit = "x" }
        default  {
            if ($Value -le 0) { return $res }
            $res.Gap = ($Target - $Value) / $Value * 100.0
        }
    }
    $res.Ok = $true
    $res.Score = switch ($res.Unit) {
        "P" { [math]::Abs($res.Gap) / 2.0 }
        "x" { if ($Target -gt 0) { [math]::Abs($res.Gap) / $Target * 100.0 } else { [math]::Abs($res.Gap) } }
        default { [math]::Abs($res.Gap) }
    }
    return $res
}

function Get-AlertStatusName {
    # Expired / Paused / Hit / Active
    param($Alert, [DateTime]$Now = (Get-Date))
    if (Test-AlertExpired -Alert $Alert -Now $Now) { return "Expired" }
    if (Test-AlertSnoozed -Alert $Alert -Now $Now) { return "Paused" }
    if ([bool]$Alert.Triggered) { return "Hit" }
    return "Active"
}

function Update-AlertSettings {
    # changes an existing alert -> "" or an error text (then nothing changes).
    # A new target arms the alert again; a new note or repeat time does not.
    param($Alert, [double]$Value, [double]$Value2 = 0, [string]$Note = "", [int]$RearmMin = 0, [string]$ExpiresAt = "", [bool]$Push = $true)
    $kind = Get-AlertKind ([string]$Alert.Condition)
    $fixed = @("SMA", "TREND")
    if ($kind -notin $fixed) {
        $bad = Test-AlertValue -Condition ([string]$Alert.Condition) -Value $Value
        if ($bad) { return $bad }
    }
    $cond2 = [string]$Alert.Condition2
    if ($cond2 -and (Get-AlertKind $cond2) -notin $fixed) {
        $bad = Test-AlertValue -Condition $cond2 -Value $Value2
        if ($bad) { return $bad }
    }
    $changed = $false
    if ($kind -notin $fixed -and [double]$Alert.TargetPrice -ne $Value) { $Alert.TargetPrice = $Value; $changed = $true }
    if ($cond2 -and (Get-AlertKind $cond2) -notin $fixed -and [double]$Alert.Target2 -ne $Value2) { $Alert.Target2 = $Value2; $changed = $true }
    $oldEnd = [string]$Alert.ExpiresAt
    foreach ($pair in @(@("Note", $Note.Trim()), @("RearmMin", $RearmMin), @("ExpiresAt", $ExpiresAt), @("Push", $Push))) {
        $Alert | Add-Member -NotePropertyName $pair[0] -NotePropertyValue $pair[1] -Force
    }
    # an alert that had run out and gets a new end starts fresh
    if ($changed -or ($oldEnd -ne $ExpiresAt -and $oldEnd -and [string]::CompareOrdinal((Get-Date).ToString("yyyy-MM-dd"), $oldEnd) -gt 0)) {
        $Alert.Triggered = $false; $Alert.TriggeredAt = ""
    }
    return ""
}

function Get-RelativeVolume {
    # Today's volume so far / average volume of the previous days up to the
    # same time of day (regular-session bars only). NaN when not computable.
    param([long[]]$Ts, [double[]]$Vol, [int]$GmtOffset = 0)
    $n = [math]::Min(@($Ts).Count, @($Vol).Count)
    if ($n -lt 2) { return [double]::NaN }
    $days = [ordered]@{}
    for ($i = 0; $i -lt $n; $i++) {
        $loc = [long]$Ts[$i] + $GmtOffset
        $day = [long][math]::Floor($loc / 86400.0)
        $tod = $loc - $day * 86400
        # string keys: an integer key would hit the "by position" indexer
        $dk = "d" + $day
        if (-not $days.Contains($dk)) { $days[$dk] = New-Object System.Collections.Generic.List[double[]] }
        $days[$dk].Add([double[]]@($tod, [double]$Vol[$i]))
    }
    $keys = @($days.Keys)
    if ($keys.Count -lt 2) { return [double]::NaN }
    $today = $days[$keys[$keys.Count - 1]]
    $lastTod = $today[$today.Count - 1][0]
    $todayVol = 0.0
    foreach ($b in $today) { $todayVol += $b[1] }
    $sum = 0.0; $cnt = 0
    for ($k = 0; $k -lt $keys.Count - 1; $k++) {
        $s = 0.0
        foreach ($b in $days[$keys[$k]]) { if ($b[0] -le $lastTod) { $s += $b[1] } }
        if ($s -gt 0) { $sum += $s; $cnt++ }
    }
    if ($cnt -eq 0 -or $sum -le 0) { return [double]::NaN }
    return ($todayVol / ($sum / $cnt))
}

function Test-QuietHours {
    # "22:00" - "07:00" (over midnight allowed); empty or equal = never quiet
    param([string]$From, [string]$To, [DateTime]$Now = (Get-Date))
    $f = [TimeSpan]::Zero; $t = [TimeSpan]::Zero
    if (-not [TimeSpan]::TryParse([string]$From, [ref]$f) -or -not [TimeSpan]::TryParse([string]$To, [ref]$t)) { return $false }
    if ($f -eq $t) { return $false }
    $n = $Now.TimeOfDay
    if ($f -lt $t) { return ($n -ge $f -and $n -lt $t) }
    return ($n -ge $f -or $n -lt $t)
}

function Get-AlertExpiryChoices {
    return [ordered]@{ "unbegrenzt" = 0; "heute" = 1; "1 Woche" = 7; "1 Monat" = 31; "3 Monate" = 92 }
}

function Get-AlertExpiryDate {
    # Days from Get-AlertExpiryChoices -> last valid day (yyyy-MM-dd), "" = no end
    param([int]$Days, [DateTime]$Now = (Get-Date))
    if ($Days -le 0) { return "" }
    if ($Days -eq 1) { return $Now.ToString("yyyy-MM-dd") }
    if ($Days -eq 31) { return $Now.AddMonths(1).ToString("yyyy-MM-dd") }
    if ($Days -eq 92) { return $Now.AddMonths(3).ToString("yyyy-MM-dd") }
    return $Now.AddDays($Days).ToString("yyyy-MM-dd")
}

function Test-AlertExpired {
    param($Alert, [DateTime]$Now = (Get-Date))
    $e = [string]$Alert.ExpiresAt
    if (-not $e) { return $false }
    return ([string]::CompareOrdinal($Now.ToString("yyyy-MM-dd"), $e) -gt 0)
}

# Phone push (ntfy or Telegram): request building is pure, sending is in the UI
function New-PushRequest {
    # Returns @{ Url; Json } or $null when the service is not configured
    param([string]$Service, [string]$Title, [string]$Message, [string]$Server = "https://ntfy.sh",
          [string]$Topic = "", [string]$Token = "", [string]$ChatId = "", [int]$Priority = 3, [string[]]$Tags = @())
    switch ($Service) {
        "ntfy" {
            if (-not $Topic -or $Topic -notmatch '^[A-Za-z0-9_-]{1,64}$') { return $null }
            $srv = ([string]$Server).Trim().TrimEnd('/')
            if (-not $srv) { $srv = "https://ntfy.sh" }
            if ($srv -notmatch '^https?://') { return $null }
            $body = [ordered]@{ topic = $Topic; title = $Title; message = $Message; priority = [math]::Max(1, [math]::Min(5, $Priority)) }
            if (@($Tags).Count -gt 0) { $body.tags = @($Tags) }
            return @{ Url = $srv; Json = ($body | ConvertTo-Json -Compress) }
        }
        "Telegram" {
            if (-not $Token -or $Token -notmatch '^\d+:[A-Za-z0-9_-]+$' -or -not $ChatId -or $ChatId -notmatch '^-?\d+$') { return $null }
            $txt = if ($Title) { "{0}`n{1}" -f $Title, $Message } else { $Message }
            $body = [ordered]@{ chat_id = $ChatId; text = $txt; disable_web_page_preview = $true }
            return @{ Url = ("https://api.telegram.org/bot{0}/sendMessage" -f $Token); Json = ($body | ConvertTo-Json -Compress) }
        }
    }
    return $null
}

function Get-TelegramChatId {
    # Chat of the newest message the bot received (getUpdates); "" if none
    param($Json)
    $id = ""
    try {
        foreach ($u in @($Json.result)) {
            $m = if ($null -ne $u.message) { $u.message } elseif ($null -ne $u.channel_post) { $u.channel_post } else { $null }
            if ($null -ne $m -and $null -ne $m.chat -and $null -ne $m.chat.id) { $id = [string]$m.chat.id }
        }
    } catch { $id = "" }
    return $id
}

function Test-PushAllowed {
    # Simple rate limit: at most $Max pushes in the last 60 seconds
    param([DateTime[]]$Sent, [DateTime]$Now = (Get-Date), [int]$Max = 10)
    $recent = @(@($Sent) | Where-Object { ($Now - $_).TotalSeconds -lt 60 })
    return ($recent.Count -lt $Max)
}

function New-RandomTopic {
    $chars = "abcdefghijkmnpqrstuvwxyz23456789".ToCharArray()
    $rng = New-Object System.Random
    return ("tw-" + (-join (1..12 | ForEach-Object { $chars[$rng.Next($chars.Length)] })))
}

function ConvertFrom-AlertShorthand {
    # "ALRT" arguments -> @{ Condition; Value } or $null
    #   >= 150 | <= 150 | TAG+ 3 | TAG- 3 | RSI+ 70 | RSI- 30 | SMA+ | SMA- | TRAIL 8
    #   EK+ 20 | EK- 10 | 52H [1] | 52L [1] | VOL 2 | DEPOT>= 50000 | DEPOT<= | DTAG+ 2 | DTAG- 2
    param([string[]]$ArgList)
    $a = @($ArgList | Where-Object { $_ })
    if ($a.Count -eq 0) { return $null }
    $k = $a[0].ToUpperInvariant()
    $vRaw = if ($a.Count -ge 2) { $a[1] } else { "" }
    if ($k -match '^(>=|<=)(.+)$') { $k = $Matches[1]; $vRaw = $Matches[2] }
    $map = @{
        ">=" = ">="; "<=" = "<="; "TAG+" = "Tag% >="; "TAG-" = "Tag% <="; "RSI+" = "RSI >="; "RSI-" = "RSI <="
        "SMA+" = "> SMA"; "SMA-" = "< SMA"; "TRAIL" = "Trailing %"; "EK+" = "EK% >="; "EK-" = "EK% <="
        "52H" = "52W Hoch"; "52L" = "52W Tief"; "VOL" = "Volumen x"
        "DEPOT>=" = "Depot >="; "DEPOT<=" = "Depot <="; "DTAG+" = "Depot Tag% >="; "DTAG-" = "Depot Tag% <="
    }
    if (-not $map.ContainsKey($k)) { return $null }
    $cond = $map[$k]
    $kind = Get-AlertKind $cond
    $v = 0.0
    if ($kind -eq "SMA") { return @{ Condition = $cond; Value = 0.0 } }
    if (-not $vRaw) {
        if ($kind -in @("HIGH52", "LOW52")) { return @{ Condition = $cond; Value = 0.0 } }
        return $null
    }
    $norm = ([string]$vRaw).Trim().Replace(",", ".").TrimEnd('%', 'x', 'X')
    if (-not [double]::TryParse($norm, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $null }
    if ($kind -in @("PCT", "PFPCT", "EKPCT") -and $k -match '-$') { $v = -[math]::Abs($v) }
    return @{ Condition = $cond; Value = $v }
}

# ---- alerts: two conditions, templates ---------------------------------------
function Test-AlertCombination {
    # "" when the two conditions can be combined, else the reason
    param([string]$First, [string]$Second)
    $a = Get-AlertKind $First; $b = Get-AlertKind $Second
    if ($a -eq "TREND" -or $b -eq "TREND") { return "Trendlinien-Alarme lassen sich nicht kombinieren." }
    if ($b -eq "TRAIL") { return "Trailing % geht nur als erste Bedingung." }
    if ((Test-PortfolioAlertKind $a) -ne (Test-PortfolioAlertKind $b)) { return "Depot-Bedingungen lassen sich nur mit Depot-Bedingungen kombinieren." }
    if ($First -eq $Second) { return "Zwei gleiche Bedingungen ergeben keinen Sinn." }
    return ""
}

function Join-AlertEvaluations {
    # both conditions must be true; no data for one = no data at all
    param($First, $Second)
    $res = @{ Ok = ($First.Ok -and $Second.Ok); Value = $First.Value; Met = $false; Text = ""; Peak = $First.Peak }
    if ($res.Ok) {
        $res.Met = ($First.Met -and $Second.Met)
        $res.Text = "{0}  UND  {1}" -f $First.Text, $Second.Text
    }
    return $res
}

function Get-TemplateConditions {
    # conditions that mean the same thing for every ticker (no absolute prices)
    return @("Tag% >=", "Tag% <=", "RSI >=", "RSI <=", "> SMA", "< SMA", "Trailing %", "EK% >=", "EK% <=", "52W Hoch", "52W Tief", "Volumen x")
}

function Test-AlertValue {
    # "" when the number fits the condition, else the hint text
    param([string]$Condition, [double]$Value)
    $kind = Get-AlertKind $Condition
    $bad = ($kind -in @("PRICE", "PFVAL", "VOL") -and $Value -le 0) -or
           ($kind -in @("RSI", "TRAIL") -and ($Value -le 0 -or $Value -ge 100)) -or
           ($kind -in @("HIGH52", "LOW52") -and ($Value -lt 0 -or $Value -gt 50))
    if ($bad) { return (Get-AlertTargetHint $Condition) }
    return ""
}

function Get-TemplateTargets {
    # Tickers a template gets an alert for: without an equal alert already;
    # EK% conditions only for tickers with a position
    param([string[]]$Symbols, $Alerts, [string]$Condition, [double]$Value, [string]$Condition2 = "", [double]$Value2 = 0, [string[]]$Held = @())
    $out = @()
    $needsPos = ((Get-AlertKind $Condition) -eq "EKPCT" -or ($Condition2 -and (Get-AlertKind $Condition2) -eq "EKPCT"))
    foreach ($s0 in @($Symbols)) {
        $s = ([string]$s0).ToUpperInvariant()
        if (-not $s -or $out -contains $s) { continue }
        if ($needsPos -and @($Held) -notcontains $s) { continue }
        $dup = @($Alerts | Where-Object { $null -ne $_ -and ([string]$_.Ticker).ToUpperInvariant() -eq $s -and [string]$_.Condition -eq $Condition -and
            [math]::Abs([double]$_.TargetPrice - $Value) -lt 1e-9 -and [string]$_.Condition2 -eq $Condition2 -and
            (-not $Condition2 -or [math]::Abs([double]$_.Target2 - $Value2) -lt 1e-9) })
        if ($dup.Count -eq 0) { $out += $s }
    }
    return $out
}

# ---- notices ahead of dates --------------------------------------------------
function Get-DueDateNotices {
    # Earnings / ex-dividend notices that are due now: 0..lead days ahead and
    # not sent yet for that date. A lead of -1 switches a kind off.
    param([hashtable]$Events, [string[]]$Symbols, [int]$EarningsLead = 1, [int]$ExDivLead = -1, [string]$AsOf = "")
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $now = if ($AsOf) { [DateTime]::ParseExact($AsOf, "yyyy-MM-dd", $inv) } else { (Get-Date).Date }
    $out = @()
    foreach ($s0 in @($Symbols)) {
        $s = ([string]$s0).ToUpperInvariant()
        $e = $Events[$s]
        if ($null -eq $e) { continue }
        foreach ($k in @(@("Earnings", "EarningsDate", "NotifiedEarnings", $EarningsLead), @("ExDiv", "ExDividendDate", "NotifiedExDiv", $ExDivLead))) {
            $lead = [int]$k[3]
            if ($lead -lt 0) { continue }
            $v = [string]$e.($k[1])
            if (-not $v -or [string]$e.($k[2]) -eq $v) { continue }
            $d = [DateTime]::MinValue
            if (-not [DateTime]::TryParseExact($v, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { continue }
            $days = [int]($d - $now).TotalDays
            if ($days -lt 0 -or $days -gt $lead) { continue }
            $out += [PSCustomObject]@{ Ticker = $s; Kind = $k[0]; Date = $v; Days = $days; Flag = $k[2] }
        }
    }
    return $out
}

# ---- calendar export (.ics) --------------------------------------------------
function ConvertTo-IcsText {
    # Events @(@{ Date; Ticker; Kind }) -> iCalendar text with all-day entries
    param($Events, [DateTime]$Now = (Get-Date))
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $esc = { param([string]$t) $t.Replace('\', '\\').Replace(';', '\;').Replace(',', '\,').Replace("`r", "").Replace("`n", '\n') }
    $fold = {
        # lines are limited to 75 bytes; continuation lines start with a space
        param([string]$line)
        $parts = New-Object System.Collections.Generic.List[string]
        $cur = ""; $bytes = 0
        foreach ($ch in $line.ToCharArray()) {
            $b = [System.Text.Encoding]::UTF8.GetByteCount([string]$ch)
            if ($bytes + $b -gt 73) { $parts.Add($cur); $cur = " "; $bytes = 1 }
            $cur += $ch; $bytes += $b
        }
        $parts.Add($cur)
        return ($parts.ToArray() -join "`r`n")
    }
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($h in @("BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//TerminalWidget//Termine//DE", "CALSCALE:GREGORIAN")) { $lines.Add($h) }
    $stamp = $Now.ToUniversalTime().ToString("yyyyMMdd'T'HHmmss'Z'", $inv)
    foreach ($e in @($Events)) {
        if ($null -eq $e) { continue }
        $d = [DateTime]::MinValue
        if (-not [DateTime]::TryParseExact([string]$e.Date, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { continue }
        $uid = (("{0}-{1}-{2}" -f $e.Date, $e.Ticker, $e.Kind) -replace '[^A-Za-z0-9\-]', '') + "@terminalwidget"
        $lines.Add("BEGIN:VEVENT")
        $lines.Add("UID:$uid")
        $lines.Add("DTSTAMP:$stamp")
        $lines.Add("DTSTART;VALUE=DATE:" + $d.ToString("yyyyMMdd", $inv))
        $lines.Add("DTEND;VALUE=DATE:" + $d.AddDays(1).ToString("yyyyMMdd", $inv))
        $lines.Add((& $fold ("SUMMARY:" + (& $esc ("{0}: {1}" -f $e.Ticker, $e.Kind)))))
        $lines.Add("TRANSP:TRANSPARENT")
        $lines.Add("END:VEVENT")
    }
    $lines.Add("END:VCALENDAR")
    return (($lines.ToArray() -join "`r`n") + "`r`n")
}

# ---- summary -----------------------------------------------------------------
function Get-ReferenceClose {
    # last daily close on or before (AsOf - DaysBack); NaN when the history does
    # not reach back that far or the match is more than 10 days older
    param([string[]]$Dates, [double[]]$Closes, [int]$DaysBack = 7, [string]$AsOf = "")
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $now = if ($AsOf) { [DateTime]::ParseExact($AsOf, "yyyy-MM-dd", $inv) } else { (Get-Date).Date }
    $limit = $now.AddDays(-$DaysBack).ToString("yyyy-MM-dd")
    $oldest = $now.AddDays(-$DaysBack - 10).ToString("yyyy-MM-dd")
    $n = [math]::Min(@($Dates).Count, @($Closes).Count)
    for ($i = $n - 1; $i -ge 0; $i--) {
        if ([string]::CompareOrdinal([string]$Dates[$i], $limit) -gt 0) { continue }
        if ([string]::CompareOrdinal([string]$Dates[$i], $oldest) -lt 0) { break }
        if ($Closes[$i] -gt 0) { return [double]$Closes[$i] }
    }
    return [double]::NaN
}

function Select-SummaryMovers {
    # items @{ Ticker; Pct } -> the Top rising and the Top falling ones
    param($Items, [int]$Top = 3)
    $list = @($Items | Where-Object { $null -ne $_ -and -not [double]::IsNaN([double]$_.Pct) })
    return [PSCustomObject]@{
        Up   = @($list | Where-Object { [double]$_.Pct -gt 0 } | Sort-Object -Property @{ Expression = { [double]$_.Pct }; Descending = $true } | Select-Object -First $Top)
        Down = @($list | Where-Object { [double]$_.Pct -lt 0 } | Sort-Object -Property @{ Expression = { [double]$_.Pct } } | Select-Object -First $Top)
    }
}

function Test-SummaryDue {
    # show the summary window by itself? Daily = once per day, Weekly = once per
    # calendar week (Monday-based)
    param([string]$Mode, [string]$LastShown, [DateTime]$Now = (Get-Date))
    if ($Mode -notin @("Daily", "Weekly")) { return $false }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $last = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact([string]$LastShown, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$last)) { return $true }
    if ($Mode -eq "Daily") { return ($last.Date -lt $Now.Date) }
    $monday = $Now.Date.AddDays(-(([int]$Now.DayOfWeek + 6) % 7))
    return ($last.Date -lt $monday)
}
