# TerminalWidget UI part 12k (intraday window, 18.0: risk calculator, journal, learning help) - dot-sourced by TerminalWidget.ps1 in order, same scope as the main script.
# Keep UTF-8 with BOM.

# ---- small form helpers -----------------------------------------------------------
function New-IntraCombo {
    # Items: array of @(key, text); the selected key is read with Get-IntraComboKey
    param($Parent, [array]$Items, [string]$Selected, [int]$X, [int]$Y, [int]$W)
    $cb = New-ThemedCombo   # 20.3.2: themed (the plain one stayed white in dark themes)
    $cb.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList; $cb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $cb.BackColor = $script:Pal.Input; $cb.ForeColor = $script:Pal.Text
    $cb.SetBounds($X, $Y, $W, (UiPx InputH))
    Set-IntraComboItems $cb $Items $Selected
    $Parent.Controls.Add($cb)
    return $cb
}
function Set-IntraComboItems {
    param($Combo, [array]$Items, [string]$Selected)
    $keys = @(); $Combo.Items.Clear()
    foreach ($it in $Items) { $keys += [string]$it[0]; [void]$Combo.Items.Add([string]$it[1]) }
    $Combo.Tag = $keys
    $i = [array]::IndexOf($keys, $Selected)
    if ($Combo.Items.Count) { $Combo.SelectedIndex = [math]::Max(0, $i) }
}
function Get-IntraComboKey { param($Combo) if ($Combo.SelectedIndex -lt 0) { return "" } return [string]@($Combo.Tag)[$Combo.SelectedIndex] }

function Get-IntraTypeItems { return @(@("CFD", "CFD"), @("Stock", (Get-IntraText "Aktie / ETF" "Stock / ETF")), @("Option", (Get-IntraText "Option (nur Kauf)" "Option (buying only)")), @("Future", "Future")) }
function Get-IntraCurrencyItems { return @(@("EUR", "EUR"), @("USD", "USD"), @("CHF", "CHF"), @("GBP", "GBP")) }

function Get-IntraProfile {
    param([string]$Id)
    $p = @((Get-IntraState).FeeProfiles | Where-Object { $_.Id -eq $Id }) | Select-Object -First 1
    if ($null -eq $p) { $p = @((Get-IntraState).FeeProfiles | Where-Object { $_.Id -eq "manual" }) | Select-Object -First 1 }
    return $p
}

# ---- risk calculator ---------------------------------------------------------------
function Add-IntraField {
    # one labelled input of the calculator; Kind text / combo / check. Registers it under Key.
    param($Page, [string]$Key, [string]$Label, [int]$Col, [int]$Row, [string]$Value = "", [string]$Kind = "text", [array]$Items = @())
    $c = $script:Intra.Calc
    # 20.2: form rows after the UI rules (row step 32, label 128, gap 8, field 152, 16 between the columns)
    $x = S ($Col * 304); $y = S ($Row * [int]$script:UiRules.RowStep)
    $lab = New-V8Label $Page (Tr $Label) $x ($y + (S 2)) (UiPx LabelW)
    if ($Kind -eq "combo") {
        $ctl = New-IntraCombo $Page $Items $Value ($x + (S 136)) $y (UiPx FieldW)
        $ctl.Add_SelectedIndexChanged({ param($sender, $e) Invoke-IntraCalcChanged ([string]$sender.Name) })
    } elseif ($Kind -eq "check") {
        $ctl = New-Object System.Windows.Forms.CheckBox
        $ctl.SetBounds(($x + (S 136)), $y, (UiPx FieldW), (UiPx CheckH)); $ctl.Checked = ($Value -eq "1"); $ctl.Text = ""
        $Page.Controls.Add($ctl)
        $ctl.Add_CheckedChanged({ param($sender, $e) Invoke-IntraCalcChanged ([string]$sender.Name) })
    } else {
        $ctl = New-V8Text $Page $Value ($x + (S 136)) $y (UiPx FieldW)
        $ctl.Add_TextChanged({ param($sender, $e) Invoke-IntraCalcChanged ([string]$sender.Name) })
    }
    $ctl.Name = $Key
    $c.Fields[$Key] = $ctl; $c.Labels[$Key] = $lab
}

function Get-IntraNum {
    param([string]$Key)
    return (ConvertFrom-UserNumber $script:Intra.Calc.Fields[$Key].Text)
}
function Get-IntraNumOr { param([string]$Key, [double]$Default) $v = Get-IntraNum $Key; if ([double]::IsNaN($v)) { return $Default } return $v }

function Update-IntraCalcFieldStates {
    # only the fields that the chosen instrument uses are enabled
    $c = $script:Intra.Calc
    $type = Get-IntraComboKey $c.Fields.Instrument
    $on = @{ Leverage = ($type -eq "CFD"); Multiplier = ($type -in @("Option", "Future", "CFD")); TickSize = ($type -eq "Future"); TickValue = ($type -eq "Future"); MarginUnit = ($type -eq "Future"); Direction = ($type -ne "Option") }
    foreach ($k in $on.Keys) { $c.Fields[$k].Enabled = $on[$k]; $c.Labels[$k].Enabled = $on[$k] }
    $isOpt = ($type -eq "Option")
    $c.Labels.Entry.Text = if ($isOpt) { Get-IntraText "Prämie Einstieg" "Premium paid" } else { Tr "Einstieg" }
    $c.Labels.Stop.Text = if ($isOpt) { Get-IntraText "Prämie Stop" "Premium stop" } else { "Stop" }
    $c.Labels.Target.Text = if ($isOpt) { Get-IntraText "Prämie Ziel" "Premium target" } else { Get-IntraText "Ziel" "Target" }
}

function Set-IntraProfileItems {
    $c = $script:Intra.Calc
    $s = Get-IntraState
    $type = Get-IntraComboKey $c.Fields.Instrument
    $items = @($s.FeeProfiles | Where-Object { $_.Type -eq $type -or $_.Type -eq "Any" } | ForEach-Object { , @($_.Id, (Tr $_.Name)) })
    $sel = if ($s.ProfileByType.ContainsKey($type)) { $s.ProfileByType[$type] } else { [string]$items[0][0] }
    Set-IntraComboItems $c.Fields.Profile $items $sel
}

function Update-IntraFxRate {
    $c = $script:Intra.Calc
    $from = ([string]$c.Fields.Currency.Text).Trim().ToUpperInvariant()
    $to = Get-IntraComboKey $c.Fields.AccountCurrency
    if ($from -notmatch '^[A-Z]{3}$') { return }
    if ($from -eq $to) { $c.Fields.Fx.Text = "1"; $c.FxNote = ""; return }
    $known = ($from -eq "EUR" -or $script:FxLive.Contains($from)) -and ($to -eq "EUR" -or $script:FxLive.Contains($to))
    $c.Fields.Fx.Text = ("{0:0.######}" -f (Convert-CurrencyValue -Amount 1.0 -FromCurrency $from -ToCurrency $to))
    $c.FxNote = if ($known) { "" } else { Get-IntraText "Wechselkurs nicht aktuell geladen - bitte prüfen." "Exchange rate not loaded live - please check." }
}

function Invoke-IntraCalcChanged {
    param([string]$Key)
    if ($null -eq $script:Intra -or $null -eq $script:Intra.Calc -or $script:Intra.Calc.Filling) { return }
    $c = $script:Intra.Calc
    $s = Get-IntraState
    $c.Filling = $true
    try {
        switch ($Key) {
            "Instrument" {
                $s.Instrument = Get-IntraComboKey $c.Fields.Instrument
                Set-IntraProfileItems
                $c.Fields.Multiplier.Text = if ($s.Instrument -eq "Option") { "100" } else { "1" }
                $c.Fields.Step.Text = "1"
            }
            "Profile" { $s.ProfileByType[(Get-IntraComboKey $c.Fields.Instrument)] = Get-IntraComboKey $c.Fields.Profile }
            "Currency" { Update-IntraFxRate }
            "AccountCurrency" { $s.AccountCurrency = Get-IntraComboKey $c.Fields.AccountCurrency; Update-IntraFxRate }
            "RiskMode" { $s.RiskMode = Get-IntraComboKey $c.Fields.RiskMode }
            "Practice" { $s.Practice = [bool]$c.Fields.Practice.Checked }
            { $_ -in @("TickSize", "TickValue") } {
                $m = Get-ContractMultiplier -TickSize (Get-IntraNumOr "TickSize" 0) -TickValue (Get-IntraNumOr "TickValue" 0)
                if (-not [double]::IsNaN($m)) { $c.Fields.Multiplier.Text = ("{0:0.########}" -f $m) }
            }
        }
        foreach ($pair in @(@("RiskValue", "RiskValue"), @("AccountSize", "AccountSize"), @("MinRR", "MinRewardRisk"), @("DayLimit", "DailyLossLimit"))) {
            if ($Key -eq $pair[0]) { $s.($pair[1]) = [math]::Max(0.0, (Get-IntraNumOr $Key 0)) }
        }
        Update-IntraCalcFieldStates
    } finally { $c.Filling = $false }
    Update-IntraCalc
    Update-IntraBanner
}

function Get-IntraCalcPlan {
    $c = $script:Intra.Calc
    $s = Get-IntraState
    $type = Get-IntraComboKey $c.Fields.Instrument
    $cur = ([string]$c.Fields.Currency.Text).Trim().ToUpperInvariant()
    $maxRisk = Get-MaxRiskAmount -Mode $s.RiskMode -Value $s.RiskValue -AccountSize $s.AccountSize
    $plan = Get-PositionPlan -Type $type -Direction (Get-IntraComboKey $c.Fields.Direction) -Entry (Get-IntraNumOr "Entry" 0) -Stop (Get-IntraNum "Stop") -Target (Get-IntraNum "Target") `
        -MaxRisk $maxRisk -FxRate (Get-IntraNumOr "Fx" 0) -Foreign ($cur -ne $s.AccountCurrency) -FeeProfile (Get-IntraProfile (Get-IntraComboKey $c.Fields.Profile)) `
        -Multiplier (Get-IntraNumOr "Multiplier" 1) -Step (Get-IntraNumOr "Step" 1) -Leverage (Get-IntraNumOr "Leverage" 1) -MarginPerUnit (Get-IntraNumOr "MarginUnit" 0) -Spread ([math]::Max(0.0, (Get-IntraNumOr "Spread" 0))) -Qty (Get-IntraNumOr "Qty" 0)
    return @{ Plan = $plan; MaxRisk = $maxRisk; Type = $type; Currency = $cur }
}

function Get-IntraWarningText {
    param([string]$Code)
    switch ($Code) {
        "NoStop"             { return Get-IntraText "Kein Stop eingetragen." "No stop entered." }
        "StopSide"           { return Get-IntraText "Der Stop liegt auf der falschen Seite des Einstiegs." "The stop is on the wrong side of the entry." }
        "RiskTooHigh"        { return Get-IntraText "Das Risiko liegt über deinem Maximum." "The risk is above your maximum." }
        "TooSmall"           { return Get-IntraText "Schon die kleinste Menge überschreitet dein maximales Risiko." "Even the smallest quantity exceeds your maximum risk." }
        "LowRewardRisk"      { return Get-IntraText "Chance/Risiko (nach Kosten) liegt unter deinem Minimum." "Reward/risk (after costs) is below your minimum." }
        "MarginAboveAccount" { return Get-IntraText "Benötigtes Kapital bzw. Margin ist höher als die Kontogröße." "Required capital or margin is above the account size." }
        "DailyLimit"         { return Get-IntraText "Tagesverlustlimit erreicht." "Daily loss limit reached." }
    }
    return $Code
}

function Update-IntraCalc {
    if ($null -eq $script:Intra -or $null -eq $script:Intra.Calc) { return }
    $c = $script:Intra.Calc
    $s = Get-IntraState
    $r = Get-IntraCalcPlan
    $p = $r.Plan; $acc = $s.AccountCurrency
    $lines = New-Object System.Collections.Generic.List[string]
    $fmt = { param($label, $value) "{0,-34}{1}" -f $label, $value }
    $lines.Add((& $fmt (Get-IntraText "Maximales Risiko" "Maximum risk") $(if ($r.MaxRisk -gt 0) { "{0:N2} {1}" -f $r.MaxRisk, $acc } else { Get-IntraText "Betrag bzw. Kontogröße eintragen" "enter amount or account size" })))
    if (-not $p.Ok) {
        $lines.Add($(switch ($p.Error) { "entry" { Get-IntraText "Einstieg eintragen." "Enter the entry price." } "fx" { Get-IntraText "Wechselkurs eintragen." "Enter the exchange rate." } default { Get-IntraText "Multiplikator prüfen." "Check the multiplier." } }))
    } else {
        $lines.Add((& $fmt (Get-IntraText "Vorschlag Menge" "Suggested quantity") (Format-IntraNumber $p.SuggestedQty "0.######")))
        $lines.Add((& $fmt (Get-IntraText "Gerechnet mit Menge" "Quantity used") (Format-IntraNumber $p.Qty "0.######")))
        $lines.Add((& $fmt (Get-IntraText "Positionswert" "Position value") (Format-IntraNumber $p.PositionValue "N2" " $acc")))
        $lines.Add((& $fmt $(if ($r.Type -in @("CFD", "Future")) { "Margin" } else { Get-IntraText "Kapitaleinsatz" "Capital needed" }) (Format-IntraNumber $p.Margin "N2" " $acc")))
        $lines.Add((& $fmt (Get-IntraText "Verlust am Stop (mit Kosten)" "Loss at stop (with costs)") (Format-IntraNumber $p.RiskAmount "N2" " $acc")))
        $lines.Add((& $fmt (Get-IntraText "Gewinn am Ziel (nach Kosten)" "Gain at target (after costs)") (Format-IntraNumber $p.RewardAmount "N2" " $acc")))
        $lines.Add((& $fmt (Get-IntraText "Chance/Risiko nach Kosten" "Reward/risk after costs") (Format-IntraNumber $p.RewardRisk "0.00")))
        $lines.Add((& $fmt (Get-IntraText "Chance/Risiko ohne Kosten" "Reward/risk before costs") (Format-IntraNumber $p.GrossRewardRisk "0.00")))
        $lines.Add((& $fmt (Get-IntraText "Kosten bei Ausstieg zum Einstieg" "Costs when exiting at entry") (Format-IntraNumber $p.RoundTripCosts "N2" " $acc")))
        $lines.Add((& $fmt "Break-even" (Format-IntraNumber $p.BreakEven "0.####" " $($r.Currency)")))
    }
    $c.Result.Text = $lines -join "`r`n"
    $day = Get-JournalDayResult -Entries (Get-IntraJournal) -Date (Get-Date).ToString("yyyy-MM-dd") -Practice $s.Practice -AccountCurrency $acc
    $warn = @(Get-RuleWarnings -Plan $(if ($p.Ok) { $p } else { $null }) -MaxRisk $r.MaxRisk -MinRewardRisk $s.MinRewardRisk -AccountSize $s.AccountSize -DayResult $day -DailyLossLimit $s.DailyLossLimit | ForEach-Object { [string][char]0x26A0 + "  " + (Get-IntraWarningText $_) })
    $c.Warnings.Text = $warn -join "`r`n"
    $fp = Get-IntraProfile (Get-IntraComboKey $c.Fields.Profile)
    $info = @()
    if ($fp.Checked) { $info += (Get-IntraText "Gebühren geprüft am {0}, Quelle {1}." "Fees checked on {0}, source {1}.") -f (Format-IsoDateDe $fp.Checked), $fp.Source }
    if ($fp.Note) { $info += (Tr $fp.Note) }
    if ($c.FxNote) { $info += $c.FxNote }
    $info += Get-IntraText "Ohne Steuern, Übernachtzinsen und schlechtere Ausführung. Preise deines Brokers eintragen." "Without taxes, overnight interest and slippage. Enter your broker's prices."
    $c.Info.Text = $info -join " "
}

function Set-IntraCalcFromSymbol {
    # symbol, currency, price and exchange rate of the symbol chosen in the intraday list
    $c = $script:Intra.Calc
    $s = Get-IntraState
    if (-not $s.Active) { return }
    $slot = Get-IntraSlot $s.Active
    $c.Filling = $true
    try {
        $c.Fields.Symbol.Text = $s.Active
        if ($null -ne $slot.Chart) {
            $c.Fields.Currency.Text = $slot.Chart.Currency
            if ($slot.Chart.Price -gt 0) { $c.Fields.Entry.Text = ("{0:0.####}" -f $slot.Chart.Price) }
            $c.Fields.Stop.Text = ""; $c.Fields.Target.Text = ""; $c.Fields.Qty.Text = ""
            Update-IntraFxRate
        }
    } finally { $c.Filling = $false }
    Update-IntraCalc
}

function Set-IntraSetupTemplate {
    # sets the setup keyword and swaps the template's checklist points (the general checklist stays untouched)
    param($Template)
    $c = $script:Intra.Calc
    $cl = $c.Checklist
    foreach ($old in @($c.TemplateItems)) { $ix = $cl.Items.IndexOf($old); if ($ix -ge 0) { $cl.Items.RemoveAt($ix) } }
    $c.TemplateItems = @()
    # 20.3.1: "(keine Vorlage)" also clears the setup word the last template had set (a typed word stays)
    if ($c.TemplateName -and $c.Fields.Setup.Text -eq $c.TemplateName) { $c.Fields.Setup.Text = "" }
    $c.TemplateName = ""
    if ($null -eq $Template) { return }
    $c.Fields.Setup.Text = (Get-IntraText $Template.De $Template.En)
    $c.TemplateName = $c.Fields.Setup.Text
    $new = @(@($(if ([string]$script:Config.Language -eq "EN") { $Template.En2 } else { $Template.De2 })) | ForEach-Object { "[" + (Get-IntraText $Template.De $Template.En) + "] " + $_ })
    foreach ($it in $new) { [void]$cl.Items.Add($it) }
    $c.TemplateItems = $new
}

function Set-IntraStopFromAtr {
    # stop = entry -/+ multiple x ATR(14) of the daily bars of the symbol in the calculator
    $c = $script:Intra.Calc
    $sym = ([string]$c.Fields.Symbol.Text).Trim().ToUpperInvariant()
    $slot = if ($sym -and $script:Intra.Data.ContainsKey($sym)) { $script:Intra.Data[$sym] } else { $null }
    if ($null -eq $slot -or $null -eq $slot.Daily) { Set-TransientStatus (Get-IntraText "Für dieses Symbol sind noch keine Tageskerzen geladen (kommen stündlich)." "No daily bars loaded for this symbol yet (refreshed hourly)."); return }
    $before = if ($null -ne $slot.Levels) { [string]$slot.Levels.SessionDate } else { "" }
    $atr = Get-AtrFromDaily -Daily $slot.Daily -Period 14 -BeforeDate $before
    $entry = Get-IntraNumOr "Entry" 0
    if ($entry -le 0 -and $null -ne $slot.Chart -and $slot.Chart.Price -gt 0) { $entry = [double]$slot.Chart.Price; $c.Fields.Entry.Text = ("{0:0.####}" -f $entry) }
    $mult = Get-IntraNumOr "AtrMult" 1.5
    $stop = Get-AtrStopPrice -Direction (Get-IntraComboKey $c.Fields.Direction) -Entry $entry -Atr $atr -Multiple $mult
    if ([double]::IsNaN($stop)) { Set-TransientStatus (Get-IntraText "Stop aus ATR nicht möglich: Einstieg oder ATR fehlt." "ATR stop not possible: entry or ATR missing."); return }
    $c.Fields.Stop.Text = ("{0:0.####}" -f $stop)
    Update-IntraCalc
    Set-TransientStatus ((Get-IntraText "ATR(14) = {0:N2}, Stop = {1:N2} ({2:0.##} x ATR)" "ATR(14) = {0:N2}, stop = {1:N2} ({2:0.##} x ATR)") -f $atr, $stop, $mult)
}

function New-IntraEntryFromCalc {
    $c = $script:Intra.Calc
    $s = Get-IntraState
    $r = Get-IntraCalcPlan
    $p = $r.Plan
    $nz = { param([double]$v) if ([double]::IsNaN($v)) { $null } else { $v } }
    return (ConvertTo-JournalEntry ([PSCustomObject]@{
        Date = (Get-Date).ToString("yyyy-MM-dd"); Time = (Get-Date).ToString("HH:mm"); Symbol = $(if ($c.Fields.Symbol.Text.Trim()) { $c.Fields.Symbol.Text } else { "?" })
        Instrument = $r.Type; Direction = $p.Direction; Practice = $s.Practice; Setup = $c.Fields.Setup.Text
        Qty = $(if (-not [double]::IsNaN($p.Qty) -and $p.Qty -gt 0) { $p.Qty } else { $null }); Entry = (& $nz (Get-IntraNum "Entry")); Stop = (& $nz (Get-IntraNum "Stop")); Target = (& $nz (Get-IntraNum "Target"))
        Currency = $r.Currency; AccountCurrency = $s.AccountCurrency; Multiplier = (Get-IntraNumOr "Multiplier" 1); FxRate = (Get-IntraNumOr "Fx" 1)
        RiskAmount = $(if ($p.Ok -and -not [double]::IsNaN($p.RiskAmount)) { [math]::Round($p.RiskAmount, 2) } else { $null })
        FeeProfileId = (Get-IntraComboKey $c.Fields.Profile); Spread = ([math]::Max(0.0, (Get-IntraNumOr "Spread" 0)))
    }))
}

function Show-IntraFeeDialog {
    $s = Get-IntraState
    $dlg = New-DialogForm -Title "Gebührenprofile" -W (S 1000) -H (S 440) -Key "IntraFees"
    [void](New-V8Label $dlg (Tr "Beträge in der Währung des Instruments, Sätze in Prozent; + Order / + Stück = Zusatzkosten. Bitte mit der Preisliste deines Brokers vergleichen.") (S 12) (S 12) (S 976) -Muted)
    $g = New-V8Grid $dlg (S 12) (S 40) (S 976) (S 344) -Editable
    Add-V8Column $g "Name" "Profil" 240 -ReadOnly
    $cols = @(@("PerUnit", "je Stück"), @("Percent", "% Wert"), @("Min", "Minimum"), @("MaxPercent", "Max. %"), @("Max", "Maximum"), @("ExtraPerOrder", "+ Order"), @("ExtraPerUnit", "+ Stück"), @("FxValuePct", "FX % Wert"), @("FxResultPct", "FX % G/V"))
    foreach ($col in $cols) { Add-V8Column $g $col[0] $col[1] 70 }
    Add-V8Column $g "Checked" "Geprüft am" 112
    $fill = {
        param($grid, $profiles)
        $grid.Rows.Clear()
        foreach ($fp in $profiles) {
            if ($fp.Id -eq "manual") { continue }
            $i = $grid.Rows.Add(); $grid.Rows[$i].Tag = $fp.Id; $grid.Rows[$i].Cells["Name"].Value = (Tr $fp.Name); $grid.Rows[$i].Cells["Checked"].Value = $fp.Checked
            foreach ($n in @("PerUnit", "Percent", "Min", "MaxPercent", "Max", "ExtraPerOrder", "ExtraPerUnit", "FxValuePct", "FxResultPct")) { $grid.Rows[$i].Cells[$n].Value = ("{0:0.#####}" -f [double]$fp.$n) }
        }
    }
    & $fill $g $s.FeeProfiles
    $script:IntraFeeGrid = $g; $script:IntraFeeFill = $fill
    $reset = New-V8Button $dlg (Tr "Standardwerte") (S 12) (S 396) (S 140)
    $reset.Add_Click({ & $script:IntraFeeFill $script:IntraFeeGrid (Get-DefaultFeeProfiles) })
    $ok = New-V8Button $dlg (Tr "Speichern") (S 892) (S 396) (UiPx ButtonW) -Role Primary; $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK; $dlg.AcceptButton = $ok
    $res = $dlg.ShowDialog($script:Intra.Form)
    if ($res -eq [System.Windows.Forms.DialogResult]::OK) {
        [void]$g.EndEdit()
        foreach ($row in $g.Rows) {
            $fp = Get-IntraProfile ([string]$row.Tag)
            foreach ($n in @("PerUnit", "Percent", "Min", "MaxPercent", "Max", "ExtraPerOrder", "ExtraPerUnit", "FxValuePct", "FxResultPct")) {
                $v = ConvertFrom-UserNumber ([string]$row.Cells[$n].Value)
                if (-not [double]::IsNaN($v) -and $v -ge 0) { $fp.$n = $v }
            }
            $fp.Checked = if ([string]$row.Cells["Checked"].Value -match '^\d{4}-\d{2}-\d{2}$') { [string]$row.Cells["Checked"].Value } else { "" }
        }
        Save-IntraState
        Update-IntraCalc
    }
    $dlg.Dispose()
}

function New-IntraCalcPage {
    param($Page, [int]$W, [int]$H)
    $s = Get-IntraState
    $script:Intra.Calc = @{ Fields = @{}; Labels = @{}; Filling = $true; FxNote = "" }
    $c = $script:Intra.Calc
    $num = { param([double]$v) if ($v -gt 0) { "{0:0.####}" -f $v } else { "" } }
    # left column: the trade
    Add-IntraField $Page "Symbol" "Symbol" 0 0 $s.Active
    Add-IntraField $Page "Instrument" "Instrument" 0 1 $s.Instrument "combo" (Get-IntraTypeItems)
    Add-IntraField $Page "Direction" "Richtung" 0 2 "Long" "combo" @(@("Long", "Long"), @("Short", "Short"))
    Add-IntraField $Page "Entry" "Einstieg" 0 3
    Add-IntraField $Page "Stop" "Stop" 0 4
    Add-IntraField $Page "Target" "Ziel" 0 5
    Add-IntraField $Page "Spread" "Spread (Kurspunkte)" 0 6
    Add-IntraField $Page "Qty" "Menge (leer = auto)" 0 7
    Add-IntraField $Page "Step" "Kleinste Stückelung" 0 8 "1"
    Add-IntraField $Page "Leverage" "Hebel (CFD)" 0 9 "5"
    Add-IntraField $Page "Multiplier" "Multiplikator je Stück" 0 10 $(if ($s.Instrument -eq "Option") { "100" } else { "1" })
    Add-IntraField $Page "TickSize" "Tickgröße (Future)" 0 11
    Add-IntraField $Page "TickValue" "Tickwert (Future)" 0 12
    Add-IntraField $Page "MarginUnit" "Margin je Kontrakt" 0 13
    # middle column: money and rules
    Add-IntraField $Page "Currency" "Kurswährung" 1 0 "USD"
    Add-IntraField $Page "AccountCurrency" "Kontowährung" 1 1 $s.AccountCurrency "combo" (Get-IntraCurrencyItems)
    Add-IntraField $Page "Fx" "1 Kurswährung = Konto" 1 2 "1"
    Add-IntraField $Page "Profile" "Gebührenprofil" 1 3 "" "combo" @(, @("manual", "-"))
    Add-IntraField $Page "RiskMode" "Risiko als" 1 4 $s.RiskMode "combo" @(@("Fixed", (Get-IntraText "fester Betrag" "fixed amount")), @("Percent", (Get-IntraText "% vom Konto" "% of account")))
    Add-IntraField $Page "RiskValue" "Maximales Risiko" 1 5 (& $num $s.RiskValue)
    Add-IntraField $Page "AccountSize" "Kontogröße" 1 6 (& $num $s.AccountSize)
    Add-IntraField $Page "MinRR" "Mindest-Chance/Risiko" 1 7 (& $num $s.MinRewardRisk)
    Add-IntraField $Page "DayLimit" "Tagesverlustlimit" 1 8 (& $num $s.DailyLossLimit)
    Add-IntraField $Page "Practice" "Übung" 1 9 $(if ($s.Practice) { "1" } else { "0" }) "check"
    Add-IntraField $Page "Setup" "Setup (Schlagwort)" 1 10
    Add-IntraField $Page "AtrMult" "Stop-Abstand in ATR" 1 11 "1,5"
    $from = New-V8Button $Page (Tr "Kurs aus der Liste übernehmen") (S 304) (S (12 * 32)) (S 288)
    $from.Add_Click({ Set-IntraCalcFromSymbol })
    $atrBtn = New-V8Button $Page (Tr "Stop aus ATR setzen") (S 304) (S (13 * 32)) (S 288)
    $atrBtn.Add_Click({ Set-IntraStopFromAtr })
    $fees = New-V8Button $Page (Tr "Gebührenprofile bearbeiten ...") (S 304) (S (14 * 32)) (S 288)
    $fees.Add_Click({ Show-IntraFeeDialog })
    # right column: result, warnings, checklist
    $rx = S 608; $rw = [math]::Max((S 368), $W - $rx - (S 8))
    $res = New-V8Label $Page "" $rx 0 $rw (S 204); $res.Font = $fontMono; $c.Result = $res
    $wl = New-V8Label $Page "" $rx (S 212) $rw (S 92); $wl.ForeColor = $colRed; $wl.Font = $fontUiBold; $c.Warnings = $wl
    [void](New-V8Label $Page (Tr "Checkliste vor dem Trade:") $rx (S 308) $rw)
    $cl = New-Object System.Windows.Forms.CheckedListBox
    $cl.SetBounds($rx, (S 332), $rw, (S 140)); $cl.CheckOnClick = $true; $cl.IntegralHeight = $false; $cl.HorizontalScrollbar = $true
    $cl.BackColor = $script:Pal.Input; $cl.ForeColor = $script:Pal.Text; $cl.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    foreach ($item in $s.Checklist) { [void]$cl.Items.Add($item) }
    $Page.Controls.Add($cl); $c.Checklist = $cl
    $to = New-V8Button $Page (Tr "Ins Journal übernehmen ...") $rx (S 480) (S 220) -Role Primary
    $to.Add_Click({
        $open = $script:Intra.Calc.Checklist.Items.Count - $script:Intra.Calc.Checklist.CheckedItems.Count
        $entry = New-IntraEntryFromCalc
        $hint = if ($open -gt 0) { (Get-IntraText "{0} Punkt(e) der Checkliste sind nicht abgehakt." "{0} checklist item(s) not ticked.") -f $open } else { "" }
        if (Show-IntraEntryDialog -Entry $entry -IsNew $true -Hint $hint) {
            for ($i = 0; $i -lt $script:Intra.Calc.Checklist.Items.Count; $i++) { $script:Intra.Calc.Checklist.SetItemChecked($i, $false) }
            Set-IntraPage "Journal"
        }
    })
    # 20.1.1: setup templates add their own checklist points on top of the general ones
    $tplBtn = New-V8Button $Page (Tr "Setup-Vorlage ...") ($rx + (S 228)) (S 480) (S 200)
    $tplBtn.Add_Click({
        $cm = New-Object System.Windows.Forms.ContextMenuStrip
        $none = $cm.Items.Add((Tr "(keine Vorlage)")); $none.Tag = $null
        foreach ($t in @(Get-IntraSetupTemplates)) { $mi = $cm.Items.Add((Get-IntraText $t.De $t.En)); $mi.Tag = $t }
        $cm.Add_ItemClicked({ param($snd, $ev) Set-IntraSetupTemplate $ev.ClickedItem.Tag })
        $cm.Show([System.Windows.Forms.Control]::MousePosition)
    })
    $info = New-V8Label $Page "" 0 (S (15 * 32 + 8)) ($rx - (S 16)) (S 84) -Muted; $c.Info = $info
    Set-IntraProfileItems
    Update-IntraCalcFieldStates
    Update-IntraFxRate
    $c.Filling = $false
}

# ---- journal -------------------------------------------------------------------------
function Get-IntraJournal {
    if ($null -eq $script:IntraJournal) {
        $list = New-Object System.Collections.ArrayList
        foreach ($raw in @(Load-JsonState -Path (Get-IntraPath "intraday-journal.json") -DefaultValue @() | ForEach-Object { $_ })) {
            try { $e = ConvertTo-JournalEntry $raw; if ($null -ne $e) { [void]$list.Add($e) } } catch { Write-WidgetLog "Journal entry skipped: $($_.Exception.Message)" "WARN" }
        }
        $script:IntraJournal = $list
    }
    return @($script:IntraJournal.ToArray())
}

function Save-IntraJournal {
    Save-JsonState -Path (Get-IntraPath "intraday-journal.json") -Data @($script:IntraJournal.ToArray())
}

function Show-IntraEntryDialog {
    # returns $true when saved
    param($Entry, [bool]$IsNew = $false, [string]$Hint = "")
    [void](Get-IntraJournal)
    $r = New-StandardDialog -Title $(if ($IsNew) { Get-IntraText "Neuer Journaleintrag" "New journal entry" } else { Get-IntraText "Eintrag bearbeiten" "Edit entry" }) -Subtitle $Hint -W 640 -BodyH 410 -OkText (Tr "Speichern") -CancelText (Tr "Abbrechen") -Key "IntraEntry"
    $body = $r.Body
    $fields = @{}
    $txt = { param($v) if ($null -eq $v) { "" } elseif ($v -is [double]) { "{0:0.######}" -f $v } else { [string]$v } }
    $defs = @(
        @("Date", "Datum (JJJJ-MM-TT)", 0, 0), @("Time", "Uhrzeit Einstieg", 0, 1), @("Symbol", "Symbol", 0, 2), @("Setup", "Setup (Schlagwort)", 0, 3), @("Qty", "Menge", 0, 4), @("Entry", "Einstieg", 0, 5), @("Stop", "Stop", 0, 6), @("Target", "Ziel", 0, 7), @("Currency", "Kurswährung", 0, 8), @("Multiplier", "Multiplikator", 0, 9), @("FxRate", "Wechselkurs zum Konto", 0, 10),
        @("Exit", "Ausstieg (leer = offen)", 1, 0), @("ExitDate", "Datum Ausstieg", 1, 1), @("ExitTime", "Uhrzeit Ausstieg", 1, 2), @("RiskAmount", "Risiko (leer = berechnet)", 1, 3), @("Fees", "Kosten (leer = berechnet)", 1, 4), @("Result", "Ergebnis (leer = berechnet)", 1, 5), @("Note", "Notiz", 1, 10)
    )
    foreach ($d in $defs) {
        $x = S ($d[2] * 312); $y = S ($d[3] * [int]$script:UiRules.RowStep)   # 20.2: two form columns after the UI rules
        $caption = if ($d[0] -eq "Target") { Get-IntraText "Ziel" "Target" } else { Tr $d[1] }
        [void](New-V8Label $body $caption $x ($y + (S 2)) (S 152))
        $value = & $txt $Entry.($d[0])
        if ($d[0] -eq "RiskAmount" -and -not ($Entry.RiskManual -or $IsNew)) { $value = "" }
        if (($d[0] -eq "Fees" -or $d[0] -eq "Result") -and -not $Entry.ResultManual) { $value = "" }
        $fields[$d[0]] = New-V8Text $body $value ($x + (S 160)) $y (S 136)
    }
    [void](New-V8Label $body "Instrument" (S 312) ((S 192) + (S 2)) (S 152))
    $fields.Instrument = New-IntraCombo $body (Get-IntraTypeItems) $Entry.Instrument (S 472) (S 192) (S 136)
    [void](New-V8Label $body (Tr "Richtung") (S 312) ((S 224) + (S 2)) (S 152))
    $fields.Direction = New-IntraCombo $body @(@("Long", "Long"), @("Short", "Short")) $Entry.Direction (S 472) (S 224) (S 136)
    [void](New-V8Label $body (Tr "Gebührenprofil") (S 312) ((S 256) + (S 2)) (S 152))
    $fields.Profile = New-IntraCombo $body @((Get-IntraState).FeeProfiles | ForEach-Object { , @($_.Id, (Tr $_.Name)) }) $Entry.FeeProfileId (S 472) (S 256) (S 136)
    $fields.Profile.DropDownWidth = S 260
    $pr = New-Object System.Windows.Forms.CheckBox
    $pr.SetBounds((S 472), (S 288), (S 136), (UiPx CheckH)); $pr.Text = Tr "Übungs-Trade"; $pr.Checked = [bool]$Entry.Practice
    $body.Controls.Add($pr); $fields.Practice = $pr
    $script:IntraDlg = @{ Fields = $fields; Entry = $Entry }
    $r.Dlg.Tag.Validate = {
        $f = $script:IntraDlg.Fields
        if ($f.Date.Text -notmatch '^\d{4}-\d{2}-\d{2}$') { return (Get-IntraText "Datum als JJJJ-MM-TT eintragen." "Enter the date as YYYY-MM-DD.") }
        if ($f.ExitDate.Text -and $f.ExitDate.Text -notmatch '^\d{4}-\d{2}-\d{2}$') { return (Get-IntraText "Datum Ausstieg als JJJJ-MM-TT eintragen." "Enter the exit date as YYYY-MM-DD.") }
        if (-not $f.Symbol.Text.Trim()) { return (Get-IntraText "Symbol fehlt." "Symbol missing.") }
        foreach ($k in "Qty", "Entry", "Stop", "Target", "Multiplier", "FxRate", "Exit", "RiskAmount", "Fees", "Result") {
            if ($f[$k].Text.Trim() -and [double]::IsNaN((ConvertFrom-UserNumber $f[$k].Text))) { return ((Get-IntraText "Keine Zahl: {0}" "Not a number: {0}") -f $f[$k].Text) }
        }
        return ""
    }
    $ok = ($r.Dlg.ShowDialog($script:Intra.Form) -eq [System.Windows.Forms.DialogResult]::OK)
    if ($ok) {
        $f = $script:IntraDlg.Fields
        $n = { param($k) $v = ConvertFrom-UserNumber $f[$k].Text; if ([double]::IsNaN($v)) { $null } else { $v } }
        $raw = [PSCustomObject]@{
            Id = $Entry.Id; Date = $f.Date.Text; Time = $f.Time.Text; ExitDate = $f.ExitDate.Text; ExitTime = $f.ExitTime.Text; Symbol = $f.Symbol.Text; Setup = $f.Setup.Text; Note = $f.Note.Text
            Instrument = (Get-IntraComboKey $f.Instrument); Direction = (Get-IntraComboKey $f.Direction); Practice = [bool]$f.Practice.Checked; FeeProfileId = (Get-IntraComboKey $f.Profile)
            Qty = (& $n "Qty"); Entry = (& $n "Entry"); Stop = (& $n "Stop"); Target = (& $n "Target"); Exit = (& $n "Exit"); Multiplier = (& $n "Multiplier"); FxRate = (& $n "FxRate")
            Currency = $f.Currency.Text.Trim().ToUpperInvariant(); AccountCurrency = $Entry.AccountCurrency; Spread = $Entry.Spread
            RiskAmount = (& $n "RiskAmount"); Fees = (& $n "Fees"); Result = (& $n "Result")
            RiskManual = [bool]$f.RiskAmount.Text.Trim(); ResultManual = [bool]$f.Result.Text.Trim()
        }
        # a risk planned in the calculator stays as long as the field is unchanged
        if ($IsNew -and $null -ne $Entry.RiskAmount -and $null -ne $raw.RiskAmount -and [math]::Abs($raw.RiskAmount - $Entry.RiskAmount) -lt 0.000001) { $raw.RiskManual = $true }
        $new = Complete-JournalEntry -Entry (ConvertTo-JournalEntry $raw) -FeeProfile (Get-IntraProfile $raw.FeeProfileId)
        if ($new.ResultManual -and -not $new.ExitDate) { $new.ExitDate = $new.Date }
        $idx = -1
        for ($i = 0; $i -lt $script:IntraJournal.Count; $i++) { if ($script:IntraJournal[$i].Id -eq $new.Id) { $idx = $i } }
        if ($idx -ge 0) { $script:IntraJournal[$idx] = $new } else { [void]$script:IntraJournal.Add($new) }
        Save-IntraJournal
        if ($null -ne $script:Intra.Journal) { Update-IntraJournalView }
        Update-IntraBanner
    }
    $r.Dlg.Dispose()
    return $ok
}

function Get-IntraSelectedEntry {
    $g = $script:Intra.Journal.Grid
    if ($g.SelectedRows.Count -eq 0) { return $null }
    $id = [string]$g.SelectedRows[0].Tag
    return (@(Get-IntraJournal | Where-Object { $_.Id -eq $id }) | Select-Object -First 1)
}

function Edit-IntraSelectedEntry {
    $e = Get-IntraSelectedEntry
    if ($null -eq $e) { return }
    # "close the trade": the exit starts with today and now
    if ($null -eq $e.Exit -and $null -eq $e.Result) {
        $e = ConvertTo-JournalEntry $e
        $e.ExitDate = (Get-Date).ToString("yyyy-MM-dd"); $e.ExitTime = (Get-Date).ToString("HH:mm")
    }
    [void](Show-IntraEntryDialog -Entry $e)
}

function Remove-IntraSelectedEntry {
    $e = Get-IntraSelectedEntry
    if ($null -eq $e) { return }
    if (-not (Confirm-Action ((Get-IntraText "Journaleintrag {0} vom {1} löschen?" "Delete the journal entry {0} of {1}?") -f $e.Symbol, (Format-IsoDateDe $e.Date)))) { return }
    for ($i = $script:IntraJournal.Count - 1; $i -ge 0; $i--) { if ($script:IntraJournal[$i].Id -eq $e.Id) { $script:IntraJournal.RemoveAt($i) } }
    Save-IntraJournal
    Update-IntraJournalView
    Update-IntraBanner
}

function Write-IntraCurve {
    param($G, [int]$W, [int]$H)
    $p = $script:Pal
    $G.Clear($p.Card)
    $j = $script:Intra.Journal
    if ($null -eq $j -or $null -eq $j.Stats -or $j.Stats.Curve.Count -eq 0) { Write-OvText $G (Get-IntraText "Noch keine abgeschlossenen Trades" "No closed trades yet") $fontUi $p.Muted 0 0 $W $H "Center"; return }
    $G.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $vals = @(0.0) + @($j.Stats.Curve)
    $lo = [double]($vals | Measure-Object -Minimum).Minimum; $hi = [double]($vals | Measure-Object -Maximum).Maximum
    if ($hi - $lo -lt 1) { $hi += 1; $lo -= 1 }
    $L = S 10; $R = $W - (S 74); $top = S 28; $bottom = $H - (S 10)
    $toY = { param([double]$v) [float]($bottom - ($bottom - $top) * (($v - $lo) / ($hi - $lo))) }
    $zero = & $toY 0
    $zp = New-Object System.Drawing.Pen($p.Muted, 1); $zp.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dot
    $G.DrawLine($zp, [float]$L, $zero, [float]$R, $zero); $zp.Dispose()
    foreach ($v in @($hi, $lo, 0.0)) { Write-OvText $G ("{0:N0}" -f $v) $fontUi $p.Muted ($R + (S 6)) ([int](& $toY $v) - (S 9)) (S 66) (S 18) }
    $pts = New-Object System.Drawing.PointF[] $vals.Count
    for ($i = 0; $i -lt $vals.Count; $i++) { $pts[$i] = New-Object System.Drawing.PointF([float]($L + ($R - $L) * $i / [double]($vals.Count - 1)), (& $toY $vals[$i])) }
    $col = if ($vals[$vals.Count - 1] -ge 0) { $colGreen } else { $colRed }
    $pen = New-Object System.Drawing.Pen($col, [single](S 2)); $G.DrawLines($pen, $pts); $pen.Dispose()
    Write-OvText $G (Get-IntraText "Aufsummiertes Ergebnis je abgeschlossenem Trade" "Summed result per closed trade") $fontUiBold $p.Text $L (S 5) ($W - 2 * $L) (S 20)
}

function Update-IntraJournalView {
    if ($null -eq $script:Intra -or $null -eq $script:Intra.Journal) { return }
    $j = $script:Intra.Journal
    $s = Get-IntraState
    $practice = ((Get-IntraComboKey $j.Mode) -eq "P")
    $acc = $s.AccountCurrency
    $all = @(Get-IntraJournal)
    $st = Get-JournalStats -Entries $all -Practice $practice -AccountCurrency $acc
    $j.Stats = $st
    $g = $j.Grid
    $g.Rows.Clear()
    $types = @{}; foreach ($t in Get-IntraTypeItems) { $types[$t[0]] = $t[1] }
    foreach ($e in @($all | Where-Object { [bool]$_.Practice -eq $practice } | Sort-Object Date, Time -Descending)) {
        $i = $g.Rows.Add(); $row = $g.Rows[$i]; $row.Tag = $e.Id
        $row.Cells["Date"].Value = "{0} {1}" -f (Format-IsoDateDe $e.Date), $e.Time
        $row.Cells["Symbol"].Value = $e.Symbol
        $row.Cells["Type"].Value = "{0} {1}" -f $types[$e.Instrument], $e.Direction
        $row.Cells["Setup"].Value = $e.Setup
        foreach ($k in "Qty", "Entry", "Stop", "Exit") { $row.Cells[$k].Value = if ($null -eq $e.$k) { "-" } else { "{0:0.####}" -f $e.$k } }
        $row.Cells["Result"].Value = if ($null -eq $e.Result) { Get-IntraText "offen" "open" } else { "{0:+0.00;-0.00;0.00} {1}" -f $e.Result, $e.AccountCurrency }
        if ($null -ne $e.Result) { $row.Cells["Result"].Style.ForeColor = if ($e.Result -gt 0) { $colGreen } elseif ($e.Result -lt 0) { $colRed } else { $script:Pal.Text } }
        $rm = Get-RMultiple $e
        $row.Cells["R"].Value = Format-IntraNumber $rm "+0.00;-0.00;0.00" " R"
    }
    $o = $st.Overall
    $summary = (Get-IntraText "Abgeschlossen: {0}   Trefferquote: {1}   Ergebnis: {2:N2} {3}   Ø R: {4} (aus {5})   Größter Drawdown: {6:N2}   Offen: {7}" "Closed: {0}   Win rate: {1}   Result: {2:N2} {3}   Avg R: {4} (from {5})   Max drawdown: {6:N2}   Open: {7}") -f $o.Count,
        (Format-IntraNumber $o.WinRate "0" " %"), $o.Total, $acc, (Format-IntraNumber $o.AvgR "+0.00;-0.00;0.00"), $o.RCount, $st.MaxDrawdown, $st.Open
    if ($st.OtherCurrency -gt 0) { $summary += "   " + ((Get-IntraText "{0} Trade(s) in anderer Kontowährung nicht mitgezählt." "{0} trade(s) in another account currency not counted.") -f $st.OtherCurrency) }
    $j.Summary.Text = $summary
    foreach ($pair in @(@($j.BySetup, $st.BySetup), @($j.ByHour, $st.ByHour))) {
        $pair[0].Rows.Clear()
        foreach ($grp in @($pair[1])) {
            [void]$pair[0].Rows.Add($grp.Name, $grp.Count, (Format-IntraNumber $grp.WinRate "0" " %"), ("{0:N2}" -f $grp.Total), (Format-IntraNumber $grp.AvgR "+0.00;-0.00;0.00"))
        }
        $pair[0].ClearSelection()
    }
    $j.Curve.Invalidate()
}

# ---- CSV import (Trading 212 CFD, IBKR Flex) ----------------------------------------
function Get-IntraImportHint {
    param($Item, [string]$State)
    $t = @()
    if ($State -eq "imported") { $t += Get-IntraText "schon importiert" "already imported" }
    if ($State -eq "similar") { $t += Get-IntraText "ähnlicher Eintrag von Hand vorhanden" "similar typed entry exists" }
    foreach ($w in @($Item.Warnings)) {
        switch ($w) {
            "ResultMismatch" { $t += Get-IntraText "Ergebnis passt nicht zu den Kursen - bitte prüfen" "result does not match the prices - please check" }
            "NoOpening" { $t += Get-IntraText "Eröffnung nicht in der Datei" "opening not in the file" }
            "CommissionCurrency" { $t += Get-IntraText "Gebühr in anderer Währung - Kosten ungenau" "fee in another currency - costs inexact" }
        }
    }
    return ($t -join "; ")
}

function Update-IntraImportPreview {
    $im = $script:IntraImport
    $res = ConvertFrom-JournalCsv -Text $im.Text -BaseCurrency (Get-IntraComboKey $im.Base) -IbkrZone (Get-IntraComboKey $im.Zone)
    $im.Result = $res
    $g = $im.Grid
    $g.Rows.Clear()
    $existing = @(Get-IntraJournal)
    foreach ($item in @($res.Items | Sort-Object { $_.Entry.ExitDate }, { $_.Entry.ExitTime })) {
        $e = $item.Entry
        $state = Get-JournalImportState -Entry $e -Existing $existing
        $i = $g.Rows.Add(); $row = $g.Rows[$i]; $row.Tag = $e
        $row.Cells["Use"].Value = ($state -eq "new")
        if ($state -eq "imported") { $row.Cells["Use"].ReadOnly = $true }
        $row.Cells["Date"].Value = ("{0} {1}" -f (Format-IsoDateDe $e.ExitDate), $e.ExitTime)
        $row.Cells["Symbol"].Value = $e.Symbol
        $row.Cells["Type"].Value = ("{0} {1}" -f $e.Instrument, $e.Direction)
        foreach ($k in "Qty", "Entry", "Exit") { $row.Cells[$k].Value = if ($null -eq $e.$k) { "-" } else { "{0:0.####}" -f $e.$k } }
        $row.Cells["Result"].Value = ("{0:+0.00;-0.00;0.00} {1}" -f $e.Result, $e.AccountCurrency)
        $row.Cells["Hint"].Value = Get-IntraImportHint $item $state
    }
    $lines = @((Get-IntraText "{0}: {1} abgeschlossene Trades gefunden. Sie werden als echte Trades gespeichert." "{0}: {1} closed trades found. They are saved as real trades.") -f $(if ($res.Kind -eq "T212") { "Trading 212 CFD" } else { "IBKR" }), @($res.Items).Count)
    if (@($res.Open).Count) { $lines += (Get-IntraText "Noch offen (nicht importiert): {0}" "Still open (not imported): {0}") -f (@($res.Open | Select-Object -Unique) -join ", ") }
    if ($res.CashRows -or $res.OtherRows -or $res.CancelledRows) { $lines += (Get-IntraText "Ignoriert: {0} Währungstausch, {1} storniert, {2} sonstige Zeilen." "Ignored: {0} currency conversion, {1} cancelled, {2} other rows.") -f $res.CashRows, $res.CancelledRows, $res.OtherRows }
    if ($res.BaseMismatch) { $lines += Get-IntraText "ACHTUNG: Die gewählte Basiswährung passt nicht zu den Wechselkursen in der Datei." "WARNING: the chosen base currency does not fit the exchange rates in the file." }
    $acc = (Get-IntraState).AccountCurrency
    if (@($res.Items | Where-Object { $_.Entry.AccountCurrency -ne $acc }).Count) { $lines += (Get-IntraText "Hinweis: Die Statistik zählt nur die Kontowährung aus dem Risikorechner (jetzt {0})." "Note: the statistics only count the account currency set in the calculator (now {0}).") -f $acc }
    $im.Summary.Text = $lines -join "`r`n"
}

function Add-IntraImportedEntries {
    param([array]$Entries)
    [void](Get-IntraJournal)
    $n = 0
    foreach ($e in @($Entries)) {
        if ((Get-JournalImportState -Entry $e -Existing @($script:IntraJournal.ToArray())) -eq "imported") { continue }
        [void]$script:IntraJournal.Add($e); $n++
    }
    if ($n) { Save-IntraJournal }
    return $n
}

function Show-IntraImportDialog {
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "CSV (*.csv)|*.csv"
    $path = ""
    if ($ofd.ShowDialog($script:Intra.Form) -eq [System.Windows.Forms.DialogResult]::OK) { $path = $ofd.FileName }
    $ofd.Dispose()
    if (-not $path) { return }
    $title = Get-IntraText "CSV importieren" "Import CSV"
    try {
        if ((Get-Item -LiteralPath $path).Length -gt 5MB) { throw (Tr "Die Datei ist zu groß.") }
        $text = [System.IO.File]::ReadAllText($path)
        $probe = ConvertFrom-JournalCsv -Text $text
    } catch { Show-InfoBox ((Tr "Datei nicht lesbar:") + " " + $_.Exception.Message) $title; return }
    if ($probe.Error) { Show-InfoBox (Get-IntraText "Datei nicht erkannt. Erwartet wird der CFD-Export von Trading 212 oder eine IBKR Activity Flex Query (Trades, Executions, CSV, Datum yyyyMMdd)." "File not recognised. Expected the Trading 212 CFD export or an IBKR Activity Flex Query (Trades, Executions, CSV, date yyyyMMdd).") $title; return }
    $r = New-StandardDialog -Title $title -Subtitle ([System.IO.Path]::GetFileName($path)) -W 980 -BodyH 440 -OkText (Get-IntraText "Importieren" "Import") -CancelText (Tr "Abbrechen") -Key "IntraImport"
    $body = $r.Body
    $isIb = ($probe.Kind -eq "IBKR")
    $l1 = New-V8Label $body (Get-IntraText "IBKR-Basiswährung" "IBKR base currency") 0 (S 2) (S 128)
    $base = New-IntraCombo $body (Get-IntraCurrencyItems) "EUR" (S 136) 0 (S 92)
    $l2 = New-V8Label $body (Get-IntraText "Zeiten in der Datei" "Times in the file") (S 244) (S 2) (S 128)
    $zone = New-IntraCombo $body @(@("NewYork", (Get-IntraText "US-Ostküste (New York)" "US Eastern (New York)")), @("Utc", "UTC"), @("Local", (Get-IntraText "wie dieser PC" "same as this PC"))) "NewYork" (S 380) 0 (S 220)
    foreach ($ctl in $l1, $base, $l2, $zone) { $ctl.Visible = $isIb }
    $top = if ($isIb) { S 32 } else { 0 }
    $g = New-V8Grid $body 0 $top (S 948) ((S 348) - $top) -Editable
    Add-V8Column $g "Use" "OK" 35 "check"
    foreach ($col in @(@("Date", "Datum Ausstieg", 105), @("Symbol", "Symbol", 60), @("Type", "Art", 90), @("Qty", "Menge", 60), @("Entry", "Einstieg", 65), @("Exit", "Ausstieg", 65), @("Result", "Ergebnis", 90), @("Hint", (Get-IntraText "Hinweis" "Note"), 220))) { Add-V8Column $g $col[0] $col[1] $col[2] -ReadOnly }
    $sum = New-V8Label $body "" 0 (S 356) (S 948) (S 80)
    $script:IntraImport = @{ Text = $text; Base = $base; Zone = $zone; Grid = $g; Summary = $sum; Result = $null }
    $base.Add_SelectedIndexChanged({ Update-IntraImportPreview })
    $zone.Add_SelectedIndexChanged({ Update-IntraImportPreview })
    Update-IntraImportPreview
    if ($r.Dlg.ShowDialog($script:Intra.Form) -eq [System.Windows.Forms.DialogResult]::OK) {
        [void]$g.EndEdit()
        $chosen = @(foreach ($row in $g.Rows) { if ([bool]$row.Cells["Use"].Value) { $row.Tag } })
        if ($chosen.Count) {
            [void](Backup-DataFiles -Reason "vor_journal_import")
            $n = Add-IntraImportedEntries -Entries $chosen
            Set-IntraComboItems $script:Intra.Journal.Mode @(@("P", (Get-IntraText "Übungs-Trades" "Practice trades")), @("R", (Get-IntraText "Echte Trades" "Real trades"))) "R"
            Update-IntraJournalView
            Update-IntraBanner
            Show-InfoBox ((Get-IntraText "{0} Trade(s) importiert." "{0} trade(s) imported.") -f $n) $title
        }
    }
    $script:IntraImport = $null
    $r.Dlg.Dispose()
}

function New-IntraJournalPage {
    param($Page, [int]$W, [int]$H)
    $script:Intra.Journal = $null
    $s = Get-IntraState
    $j = @{ Stats = $null }
    # 20.2: tool row after the UI rules (8 px gaps, inputs centred on the buttons)
    $tx = Get-UiRowPositions -X 0 -Widths @((S 160), (S 140), (S 192), (S 100), (S 160), (S 140)) -Gap (UiPx Gap)
    $mode = New-IntraCombo $Page @(@("P", (Get-IntraText "Übungs-Trades" "Practice trades")), @("R", (Get-IntraText "Echte Trades" "Real trades"))) $(if ($s.Practice) { "P" } else { "R" }) $tx[0] (S 2) (S 160)
    $mode.Add_SelectedIndexChanged({ Update-IntraJournalView })
    $j.Mode = $mode
    $new = New-V8Button $Page (Tr "Neuer Eintrag ...") $tx[1] 0 (S 140) -Role Primary
    $new.Add_Click({
        $s = Get-IntraState
        $e = ConvertTo-JournalEntry ([PSCustomObject]@{ Date = (Get-Date).ToString("yyyy-MM-dd"); Time = (Get-Date).ToString("HH:mm"); Symbol = $(if ($s.Active) { $s.Active } else { "?" }); Practice = ((Get-IntraComboKey $script:Intra.Journal.Mode) -eq "P"); AccountCurrency = $s.AccountCurrency; Instrument = $s.Instrument; Currency = $s.AccountCurrency })
        [void](Show-IntraEntryDialog -Entry $e -IsNew $true)
    })
    $edit = New-V8Button $Page (Tr "Bearbeiten / schließen ...") $tx[2] 0 (S 192); $edit.Add_Click({ Edit-IntraSelectedEntry })
    $del = New-V8Button $Page (Tr "Löschen") $tx[3] 0 (S 100); $del.Add_Click({ Remove-IntraSelectedEntry })
    $imp = New-V8Button $Page (Get-IntraText "CSV importieren ..." "Import CSV ...") $tx[4] 0 (S 160); $imp.Add_Click({ Show-IntraImportDialog })
    $rev = New-V8Button $Page (Tr "Auswertung ...") $tx[5] 0 (S 140); $rev.Add_Click({ Show-IntraReviewDialog })
    $topH = [int](($H - (S 64)) * 0.5)
    $g = New-V8Grid $Page 0 (S 36) $W $topH
    $g.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left, Right"
    foreach ($col in @(@("Date", "Datum", 110), @("Symbol", "Symbol", 70), @("Type", "Art", 100), @("Setup", "Setup", 90), @("Qty", "Menge", 55), @("Entry", "Einstieg", 65), @("Stop", "Stop", 65), @("Exit", "Ausstieg", 65), @("Result", "Ergebnis", 100), @("R", "R", 55))) { Add-V8Column $g $col[0] $col[1] $col[2] }
    $g.Add_CellDoubleClick({ param($sender, $e) if ($e.RowIndex -ge 0) { Edit-IntraSelectedEntry } })
    $j.Grid = $g
    $sum = New-V8Label $Page "" 0 ((S 40) + $topH) $W (UiPx LabelH); $sum.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left, Right"; $sum.Font = $fontUiBold; $j.Summary = $sum
    $y = (S 64) + $topH; $bh = $H - $y
    $half = [int](($bh - (UiPx Gap)) / 2)
    $k = 0
    foreach ($def in @(@("BySetup", "Setup"), @("ByHour", "Stunde"))) {
        $sg = New-V8Grid $Page 0 ($y + $k * ($half + (UiPx Gap))) (S 460) $half
        $sg.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left"
        Add-V8Column $sg "G" $def[1] 100; Add-V8Column $sg "N" "Trades" 55; Add-V8Column $sg "W" "Trefferquote" 80; Add-V8Column $sg "T" "Ergebnis" 80; Add-V8Column $sg "AR" "Ø R" 55
        $j[$def[0]] = $sg; $k++
    }
    $pn = New-Object System.Windows.Forms.Panel
    $pn.SetBounds((S 468), $y, ($W - (S 468)), $bh); $pn.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Bottom, Left, Right"
    Enable-DoubleBuffering -Control $pn
    $pn.Add_Paint({ param($sender, $e) try { Write-IntraCurve -G $e.Graphics -W $sender.ClientSize.Width -H $sender.ClientSize.Height } catch { Write-WidgetLog "Intraday curve: $($_.Exception.Message)" "WARN" } })
    $pn.Add_Resize({ param($sender, $e) $sender.Invalidate() })
    $Page.Controls.Add($pn); $j.Curve = $pn
    $script:Intra.Journal = $j
}

# ---- learning help ------------------------------------------------------------------
function New-IntraLearnPage {
    param($Page, [int]$W, [int]$H)
    $g = New-V8Grid $Page 0 0 ($W - (S 392)) $H
    $g.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Bottom, Left, Right"
    Add-V8Column $g "Term" "Begriff" 70; Add-V8Column $g "Text" "Erklärung" 300
    $g.Columns["Text"].DefaultCellStyle.WrapMode = [System.Windows.Forms.DataGridViewTriState]::True
    $script:Intra.LearnGrid = $g
    $g.AutoSizeRowsMode = [System.Windows.Forms.DataGridViewAutoSizeRowsMode]::AllCells
    foreach ($x in Get-IntradayGlossary) { [void]$g.Rows.Add($x.Term, (Get-IntraText $x.De $x.En)) }
    $lab = New-V8Label $Page (Tr "Checkliste (ein Punkt je Zeile):") ($W - (S 384)) 0 (S 384)
    $lab.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Right"
    $tb = New-V8Text $Page ((Get-IntraState).Checklist -join "`r`n") ($W - (S 384)) (S 24) (S 384)
    $tb.Multiline = $true; $tb.AcceptsReturn = $true; $tb.ScrollBars = "Vertical"; $tb.Height = S 260; $tb.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Right"
    $script:Intra.ChecklistBox = $tb
    $save = New-V8Button $Page (Tr "Checkliste speichern") ($W - (S 384)) (S 292) (S 180) -Role Primary; $save.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Right"
    $save.Add_Click({
        $s = Get-IntraState
        $s.Checklist = @($script:Intra.ChecklistBox.Lines | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        Save-IntraState
        $script:Intra.Calc.Checklist.Items.Clear()
        foreach ($item in $s.Checklist) { [void]$script:Intra.Calc.Checklist.Items.Add($item) }
    })
}

foreach ($pair in @(
    @('Richtung', 'Direction'), @('Einstieg', 'Entry'), @('Ziel', 'Target'), @('Spread (Kurspunkte)', 'Spread (price units)'), @('Menge (leer = auto)', 'Quantity (empty = auto)'), @('Kleinste Stückelung', 'Smallest step'), @('Hebel (CFD)', 'Leverage (CFD)'),
    @('Multiplikator je Stück', 'Multiplier per unit'), @('Tickgröße (Future)', 'Tick size (future)'), @('Tickwert (Future)', 'Tick value (future)'), @('Margin je Kontrakt', 'Margin per contract'), @('Kurswährung', 'Price currency'), @('Kontowährung', 'Account currency'), @('1 Kurswährung = Konto', '1 price cur. = account'),
    @('Gebührenprofil', 'Fee profile'), @('Risiko als', 'Risk as'), @('Maximales Risiko', 'Maximum risk'), @('Kontogröße', 'Account size'), @('Mindest-Chance/Risiko', 'Minimum reward/risk'), @('Tagesverlustlimit', 'Daily loss limit'), @('Übung', 'Practice'), @('Setup (Schlagwort)', 'Setup (tag)'),
    @('Kurs aus der Liste übernehmen', 'Take price from the list'), @('Gebührenprofile bearbeiten ...', 'Edit fee profiles ...'), @('Checkliste vor dem Trade:', 'Pre-trade checklist:'), @('Ins Journal übernehmen ...', 'Add to journal ...'), @('Gebührenprofile', 'Fee profiles'),
    @('Beträge in der Währung des Instruments, Sätze in Prozent; + Order / + Stück = Zusatzkosten. Bitte mit der Preisliste deines Brokers vergleichen.', 'Amounts in the currency of the instrument, rates in percent; + per order / + per unit = extra costs. Please compare with your broker''s price list.'), @('Profil', 'Profile'), @('je Stück', 'per unit'), @('% Wert', '% of value'), @('Max. %', 'Max. %'), @('Maximum', 'Maximum'), @('+ Order', '+ per order'), @('+ Stück', '+ per unit'), @('FX % Wert', 'FX % of value'), @('FX % G/V', 'FX % of P/L'), @('Geprüft am', 'Checked on'), @('Standardwerte', 'Defaults'),
    @('Datum (JJJJ-MM-TT)', 'Date (YYYY-MM-DD)'), @('Uhrzeit Einstieg', 'Entry time'), @('Menge', 'Quantity'), @('Multiplikator', 'Multiplier'), @('Wechselkurs zum Konto', 'Rate to account'), @('Ausstieg (leer = offen)', 'Exit (empty = open)'), @('Datum Ausstieg', 'Exit date'), @('Uhrzeit Ausstieg', 'Exit time'), @('Risiko (leer = berechnet)', 'Risk (empty = calculated)'), @('Kosten (leer = berechnet)', 'Costs (empty = calculated)'), @('Ergebnis (leer = berechnet)', 'Result (empty = calculated)'), @('Übungs-Trade', 'Practice trade'),
    @('Spread und Übernachtzinsen kommen dazu (laut App je Produkt).', 'Spread and overnight interest are extra (per product, see the app).'),
    @('Britische IBKR-Seite; Spread, Finanzierung und Währungstausch nicht enthalten.', 'UK IBKR page; spread, financing and currency conversion not included.'),
    @('Steuern und Börsenabgaben je Markt nicht enthalten.', 'Taxes and exchange charges per market not included.'),
    @('Währungstausch nicht enthalten.', 'Currency conversion not included.'),
    @('Börsen-, Clearing- und Abgaben kommen dazu (Felder ''Zusatz'').', 'Exchange, clearing and regulatory fees are extra (fields ''+ per order'' / ''+ per unit'').'),
    @('Börsen- und Clearingentgelte kommen dazu (Felder ''Zusatz'').', 'Exchange and clearing fees are extra (fields ''+ per order'' / ''+ per unit'').'),
    @('Obergrenze je Kontrakt; Abgaben können dazukommen.', 'Upper rate per contract; regulatory fees may be extra.'),
    @('Obergrenze je Kontrakt; Börsengebühren kommen dazu (Felder ''Zusatz'').', 'Upper rate per contract; exchange fees are extra (fields ''+ per order'' / ''+ per unit'').'),
    @('IBKR CFD US-Aktien', 'IBKR CFD US shares'),
    @('IBKR CFD Europa (EUR)', 'IBKR CFD Europe (EUR)'),
    @('Trading 212 Invest (Aktien/ETFs)', 'Trading 212 Invest (stocks/ETFs)'),
    @('IBKR US-Aktien Fixed', 'IBKR US stocks fixed'),
    @('IBKR US-Aktien Tiered (erste Stufe)', 'IBKR US stocks tiered (first tier)'),
    @('IBKR DE/AT-Aktien Fixed (SmartRouting)', 'IBKR DE/AT stocks fixed (SmartRouting)'),
    @('IBKR DE/AT-Aktien Tiered (erste Stufe)', 'IBKR DE/AT stocks tiered (first tier)'),
    @('IBKR US-Optionen Fixed', 'IBKR US options fixed'),
    @('IBKR US-Futures Fixed', 'IBKR US futures fixed'),
    @('Ohne Gebühren / selbst eingetragen', 'No fees / typed by hand'),
    @('Ich habe einen Stop und weiß, warum er dort liegt.', 'I have a stop and know why it is there.'),
    @('Das Risiko liegt innerhalb meines Maximums.', 'The risk is within my maximum.'),
    @('Chance/Risiko passt zu meiner Regel.', 'Reward/risk fits my rule.'),
    @('Ich habe Spread und Gebühren angesehen.', 'I have looked at spread and fees.'),
    @('Ich kenne Termine, die heute den Kurs bewegen können.', 'I know which events can move the price today.'),
    @('Mein Tagesverlustlimit ist nicht erreicht.', 'My daily loss limit is not reached.'),
    @('Ich handle nach Plan, nicht um Verluste zurückzuholen.', 'I trade my plan, not to win back losses.'),
    @('Neuer Eintrag ...', 'New entry ...'), @('Bearbeiten / schließen ...', 'Edit / close ...'), @('Art', 'Type'), @('Ausstieg', 'Exit'), @('Stunde', 'Hour'), @('Trefferquote', 'Win rate'), @('Begriff', 'Term'), @('Erklärung', 'Explanation'), @('Checkliste (ein Punkt je Zeile):', 'Checklist (one item per line):'), @('Checkliste speichern', 'Save checklist')
)) { if (-not $script:EnText.ContainsKey($pair[0])) { $script:EnText[$pair[0]] = $pair[1] } }

# ---- v19.0: review window (rule breaks, week, more splits) ---------------------------------
function Get-IntraReviewText {
    param([string]$Date = "")
    $s = Get-IntraState
    $practice = if ($null -ne $script:Intra -and $null -ne $script:Intra.Journal) { ((Get-IntraComboKey $script:Intra.Journal.Mode) -eq "P") } else { [bool]$s.Practice }
    $acc = $s.AccountCurrency
    if (-not $Date) { $Date = (Get-Date).ToString("yyyy-MM-dd") }
    $all = @(Get-IntraJournal)
    $mode = if ($practice) { Get-IntraText "Übung" "practice" } else { Get-IntraText "echt" "real" }
    $t = New-Object System.Collections.Generic.List[string]
    $w = Get-JournalWeek -Entries $all -Date $Date -Practice $practice -AccountCurrency $acc
    $t.Add(("{0} ({1})  {2} - {3}" -f (Get-IntraText "WOCHENRÜCKBLICK" "WEEK REVIEW"), $mode, (Format-IsoDateDe $w.From), (Format-IsoDateDe $w.To)))
    $g = $w.Group
    if ($g.Count -eq 0) { $t.Add((Get-IntraText "Keine abgeschlossenen Trades in dieser Woche." "No closed trades this week.")) }
    else {
        $t.Add(((Get-IntraText "Trades: {0}   Trefferquote: {1}   Ergebnis: {2:N2} {3}   Ø R: {4}" "Trades: {0}   Win rate: {1}   Result: {2:N2} {3}   Avg R: {4}") -f $g.Count, (Format-IntraNumber $g.WinRate "0" " %"), $g.Total, $acc, (Format-IntraNumber $g.AvgR "+0.00;-0.00;0.00")))
        $names = @(Get-IntraText "Mo" "Mon"; Get-IntraText "Di" "Tue"; Get-IntraText "Mi" "Wed"; Get-IntraText "Do" "Thu"; Get-IntraText "Fr" "Fri"; Get-IntraText "Sa" "Sat"; Get-IntraText "So" "Sun")
        $dl = @(); for ($i = 0; $i -lt 7; $i++) { if ($i -lt 5 -or [math]::Abs($w.Days[$i].Result) -gt 0) { $dl += ("{0} {1:+0.00;-0.00;0.00}" -f $names[$i], $w.Days[$i].Result) } }
        $t.Add($dl -join "   ")
        if ($null -ne $w.Best) { $t.Add(((Get-IntraText "Bester Trade: {0} {1:+0.00;-0.00;0.00}   Schlechtester: {2} {3:+0.00;-0.00;0.00}" "Best trade: {0} {1:+0.00;-0.00;0.00}   Worst: {2} {3:+0.00;-0.00;0.00}") -f $w.Best.Symbol, $w.Best.Result, $w.Worst.Symbol, $w.Worst.Result)) }
    }
    $t.Add("")
    $t.Add((Get-IntraText "REGELVERSTÖSSE (alle abgeschlossenen Trades)" "RULE BREAKS (all closed trades)"))
    $texts = @{ NoStop = (Get-IntraText "kein Stop" "no stop"); NoRisk = (Get-IntraText "kein Risikobetrag" "no risk amount"); LowRR = (Get-IntraText "Chance/Risiko unter dem Minimum" "reward/risk below the minimum"); AfterLimit = (Get-IntraText "nach erreichtem Tagesverlustlimit eröffnet" "opened after the daily loss limit was reached") }
    $rb = @(Get-JournalRuleBreaks -Entries $all -Practice $practice -AccountCurrency $acc -MinRewardRisk $s.MinRewardRisk -DailyLossLimit $s.DailyLossLimit)
    if ($rb.Count -eq 0) { $t.Add((Get-IntraText "Keine Verstöße." "No breaks.")) }
    else {
        $t.Add(((Get-IntraText "{0} Trade(s) mit Verstoß, Ergebnis dieser Trades {1:N2} {2}" "{0} trade(s) with a break, result of these trades {1:N2} {2}") -f $rb.Count, (($rb | Measure-Object -Property Result -Sum).Sum), $acc))
        foreach ($r in ($rb | Select-Object -Last 30)) { $t.Add(("  {0} {1}  {2}  {3:+0.00;-0.00;0.00}  {4}" -f (Format-IsoDateDe $r.Date), $r.Time, $r.Symbol, $r.Result, (@($r.Breaks | ForEach-Object { $texts[$_] }) -join ", "))) }
    }
    $t.Add("")
    $sp = Get-JournalSplits -Entries $all -Practice $practice -AccountCurrency $acc
    $wdn = @(Get-IntraText "Montag" "Monday"; Get-IntraText "Dienstag" "Tuesday"; Get-IntraText "Mittwoch" "Wednesday"; Get-IntraText "Donnerstag" "Thursday"; Get-IntraText "Freitag" "Friday"; Get-IntraText "Samstag" "Saturday"; Get-IntraText "Sonntag" "Sunday")
    $types = @{}; foreach ($ty in Get-IntraTypeItems) { $types[$ty[0]] = $ty[1] }
    foreach ($blk in @(@((Get-IntraText "NACH INSTRUMENT" "BY INSTRUMENT"), $sp.ByInstrument, { param($n) if ($types.ContainsKey($n)) { $types[$n] } else { $n } }), @((Get-IntraText "NACH RICHTUNG" "BY DIRECTION"), $sp.ByDirection, { param($n) $n }), @((Get-IntraText "NACH WOCHENTAG DER ERÖFFNUNG" "BY WEEKDAY OF ENTRY"), $sp.ByWeekday, { param($n) if ($n -match '^[0-6]$') { $wdn[[int]$n] } else { $n } }))) {
        $t.Add($blk[0])
        if (@($blk[1]).Count -eq 0) { $t.Add("  -") }
        foreach ($grp in @($blk[1])) { $t.Add(("  {0,-16} {1,3} Trades   {2,5}   {3,10:N2}   Ø R {4}" -f (& $blk[2] $grp.Name), $grp.Count, (Format-IntraNumber $grp.WinRate "0" " %"), $grp.Total, (Format-IntraNumber $grp.AvgR "+0.00;-0.00;0.00"))) }
        $t.Add("")
    }
    return ($t -join "`r`n")
}

function Show-IntraReviewDialog {
    $dlg = New-DialogForm -Title "Auswertung" -W (S 760) -H (S 640) -Key "IntraReview"
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Multiline = $true; $tb.ReadOnly = $true; $tb.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical; $tb.WordWrap = $false
    $tb.SetBounds((S 12), (S 12), (S 736), (S 580)); $tb.Font = $fontMonoLarge   # 20.2: shared font step
    $tb.BackColor = $script:Pal.Input; $tb.ForeColor = $script:Pal.Text; $tb.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $tb.Text = Get-IntraReviewText
    $dlg.Controls.Add($tb)
    $ok = New-V8Button $dlg (Tr "Schließen") (S 652) (S 600) (UiPx ButtonW) -Role Primary; $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK; $dlg.AcceptButton = $ok
    [void]$dlg.ShowDialog($script:Intra.Form)
    $dlg.Dispose()
}
