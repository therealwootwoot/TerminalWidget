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
    $x = S ($Col * 304); $y = (S ($Row * [int]$script:UiRules.RowStep)) + [int]$c.Top   # 20.7: below the section titles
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
    Set-IntraTip $ctl ("Calc" + $Key); Set-IntraTip $lab ("Calc" + $Key)   # 20.4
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

function Sync-IntraCalcSymbol {
    # 20.7: the calculator follows the symbol chosen under Marken, unless you typed another symbol into it yourself
    $c = $script:Intra.Calc
    $s = Get-IntraState
    if ($null -eq $c -or -not $s.Active) { return }
    $now = ([string]$c.Fields.Symbol.Text).Trim().ToUpperInvariant()
    if ($now -eq $s.Active.ToUpperInvariant()) { return }
    if ($now -and $now -ne ([string]$c.AutoSym).ToUpperInvariant()) { return }
    Set-IntraCalcFromSymbol
    Set-TransientStatus ((Get-IntraText "Risikorechner: {0} übernommen" "Risk calculator: {0} taken over") -f $s.Active) 4
}

function Set-IntraCalcFromSymbol {
    # symbol, currency, price and exchange rate of the symbol chosen in the intraday list
    $c = $script:Intra.Calc
    $s = Get-IntraState
    if (-not $s.Active) { return }
    $slot = Get-IntraSlot $s.Active
    $c.Filling = $true
    try {
        $c.Fields.Symbol.Text = $s.Active; $c.AutoSym = [string]$s.Active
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
        Instrument = $r.Type; Direction = $p.Direction; Practice = $s.Practice; Setup = $c.Fields.Setup.Text; Swing = [bool]$c.Fields.Swing.Checked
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
    $script:Intra.Calc = @{ Fields = @{}; Labels = @{}; Filling = $true; FxNote = ""; Top = (UiPx RowStep); AutoSym = [string]$s.Active }
    $c = $script:Intra.Calc
    $ct = [int]$c.Top
    # 20.7: section titles over the three columns
    foreach ($sec in @(@(0, "Trade", "Trade"), @(304, "Geld und Regeln", "Money and rules"), @(608, "Ergebnis", "Result"))) {
        $st = New-V8Label $Page (Get-IntraText $sec[1] $sec[2]) (S $sec[0]) 0 (S 288) (UiPx InputH); $st.Font = $fontUiTitle
    }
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
    Add-IntraField $Page "Swing" "Swing (mehrere Tage)" 0 14 "0" "check"   # 20.6
    $from = New-V8Button $Page (Tr "Kurs aus der Liste übernehmen") (S 304) ($ct + (S (12 * 32))) (S 288)
    $from.Add_Click({ Set-IntraCalcFromSymbol }); Set-IntraTip $from "CalcFromList"
    $atrBtn = New-V8Button $Page (Tr "Stop aus ATR setzen") (S 304) ($ct + (S (13 * 32))) (S 288)
    $atrBtn.Add_Click({ Set-IntraStopFromAtr }); Set-IntraTip $atrBtn "CalcAtrStop"
    $fees = New-V8Button $Page (Tr "Gebührenprofile bearbeiten ...") (S 304) ($ct + (S (14 * 32))) (S 288)
    $fees.Add_Click({ Show-IntraFeeDialog }); Set-IntraTip $fees "CalcFees"
    # right column: result, warnings, checklist
    $rx = S 608; $rw = [math]::Max((S 368), $W - $rx - (S 8))
    $res = New-V8Label $Page "" $rx $ct $rw (S 204); $res.Font = $fontMono; $c.Result = $res
    # 20.7: the result sits on a card
    $res.BackColor = $script:Pal.Card; $res.Padding = New-Object System.Windows.Forms.Padding((S 8))
    $wl = New-V8Label $Page "" $rx ($ct + (S 212)) $rw (S 92); $wl.ForeColor = $colRed; $wl.Font = $fontUiBold; $c.Warnings = $wl
    [void](New-V8Label $Page (Tr "Checkliste vor dem Trade:") $rx ($ct + (S 308)) $rw)
    $cl = New-Object System.Windows.Forms.CheckedListBox
    $cl.SetBounds($rx, ($ct + (S 332)), $rw, (S 140)); $cl.CheckOnClick = $true; $cl.IntegralHeight = $false; $cl.HorizontalScrollbar = $true
    $cl.BackColor = $script:Pal.Input; $cl.ForeColor = $script:Pal.Text; $cl.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    foreach ($item in $s.Checklist) { [void]$cl.Items.Add($item) }
    $Page.Controls.Add($cl); $c.Checklist = $cl
    Set-IntraTip $res "CalcResult"; Set-IntraTip $wl "CalcWarnings"; Set-IntraTip $cl "CalcChecklist"   # 20.4
    $to = New-V8Button $Page (Tr "Ins Journal übernehmen ...") $rx ($ct + (S 480)) (S 220) -Role Primary
    $to.Add_Click({
        $open = $script:Intra.Calc.Checklist.Items.Count - $script:Intra.Calc.Checklist.CheckedItems.Count
        $entry = New-IntraEntryFromCalc
        $hint = if ($open -gt 0) { (Get-IntraText "{0} Punkt(e) der Checkliste sind nicht abgehakt." "{0} checklist item(s) not ticked.") -f $open } else { "" }
        if (Show-IntraEntryDialog -Entry $entry -IsNew $true -Hint $hint) {
            for ($i = 0; $i -lt $script:Intra.Calc.Checklist.Items.Count; $i++) { $script:Intra.Calc.Checklist.SetItemChecked($i, $false) }
            Set-IntraPage "Journal"
        }
    })
    Set-IntraTip $to "CalcToJournal"
    # 20.1.1: setup templates add their own checklist points on top of the general ones
    $tplBtn = New-V8Button $Page (Tr "Setup-Vorlage ...") ($rx + (S 228)) ($ct + (S 480)) (S 200)
    $tplBtn.Add_Click({
        $cm = New-Object System.Windows.Forms.ContextMenuStrip
        $none = $cm.Items.Add((Tr "(keine Vorlage)")); $none.Tag = $null
        foreach ($t in @(Get-IntraSetupTemplates)) { $mi = $cm.Items.Add((Get-IntraText $t.De $t.En)); $mi.Tag = $t }
        $cm.Add_ItemClicked({ param($snd, $ev) Set-IntraSetupTemplate $ev.ClickedItem.Tag })
        $cm.Show([System.Windows.Forms.Control]::MousePosition)
    })
    Set-IntraTip $tplBtn "CalcTemplate"
    $info = New-V8Label $Page "" 0 ($ct + (S (15 * 32 + 8))) ($rx - (S 16)) (S 84) -Muted; $c.Info = $info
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
    # 20.6: swing trade (several days), counted apart from the intraday statistics
    $sw = New-Object System.Windows.Forms.CheckBox
    $sw.SetBounds((S 312), (S 288), (S 152), (UiPx CheckH)); $sw.Text = Get-IntraText "Swing-Trade" "Swing trade"; $sw.Checked = [bool]$Entry.Swing
    $body.Controls.Add($sw); $fields.Swing = $sw
    Set-IntraTip $sw "CalcSwing"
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
            Instrument = (Get-IntraComboKey $f.Instrument); Direction = (Get-IntraComboKey $f.Direction); Practice = [bool]$f.Practice.Checked; Swing = [bool]$f.Swing.Checked; FeeProfileId = (Get-IntraComboKey $f.Profile)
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

function Get-IntraModeItems {
    # 20.6: journal selection; P / R = intraday practice / real, PS / RS = swing
    return @(@("P", (Get-IntraText "Übungs-Trades" "Practice trades")), @("R", (Get-IntraText "Echte Trades" "Real trades")), @("PS", (Get-IntraText "Swing (Übung)" "Swing (practice)")), @("RS", (Get-IntraText "Swing (echt)" "Swing (real)")))
}

function Get-IntraJournalMode {
    $k = ""
    if ($null -ne $script:Intra -and $null -ne $script:Intra.Journal) { $k = [string](Get-IntraComboKey $script:Intra.Journal.Mode) }
    if (-not $k) { $k = if ((Get-IntraState).Practice) { "P" } else { "R" } }
    return @{ Key = $k; Practice = ($k -like "P*"); Swing = ($k -like "?S") }
}

function Update-IntraJournalView {
    if ($null -eq $script:Intra -or $null -eq $script:Intra.Journal) { return }
    $j = $script:Intra.Journal
    $s = Get-IntraState
    $m = Get-IntraJournalMode
    $practice = $m.Practice; $swing = $m.Swing
    $acc = $s.AccountCurrency
    $all = @(Get-IntraJournal)
    $today = (Get-Date).ToString("yyyy-MM-dd")
    # 20.7: period filter by entry date
    $period = if ($null -ne $j.Period) { Get-IntraComboKey $j.Period } else { "All" }
    $all = @(Select-JournalPeriod -Entries $all -Period $period -Today $today)
    $sw = $null
    if ($swing) { $sw = Get-SwingStats -Entries $all -Practice $practice -AccountCurrency $acc -AsOfDate $today; $st = $sw.Stats }
    else { $st = Get-JournalStats -Entries $all -Practice $practice -AccountCurrency $acc }
    $j.Stats = $st
    $g = $j.Grid
    $sortCol = $g.SortedColumn; $sortOrd = $g.SortOrder   # 20.7: keep the sorting of the user
    $g.Rows.Clear()
    $types = @{}; foreach ($t in Get-IntraTypeItems) { $types[$t[0]] = $t[1] }
    foreach ($e in @($all | Where-Object { [bool]$_.Practice -eq $practice -and [bool]$_.Swing -eq $swing } | Sort-Object Date, Time -Descending)) {
        $i = $g.Rows.Add(); $row = $g.Rows[$i]; $row.Tag = $e.Id
        $row.Cells["Date"].Value = "{0} {1}" -f (Format-IsoDateDe $e.Date), $e.Time
        $row.Cells["Date"].Tag = "{0} {1}" -f $e.Date, $e.Time
        foreach ($k in "Qty", "Entry", "Stop", "Exit", "Result") { if ($null -ne $e.$k) { $row.Cells[$k].Tag = [double]$e.$k } }
        $row.Cells["Symbol"].Value = $e.Symbol
        $row.Cells["Type"].Value = "{0} {1}" -f $types[$e.Instrument], $e.Direction
        $row.Cells["Setup"].Value = $e.Setup
        foreach ($k in "Qty", "Entry", "Stop", "Exit") { $row.Cells[$k].Value = if ($null -eq $e.$k) { "-" } else { "{0:0.####}" -f $e.$k } }
        $row.Cells["Result"].Value = if ($null -eq $e.Result -and $swing) { (Get-IntraText "offen, {0:0} T." "open, {0:0} d") -f (Get-JournalHoldDays $e $today) } elseif ($null -eq $e.Result) { Get-IntraText "offen" "open" } else { "{0:+0.00;-0.00;0.00} {1}" -f $e.Result, $e.AccountCurrency }
        if ($null -ne $e.Result) { $row.Cells["Result"].Style.ForeColor = if ($e.Result -gt 0) { $colGreen } elseif ($e.Result -lt 0) { $colRed } else { $script:Pal.Text } }
        $rm = Get-RMultiple $e
        $row.Cells["R"].Value = Format-IntraNumber $rm "+0.00;-0.00;0.00" " R"
        if (-not [double]::IsNaN($rm)) { $row.Cells["R"].Tag = [double]$rm }
    }
    if ($null -ne $sortCol -and $sortOrd -ne [System.Windows.Forms.SortOrder]::None) {
        $g.Sort($sortCol, $(if ($sortOrd -eq [System.Windows.Forms.SortOrder]::Ascending) { [System.ComponentModel.ListSortDirection]::Ascending } else { [System.ComponentModel.ListSortDirection]::Descending }))
    }
    $o = $st.Overall
    $summary = (Get-IntraText "Abgeschlossen: {0}   Trefferquote: {1}   Ergebnis: {2:N2} {3}   Ø R: {4} (aus {5})`r`nGrößter Drawdown: {6:N2}   Offen: {7}" "Closed: {0}   Win rate: {1}   Result: {2:N2} {3}   Avg R: {4} (from {5})`r`nMax drawdown: {6:N2}   Open: {7}") -f $o.Count,
        (Format-IntraNumber $o.WinRate "0" " %"), $o.Total, $acc, (Format-IntraNumber $o.AvgR "+0.00;-0.00;0.00"), $o.RCount, $st.MaxDrawdown, $st.Open
    if ($st.OtherCurrency -gt 0) { $summary += "   " + ((Get-IntraText "{0} Trade(s) in anderer Kontowährung nicht mitgezählt." "{0} trade(s) in another account currency not counted.") -f $st.OtherCurrency) }
    if ($swing) { $summary += "   " + ((Get-IntraText "Ø Haltedauer: {0} Tage (Gewinner {1}, Verlierer {2})" "Avg holding: {0} days (winners {1}, losers {2})") -f (Format-IntraNumber $sw.AvgHoldDays "0.0" ""), (Format-IntraNumber $sw.AvgHoldWin "0.0" ""), (Format-IntraNumber $sw.AvgHoldLoss "0.0" "")) }
    if ($period -ne "All") { $summary += "   " + ((Get-IntraText "Zeitraum: {0}" "Period: {0}") -f $j.Period.Text) }
    $j.Summary.Text = $summary
    # 20.6: in swing mode the second table groups by holding time instead of the hour of the entry
    $j.ByHour.Columns["G"].HeaderText = if ($swing) { Get-IntraText "Haltedauer (Tage)" "Holding (days)" } else { Tr "Stunde" }
    $second = if ($swing) { $sw.ByHold } else { $st.ByHour }
    foreach ($pair in @(@($j.BySetup, $st.BySetup), @($j.ByHour, $second))) {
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
            Set-IntraComboItems $script:Intra.Journal.Mode (Get-IntraModeItems) "R"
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
    $tx = Get-UiRowPositions -X 0 -Widths @((S 160), (S 140), (S 192), (S 100), (S 160), (S 140), (S 140)) -Gap (UiPx Gap)
    $mode = New-IntraCombo $Page (Get-IntraModeItems) $(if ($s.Practice) { "P" } else { "R" }) $tx[0] (S 2) (S 160)
    $mode.Add_SelectedIndexChanged({ Update-IntraJournalView })
    $j.Mode = $mode; Set-IntraTip $mode "JournalMode"
    $new = New-V8Button $Page (Tr "Neuer Eintrag ...") $tx[1] 0 (S 140) -Role Primary
    $new.Add_Click({
        $s = Get-IntraState
        $e = ConvertTo-JournalEntry ([PSCustomObject]@{ Date = (Get-Date).ToString("yyyy-MM-dd"); Time = (Get-Date).ToString("HH:mm"); Symbol = $(if ($s.Active) { $s.Active } else { "?" }); Practice = (Get-IntraJournalMode).Practice; Swing = (Get-IntraJournalMode).Swing; AccountCurrency = $s.AccountCurrency; Instrument = $s.Instrument; Currency = $s.AccountCurrency })
        [void](Show-IntraEntryDialog -Entry $e -IsNew $true)
    })
    $edit = New-V8Button $Page (Tr "Bearbeiten / schließen ...") $tx[2] 0 (S 192); $edit.Add_Click({ Edit-IntraSelectedEntry })
    $del = New-V8Button $Page (Tr "Löschen") $tx[3] 0 (S 100); $del.Add_Click({ Remove-IntraSelectedEntry })
    $imp = New-V8Button $Page (Get-IntraText "CSV importieren ..." "Import CSV ...") $tx[4] 0 (S 160); $imp.Add_Click({ Show-IntraImportDialog })
    $rev = New-V8Button $Page (Tr "Auswertung ...") $tx[5] 0 (S 140); $rev.Add_Click({ Show-IntraReviewDialog })
    # 20.7: period filter (entry date)
    $per = New-IntraCombo $Page @(@("All", (Get-IntraText "Alles" "All")), @("Today", (Get-IntraText "Heute" "Today")), @("Week", (Get-IntraText "Diese Woche" "This week")), @("Month", (Get-IntraText "Dieser Monat" "This month"))) "All" $tx[6] (S 2) (S 140)
    $per.Add_SelectedIndexChanged({ Update-IntraJournalView })
    $j.Period = $per; Set-IntraTip $per "JournalPeriod"
    foreach ($tp in @(@($new, "JournalNew"), @($edit, "JournalEdit"), @($del, "JournalDelete"), @($imp, "JournalImport"), @($rev, "JournalReview"))) { Set-IntraTip $tp[0] $tp[1] }   # 20.4
    $topH = [int](($H - (S 84)) * 0.5)   # 20.7: room for the two-line summary
    $g = New-V8Grid $Page 0 (S 36) $W $topH
    $g.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left, Right"
    foreach ($col in @(@("Date", "Datum", 110), @("Symbol", "Symbol", 70), @("Type", "Art", 100), @("Setup", "Setup", 90), @("Qty", "Menge", 55), @("Entry", "Einstieg", 65), @("Stop", "Stop", 65), @("Exit", "Ausstieg", 65), @("Result", "Ergebnis", 100), @("R", "R", 55))) { Add-V8Column $g $col[0] $col[1] $col[2] }
    $g.Add_CellDoubleClick({ param($sender, $e) if ($e.RowIndex -ge 0) { Edit-IntraSelectedEntry } })
    $j.Grid = $g
    # 20.7: a click on a column head sorts (numbers by value, dates by date)
    foreach ($col in $g.Columns) { $col.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::Automatic }
    $g.Add_SortCompare({
        param($sender, $e)
        $a = $sender.Rows[$e.RowIndex1].Cells[$e.Column.Index].Tag; if ($null -eq $a) { $a = [string]$e.CellValue1 }
        $b = $sender.Rows[$e.RowIndex2].Cells[$e.Column.Index].Tag; if ($null -eq $b) { $b = [string]$e.CellValue2 }
        $e.SortResult = Compare-JournalSortValue $a $b
        $e.Handled = $true
    })
    Set-IntraColumnTips $g @{ Date = "JColDate"; Symbol = "JColSymbol"; Type = "JColType"; Setup = "JColSetup"; Qty = "JColQty"; Entry = "JColEntry"; Stop = "JColStop"; Exit = "JColExit"; Result = "JColResult"; R = "JColR" } -Suffix (Get-IntraTip "JColSort")
    $sum = New-V8Label $Page "" 0 ((S 40) + $topH) $W (S 40); $sum.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left, Right"; $sum.Font = $fontUiBold; $j.Summary = $sum
    Set-IntraTip $sum "JournalSummary"
    $y = (S 84) + $topH; $bh = $H - $y
    $half = [int](($bh - (UiPx Gap)) / 2)
    $k = 0
    foreach ($def in @(@("BySetup", "Setup"), @("ByHour", "Stunde"))) {
        $sg = New-V8Grid $Page 0 ($y + $k * ($half + (UiPx Gap))) (S 460) $half
        $sg.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left"
        Add-V8Column $sg "G" $def[1] 100; Add-V8Column $sg "N" "Trades" 55; Add-V8Column $sg "W" "Trefferquote" 80; Add-V8Column $sg "T" "Ergebnis" 80; Add-V8Column $sg "AR" "Ø R" 55
        $gk = if ($def[0] -eq "ByHour") { "JColGroupHour" } else { "JColGroupSetup" }
        Set-IntraColumnTips $sg @{ G = $gk; N = "JColGroupCount"; W = "JColGroupWin"; T = "JColGroupTotal"; AR = "JColGroupAvgR" }
        $j[$def[0]] = $sg; $k++
    }
    $pn = New-Object System.Windows.Forms.Panel
    $pn.SetBounds((S 468), $y, ($W - (S 468)), $bh); $pn.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Bottom, Left, Right"
    Enable-DoubleBuffering -Control $pn
    $pn.Add_Paint({ param($sender, $e) try { Write-IntraCurve -G $e.Graphics -W $sender.ClientSize.Width -H $sender.ClientSize.Height } catch { Write-WidgetLog "Intraday curve: $($_.Exception.Message)" "WARN" } })
    $pn.Add_Resize({ param($sender, $e) $sender.Invalidate() })
    $Page.Controls.Add($pn); $j.Curve = $pn
    Set-IntraTip $pn "JournalCurve"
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
    Set-IntraTip $tb "LearnChecklist"
    $save = New-V8Button $Page (Tr "Checkliste speichern") ($W - (S 384)) (S 292) (S 180) -Role Primary; $save.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Right"
    Set-IntraTip $save "LearnSave"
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
    $m = Get-IntraJournalMode
    $practice = $m.Practice; $swing = $m.Swing
    $acc = $s.AccountCurrency
    if (-not $Date) { $Date = (Get-Date).ToString("yyyy-MM-dd") }
    $all = @(Get-IntraJournal)
    $mode = if ($practice) { Get-IntraText "Übung" "practice" } else { Get-IntraText "echt" "real" }
    if ($swing) { $mode = "Swing, " + $mode }
    $t = New-Object System.Collections.Generic.List[string]
    $w = Get-JournalWeek -Entries $all -Date $Date -Practice $practice -AccountCurrency $acc -Swing $swing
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
    $rb = @(Get-JournalRuleBreaks -Entries $all -Practice $practice -AccountCurrency $acc -MinRewardRisk $s.MinRewardRisk -DailyLossLimit $s.DailyLossLimit -Swing $swing)
    if ($rb.Count -eq 0) { $t.Add((Get-IntraText "Keine Verstöße." "No breaks.")) }
    else {
        $t.Add(((Get-IntraText "{0} Trade(s) mit Verstoß, Ergebnis dieser Trades {1:N2} {2}" "{0} trade(s) with a break, result of these trades {1:N2} {2}") -f $rb.Count, (($rb | Measure-Object -Property Result -Sum).Sum), $acc))
        foreach ($r in ($rb | Select-Object -Last 30)) { $t.Add(("  {0} {1}  {2}  {3:+0.00;-0.00;0.00}  {4}" -f (Format-IsoDateDe $r.Date), $r.Time, $r.Symbol, $r.Result, (@($r.Breaks | ForEach-Object { $texts[$_] }) -join ", "))) }
    }
    $t.Add("")
    $sp = Get-JournalSplits -Entries $all -Practice $practice -AccountCurrency $acc -Swing $swing
    if ($swing) {
        # 20.6: holding time and the open swing trades
        $sw = Get-SwingStats -Entries $all -Practice $practice -AccountCurrency $acc -AsOfDate $Date
        $t.Add((Get-IntraText "HALTEDAUER (abgeschlossene Swing-Trades, Kalendertage)" "HOLDING TIME (closed swing trades, calendar days)"))
        $t.Add(((Get-IntraText "  Ø {0}   Gewinner Ø {1}   Verlierer Ø {2}   längster {3}" "  Avg {0}   winners avg {1}   losers avg {2}   longest {3}") -f (Format-IntraNumber $sw.AvgHoldDays "0.0" ""), (Format-IntraNumber $sw.AvgHoldWin "0.0" ""), (Format-IntraNumber $sw.AvgHoldLoss "0.0" ""), (Format-IntraNumber $sw.LongestHold "0" "")))
        $t.Add(((Get-IntraText "  Längste Verlustserie: {0} Trades   Offen: {1}" "  Longest losing streak: {0} trades   Open: {1}") -f $sw.LossStreak, @($sw.OpenTrades).Count))
        foreach ($grp in @($sw.ByHold)) { $t.Add(("  {0,-16} {1,3} Trades   {2,5}   {3,10:N2}   Ø R {4}" -f ($grp.Name + (Get-IntraText " Tage" " days")), $grp.Count, (Format-IntraNumber $grp.WinRate "0" " %"), $grp.Total, (Format-IntraNumber $grp.AvgR "+0.00;-0.00;0.00"))) }
        $t.Add((Get-IntraText "OFFENE SWING-TRADES" "OPEN SWING TRADES"))
        if (@($sw.OpenTrades).Count -eq 0) { $t.Add("  -") }
        foreach ($o in @($sw.OpenTrades)) { $t.Add(("  {0}  {1,-10} {2,-5}  {3}: {4}   Stop {5}   {6} {7}" -f (Format-IsoDateDe $o.Date), $o.Symbol, $o.Direction, (Tr "Einstieg"), (Format-IntraNumber $(if ($null -ne $o.Entry) { [double]$o.Entry } else { [double]::NaN }) "0.####" ""), (Format-IntraNumber $(if ($null -ne $o.Stop) { [double]$o.Stop } else { [double]::NaN }) "0.####" ""), (Format-IntraNumber $o.Days "0" ""), (Get-IntraText "Tage" "days"))) }
        $t.Add("")
    }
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

# ---- 20.4: hover explanations for the trading window -------------------------------------
# One table for all tips of the window Handel and the replay: key -> German, English.
# Set-IntraTip registers them with Set-Tip, so the tooltip setting (off / short / long) applies.
function Get-IntraTipTable {
    return @{
        # header, banner, status line
        TabLevels = @("Kursmarken des gewählten Werts (Vortag, Pivot, Woche, Monat, Eröffnungsspanne, VWAP, eigene Marken) mit Chart und Alarm-Haken. Taste: Strg+1.", "Price levels of the chosen symbol (previous day, pivot, week, month, opening range, VWAP, own levels) with chart and alert ticks. Key: Ctrl+1.")
        TabCalc = @("Positionsgröße aus Einstieg, Stop und maximalem Risiko berechnen, mit Gebühren, Spread, Chance/Risiko und Checkliste. Taste: Strg+2. Er übernimmt den unter Marken gewählten Wert, solange du kein anderes Symbol eingetippt hast.", "Work out the position size from entry, stop and maximum risk, with fees, spread, reward/risk and checklist. Key: Ctrl+2. It takes the symbol chosen under Levels, as long as you have not typed another symbol.")
        TabScan = @("Alle Werte deiner Liste auf einen Blick: Tagesveränderung, Gap, relatives Volumen, Abstand zum VWAP. Dazu die Alarme von heute. Taste: Strg+3.", "All symbols of your list at a glance: change, gap, relative volume, distance to VWAP. Plus today's alerts. Key: Ctrl+3.")
        TabJournal = @("Deine Trades (Übung und echt getrennt) mit Ergebnis und R, ausgewertet nach Setup und Uhrzeit. Taste: Strg+4.", "Your trades (practice and real apart) with result and R, analysed by setup and hour. Key: Ctrl+4.")
        TabLearn = @("Die Begriffe des Fensters kurz erklärt; hier bearbeitest du auch deine Checkliste vor dem Trade. Taste: Strg+5.", "The terms of this window in short; you also edit your pre-trade checklist here. Key: Ctrl+5.")
        Replay = @("Einen vergangenen Handelstag Kerze für Kerze abspielen und Übungs-Trades setzen. Die Kurse kommen aus dem Archiv deiner Werte (bis 90 Tage).", "Play back a past trading day bar by bar and place practice trades. The prices come from the archive of your symbols (up to 90 days).")
        ViewDay = @("Chart des aktuellen Handelstags in 5-Minuten-Kerzen, mit Vor- und Nachbörse.", "Chart of the current trading day in 5-minute bars, with pre- and after-market.")
        ViewWeek = @("Die letzten 5 Handelstage. Die Kerzengröße wählst du links daneben.", "The last 5 trading days. Pick the bar size to the left.")
        ViewMonth = @("Die letzten 22 Handelstage in Tageskerzen, mit Monats- und Vormonatslinien.", "The last 22 trading days in daily bars, with this and last month's lines.")
        Candle5 = @("Wochenchart in 5-Minuten-Kerzen (am genauesten, aber eng).", "Week chart in 5-minute bars (most detail, but tight).")
        Candle15 = @("Wochenchart in 15-Minuten-Kerzen (Standard).", "Week chart in 15-minute bars (default).")
        Candle60 = @("Wochenchart in Stundenkerzen, beginnend mit der Börseneröffnung.", "Week chart in 1-hour bars, starting at the market open.")
        Banner = @("Erscheint, wenn dein heutiger Verlust das Tagesverlustlimit aus dem Risikorechner erreicht (oder zu 80 %, falls unter Alarme eingeschaltet). Es wird nichts gesperrt.", "Shows when today's loss reaches the daily loss limit of the risk calculator (or 80 % of it, if switched on under Alerts). Nothing is blocked.")
        Status = @("Datenquelle, Alter des letzten Kurses und letzter Abruf. Die Kurse sind die des Basiswerts, nicht die CFD-Kurse deines Brokers.", "Data source, age of the last price and last fetch. Prices are those of the underlying, not your broker's CFD quotes.")
        # page Marken
        SymbolList = @("Deine Werte (höchstens 10). Klick wählt den Wert für Chart, Tabelle und Rechner. Rechtsklick: Werte aus Depot oder Beobachtung hinzufügen.", "Your symbols (at most 10). A click picks the symbol for chart, table and calculator. Right-click: add symbols from the depot or watchlist.")
        SymbolBox = @("Symbol eintippen (z. B. AAPL oder SAP.DE, mehrere mit Komma getrennt) und Enter drücken.", "Type a symbol (e.g. AAPL or SAP.DE, several separated by commas) and press Enter.")
        SymbolAdd = @("Das Symbol aus dem Feld darüber zur Liste hinzufügen.", "Add the symbol from the box above to the list.")
        SymbolRemove = @("Den gewählten Wert aus der Liste entfernen.", "Remove the chosen symbol from the list.")
        MarkAdd = @("Eigene Marke anlegen: Linie, Zone, Trendlinie oder Notiz, auf Wunsch mit Alarm.", "Add your own level: line, zone, trend line or note, with an alert if you like.")
        MarkDel = @("Die in der Tabelle gewählte eigene Marke löschen. Berechnete Marken bleiben immer.", "Delete the own level chosen in the table. Calculated levels always stay.")
        AlertSettings = @("Weitere Alarme: relatives Volumen ab einer Schwelle und Warnung bei 80 % des Tagesverlustlimits.", "More alerts: relative volume above a threshold and a warning at 80 % of the daily loss limit.")
        OpeningRange = @("Länge der Eröffnungsspanne: Hoch und Tief der ersten 5, 15 oder 30 Minuten des Haupthandels.", "Length of the opening range: high and low of the first 5, 15 or 30 minutes of the regular session.")
        ColAlert = @("Haken = Alarm, wenn der Kurs diese Marke erreicht (nur bei offenem Fenster, je Marke einmal am Tag). Laufende Hochs und Tiefs können keinen Alarm haben.", "Tick = alert when the price reaches this level (only while the window is open, once per level and day). Running highs and lows cannot have an alert.")
        ColMark = @("Name der Marke. Mit der Maus auf einer Zeile siehst du, wie sie berechnet wird.", "Name of the level. Hover a row to see how it is calculated.")
        ColLevel = @("Kurs der Marke in der Währung des Werts. (läuft) = die Eröffnungsspanne ist noch nicht vorbei.", "Price of the level in the symbol's currency. (forming) = the opening range is not over yet.")
        ColDist = @("Abstand der Marke vom aktuellen Kurs in Prozent. Plus = die Marke liegt über dem Kurs, Minus = darunter.", "Distance of the level from the current price in percent. Plus = the level is above the price, minus = below.")
        # rows of the level table (keys of Get-IntradayLevelDefs)
        LevelPrevHigh = @("Höchster Kurs des Vortags im Haupthandel. Oft reagiert der Kurs an dieser Marke.", "Highest price of the previous day in the regular session. Prices often react here.")
        LevelPrevLow = @("Tiefster Kurs des Vortags im Haupthandel. Oft reagiert der Kurs an dieser Marke.", "Lowest price of the previous day in the regular session. Prices often react here.")
        LevelPrevClose = @("Schlusskurs des Vortags. Bezug für die Tagesveränderung und den Gap.", "Previous day's close. The reference for the day's change and the gap.")
        LevelR2 = @("Pivot-Widerstand 2 = P + (Vortageshoch - Vortagestief). Eine Rechenmarke, keine Vorhersage.", "Pivot resistance 2 = P + (previous high - previous low). A calculated level, not a forecast.")
        LevelR1 = @("Pivot-Widerstand 1 = 2 x P - Vortagestief. Eine Rechenmarke, keine Vorhersage.", "Pivot resistance 1 = 2 x P - previous low. A calculated level, not a forecast.")
        LevelP = @("Pivot-Punkt P = (Hoch + Tief + Schluss des Vortags) / 3. Darüber gilt der Tag oft als stark, darunter als schwach.", "Pivot point P = (previous high + low + close) / 3. Above it the day is often read as strong, below as weak.")
        LevelS1 = @("Pivot-Unterstützung 1 = 2 x P - Vortageshoch. Eine Rechenmarke, keine Vorhersage.", "Pivot support 1 = 2 x P - previous high. A calculated level, not a forecast.")
        LevelS2 = @("Pivot-Unterstützung 2 = P - (Vortageshoch - Vortagestief). Eine Rechenmarke, keine Vorhersage.", "Pivot support 2 = P - (previous high - previous low). A calculated level, not a forecast.")
        LevelWeekHigh = @("Höchster Kurs der Vorwoche.", "Highest price of the previous week.")
        LevelWeekLow = @("Tiefster Kurs der Vorwoche.", "Lowest price of the previous week.")
        LevelCurWeekHigh = @("Bisheriges Hoch dieser Woche. Es kann sich noch ändern, daher kein Alarm.", "This week's high so far. It can still change, so no alert.")
        LevelCurWeekLow = @("Bisheriges Tief dieser Woche. Es kann sich noch ändern, daher kein Alarm.", "This week's low so far. It can still change, so no alert.")
        LevelMonthHigh = @("Bisheriges Hoch dieses Monats. Es kann sich noch ändern, daher kein Alarm.", "This month's high so far. It can still change, so no alert.")
        LevelMonthLow = @("Bisheriges Tief dieses Monats. Es kann sich noch ändern, daher kein Alarm.", "This month's low so far. It can still change, so no alert.")
        LevelPrevMonthHigh = @("Höchster Kurs des Vormonats.", "Highest price of the previous month.")
        LevelPrevMonthLow = @("Tiefster Kurs des Vormonats.", "Lowest price of the previous month.")
        LevelPreHigh = @("Höchster Kurs der heutigen Vorbörse (vor dem Haupthandel). Nur wenn die Quelle Vorbörsenkurse liefert.", "Highest price of today's pre-market (before the regular session). Only if the source delivers pre-market prices.")
        LevelPreLow = @("Tiefster Kurs der heutigen Vorbörse (vor dem Haupthandel). Nur wenn die Quelle Vorbörsenkurse liefert.", "Lowest price of today's pre-market (before the regular session). Only if the source delivers pre-market prices.")
        LevelOrHigh = @("Hoch der Eröffnungsspanne: höchster Kurs der ersten 5, 15 oder 30 Minuten (unten einstellbar). Ein Ausbruch darüber gilt als Stärke.", "Opening range high: highest price of the first 5, 15 or 30 minutes (set below). A break above it is read as strength.")
        LevelOrLow = @("Tief der Eröffnungsspanne: tiefster Kurs der ersten 5, 15 oder 30 Minuten (unten einstellbar). Ein Bruch darunter gilt als Schwäche.", "Opening range low: lowest price of the first 5, 15 or 30 minutes (set below). A break below it is read as weakness.")
        LevelVwap = @("VWAP: volumengewichteter Durchschnittskurs des Tages (nur Haupthandel). Über dem VWAP haben Käufer im Schnitt Gewinn, darunter Verlust.", "VWAP: volume-weighted average price of the day (regular session only). Above it buyers are in profit on average, below at a loss.")
        LevelOpen = @("Erster Kurs des heutigen Haupthandels.", "First price of today's regular session.")
        LevelDayHigh = @("Bisheriges Tageshoch im Haupthandel. Es kann sich noch ändern, daher kein Alarm.", "Today's high so far in the regular session. It can still change, so no alert.")
        LevelDayLow = @("Bisheriges Tagestief im Haupthandel. Es kann sich noch ändern, daher kein Alarm.", "Today's low so far in the regular session. It can still change, so no alert.")
        LevelOwn = @("Deine eigene Marke. Löschen mit 'Marke löschen'.", "Your own level. Delete it with 'Delete level'.")
        # page Risikorechner (keys of Add-IntraField, prefixed Calc)
        CalcSymbol = @("Symbol des Trades; es wird ins Journal übernommen.", "Symbol of the trade; it goes into the journal.")
        CalcInstrument = @("Art des Produkts. Bestimmt, welche Felder gebraucht werden; die anderen sind grau.", "Kind of product. Decides which fields are used; the others are grey.")
        CalcDirection = @("Long: Gewinn bei steigendem Kurs. Short: Gewinn bei fallendem Kurs.", "Long gains when the price rises, short gains when it falls.")
        CalcEntry = @("Geplanter Einstiegskurs. Bei Optionen die bezahlte Prämie je Stück.", "Planned entry price. For options the premium paid per unit.")
        CalcStop = @("Kurs, bei dem du aussteigst, wenn der Trade nicht aufgeht. Der Abstand zum Einstieg bestimmt die Menge.", "Price at which you get out if the trade fails. Its distance to the entry decides the quantity.")
        CalcTarget = @("Kursziel. Daraus folgt Chance/Risiko; leer lassen geht auch.", "Price target. Reward/risk follows from it; it may stay empty.")
        CalcSpread = @("Abstand zwischen Kauf- und Verkaufskurs in Kurspunkten (z. B. 0,05). Er wird als Kosten mitgerechnet.", "Gap between buy and sell price in price units (e.g. 0.05). It counts as a cost.")
        CalcQty = @("Leer: der Rechner wählt die größte Menge, deren Verlust am Stop mit allen Kosten in dein Risiko passt. Mit Zahl: prüft genau diese Menge.", "Empty: the calculator picks the largest quantity whose loss at the stop, with all costs, fits your risk. With a number: checks exactly this quantity.")
        CalcStep = @("Kleinste handelbare Menge, z. B. 1 Aktie oder 0,1 bei CFDs. Die Menge wird darauf abgerundet.", "Smallest tradable quantity, e.g. 1 share or 0.1 for CFDs. The quantity is rounded down to it.")
        CalcLeverage = @("Hebel des CFD, z. B. 5 = 20 % Margin. Gewinn und Verlust rechnen trotzdem mit dem vollen Positionswert.", "Leverage of the CFD, e.g. 5 = 20 % margin. Gains and losses still use the full position value.")
        CalcMultiplier = @("Geldwert einer Kursbewegung um 1 je Stück: Aktien und CFDs meist 1, US-Optionen 100, Futures laut Kontrakt.", "Money value of a price move of 1 per unit: shares and CFDs mostly 1, US options 100, futures per contract.")
        CalcTickSize = @("Kleinste Kursstufe des Futures (z. B. 0,25). Mit dem Tickwert ergibt sich der Multiplikator.", "Smallest price step of the future (e.g. 0.25). With the tick value it gives the multiplier.")
        CalcTickValue = @("Geldwert eines Ticks je Kontrakt (z. B. 12,50 USD).", "Money value of one tick per contract (e.g. 12.50 USD).")
        CalcMarginUnit = @("Sicherheit, die dein Broker je Kontrakt hinterlegt haben will.", "Deposit your broker wants per contract.")
        CalcCurrency = @("Währung, in der der Wert notiert (z. B. USD).", "Currency the symbol is quoted in (e.g. USD).")
        CalcAccountCurrency = @("Währung deines Kontos. Risiko, Kosten und Ergebnis werden darin gerechnet.", "Currency of your account. Risk, costs and result are worked out in it.")
        CalcFx = @("Wechselkurs: 1 Einheit der Kurswährung in Kontowährung. Wird automatisch eingesetzt; bitte prüfen.", "Exchange rate: 1 unit of the price currency in account currency. Filled in automatically; please check.")
        CalcProfile = @("Gebührenmodell deines Brokers für dieses Produkt. Anpassen mit 'Gebührenprofile bearbeiten'.", "Fee model of your broker for this product. Change it with 'Edit fee profiles'.")
        CalcRiskMode = @("Maximales Risiko als fester Betrag oder als Prozent der Kontogröße.", "Maximum risk as a fixed amount or as percent of the account size.")
        CalcRiskValue = @("So viel willst du höchstens verlieren, wenn der Stop greift, einschließlich Spread und Gebühren.", "The most you want to lose if the stop is hit, including spread and fees.")
        CalcAccountSize = @("Kontostand; nur nötig, wenn das Risiko in Prozent angegeben ist.", "Account balance; only needed when the risk is given in percent.")
        CalcMinRR = @("Deine Regel: Gewinn am Ziel mindestens so viel mal der Verlust am Stop (z. B. 2). Darunter erscheint eine Warnung.", "Your rule: the gain at the target at least this many times the loss at the stop (e.g. 2). Below it a warning shows.")
        CalcDayLimit = @("Erreicht dein Verlust heute diesen Betrag, erscheint oben ein Warnbalken. 0 = aus. Es wird nichts gesperrt.", "When today's loss reaches this amount, a warning bar shows at the top. 0 = off. Nothing is blocked.")
        CalcPractice = @("Haken: neue Einträge zählen als Übungs-Trades, getrennt von echten.", "Ticked: new entries count as practice trades, apart from real ones.")
        CalcSwing = @("Haken: der Trade läuft über mehrere Tage. Swing-Trades zählen nicht in die Intraday-Auswertung und nicht ins Tagesverlustlimit; sie haben eine eigene Auswertung mit Haltedauer.", "Ticked: the trade runs over several days. Swing trades do not count in the intraday statistics or the daily loss limit; they have their own statistics with holding time.")
        CalcSetup = @("Ein Wort für die Art des Trades (z. B. Ausbruch). Das Journal wertet danach aus.", "One word for the kind of trade (e.g. breakout). The journal groups by it.")
        CalcAtrMult = @("Stop-Abstand als Vielfaches der ATR(14), der durchschnittlichen Tagesspanne der letzten 14 Tage. Für 'Stop aus ATR setzen'.", "Stop distance as a multiple of ATR(14), the average daily range of the last 14 days. Used by 'Set stop from ATR'.")
        CalcFromList = @("Symbol, Währung und aktuellen Kurs des unter Marken gewählten Werts übernehmen (Kurs als Einstieg).", "Take symbol, currency and current price of the symbol chosen under Levels (price as entry).")
        CalcAtrStop = @("Stop = Einstieg minus (Long) bzw. plus (Short) ATR(14) x Faktor. Braucht die Tageskerzen des Symbols.", "Stop = entry minus (long) or plus (short) ATR(14) x factor. Needs the daily bars of the symbol.")
        CalcFees = @("Gebühren je Broker und Produkt ansehen und anpassen.", "View and change the fees per broker and product.")
        CalcResult = @("Ergebnis: Menge, Positionswert, Margin, Risiko, Kosten, Chance/Risiko und Break-even (Ausstieg, bei dem nach allen Kosten null bleibt).", "Result: quantity, position value, margin, risk, costs, reward/risk and break-even (the exit at which zero is left after all costs).")
        CalcWarnings = @("Warnungen, wenn etwas gegen deine Regeln spricht (z. B. kein Stop, Risiko zu groß, Chance/Risiko zu klein).", "Warnings when something breaks your rules (e.g. no stop, risk too large, reward/risk too small).")
        CalcChecklist = @("Vor jedem Trade abhaken. Die Punkte änderst du auf der Seite Lernen.", "Tick before every trade. You change the items on the page Learn.")
        CalcToJournal = @("Den geplanten Trade als offenen Eintrag ins Journal übernehmen. Nicht abgehakte Punkte der Checkliste werden dort angezeigt.", "Add the planned trade to the journal as an open entry. Unticked checklist items are shown there.")
        CalcTemplate = @("Vorlage für ein Setup: setzt das Setup-Wort und fügt eigene Punkte zur Checkliste hinzu.", "Template for a setup: sets the setup word and adds its own checklist items.")
        # page Scanner
        ScanSymbol = @("Symbol des Werts. Doppelklick öffnet ihn unter Marken.", "Symbol. Double-click opens it under Levels.")
        ScanPrice = @("Letzter Kurs des Basiswerts.", "Last price of the underlying.")
        ScanChange = @("Veränderung zum Schlusskurs des Vortags in Prozent.", "Change against the previous close in percent.")
        ScanGap = @("Gap: Abstand der heutigen Eröffnung vom Vortagesschluss in Prozent.", "Gap: distance of today's open from the previous close in percent.")
        ScanRelVol = @("Relatives Volumen: heutiges Volumen bis jetzt im Vergleich zum Schnitt früherer Tage bis zur selben Uhrzeit. 2,00x = doppelt so viel wie üblich.", "Relative volume: today's volume so far against the average of earlier days up to the same time. 2.00x = twice the usual.")
        ScanVwapDist = @("Abstand des Kurses vom VWAP in Prozent. Plus = über dem VWAP.", "Distance of the price from VWAP in percent. Plus = above VWAP.")
        ScanAge = @("Alter des letzten Kurses. Im Haupthandel zeigt es die Verzögerung der Quelle.", "Age of the last price. During the regular session it shows the delay of the source.")
        ScanAlertsOn = @("Schaltet alle Kursmarken-Alarme ein oder aus. Welche Marken einen Alarm haben, stellst du unter Marken mit dem Haken ein.", "Switches all level alerts on or off. Which levels alert is set under Levels with the tick.")
        ScanSound = @("Alarme mit Ton statt nur als Hinweis.", "Alerts with a sound instead of a silent note.")
        ScanSourceTest = @("Prüft, was die Datenquelle je Wert liefert (Kursalter, Vorbörse, Volumen, Verlauf) und speichert den Bericht als Textdatei.", "Checks what the data source delivers per symbol (price age, pre-market, volume, history) and saves the report as a text file.")
        ScanAlertTitle = @("Die Kursmarken- und Volumen-Alarme seit dem Öffnen des Fensters.", "The level and volume alerts since the window was opened.")
        ScanAlertList = @("Ausgelöste Alarme seit dem Öffnen des Fensters, neueste oben (höchstens 30).", "Alerts raised since the window was opened, newest first (at most 30).")
        # page Journal
        JournalMode = @("Übungs-Trades oder echte Trades anzeigen, jeweils Intraday oder Swing (mehrere Tage). Alle vier werden getrennt ausgewertet.", "Show practice or real trades, each intraday or swing (several days). All four are analysed apart.")
        JournalPeriod = @("Nur Trades zeigen und auswerten, die heute, in dieser Woche (Montag bis Sonntag) oder in diesem Monat eröffnet wurden.", "Only show and analyse trades opened today, this week (Monday to Sunday) or this month.")
        JColSort = @("Klick auf den Spaltenkopf sortiert, ein zweiter Klick dreht um.", "Click the column head to sort, click again to reverse.")
        JournalNew = @("Einen Trade von Hand eintragen.", "Enter a trade by hand.")
        JournalEdit = @("Den gewählten Eintrag bearbeiten. Mit Ausstiegskurs gilt er als geschlossen. Doppelklick auf die Zeile geht auch.", "Edit the chosen entry. With an exit price it counts as closed. A double-click on the row works too.")
        JournalDelete = @("Den gewählten Eintrag löschen (mit Rückfrage).", "Delete the chosen entry (asks first).")
        JournalImport = @("Trades aus einer CSV-Datei übernehmen: Trading 212 (CFD) oder IBKR (Flex-Bericht). Schon importierte werden erkannt.", "Import trades from a CSV file: Trading 212 (CFD) or IBKR (Flex report). Already imported ones are recognised.")
        JournalReview = @("Wochenrückblick, Regelverstöße und Auswertung nach Instrument, Richtung und Wochentag.", "Week review, rule breaks and analysis by instrument, direction and weekday.")
        JColDate = @("Datum und Uhrzeit des Einstiegs.", "Date and time of the entry.")
        JColSymbol = @("Symbol des Trades.", "Symbol of the trade.")
        JColType = @("Instrument und Richtung (Long / Short).", "Instrument and direction (long / short).")
        JColSetup = @("Setup-Wort aus dem Rechner oder dem Eintrag.", "Setup word from the calculator or the entry.")
        JColQty = @("Menge (Stück, Kontrakte oder CFD-Einheiten).", "Quantity (units, contracts or CFD units).")
        JColEntry = @("Einstiegskurs.", "Entry price.")
        JColStop = @("Geplanter Stop. Ohne Stop gibt es kein R.", "Planned stop. Without a stop there is no R.")
        JColExit = @("Ausstiegskurs. - = der Trade ist noch offen.", "Exit price. - = the trade is still open.")
        JColResult = @("Ergebnis in Kontowährung nach Spread und Gebühren.", "Result in account currency after spread and fees.")
        JColR = @("Ergebnis geteilt durch das geplante Risiko (1 R). +2 R = doppelt so viel gewonnen wie riskiert.", "Result divided by the planned risk (1 R). +2 R = won twice what was risked.")
        JournalSummary = @("Trefferquote = Anteil der Gewinner. Ø R = durchschnittliches Ergebnis in R. Drawdown = größter Rückgang der Summe von einem früheren Höchststand.", "Win rate = share of winners. Avg R = average result in R. Drawdown = largest fall of the sum from an earlier high.")
        JColGroupSetup = @("Setup-Wort der Trades.", "Setup word of the trades.")
        JColGroupHour = @("Stunde der Eröffnung (Ortszeit).", "Hour of the entry (local time).")
        JColGroupCount = @("Anzahl abgeschlossener Trades.", "Number of closed trades.")
        JColGroupWin = @("Anteil der Trades mit Gewinn.", "Share of winning trades.")
        JColGroupTotal = @("Summe der Ergebnisse in Kontowährung.", "Sum of the results in account currency.")
        JColGroupAvgR = @("Durchschnittliches Ergebnis in R (nur Trades mit Stop).", "Average result in R (only trades with a stop).")
        JournalCurve = @("Aufsummiertes Ergebnis nach jedem abgeschlossenen Trade, in Kontowährung.", "Summed result after each closed trade, in account currency.")
        # page Lernen
        LearnChecklist = @("Deine Checkliste vor dem Trade, ein Punkt je Zeile. Sie erscheint im Risikorechner.", "Your pre-trade checklist, one item per line. It shows in the risk calculator.")
        LearnSave = @("Checkliste speichern und im Risikorechner übernehmen.", "Save the checklist and use it in the risk calculator.")
        # replay
        ReplaySymbol = @("Wert aus dem Archiv. Es füllt sich, solange das Fenster Handel offen ist.", "Symbol from the archive. It fills while the trading window is open.")
        ReplayDay = @("Handelstag zum Abspielen (nur Tage mit mindestens 10 Kerzen im Haupthandel).", "Trading day to play back (only days with at least 10 bars in the regular session).")
        ReplayView = @("Tag in 5-Minuten-Kerzen oder die Woche bis zu diesem Tag in 5-, 15-Minuten- oder Stundenkerzen.", "The day in 5-minute bars, or the week up to that day in 5-minute, 15-minute or 1-hour bars.")
        ReplayPlay = @("Abspielen oder anhalten. Taste: Leertaste.", "Play or pause. Key: Space.")
        ReplayStep = @("Eine Kerze weiter (hält das Abspielen an). Taste: Pfeil rechts.", "One bar on (pauses the playback). Key: Right arrow.")
        ReplayBack = @("Zurück an den Anfang des Tages. Ein offener Replay-Trade wird verworfen. Taste: Pos1.", "Back to the start of the day. An open replay trade is dropped. Key: Home.")
        ReplaySpeed = @("Kerzen pro Sekunde beim Abspielen.", "Bars per second during playback.")
        ReplayLong = @("Übungs-Trade Long zum Schlusskurs der letzten sichtbaren Kerze eröffnen. Taste: L.", "Open a long practice trade at the close of the last visible bar. Key: L.")
        ReplayShort = @("Übungs-Trade Short zum Schlusskurs der letzten sichtbaren Kerze eröffnen. Taste: S.", "Open a short practice trade at the close of the last visible bar. Key: S.")
        ReplayClose = @("Offenen Replay-Trade zum Schlusskurs der letzten sichtbaren Kerze schließen. Replay-Trades werden getrennt vom Journal gespeichert. Taste: C.", "Close the open replay trade at the close of the last visible bar. Replay trades are kept apart from the journal. Key: C.")
        ReplayStats = @("Alle Replay-Trades zusammen, getrennt von Übung und echten Trades.", "All replay trades together, apart from practice and real trades.")
    }
}

function Get-IntraTip {
    param([string]$Key)
    if ($null -eq $script:IntraTipTable) { $script:IntraTipTable = Get-IntraTipTable }
    $t = $script:IntraTipTable[$Key]
    if ($null -eq $t) { return "" }
    return (Get-IntraText $t[0] $t[1])
}

function Set-IntraTip {
    param($Ctl, [string]$Key)
    if ($null -eq $Ctl) { return }
    # buttons keep their own caption as the screen-reader name (Set-Tip would take the tip's first words)
    if ($Ctl -is [System.Windows.Forms.ButtonBase] -and -not $Ctl.AccessibleName -and $Ctl.Text) { $Ctl.AccessibleName = $Ctl.Text }
    try { Set-Tip -Ctl $Ctl -Text (Get-IntraTip $Key) }
    catch { Write-WidgetLog "Intraday tip ${Key}: $($_.Exception.Message)" "WARN" }
}

function Set-IntraColumnTips {
    # Map: column name -> tip key. Cell tips follow the tooltip setting (off = none).
    param($Grid, [hashtable]$Map, [string]$Suffix = "")
    if ($null -eq $Grid) { return }
    $Grid.ShowCellToolTips = ((Get-TipModeNow) -ne "Off")
    foreach ($k in $Map.Keys) { if ($Grid.Columns.Contains($k)) { $Grid.Columns[$k].ToolTipText = ((Get-IntraTip $Map[$k]) + $(if ($Suffix) { " " + $Suffix } else { "" })) } }
}
