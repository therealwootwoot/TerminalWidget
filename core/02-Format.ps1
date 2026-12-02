# ==============================================================================
# core\02-Format.ps1
# Number parsing and formatting, currencies, small array helpers
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

# Prices, indicators, parsing, formatting
function Normalize-CurrencyAndPrice {
    param([double]$Price, [string]$RawCurrency)
    # NOTE: case-sensitive compares! PowerShell's -eq ignores case, so
    # "GBP" -eq "GBp" is TRUE and would divide already-normalized prices again.
    if ($RawCurrency -ceq "GBp" -or $RawCurrency -ceq "GBX") {
        return @{ Price = ($Price / 100.0); Currency = "GBP" }
    }
    if ($RawCurrency -ceq "ZAc") {
        return @{ Price = ($Price / 100.0); Currency = "ZAR" }
    }
    if ($RawCurrency -ceq "ILA") {
        return @{ Price = ($Price / 100.0); Currency = "ILS" }
    }
    $c = if ($RawCurrency) { $RawCurrency.ToUpper() } else { "USD" }
    return @{ Price = $Price; Currency = $c }
}

function Get-ArrayTail {
    param([double[]]$Values, [int]$Count)
    $out = New-Object double[] $Count
    if ($Count -gt 0) { [Array]::Copy($Values, $Values.Length - $Count, $out, 0, $Count) }
    return , $out
}

function Get-ArraySlice {
    # Slice that survives PowerShell's array unrolling (also for 0/1 items)
    param($Arr, [int]$A, [int]$B)
    if ($null -eq $Arr) { return ,@() }
    $cnt = @($Arr).Count
    if ($cnt -le $B -or $A -lt 0 -or $B -lt $A) { return ,@() }
    if ($A -eq 0 -and $B -eq ($cnt - 1)) { return ,$Arr }
    return ,@($Arr[$A..$B])
}

function Format-CompactNumber {
    param([double]$V)
    $a = [math]::Abs($V)
    if ($a -ge 1e9) { return ("{0:N2}B" -f ($V / 1e9)) }
    if ($a -ge 1e6) { return ("{0:N2}M" -f ($V / 1e6)) }
    if ($a -ge 1e4) { return ("{0:N1}K" -f ($V / 1e3)) }
    return ("{0:N0}" -f $V)
}

function ConvertTo-InvariantNumberString {
    # Accepts 1234.56 | 1234,56 | 1.234,56 | 1,234.56 | 1'234.56 | 1 234,56 | 1.234.567
    param([string]$Raw)
    $t = $Raw.Trim() -replace "[\s']", ""   # \s also covers non-breaking spaces
    # Currency code / symbol before or after the number (v3.0: also prefixes,
    # Euro and Pound signs; built from char codes so the file stays ASCII)
    $sym = 'EUR|USD|CHF|GBP|\$|' + [char]0x20AC + '|' + [char]0x00A3
    $t = $t -replace "^($sym)", ""
    $t = $t -replace "($sym|%)$", ""
    $lastDot   = $t.LastIndexOf(".")
    $lastComma = $t.LastIndexOf(",")
    if ($lastDot -ge 0 -and $lastComma -ge 0) {
        # Both present: whichever comes last is the decimal separator
        if ($lastComma -gt $lastDot) { $t = $t.Replace(".", "").Replace(",", ".") }
        else { $t = $t.Replace(",", "") }
    } elseif ($lastComma -ge 0) {
        if (($t.Split(",").Count - 1) -gt 1) { $t = $t.Replace(",", "") }   # 1,234,567
        else { $t = $t.Replace(",", ".") }                                   # 1234,56
    } elseif (($t.Split(".").Count - 1) -gt 1) {
        $t = $t.Replace(".", "")                                             # 1.234.567
    }
    return $t
}

function Test-DecimalInput {
    # $true if empty or a valid number; used to give feedback instead of silently using 0
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return $true }
    $val = 0.0
    return [double]::TryParse((ConvertTo-InvariantNumberString $Raw), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$val)
}

function Parse-DecimalInput {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return 0.0 }
    $val = 0.0
    if ([double]::TryParse((ConvertTo-InvariantNumberString $Raw), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$val)) {
        if ([double]::IsNaN($val) -or [double]::IsInfinity($val)) { return 0.0 }
        return $val
    }
    return 0.0
}

function Format-EditNumber {
    # v7.1.1: number for an input field - decimal separator of the system, no
    # grouping, so Parse-DecimalInput reads it back unchanged
    param([double]$Value, [System.Globalization.CultureInfo]$Culture = [System.Globalization.CultureInfo]::CurrentCulture)
    $t = $Value.ToString("0.##########", [System.Globalization.CultureInfo]::InvariantCulture)
    if ($Culture.NumberFormat.NumberDecimalSeparator -eq ",") { return $t.Replace(".", ",") }
    return $t
}

function Format-RearmLabel {
    param([int]$Min)
    if ($Min -ge 1440) { return ("{0}T" -f [int]($Min / 1440)) }
    if ($Min -ge 60) { return ("{0}h" -f [int]($Min / 60)) }
    return ("{0}m" -f $Min)
}

# v3.0 additions

# Lists shared by UI and logic. Functions (not $script: variables) so they are
# available no matter in which order the UI script builds its controls - in
# v2.9 the alert-condition list was defined AFTER the combo box was filled,
# which left the "Bedingung" dropdown empty on every fresh start.
function Get-DisplayCurrencies {
    return @("EUR", "USD", "CHF", "GBP")
}

function Get-NextDisplayCurrency {
    # W key: EUR -> USD -> CHF -> GBP -> EUR (unknown -> first entry)
    param([string]$Current)
    $list = @(Get-DisplayCurrencies)
    $i = [array]::IndexOf($list, ([string]$Current).Trim().ToUpper())
    return $list[($i + 1) % $list.Count]
}

function Get-NextCurrencyMode {
    # v5.1: W key with automatic currency: AUTO -> EUR -> USD -> CHF -> GBP -> AUTO
    param([string]$Current, [bool]$Auto)
    $list = @("AUTO") + @(Get-DisplayCurrencies)
    $cur = if ($Auto) { "AUTO" } else { ([string]$Current).Trim().ToUpper() }
    $i = [array]::IndexOf($list, $cur)
    return $list[($i + 1) % $list.Count]
}

function Get-TickerCurrencyGuess {
    # v5.1: trading currency from the exchange suffix, until Yahoo has answered
    param([string]$Symbol)
    $u = ([string]$Symbol).Trim().ToUpper()
    if ($u -match '=X$') {
        $pair = $u -replace '=X$', ''
        if ($pair.Length -ge 6) { return $pair.Substring(3, 3) } else { return $pair }
    }
    if ($u.StartsWith("^")) { return "" }
    if ($u -notmatch '\.([A-Z]+)$') { return "USD" }
    switch ($Matches[1]) {
        { $_ -in @("DE", "F", "BE", "DU", "HM", "HA", "MU", "SG", "PA", "AS", "BR", "MI", "MC", "VI", "HE", "LS", "IR", "AT") } { return "EUR" }
        "SW" { return "CHF" }
        "L"  { return "GBP" }
        "TO" { return "CAD" }
        "V"  { return "CAD" }
        "T"  { return "JPY" }
        "HK" { return "HKD" }
        "ST" { return "SEK" }
        "CO" { return "DKK" }
        "OL" { return "NOK" }
        "AX" { return "AUD" }
        "WA" { return "PLN" }
        default { return "" }
    }
}

function Get-NormalizedCurrencyCode {
    # ISO code for a stored or Yahoo currency: GBp/GBX -> GBP, ZAc -> ZAR,
    # ILA -> ILS, otherwise upper case. "" if it is not a 3-letter code.
    # (v2.9 silently turned every position currency other than EUR/USD/CHF
    #  into EUR when loading portfolio.json - e.g. GBP positions booked via
    #  the transaction dialog.)
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return "" }
    $t = $Raw.Trim()
    if ($t -ceq "GBp" -or $t -ceq "GBX") { return "GBP" }
    if ($t -ceq "ZAc") { return "ZAR" }
    if ($t -ceq "ILA") { return "ILS" }
    $u = $t.ToUpperInvariant()
    if ($u -cmatch '^[A-Z]{3}$') { return $u }
    return ""
}

function ConvertTo-TsvTable {
    # v4.9.5: header + rows -> tab-separated text (pastes into Excel / mail);
    # tabs and line breaks inside a cell become spaces
    param([string[]]$Headers, $Rows)
    $clean = { param($v) (([string]$v) -replace '[\t\r\n]+', ' ').Trim() }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add((@($Headers | ForEach-Object { & $clean $_ }) -join "`t"))
    foreach ($r in @($Rows)) {
        if ($null -eq $r) { continue }
        $lines.Add((@(@($r) | ForEach-Object { & $clean $_ }) -join "`t"))
    }
    return ($lines -join "`r`n")
}

function ConvertTo-CsvText {
    # Excel-friendly CSV (semicolon for German Excel); quotes where needed
    param([string[]]$Headers, $Rows, [string]$Separator = ";")
    $q = {
        param($v)
        $s = [string]$v
        if ($s.Contains($Separator) -or $s.Contains('"') -or $s.Contains("`n") -or $s.Contains("`r")) { return '"' + $s.Replace('"', '""') + '"' }
        return $s
    }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add((@($Headers | ForEach-Object { & $q $_ }) -join $Separator))
    foreach ($r in @($Rows)) { if ($null -ne $r) { $lines.Add((@(@($r) | ForEach-Object { & $q $_ }) -join $Separator)) } }
    return ($lines.ToArray() -join "`r`n")
}
