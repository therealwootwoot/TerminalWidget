# ==============================================================================
# core\08-Import.ps1
# CSV and broker import (Trading 212, IBKR Flex), booking checks, watchlist CSV
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

# CSV
function ConvertTo-CsvField {
    # One text field for a ';'-separated CSV: quoted when needed, and text that
    # Excel would run as a formula (=, +, -, @ at the start) is neutralised.
    # Use for free text only (notes, names) - not for numbers.
    param([string]$Value, [string]$Delimiter = ";")
    $v = [string]$Value
    if ($v -match '^[=+\-@\t\r]') { $v = "'" + $v }
    if ($v.Contains($Delimiter) -or $v.Contains('"') -or $v.Contains("`n") -or $v.Contains("`r")) {
        $v = '"' + $v.Replace('"', '""') + '"'
    }
    return $v
}

# v4.5: broker CSV import, depots
function Get-CsvDelimiter {
    # ; , or TAB - whichever splits the first lines most consistently
    param([string[]]$Lines)
    $sample = @($Lines | Where-Object { $_ -and $_.Trim() } | Select-Object -First 10)
    $best = ";"; $bestScore = -1
    foreach ($d in @(";", ",", "`t", "|")) {
        $counts = @($sample | ForEach-Object { @(Split-CsvLine -Line $_ -Delimiter $d).Count })
        if ($counts.Count -eq 0) { continue }
        $max = ($counts | Measure-Object -Maximum).Maximum
        if ($max -lt 2) { continue }
        $same = @($counts | Where-Object { $_ -eq $max }).Count
        $score = $same * 100 + $max
        if ($score -gt $bestScore) { $bestScore = $score; $best = $d }
    }
    return $best
}

function Split-CsvLine {
    # One CSV line -> fields (quotes, doubled quotes inside quotes)
    param([string]$Line, [string]$Delimiter = ";")
    $out = New-Object System.Collections.Generic.List[string]
    $sb = New-Object System.Text.StringBuilder
    $inQ = $false
    $d = [char]$Delimiter
    for ($i = 0; $i -lt $Line.Length; $i++) {
        $ch = $Line[$i]
        if ($inQ) {
            if ($ch -eq '"') {
                if ($i + 1 -lt $Line.Length -and $Line[$i + 1] -eq '"') { [void]$sb.Append('"'); $i++ }
                else { $inQ = $false }
            } else { [void]$sb.Append($ch) }
        } elseif ($ch -eq '"') { $inQ = $true }
        elseif ($ch -eq $d) { $out.Add($sb.ToString().Trim()); [void]$sb.Clear() }
        else { [void]$sb.Append($ch) }
    }
    $out.Add($sb.ToString().Trim())
    return $out.ToArray()
}

function ConvertFrom-CsvText {
    # -> @{ Delimiter; Headers = string[]; Rows = @(string[]) }; the header is the
    # first line with as many fields as the widest line (skips broker preambles)
    param([string]$Text)
    $lines = @(([string]$Text) -split "`r?`n" | Where-Object { $_.Trim() })
    $res = @{ Delimiter = ";"; Headers = @(); Rows = @() }
    if ($lines.Count -eq 0) { return $res }
    $d = Get-CsvDelimiter -Lines $lines
    $split = @($lines | ForEach-Object { ,(Split-CsvLine -Line $_ -Delimiter $d) })
    $max = (@($split | ForEach-Object { $_.Count }) | Measure-Object -Maximum).Maximum
    $h = 0
    while ($h -lt $split.Count -and $split[$h].Count -lt [math]::Max(2, $max - 1)) { $h++ }
    if ($h -ge $split.Count) { return $res }
    $res.Delimiter = $d
    $res.Headers = @($split[$h] | ForEach-Object { ([string]$_).Trim().Trim([char]0xFEFF) })
    $rows = @()
    for ($i = $h + 1; $i -lt $split.Count; $i++) { if (@($split[$i] | Where-Object { $_ }).Count -gt 0) { $rows += ,$split[$i] } }
    $res.Rows = $rows
    return $res
}

function Get-CsvFieldNames {
    return [ordered]@{
        Date = "Datum"; Type = "Art"; Ident = "Ticker / ISIN"; Shares = "Stück"; Price = "Kurs"
        Amount = "Betrag"; Fee = "Gebühr"; Tax = "Steuer"; Currency = "Währung"; Name = "Name"
    }
}

function Get-CsvColumnGuess {
    # Header names -> @{ Field = column index or -1 }
    param([string[]]$Headers)
    $pat = [ordered]@{
        Date     = '^(datum|date|buchungstag|buchungsdatum|handelstag|ausführungsdatum|ausfuehrungsdatum|valuta|trade ?date|transaction ?date|zeit|time)'
        Type     = '^(typ|type|art|transaktion|transaktionsart|geschäftsart|geschaeftsart|buchungsart|transaction ?type|action|vorgang|aktion)'
        Ident    = '^(isin|symbol|ticker|wertpapier ?kennnummer|wkn|instrument)'
        Shares   = '^(stück|stueck|stk|anzahl|menge|quantity|shares|nominale|units|anteile|no\.? ?of ?shares)'
        Price    = '^(kurs($|[\s\(/])|preis|price|ausführungskurs|ausfuehrungskurs|execution ?price|t\. ?price|price ?per ?share)'
        Amount   = '^(betrag|amount|gesamt|total|kurswert|wert$|value|net ?amount|proceeds|summe)'
        Fee      = '^(gebühr|gebuehr|gebühren|gebuehren|provision|fee|fees|commission|comm|kosten|spesen)'
        Tax      = '^(steuer|steuern|tax|taxes|quellensteuer|kapitalertragsteuer|withholding ?tax)'
        Currency = '^(währung|waehrung|currency|whg|ccy)'
        Name     = '^(name|bezeichnung|wertpapier|titel|description|beschreibung)'
    }
    $map = @{}
    foreach ($f in $pat.Keys) { $map[$f] = -1 }
    $used = @{}
    # ISIN columns win over name columns for the identifier
    foreach ($f in $pat.Keys) {
        for ($i = 0; $i -lt @($Headers).Count; $i++) {
            if ($used.ContainsKey($i)) { continue }
            $h = ([string]$Headers[$i]).Trim().ToLowerInvariant()
            if ($h -match $pat[$f]) { $map[$f] = $i; $used[$i] = $true; break }
        }
    }
    # v5.5: extra columns (e.g. Trading212): currency of the total / of the
    # withholding tax, exchange rate, further fees in the account currency
    $extra = [ordered]@{
        AmountCurrency = '^(currency|währung|waehrung) ?\((total|gesamt|betrag)'
        TaxCurrency    = '^(currency|währung|waehrung) ?\((withholding|quellensteuer)'
        Rate           = '^(exchange ?rate|wechselkurs|devisenkurs|fx ?rate)'
        Broker         = '^(broker|depotbank)$'
    }
    foreach ($f in $extra.Keys) {
        $map[$f] = -1
        for ($i = 0; $i -lt @($Headers).Count; $i++) {
            if (([string]$Headers[$i]).Trim().ToLowerInvariant() -match $extra[$f]) { $map[$f] = $i; break }
        }
    }
    $fx = @()
    for ($i = 0; $i -lt @($Headers).Count; $i++) {
        if ($used.ContainsKey($i)) { continue }
        $h = ([string]$Headers[$i]).Trim().ToLowerInvariant()
        if ($h -match '^(currency conversion fee|stamp duty|french transaction tax|transaction fee|finra fee|charge amount|ptm levy)') { $fx += $i }
    }
    $map["FeeExtra"] = $fx
    return $map
}

function ConvertFrom-CsvNumber {
    # "1.234,56" / "1,234.56" / "-12,5" / "12 EUR" -> double; NaN if not a number
    param([string]$Raw)
    $t = ([string]$Raw).Trim() -replace '[^\d,\.\-+]', ''
    if (-not $t -or $t -eq '-' -or $t -eq '+') { return [double]::NaN }
    $lc = $t.LastIndexOf(','); $ld = $t.LastIndexOf('.')
    if ($lc -ge 0 -and $ld -ge 0) {
        if ($lc -gt $ld) { $t = $t.Replace('.', '').Replace(',', '.') } else { $t = $t.Replace(',', '') }
    } elseif ($lc -ge 0) {
        # "1,234" with exactly 3 digits after a single comma and more before: thousands
        $parts = $t.Split(',')
        if ($parts.Count -gt 2) { $t = $t.Replace(',', '') } else { $t = $t.Replace(',', '.') }
    } elseif ($ld -ge 0) {
        $parts = $t.Split('.')
        if ($parts.Count -gt 2) { $t = $t.Replace('.', '') }
    }
    $v = 0.0
    if ([double]::TryParse($t, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
    return [double]::NaN
}

function ConvertFrom-CsvType {
    # Broker wording -> Kauf / Verkauf / Dividende / "" (skip)
    param([string]$Raw)
    $t = ([string]$Raw).Trim().ToLowerInvariant()
    if (-not $t) { return "" }
    # v5.5: cash movements (go to the cash account, not to the bookings)
    if ($t -match '^(deposit|einzahlung|einlage)') { return "Einzahlung" }
    if ($t -match '^(withdrawal|auszahlung|entnahme)') { return "Auszahlung" }
    if ($t -match 'interest on cash|lending interest|cash interest|zinsgutschrift|habenzins') { return "Zinsen" }
    if ($t -match 'dividend|ausschüttung|ausschuettung|ertrag|distribution|coupon|zins') { return "Dividende" }
    if ($t -match 'verkauf|sell|^s$|^sld$|^sale') { return "Verkauf" }
    if ($t -match 'kauf|buy|^b$|^bot$|sparplan|savings ?plan|purchase|einbuchung') { return "Kauf" }
    return ""
}

function Test-Isin {
    param([string]$Text)
    return ([string]$Text).Trim().ToUpperInvariant() -match '^[A-Z]{2}[A-Z0-9]{9}\d$'
}

function ConvertFrom-BrokerRows {
    # Rows + column map -> @(@{ Date; Type; Ident; Name; Shares; Price; Fee; Currency; Ok; Note })
    # Price = per share for buys/sells, total gross amount for dividends (like the widget's own bookings)
    # v5.5: cash rows (Einzahlung / Auszahlung / Zinsen) come back with Cash = $true
    # and Amount (signed, in AmountCurrency); Trading212: fees in the account
    # currency are converted with the row's exchange rate when it checks out
    param([array]$Rows, [hashtable]$Map, [string]$DefaultCurrency = "EUR")
    $get = { param($R, [string]$F) $i = if ($Map.ContainsKey($F) -and $null -ne $Map[$F] -and $Map[$F] -isnot [array]) { [int]$Map[$F] } else { -1 }; if ($i -ge 0 -and $i -lt @($R).Count) { return [string]$R[$i] } return "" }
    $feeCols = if ($Map.ContainsKey("FeeExtra")) { @($Map["FeeExtra"]) } else { @() }
    $out = @()
    foreach ($r in @($Rows)) {
        $o = [ordered]@{ Date = ""; Type = ""; Ident = ""; Name = ""; Shares = 0.0; Price = 0.0; Fee = 0.0; Currency = $DefaultCurrency; Ok = $false; Note = ""; Cash = $false; Amount = 0.0; Broker = "" }
        $o.Broker = (& $get $r "Broker").Trim()
        $dRaw = ((& $get $r "Date").Trim()) -replace '[T ,;].*$', ''
        $o.Date = ConvertTo-IsoDate $dRaw
        $o.Ident = (& $get $r "Ident").Trim().ToUpperInvariant()
        $o.Name = (& $get $r "Name").Trim()
        $cur = Get-NormalizedCurrencyCode (& $get $r "Currency")
        if ($cur) { $o.Currency = $cur }
        $sh = ConvertFrom-CsvNumber (& $get $r "Shares")
        $px = ConvertFrom-CsvNumber (& $get $r "Price")
        $am = ConvertFrom-CsvNumber (& $get $r "Amount")
        $fe = ConvertFrom-CsvNumber (& $get $r "Fee")
        $tx = ConvertFrom-CsvNumber (& $get $r "Tax")
        $typ = if ([int]$Map["Type"] -ge 0) { ConvertFrom-CsvType (& $get $r "Type") } else { "" }
        if (-not $typ -and [int]$Map["Type"] -lt 0 -and -not [double]::IsNaN($sh) -and $sh -ne 0) { $typ = if ($sh -lt 0) { "Verkauf" } else { "Kauf" } }
        $o.Type = $typ
        $amCur = Get-NormalizedCurrencyCode (& $get $r "AmountCurrency")
        if ($typ -in @("Einzahlung", "Auszahlung", "Zinsen")) {
            $o.Cash = $true
            $o.Currency = if ($amCur) { $amCur } else { $o.Currency }
            $v = if (-not [double]::IsNaN($am)) { [math]::Abs($am) } elseif (-not [double]::IsNaN($px)) { [math]::Abs($px) } else { 0.0 }
            $o.Amount = if ($typ -eq "Auszahlung") { -$v } else { $v }
            $why = @()
            if (-not $o.Date) { $why += "Datum fehlt" }
            if ($v -le 0) { $why += "Betrag fehlt" }
            $o.Ok = ($why.Count -eq 0); $o.Note = $why -join ", "
            $out += [PSCustomObject]$o
            continue
        }
        # factor: account currency -> price currency (only if the row's numbers agree)
        $rate = ConvertFrom-CsvNumber (& $get $r "Rate")
        $acc2px = $(if (-not $amCur -or $amCur -eq $o.Currency) { 1.0 } else { [double]::NaN })
        if ([double]::IsNaN($acc2px) -and $rate -gt 0 -and $sh -ne 0 -and $px -gt 0 -and -not [double]::IsNaN($am) -and $am -ne 0) {
            $gross = [math]::Abs($sh) * $px
            if ([math]::Abs($gross / $rate / [math]::Abs($am) - 1) -lt 0.03) { $acc2px = $rate }
            elseif ([math]::Abs($gross * $rate / [math]::Abs($am) - 1) -lt 0.03) { $acc2px = 1 / $rate }
        }
        $feeAcc = 0.0
        foreach ($fc in $feeCols) { if ([int]$fc -ge 0 -and [int]$fc -lt @($r).Count) { $fv = ConvertFrom-CsvNumber ([string]$r[[int]$fc]); if (-not [double]::IsNaN($fv)) { $feeAcc += [math]::Abs($fv) } } }
        $o.Fee = if ([double]::IsNaN($fe)) { 0.0 } else { [math]::Abs($fe) }
        if ($feeAcc -gt 0) {
            if (-not [double]::IsNaN($acc2px)) { $o.Fee += $feeAcc * $acc2px }
            else { $o.Note = "Gebühr ({0:N2} {1}) nicht umgerechnet" -f $feeAcc, $amCur }
        }
        $taxCur = Get-NormalizedCurrencyCode (& $get $r "TaxCurrency")
        if (-not [double]::IsNaN($tx) -and $taxCur -and $taxCur -ne $o.Currency) {
            $tx = if ($taxCur -eq $amCur -and -not [double]::IsNaN($acc2px)) { $tx * $acc2px } else { [double]::NaN }
        }
        if (-not [double]::IsNaN($tx) -and $o.Type -ne "Dividende") { $o.Fee += [math]::Abs($tx) }
        $o.Shares = if ([double]::IsNaN($sh)) { 0.0 } else { [math]::Abs($sh) }
        if ($o.Type -eq "Dividende") {
            # v5.5: the total is in another currency (Trading212: account currency) -> gross from shares x per share
            $useGross = ($amCur -and $amCur -ne $o.Currency -and $o.Shares -gt 0 -and -not [double]::IsNaN($px) -and $px -gt 0)
            $o.Price = if ($useGross) { [math]::Abs($px) * $o.Shares } elseif (-not [double]::IsNaN($am) -and $am -ne 0) { [math]::Abs($am) } elseif (-not [double]::IsNaN($px) -and $o.Shares -gt 0) { [math]::Abs($px) * $o.Shares } else { 0.0 }
            if (-not [double]::IsNaN($tx)) { $o.Fee += [math]::Abs($tx) }
        } else {
            if (-not [double]::IsNaN($px) -and $px -ne 0) { $o.Price = [math]::Abs($px) }
            elseif (-not [double]::IsNaN($am) -and $o.Shares -gt 0) {
                # amount usually includes the fee: buys paid amount + fee, sells receive amount - fee
                $net = [math]::Abs($am)
                $gross = if ($o.Type -eq "Kauf") { $net - $o.Fee } else { $net + $o.Fee }
                if ($gross -le 0) { $gross = $net }
                $o.Price = $gross / $o.Shares
            }
        }
        $why = @()
        if (-not $o.Type) { $why += "Art unbekannt" }
        if (-not $o.Date) { $why += "Datum fehlt" }
        if (-not $o.Ident) { $why += "Ticker/ISIN fehlt" }
        if ($o.Type -ne "Dividende" -and $o.Shares -le 0) { $why += "Stück fehlen" }
        if ($o.Price -le 0) { $why += "Kurs/Betrag fehlt" }
        $o.Ok = ($why.Count -eq 0)
        $o.Note = (@(@($why) + @($(if ($o.Note) { $o.Note }))) | Where-Object { $_ }) -join ", "
        $out += [PSCustomObject]$o
    }
    return $out
}

function Test-DuplicateTransaction {
    # Same date, ticker, type, shares and price (0.5 % tolerance) as an existing booking
    param([array]$Existing, $New)
    foreach ($t in @($Existing)) {
        if ([string]$t.Date -ne [string]$New.Date -or ([string]$t.Ticker).ToUpper() -ne ([string]$New.Ticker).ToUpper() -or [string]$t.Type -ne [string]$New.Type) { continue }
        if ([math]::Abs([double]$t.Shares - [double]$New.Shares) -gt 1e-6 * [math]::Max(1, [double]$New.Shares)) { continue }
        $p = [math]::Max(1e-9, [math]::Abs([double]$New.Price))
        if ([math]::Abs([double]$t.Price - [double]$New.Price) / $p -le 0.005) { return $true }
    }
    return $false
}

function Get-YahooSymbolFromSearch {
    # First equity / ETF / fund symbol of a search response; prefers $PreferSuffix (e.g. ".DE")
    param($Json, [string]$PreferSuffix = "")
    $items = @(ConvertFrom-YahooSearch $Json | Where-Object { $_.QuoteType -in @("EQUITY", "ETF", "MUTUALFUND") })
    if ($items.Count -eq 0) { return "" }
    if ($PreferSuffix) { foreach ($i in $items) { if ($i.Symbol.EndsWith($PreferSuffix.ToUpperInvariant())) { return $i.Symbol } } }
    return $items[0].Symbol
}

function ConvertTo-DepotId {
    # Display name -> folder-safe id
    param([string]$Name)
    $s = ([string]$Name).Trim().ToLowerInvariant()
    $s = $s.Replace('ä', 'ae').Replace('ö', 'oe').Replace('ü', 'ue').Replace('ß', 'ss')
    $s = ($s -replace '[^a-z0-9]+', '-').Trim('-')
    if (-not $s) { $s = "depot" }
    if ($s.Length -gt 40) { $s = $s.Substring(0, 40).Trim('-') }
    return $s
}

# ---- IBKR Flex import (v12.2) ------------------------------------------------
# The Flex Web Service only creates and returns reports; it cannot trade.
function Get-FlexUrl {
    # fixed host on purpose: the <url> inside a response is ignored, so the token never goes anywhere else
    param([ValidateSet("Send", "Get")][string]$Step, [string]$Token, [string]$Reference)
    $name = if ($Step -eq "Send") { "SendRequest" } else { "GetStatement" }
    return "https://ndcdyn.interactivebrokers.com/AccountManagement/FlexWebService/{0}?t={1}&q={2}&v=3" -f $name, [uri]::EscapeDataString($Token.Trim()), [uri]::EscapeDataString($Reference.Trim())
}

function ConvertTo-FlexDocument {
    # XML text -> XmlDocument, without DTDs or external references; $null when it is not XML
    param([string]$Text)
    if (-not $Text -or -not $Text.Trim()) { return $null }
    $set = New-Object System.Xml.XmlReaderSettings
    $set.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $set.XmlResolver = $null
    try {
        $reader = [System.Xml.XmlReader]::Create((New-Object System.IO.StringReader($Text.Trim().TrimStart([char]0xFEFF))), $set)
        try { $doc = New-Object System.Xml.XmlDocument; $doc.XmlResolver = $null; $doc.Load($reader) } finally { $reader.Close() }
        return $doc
    } catch { return $null }
}

function Get-FlexErrorText {
    param([string]$Code, [string]$Message = "")
    $t = switch ($Code) {
        "1012" { "Der Token ist abgelaufen. Im Client Portal einen neuen erzeugen (Gültigkeit bis 1 Jahr wählbar)." }
        "1013" { "IBKR lehnt diese Internet-Adresse ab (IP-Beschränkung des Tokens)." }
        "1014" { "Die Query-ID ist ungültig." }
        "1015" { "Der Token ist ungültig." }
        "1018" { "Zu viele Abrufe. Bitte eine Minute warten." }
        default { "IBKR meldet: " + $Message }
    }
    if ($Code) { return "$t (Code $Code)" }
    return $t
}

function Get-FlexStep {
    # what to do with an answer. Phase "Send" or "Get"; Attempt = number of answers so far in this phase (1..).
    # -> @{ Action = "Get" | "Retry" | "Done" | "Fail"; Reference; Wait (seconds); Message }
    param([string]$Text, [string]$Phase, [int]$Attempt = 1, [int]$MaxAttempts = 8)
    $r = @{ Action = "Fail"; Reference = ""; Wait = 0; Message = "Unerwartete Antwort von IBKR (kein XML)." }
    $doc = ConvertTo-FlexDocument $Text
    if ($null -eq $doc) { return $r }
    $root = $doc.DocumentElement
    if ($root.Name -eq "FlexQueryResponse") {
        if ($Phase -eq "Get") { $r.Action = "Done"; $r.Message = "" }
        return $r
    }
    if ($root.Name -ne "FlexStatementResponse") { $r.Message = "Unerwartete Antwort von IBKR."; return $r }
    $val = { param($n) $node = $root.SelectSingleNode($n); if ($null -ne $node) { $node.InnerText.Trim() } else { "" } }
    if ((& $val "Status") -eq "Success" -and $Phase -eq "Send") {
        $ref = & $val "ReferenceCode"
        if ($ref -match '^\d+$') { return @{ Action = "Get"; Reference = $ref; Wait = 3; Message = "" } }
        return $r
    }
    $code = & $val "ErrorCode"
    $r.Message = Get-FlexErrorText -Code $code -Message (& $val "ErrorMessage")
    # "try again shortly" codes
    if ($code -in @("1001", "1004", "1005", "1006", "1007", "1008", "1009", "1018", "1019", "1021") -and $Attempt -lt $MaxAttempts) {
        $r.Action = "Retry"
        $r.Wait = if ($code -eq "1018") { 20 } else { 5 }
    }
    return $r
}

function ConvertFrom-IbkrDate {
    # yyyyMMdd or yyyy-MM-dd, optionally followed by a time. Day/month formats are ambiguous and refused ("").
    param([string]$Text)
    $t = ([string]$Text).Trim()
    if ($t -match '^(\d{4})-?(\d{2})-?(\d{2})($|[;, T])') {
        $d = [DateTime]::MinValue
        $iso = "{0}-{1}-{2}" -f $Matches[1], $Matches[2], $Matches[3]
        if ([DateTime]::TryParseExact($iso, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { return $iso }
    }
    return ""
}

function ConvertTo-IbkrSymbol {
    # IBKR symbol + listing exchange -> Yahoo symbol; "" when the exchange is unknown (the user fills it in)
    param([string]$Symbol, [string]$Exchange)
    $s = ([string]$Symbol).Trim()
    $x = ([string]$Exchange).Trim().ToUpperInvariant()
    if (-not $s) { return "" }
    if ($x -in @("NASDAQ", "NYSE", "ARCA", "AMEX", "BATS", "IEX", "PINK")) { return ($s.ToUpperInvariant() -replace '[ .]', '-') }
    $suffix = @{
        "IBIS" = ".DE"; "IBIS2" = ".DE"; "FWB" = ".F"; "FWB2" = ".F"; "SWB" = ".SG"; "SWB2" = ".SG"; "GETTEX" = ".MU"; "GETTEX2" = ".MU"; "VSE" = ".VI"; "EBS" = ".SW"
        "LSE" = ".L"; "LSEETF" = ".L"; "AEB" = ".AS"; "SBF" = ".PA"; "BVME" = ".MI"; "BVME.ETF" = ".MI"; "BM" = ".MC"; "SFB" = ".ST"; "CPH" = ".CO"; "OSE" = ".OL"; "HEX" = ".HE"
        "ENEXT.BE" = ".BR"; "BVL" = ".LS"; "TSE" = ".TO"; "VENTURE" = ".V"; "TSEJ" = ".T"; "SEHK" = ".HK"; "ASX" = ".AX"
    }
    if (-not $suffix.ContainsKey($x)) { return "" }
    $s = $s.TrimEnd('.').ToUpperInvariant() -replace '[ .]', '-'
    if ($x -eq "SEHK" -and $s -match '^\d{1,3}$') { $s = $s.PadLeft(4, '0') }
    return $s + $suffix[$x]
}

function Get-IbkrKnownIds {
    # ids of already imported rows, read from the notes ("IBKR #T123" / "IBKR #C456,C457")
    param($Transactions, $CashEntries)
    $set = New-Object System.Collections.Generic.HashSet[string]
    foreach ($item in @($Transactions) + @($CashEntries)) {
        if ($null -eq $item) { continue }
        if ([string]$item.Note -match 'IBKR #([A-Za-z0-9,._:|-]+)') { foreach ($id in $Matches[1].Split(',')) { if ($id) { [void]$set.Add($id) } } }
    }
    return , $set
}

function ConvertFrom-FlexReport {
    # An Activity Flex Query result (XML) -> bookings, cash movements and open positions.
    # KnownIds: rows imported earlier are marked Known (a dividend and its tax are grouped among the new rows only).
    param([string]$Text, $KnownIds = $null)
    $out = [PSCustomObject]@{ Ok = $false; Error = ""; Accounts = @(); From = ""; To = ""; Trades = @(); Cash = @(); Positions = @(); Skipped = @{}; Warnings = @(); HasTrades = $false; HasCash = $false; HasPositions = $false; Known = 0 }
    $doc = ConvertTo-FlexDocument $Text
    if ($null -eq $doc -or $doc.DocumentElement.Name -ne "FlexQueryResponse") { $out.Error = "Das ist kein IBKR-Flex-Bericht im XML-Format."; return $out }
    $statements = @($doc.SelectNodes("//FlexStatement"))
    if ($statements.Count -eq 0) { $out.Error = "Der Bericht enthält keinen Kontoauszug."; return $out }
    if ($null -eq $KnownIds) { $KnownIds = New-Object System.Collections.Generic.HashSet[string] }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $num = { param($el, $name) $v = 0.0; if ([double]::TryParse(($el.GetAttribute($name) -replace ',', ''), [System.Globalization.NumberStyles]::Float, $inv, [ref]$v)) { $v } else { 0.0 } }
    $first = { param($el, [string[]]$names) foreach ($n in $names) { $v = $el.GetAttribute($n).Trim(); if ($v) { return $v } }; return "" }
    $skip = { param([string]$why) $out.Skipped[$why] = [int]$out.Skipped[$why] + 1 }
    $seen = @{}
    # a stable id; rows without one get an id built from their content
    $makeId = {
        param([string]$prefix, [string]$raw, [string]$content)
        if ($raw) { return $prefix + ($raw -replace '[^A-Za-z0-9._-]', '') }
        $base = $prefix + "x" + ($content -replace '[^A-Za-z0-9._:|-]', '')
        $seen[$base] = [int]$seen[$base] + 1
        if ($seen[$base] -gt 1) { return "$base-$($seen[$base])" }
        return $base
    }
    $trades = New-Object System.Collections.Generic.List[object]
    $cash = New-Object System.Collections.Generic.List[object]
    $positions = New-Object System.Collections.Generic.List[object]
    $divRows = New-Object System.Collections.Generic.List[object]
    $cancels = New-Object System.Collections.Generic.List[object]
    $badDates = 0
    $knownDiv = @{}
    # a report broken out by day has one statement per day: positions are a state, not
    # a movement, so only the newest day of each account counts
    $newest = @{}
    foreach ($st in $statements) {
        $acc = $st.GetAttribute("accountId"); $t = ConvertFrom-IbkrDate $st.GetAttribute("toDate")
        if (-not $newest.ContainsKey($acc) -or [string]::CompareOrdinal($t, $newest[$acc]) -gt 0) { $newest[$acc] = $t }
    }
    foreach ($st in $statements) {
        $acc = $st.GetAttribute("accountId")
        if ($acc -and $out.Accounts -notcontains $acc) { $out.Accounts += $acc }
        $f = ConvertFrom-IbkrDate $st.GetAttribute("fromDate"); $t = ConvertFrom-IbkrDate $st.GetAttribute("toDate")
        if ($f -and (-not $out.From -or [string]::CompareOrdinal($f, $out.From) -lt 0)) { $out.From = $f }
        if ($t -and [string]::CompareOrdinal($t, $out.To) -gt 0) { $out.To = $t }
        if ($null -ne $st.SelectSingleNode("Trades")) { $out.HasTrades = $true }
        if ($null -ne $st.SelectSingleNode("CashTransactions")) { $out.HasCash = $true }
        if ($null -ne $st.SelectSingleNode("OpenPositions")) { $out.HasPositions = $true }

        # ---- trades: one level of detail only, otherwise everything counts twice
        $rows = @($st.SelectNodes("Trades/Trade"))
        $levels = @($rows | ForEach-Object { $_.GetAttribute("levelOfDetail").ToUpperInvariant() })
        $use = if ($levels -contains "EXECUTION") { "EXECUTION" } elseif ($levels -contains "ORDER") { "ORDER" } else { "" }
        foreach ($el in $rows) {
            if ($el.GetAttribute("levelOfDetail").ToUpperInvariant() -ne $use) { continue }
            $cat = $el.GetAttribute("assetCategory").ToUpperInvariant()
            if ($cat -notin @("STK", "FUND")) { & $skip $(if ($cat -eq "CASH") { "Devisen (nur Umrechnung)" } elseif ($cat) { $cat } else { "?" }); continue }
            $date = ConvertFrom-IbkrDate (& $first $el @("tradeDate", "dateTime"))
            if (-not $date) { $badDates++; continue }
            $side = $el.GetAttribute("buySell").ToUpperInvariant()
            $qty = [math]::Abs((& $num $el "quantity"))
            $price = & $num $el "tradePrice"
            $sym = $el.GetAttribute("symbol").Trim()
            if (-not $sym -or $qty -le 0 -or $price -le 0 -or $side -notmatch '^(BUY|SELL)') { & $skip "unvollständig"; continue }
            $cur = $el.GetAttribute("currency").ToUpperInvariant()
            # commission is negative when paid; it may be charged in another currency
            $com = -1.0 * (& $num $el "ibCommission")
            $comCur = $el.GetAttribute("ibCommissionCurrency").ToUpperInvariant()
            $feeNote = ""
            if ($com -ne 0 -and $comCur -and $comCur -ne $cur) {
                $rate = & $num $el "fxRateToBase"      # trade currency -> account base currency
                $baseCur = $st.SelectSingleNode("AccountInformation")
                $baseCur = if ($null -ne $baseCur) { $baseCur.GetAttribute("currency").ToUpperInvariant() } else { "" }
                if ($rate -gt 0 -and $baseCur -and $comCur -eq $baseCur) { $com = $com / $rate }
                else { $feeNote = "Gebühr {0:0.00} {1} nicht umgerechnet - bitte nachtragen" -f $com, $comCur; $com = 0.0 }
            }
            $fee = [math]::Max(0.0, $com) + [math]::Abs((& $num $el "taxes"))
            $raw = & $first $el @("tradeID", "transactionID", "ibExecID", "ibOrderID")
            $id = & $makeId "T" $raw ("{0}|{1}|{2}|{3}|{4}" -f (& $first $el @("dateTime", "tradeDate")), $sym, $side, $qty.ToString($inv), $price.ToString($inv))
            $row = [PSCustomObject]@{ Ids = @($id); Date = $date; Ident = $sym; Exchange = (& $first $el @("listingExchange", "exchange")); Isin = $el.GetAttribute("isin"); Type = $(if ($side.StartsWith("BUY")) { "Kauf" } else { "Verkauf" }); Shares = $qty; Price = $price; Fee = $fee; Currency = $cur; Note = $feeNote; Known = $KnownIds.Contains($id); Cancelled = $false }
            if ($side -match '\(CA') { $cancels.Add($row) } else { $trades.Add($row) }
        }

        # ---- cash transactions
        $rows = @($st.SelectNodes("CashTransactions/CashTransaction"))
        $hasDetail = @($rows | Where-Object { $_.GetAttribute("levelOfDetail").ToUpperInvariant() -eq "DETAIL" }).Count -gt 0
        foreach ($el in $rows) {
            if ($hasDetail -and $el.GetAttribute("levelOfDetail").ToUpperInvariant() -ne "DETAIL") { continue }
            $type = $el.GetAttribute("type").Trim()
            $date = ConvertFrom-IbkrDate (& $first $el @("settleDate", "dateTime", "reportDate"))
            if (-not $date) { $badDates++; continue }
            $amount = & $num $el "amount"
            $cur = $el.GetAttribute("currency").ToUpperInvariant()
            $sym = $el.GetAttribute("symbol").Trim()
            if ($amount -eq 0) { continue }
            $id = & $makeId "C" (& $first $el @("transactionID")) ("{0}|{1}|{2}|{3}|{4}" -f $date, ($type -replace ' ', ''), $sym, $amount.ToString($inv), $cur)
            $isDiv = $type -match '^(Dividends|Payment In Lieu Of Dividends)$'
            $isTax = $type -eq "Withholding Tax"
            if (($isDiv -or $isTax) -and $sym) {
                if ($KnownIds.Contains($id)) { $knownDiv["$sym|$date|$cur"] = $true; continue }
                $divRows.Add([PSCustomObject]@{ Id = $id; Date = $date; Ident = $sym; Exchange = (& $first $el @("listingExchange", "exchange")); Isin = $el.GetAttribute("isin"); Currency = $cur; Gross = $(if ($isDiv) { $amount } else { 0.0 }); Tax = $(if ($isTax) { -$amount } else { 0.0 }) })
                continue
            }
            $kind = if ($type -match 'Deposit') { if ($amount -gt 0) { "Einzahlung" } else { "Auszahlung" } }
                    elseif ($type -match 'Interest') { "Zinsen" }
                    elseif ($type -match 'Fee|Commission|Withholding Tax') { "Gebühr" }
                    else { "" }
            if (-not $kind) { & $skip $type; continue }
            $cash.Add([PSCustomObject]@{ Ids = @($id); Date = $date; Kind = $kind; Amount = $amount; Currency = $cur; Text = $el.GetAttribute("description"); Known = $KnownIds.Contains($id) })
        }

        # ---- open positions (for the comparison after the import)
        $rows = if ($t -eq $newest[$acc]) { @($st.SelectNodes("OpenPositions/OpenPosition")) } else { @() }
        $hasSummary = @($rows | Where-Object { $_.GetAttribute("levelOfDetail").ToUpperInvariant() -eq "SUMMARY" }).Count -gt 0
        foreach ($el in $rows) {
            if ($hasSummary -and $el.GetAttribute("levelOfDetail").ToUpperInvariant() -ne "SUMMARY") { continue }
            if ($el.GetAttribute("assetCategory").ToUpperInvariant() -notin @("STK", "FUND")) { continue }
            $positions.Add([PSCustomObject]@{ Ident = $el.GetAttribute("symbol").Trim(); Exchange = (& $first $el @("listingExchange", "exchange")); Isin = $el.GetAttribute("isin"); Shares = (& $num $el "position"); CostBasis = (& $num $el "costBasisMoney"); Currency = $el.GetAttribute("currency").ToUpperInvariant() })
        }
    }

    # dividend rows can lack the exchange: take it from a trade or position of the same instrument,
    # so one instrument gets one symbol
    $known = @($trades.ToArray()) + @($positions.ToArray())
    foreach ($d in $divRows) {
        if ($d.Exchange) { continue }
        $hit = $known | Where-Object { $_.Exchange -and (($d.Isin -and $_.Isin -eq $d.Isin) -or ($_.Ident -eq $d.Ident -and $_.Currency -eq $d.Currency)) } | Select-Object -First 1
        if ($null -ne $hit) { $d.Exchange = $hit.Exchange }
    }

    # a cancellation removes the trade it cancels (same instrument, side, quantity and price)
    foreach ($c in $cancels) {
        $hit = $trades | Where-Object { -not $_.Cancelled -and $_.Ident -eq $c.Ident -and $_.Type -eq $c.Type -and [math]::Abs($_.Shares - $c.Shares) -lt 1e-9 -and [math]::Abs($_.Price - $c.Price) -lt 1e-9 } | Select-Object -First 1
        if ($null -ne $hit) { $hit.Cancelled = $true }
        else { $out.Warnings += "Stornierung ohne passende Order: {0} {1} {2} - bitte in IBKR prüfen." -f $c.Date, $c.Type, $c.Ident }
    }
    $out.Trades = @($trades | Where-Object { -not $_.Cancelled })

    # one dividend booking per instrument, day and currency: gross amount, withholding tax as fee
    $groups = [ordered]@{}
    foreach ($d in $divRows) {
        $k = "{0}|{1}|{2}" -f $d.Ident, $d.Date, $d.Currency
        if (-not $groups.Contains($k)) { $groups[$k] = New-Object System.Collections.Generic.List[object] }
        $groups[$k].Add($d)
    }
    foreach ($k in @($groups.Keys)) {
        $list = $groups[$k]
        $gross = 0.0; $tax = 0.0
        foreach ($d in $list) { $gross += $d.Gross; $tax += $d.Tax }
        $a = $list[0]
        $ids = @($list | ForEach-Object { $_.Id })
        if ($gross -gt 0.0000001) {
            $out.Trades += [PSCustomObject]@{ Ids = $ids; Date = $a.Date; Ident = $a.Ident; Exchange = $a.Exchange; Isin = $a.Isin; Type = "Dividende"; Shares = 0.0; Price = [math]::Round($gross, 6); Fee = [math]::Round($tax, 6); Currency = $a.Currency; Note = ""; Known = $false; Cancelled = $false }
        } elseif ([math]::Abs($gross - $tax) -gt 0.0000001) {
            # a later tax correction or a reversed dividend: only money moves
            $cash.Add([PSCustomObject]@{ Ids = $ids; Date = $a.Date; Kind = "Gebühr"; Amount = [math]::Round($gross - $tax, 6); Currency = $a.Currency; Text = "Steuer-/Dividendenkorrektur $($a.Ident)"; Known = $false })
        }
    }
    $out.Trades = @($out.Trades | Sort-Object -Property @{ Expression = { $_.Date } }, @{ Expression = { $_.Ids[0] } })
    $out.Cash = @($cash | Sort-Object -Property @{ Expression = { $_.Date } })
    $out.Positions = $positions.ToArray()
    $out.Known = $knownDiv.Count + @($out.Trades | Where-Object { $_.Known }).Count + @($out.Cash | Where-Object { $_.Known }).Count
    if ($badDates -gt 0) { $out.Warnings += "{0} Zeilen ohne lesbares Datum. In der Flex Query als Datumsformat yyyyMMdd einstellen." -f $badDates }
    if (-not $out.HasTrades) { $out.Warnings += "Der Bericht hat keinen Abschnitt 'Trades'." }
    $out.Ok = $true
    return $out
}

function Get-IbkrKey {
    # one key per instrument of a report row, used to remember the chosen widget symbol
    param($Item)
    return ("{0}@{1}" -f [string]$Item.Ident, [string]$Item.Exchange).ToUpperInvariant()
}

function Get-IbkrImportPlan {
    # preview rows: Item, Cash, Sym, Use, State ("new" | "known" | "dup" | "nosym" | "cashoff")
    # Existing = bookings of the target depot. Look-alike check only against bookings without an IBKR id,
    # so two equal partial fills stay two bookings.
    param($Report, $Existing = @(), $ExistingCash = @(), [hashtable]$Symbols = @{}, [bool]$WithCash = $false)
    $manual = @(@($Existing) | Where-Object { $null -ne $_ -and [string]$_.Note -notmatch 'IBKR #' })
    foreach ($t in @($Report.Trades)) {
        $sym = [string]$Symbols[(Get-IbkrKey $t)]
        if (-not $sym) { $sym = ConvertTo-IbkrSymbol $t.Ident $t.Exchange }
        $state = "new"
        if ($t.Known) { $state = "known" }
        elseif (-not $sym) { $state = "nosym" }
        elseif ($manual.Count -gt 0 -and (Test-DuplicateTransaction -Existing $manual -New ([PSCustomObject]@{ Date = $t.Date; Ticker = $sym; Type = $t.Type; Shares = $t.Shares; Price = $t.Price }))) { $state = "dup" }
        [PSCustomObject]@{ Item = $t; Cash = $false; Sym = $sym; Use = ($state -eq "new"); State = $state }
    }
    foreach ($c in @($Report.Cash)) {
        $state = "new"
        if ($c.Known) { $state = "known" }
        elseif (-not $WithCash) { $state = "cashoff" }
        elseif (@(@($ExistingCash) | Where-Object { $null -ne $_ -and [string]$_.Note -notmatch 'IBKR #' -and [string]$_.Date -eq $c.Date -and [string]$_.Kind -eq $c.Kind -and [math]::Abs([double]$_.Amount - [double]$c.Amount) -lt 0.005 }).Count -gt 0) { $state = "dup" }
        [PSCustomObject]@{ Item = $c; Cash = $true; Sym = ""; Use = ($state -eq "new"); State = $state }
    }
}

function Get-IbkrNote {
    param($Item)
    $n = "IBKR #" + (@($Item.Ids) -join ",")
    if ($Item.Cash -or $Item.Kind) { if ($Item.Text) { $n += " - " + ([string]$Item.Text).Trim() } }
    elseif ($Item.Note) { $n += " - " + [string]$Item.Note }
    return $n
}

function Get-IbkrTargetPositions {
    # IBKR's open positions as widget positions: symbol -> @{ Shares; AvgPrice; Currency }.
    # AvgPrice = cost basis / shares. Problems (short, no symbol, two currencies, no cost basis) go to Skipped.
    param($Positions, [hashtable]$Symbols = @{})
    $sum = [ordered]@{}
    $skipped = New-Object System.Collections.Generic.List[string]
    foreach ($p in @($Positions)) {
        if ($null -eq $p -or [math]::Abs([double]$p.Shares) -lt 1e-9) { continue }
        $sym = [string]$Symbols[(Get-IbkrKey $p)]
        if (-not $sym) { $sym = ConvertTo-IbkrSymbol $p.Ident $p.Exchange }
        if (-not $sym) { $skipped.Add("$($p.Ident): kein Symbol"); continue }
        $sym = $sym.ToUpper()
        if (-not $sum.Contains($sym)) { $sum[$sym] = @{ Shares = 0.0; Cost = 0.0; Currency = [string]$p.Currency; Bad = "" } }
        $e = $sum[$sym]
        if ($e.Currency -ne [string]$p.Currency) { $e.Bad = "zwei Währungen" }
        if ([double]$p.Shares -lt 0) { $e.Bad = "Short-Position" }
        elseif ([double]$p.CostBasis -le 0) { $e.Bad = "kein Einstandswert im Bericht" }
        $e.Shares += [double]$p.Shares; $e.Cost += [double]$p.CostBasis
    }
    $map = [ordered]@{}
    foreach ($sym in $sum.Keys) {
        $e = $sum[$sym]
        if ($e.Bad) { $skipped.Add("$($sym): $($e.Bad)"); continue }
        $map[$sym] = @{ Shares = $e.Shares; AvgPrice = $e.Cost / $e.Shares; Currency = $e.Currency }
    }
    return [PSCustomObject]@{ Map = $map; Skipped = $skipped.ToArray() }
}

function Compare-IbkrPositions {
    # IBKR's open positions against the shares the bookings add up to.
    # SymbolOf: scriptblock (position) -> widget symbol. -> rows Ticker, Ibkr, Widget, Diff, Ok
    param($Positions, $Transactions, [scriptblock]$SymbolOf, [hashtable]$Splits = @{})
    $ibkr = [ordered]@{}
    foreach ($p in @($Positions)) {
        if ($null -eq $p) { continue }
        $sym = ([string](& $SymbolOf $p)).ToUpper()
        if (-not $sym) { $sym = ([string]$p.Ident).ToUpper() }
        $ibkr[$sym] = [double]$ibkr[$sym] + [double]$p.Shares
    }
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($k in $ibkr.Keys) { $names.Add($k) }
    foreach ($t in @($Transactions)) { if ($null -ne $t -and [string]$t.Type -in @("Kauf", "Verkauf")) { $u = ([string]$t.Ticker).ToUpper(); if (-not $names.Contains($u)) { $names.Add($u) } } }
    foreach ($sym in $names) {
        $mine = Get-PositionFromTransactions -Transactions @($Transactions) -Ticker $sym -Splits $Splits
        $have = if ($null -ne $mine) { [double]$mine.Shares } else { 0.0 }
        $their = [double]$ibkr[$sym]
        $clamped = ($null -ne $mine -and [bool]$mine.Clamped)
        if ([math]::Abs($their) -lt 1e-6 -and [math]::Abs($have) -lt 1e-6 -and -not $clamped) { continue }
        [PSCustomObject]@{ Ticker = $sym; Ibkr = $their; Widget = $have; Diff = $have - $their; Ok = ([math]::Abs($have - $their) -lt 0.0001 -and -not $clamped) }
    }
}

function Test-Bookings {
    # data check of one depot: -> findings @{ Level ("error" | "warn" | "info"); Ticker; Date; Text (template); Values; Hint }
    # Values of type [double] are share counts or money (hidden in privacy mode), strings are harmless.
    param([array]$Transactions, [hashtable]$Portfolio = @{}, [hashtable]$Splits = @{}, [string]$Today = "")
    if (-not $Today) { $Today = (Get-Date).ToString("yyyy-MM-dd") }
    if ($null -eq $Portfolio) { $Portfolio = @{} }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $out = New-Object System.Collections.Generic.List[object]
    $add = { param([string]$Level, [string]$Ticker, [string]$Date, [string]$Text, [object[]]$Values, [string]$Hint) $out.Add([PSCustomObject]@{ Level = $Level; Ticker = $Ticker; Date = $Date; Text = $Text; Values = @($Values); Hint = $Hint }) }
    $isDate = { param([string]$s) $d = [DateTime]::MinValue; [DateTime]::TryParseExact($s, "yyyy-MM-dd", $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d) }

    $groups = @{}
    $i = 0
    foreach ($tx in @($Transactions)) {
        $i++
        if ($null -eq $tx -or -not $tx.Ticker) { continue }
        $type = [string]$tx.Type
        if ($type -notin @("Kauf", "Verkauf", "Dividende")) { continue }
        $sym = ([string]$tx.Ticker).ToUpper()
        $date = [string]$tx.Date
        if (-not (& $isDate $date)) { & $add "error" $sym $date "{0} ohne lesbares Datum" @($type) "Buchung in der Historie korrigieren"; continue }
        if ([string]::CompareOrdinal($date, $Today) -gt 0) { & $add "error" $sym $date "{0} mit Datum in der Zukunft" @($type) "Datum prüfen" }
        if ($type -eq "Dividende") {
            if ([double]$tx.Price -le 0) { & $add "error" $sym $date "Dividende ohne Betrag" @() "Betrag eintragen oder Buchung löschen"; continue }
            if ([double]$tx.Fee -gt [double]$tx.Price) { & $add "warn" $sym $date "Abzug ({0}) größer als die Dividende ({1})" @([double]$tx.Fee, [double]$tx.Price) "Brutto und Steuer prüfen" }
        } elseif ([double]$tx.Shares -le 0 -or [double]$tx.Price -le 0) {
            & $add "error" $sym $date "{0} mit Stück oder Kurs 0" @($type) "Die Buchung wird in Berechnungen übersprungen"
            continue
        }
        if (-not $groups.ContainsKey($sym)) { $groups[$sym] = New-Object System.Collections.Generic.List[object] }
        $groups[$sym].Add([PSCustomObject]@{ Date = $date; Idx = $i; Tx = $tx })
    }

    foreach ($sym in @($groups.Keys | Sort-Object)) {
        $ordered = @($groups[$sym] | Sort-Object -Property @{ Expression = { $_.Date } }, @{ Expression = { $_.Idx } })

        # two bookings that look the same; rows with their own IBKR number are real separate fills
        $seen = @{}
        foreach ($o in $ordered) {
            $tx = $o.Tx
            $k = "{0}|{1}|{2}|{3}|{4}" -f $tx.Date, $tx.Type, ([double]$tx.Shares).ToString("R", $inv), ([double]$tx.Price).ToString("R", $inv), $tx.Currency
            $id = if ([string]$tx.Note -match 'IBKR #([A-Za-z0-9,._:|-]+)') { $Matches[1] } else { "" }
            if ($seen.ContainsKey($k)) {
                if (-not $id -or -not $seen[$k].Id -or $id -eq $seen[$k].Id) { & $add "warn" $sym $o.Date "{0} doppelt gebucht? Gleicher Tag, gleiche Stückzahl und gleicher Kurs" @([string]$tx.Type) "Wenn es kein Teilverkauf bzw. Teilkauf war: eine Buchung löschen" }
            } else { $seen[$k] = @{ Id = $id } }
        }

        $currencies = @($ordered | Where-Object { [string]$_.Tx.Type -ne "Dividende" } | ForEach-Object { Get-NormalizedCurrencyCode ([string]$_.Tx.Currency) } | Sort-Object -Unique)
        if ($currencies.Count -gt 1) { & $add "warn" $sym "" "Käufe / Verkäufe in mehreren Währungen ({0})" @(($currencies -join ", ")) "Die Positionsberechnung nutzt nur die erste Währung" }

        # holding over time (splits multiply it)
        $spl = @(Get-SplitEvents -Splits $Splits -Ticker $sym)
        $k = 0; $sh = 0.0; $soldOut = ""; $hasTrade = $false
        foreach ($o in $ordered) {
            $tx = $o.Tx
            while ($k -lt $spl.Count -and [string]::CompareOrdinal([string]$spl[$k].Date, $o.Date) -le 0) { $sh *= [double]$spl[$k].Ratio; $k++ }
            switch ([string]$tx.Type) {
                "Kauf" { $sh += [double]$tx.Shares; $hasTrade = $true; $soldOut = "" }
                "Verkauf" {
                    $hasTrade = $true
                    $q = [double]$tx.Shares
                    if ($q -gt ($sh + 0.000001)) { & $add "error" $sym $o.Date "Verkauf von {0} Stück, laut Buchungen waren nur {1} im Bestand" @($q, [double]$sh) "Fehlenden Kauf nachtragen (oder Menge prüfen)"; $sh = 0.0 }
                    else { $sh -= $q }
                    if ($sh -le 0.000001) { $sh = 0.0; $soldOut = $o.Date }
                }
                "Dividende" {
                    # payment can follow a sale by some weeks
                    $late = $false
                    if ($sh -le 0 -and $soldOut) { $late = (([DateTime]::ParseExact($o.Date, "yyyy-MM-dd", $inv) - [DateTime]::ParseExact($soldOut, "yyyy-MM-dd", $inv)).TotalDays -gt 90) }
                    if ($sh -le 0 -and (-not $soldOut -or $late)) { & $add "info" $sym $o.Date "Dividende ohne Bestand laut Buchungen" @() "Fehlt ein Kauf, oder stimmt das Symbol nicht?" }
                }
            }
        }
        while ($k -lt $spl.Count -and [string]::CompareOrdinal([string]$spl[$k].Date, $Today) -le 0) { $sh *= [double]$spl[$k].Ratio; $k++ }

        if ($hasTrade) {
            $pf = $null
            foreach ($key in $Portfolio.Keys) { if (([string]$key).ToUpper() -eq $sym) { $pf = $Portfolio[$key] } }
            $have = if ($null -ne $pf) { [double]$pf.Shares } else { 0.0 }
            if ([math]::Abs($have - $sh) -gt (0.0001 * [math]::Max(1.0, [math]::Abs($have)))) {
                & $add "warn" $sym "" "Portfolio zeigt {0} Stück, die Buchungen ergeben {1}" @($have, [double]$sh) "Fehlende Buchungen nachtragen oder die Position aus den Buchungen neu berechnen"
            }
        }
    }

    foreach ($sym in @($Portfolio.Keys | Sort-Object)) {
        $u = ([string]$sym).ToUpper()
        $trades = @()
        if ($groups.ContainsKey($u)) { $trades = @($groups[$u] | Where-Object { [string]$_.Tx.Type -ne "Dividende" }) }
        if ($trades.Count -eq 0 -and [double]$Portfolio[$sym].Shares -gt 0) { & $add "info" $u "" "Position ohne Käufe in den Buchungen" @() "Ohne Kaufbuchung fehlt sie im Verlauf (Kaufdaten nachtragen)" }
    }
    foreach ($m in @(Find-PositionCurrencyMismatch -Portfolio $Portfolio -Transactions $Transactions)) {
        & $add "warn" $m.Ticker "" "Position in {0}, gebucht wurde in {1}" @([string]$m.PositionCurrency, [string]$m.TransactionCurrencies) "Währung der Position prüfen"
    }
    $rank = @{ error = 0; warn = 1; info = 2 }
    return @($out | Sort-Object -Property @{ Expression = { $rank[$_.Level] } }, @{ Expression = { $_.Ticker } }, @{ Expression = { $_.Date } })
}

function Get-FindingKey {
    # stable short id of a finding, so "hide" survives a restart; a hash, so the config holds no symbols or amounts
    param($Finding)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $vals = @(@($Finding.Values) | ForEach-Object { if ($_ -is [double]) { ([double]$_).ToString("0.######", $inv) } else { [string]$_ } })
    $s = "{0}|{1}|{2}|{3}|{4}" -f $Finding.Level, $Finding.Ticker, $Finding.Date, $Finding.Text, ($vals -join ";")
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $b = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($s)) } finally { $sha.Dispose() }
    return (($b[0..7] | ForEach-Object { $_.ToString("x2") }) -join "")
}

function Format-FindingText {
    # template + values; numbers are shares or money -> hidden in privacy mode. Translate = scriptblock for template and words
    param($Finding, [bool]$Private = $false, [scriptblock]$Translate = $null)
    $inv = [System.Globalization.CultureInfo]::CurrentCulture
    $tpl = if ($Translate) { [string](& $Translate $Finding.Text) } else { [string]$Finding.Text }
    $vals = New-Object System.Collections.Generic.List[object]
    foreach ($v in @($Finding.Values)) {
        if ($v -is [double]) { $vals.Add((Protect-Amount ([double]$v).ToString("#,##0.####", $inv) $Private)) }
        elseif ($Translate) { $vals.Add([string](& $Translate ([string]$v))) }
        else { $vals.Add([string]$v) }
    }
    if ($vals.Count -eq 0) { return $tpl }
    return ($tpl -f $vals.ToArray())
}

# ---- watchlist CSV -----------------------------------------------------------
function ConvertTo-WatchlistCsv {
    # Rows @{ Ticker; Groups (string[]); Target; Currency; Note }
    param($Rows)
    $inv = [System.Globalization.CultureInfo]::GetCultureInfo("de-DE")
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("Ticker;Gruppen;Zielkurs;Währung;Notiz")
    foreach ($r in @($Rows)) {
        if ($null -eq $r) { continue }
        $tg = if ([double]$r.Target -gt 0) { ([double]$r.Target).ToString("0.########", $inv) } else { "" }
        $note = (([string]$r.Note) -replace '[\r\n]+', ' ').Trim()
        $lines.Add((@((ConvertTo-CsvField ([string]$r.Ticker)), (ConvertTo-CsvField (@($r.Groups) -join "|")), $tg, $(if ($tg) { [string]$r.Currency } else { "" }), (ConvertTo-CsvField $note)) -join ";"))
    }
    return (($lines.ToArray() -join "`r`n") + "`r`n")
}

function ConvertFrom-WatchlistCsv {
    # -> @{ Rows; Skipped }. A header line with "Ticker" is expected; other
    # columns are optional. ^GSPC style symbols are allowed.
    param([string]$Text)
    $res = [PSCustomObject]@{ Rows = @(); Skipped = 0 }
    $csv = ConvertFrom-CsvText $Text
    $h = @($csv.Headers | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() })
    $col = { param([string[]]$names) foreach ($n in $names) { $i = [array]::IndexOf([string[]]$h, $n); if ($i -ge 0) { return $i } } return -1 }
    $iT = & $col @("ticker", "symbol")
    if ($iT -lt 0) {
        # a single column without header options still needs the header word
        $lines = @(([string]$Text) -split "`r?`n" | ForEach-Object { $_.Trim().Trim([char]0xFEFF) } | Where-Object { $_ })
        if ($lines.Count -eq 0 -or $lines[0].ToLowerInvariant() -notin @("ticker", "symbol")) { return $res }
        $csv = @{ Rows = @($lines | Select-Object -Skip 1 | ForEach-Object { ,[string[]]@($_) }) }
        $h = @("ticker"); $iT = 0
    }
    $iG = & $col @("gruppen", "gruppe", "groups"); $iP = & $col @("zielkurs", "target"); $iC = & $col @("währung", "currency"); $iN = & $col @("notiz", "note")
    $get = { param($row, [int]$i) if ($i -ge 0 -and $i -lt @($row).Count) { return ([string]$row[$i]).Trim() } return "" }
    $seen = @{}
    $rows = @()
    foreach ($row in @($csv.Rows)) {
        $sym = (& $get $row $iT).TrimStart("'").ToUpperInvariant()
        if ($sym -notmatch '^[A-Z0-9\^][A-Z0-9\.\-=\^]{0,19}$' -or $seen.ContainsKey($sym)) { $res.Skipped++; continue }
        $seen[$sym] = $true
        $tg = 0.0
        $raw = & $get $row $iP
        if ($raw) { $x = ConvertFrom-CsvNumber $raw; if (-not [double]::IsNaN($x) -and $x -gt 0) { $tg = $x } }
        $cur = (& $get $row $iC).ToUpperInvariant()
        if ($cur -notmatch '^[A-Z]{3}$') { $cur = "" }
        $note = & $get $row $iN
        if ($note -match "^'[=+\-@]") { $note = $note.Substring(1) }
        $grp = @((& $get $row $iG).TrimStart("'") -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_.Length -le 40 })
        $rows += [PSCustomObject]@{ Ticker = $sym; Groups = $grp; Target = $tg; Currency = $cur; Note = $note }
    }
    $res.Rows = $rows
    return $res
}
