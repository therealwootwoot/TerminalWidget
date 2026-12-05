# TerminalWidget UI part 12d (Goals, costs, watchlist CSV, V8.0) - dot-sourced by TerminalWidget.ps1 in order, same scope as the main script.
# Keep UTF-8 with BOM.

# ==============================================================================
# fees and interest per year and depot
# ==============================================================================
function Get-DepotBookings {
    # bookings and cash entries of one depot, read from its files (read only)
    param([string]$Id)
    if ($Id -eq [string]$script:Config.ActiveDepot) {
        return @{ Transactions = @($script:Transactions.ToArray()); Cash = @($script:Cash.Entries.ToArray()) }
    }
    $dir = if ($Id) { Join-Path $script:DepotDir $Id } else { $script:DataDir }
    $tx = @(Load-JsonState -Path (Join-Path $dir "transactions.json") -DefaultValue @() | Where-Object { $null -ne $_ -and $_.Type })
    $cash = Load-JsonState -Path (Join-Path $dir "cash.json") -DefaultValue $null
    return @{ Transactions = $tx; Cash = @($(if ($null -ne $cash) { @($cash.Entries) | Where-Object { $null -ne $_ } })) }
}

function Get-FeeRows {
    $base = [string]$script:Config.Currency
    $fb = @{}
    foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
    $hist = Get-FxHistoryMap
    $priv = [bool]$script:Config.PrivacyMode
    $money = { param([double]$v) Protect-Amount -Text ("{0:N2}" -f $v) -On $priv }
    $rows = @(); $approx = $false
    $totals = @{}
    foreach ($d in @(Get-DepotList)) {
        $b = Get-DepotBookings -Id ([string]$d.Id)
        foreach ($y in @(Get-FeeOverview -Transactions $b.Transactions -CashEntries $b.Cash -Base $base -History $hist -FallbackFromEur $fb)) {
            if ($y.Approx) { $approx = $true }
            $rows += [PSCustomObject]@{ Year = $y.Year; Depot = [string]$d.Name; Data = $y }
            if (-not $totals.ContainsKey($y.Year)) { $totals[$y.Year] = @{ O = 0.0; A = 0.0; I = 0.0; N = 0; Depots = 0 } }
            $t = $totals[$y.Year]; $t.O += $y.OrderFees; $t.A += $y.AccountFees; $t.I += $y.Interest; $t.N += $y.Orders; $t.Depots++
        }
    }
    $out = @()
    foreach ($yr in @($totals.Keys | Sort-Object -Descending)) {
        foreach ($r in @($rows | Where-Object { $_.Year -eq $yr })) {
            $x = $r.Data
            $out += ,@([string]$yr, $r.Depot, [string]$x.Orders, (& $money $x.OrderFees), (& $money $x.AccountFees), (& $money ($x.OrderFees + $x.AccountFees)), (& $money $x.Interest))
        }
        $t = $totals[$yr]
        if ($t.Depots -gt 1) { $out += ,@([string]$yr, (Tr "Alle Depots"), [string]$t.N, (& $money $t.O), (& $money $t.A), (& $money ($t.O + $t.A)), (& $money $t.I)) }
    }
    return @{ Rows = $out; Approx = $approx; Base = $base }
}

function Get-BrokerFeeRows {
    # all depots together, per year and broker (10.4)
    $base = [string]$script:Config.Currency
    $fb = @{}
    foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
    $priv = [bool]$script:Config.PrivacyMode
    $money = { param([double]$v) Protect-Amount -Text ("{0:N2}" -f $v) -On $priv }
    $all = @(foreach ($d in @(Get-DepotList)) { (Get-DepotBookings -Id ([string]$d.Id)).Transactions })
    $rows = @(); $approx = $false
    foreach ($r in @(Get-BrokerFeeOverview -Transactions $all -Base $base -History (Get-FxHistoryMap) -FallbackFromEur $fb)) {
        if ($r.Approx) { $approx = $true }
        $name = if ($r.Broker) { $r.Broker } else { Tr "(ohne Broker)" }
        $rows += ,@([string]$r.Year, $name, [string]$r.Orders, (& $money $r.Volume), (& $money $r.Fees), (& $money $r.PerOrder), ("{0:N2} %" -f $r.Pct))
    }
    return @{ Rows = $rows; Approx = $approx; Base = $base }
}

function Set-GoalsGridMode {
    # same seven columns, other headings
    param([bool]$ByBroker)
    $g = $script:GoalCtl.Grid
    $heads = if ($ByBroker) { @("Jahr", "Broker", "Orders", "Volumen", "Ordergebühren", "je Order", "vom Volumen") }
             else { @("Jahr", "Depot", "Orders", "Ordergebühren", "Kontogebühren", "Kosten gesamt", "Zinsen") }
    for ($i = 0; $i -lt $heads.Count; $i++) { $g.Columns[$i].HeaderText = Tr $heads[$i] }
}

# ==============================================================================
# goals
# ==============================================================================
function Get-DividendForecast {
    # expected dividends of the next 12 months for one depot (default: the open one), from the
    # same data as the analysis page. Loading = positions without data yet.
    param([string]$Base, $Holdings = $null)
    if ($null -eq $Holdings) { $Holdings = $script:Portfolio }
    $today = (Get-Date).ToString("yyyy-MM-dd")
    $res = @{ Income = 0.0; Loading = 0; Positions = 0 }
    foreach ($k in @($Holdings.Keys)) {
        $sym = ([string]$k).ToUpper()
        $sh = [double]$Holdings[$k].Shares
        if ($sh -le 0) { continue }
        $res.Positions++
        $dh = $script:DivHist[$sym]
        if ($null -eq $dh -or $dh.Failed) { $res.Loading++; continue }
        $st = Get-DividendStats -Dividends $dh.Divs -AsOf $today
        if ($null -eq $st) { continue }
        $cur = if ($dh.Currency) { [string]$dh.Currency } else { Get-InstrumentCurrency $sym }
        if (-not $cur) { $cur = [string]$Holdings[$k].Currency }
        foreach ($pj in @(Get-DividendProjection -Dividends $dh.Divs -AsOf $today -Stats $st)) {
            $res.Income += [double](Convert-CurrencyValue -Amount ([double]$pj.Amount * $sh) -FromCurrency $cur -ToCurrency $Base)
        }
    }
    return $res
}

function Get-DepotHoldings {
    # symbol -> position of one depot; the open one from memory, others from their file (read only)
    param([string]$Id)
    if ($Id -eq [string]$script:Config.ActiveDepot) { return $script:Portfolio }
    $dir = if ($Id) { Join-Path $script:DepotDir $Id } else { $script:DataDir }
    $res = @{}
    $raw = Load-JsonState -Path (Join-Path $dir "portfolio.json") -DefaultValue $null
    if ($null -ne $raw) {
        foreach ($prop in $raw.PSObject.Properties) {
            if ($null -eq $prop.Value) { continue }
            $cur = Get-NormalizedCurrencyCode ([string]$prop.Value.Currency)
            if (-not $cur) { $cur = "EUR" }
            $res[$prop.Name.ToUpper()] = [PSCustomObject]@{ Ticker = $prop.Name.ToUpper(); Shares = [double]$prop.Value.Shares; AvgPrice = [double]$prop.Value.AvgPrice; Currency = $cur }
        }
    }
    return $res
}

function Get-HoldingsValue {
    # market value in Base. Missing = positions without a quote or exchange rate (then Value is only a part)
    param($Holdings, [string]$Base)
    $res = @{ Value = 0.0; Missing = 0; Cached = 0; Count = 0 }
    foreach ($k in @($Holdings.Keys)) {
        $sym = ([string]$k).ToUpper()
        $sh = [double]$Holdings[$k].Shares
        if ($sh -le 0) { continue }
        $res.Count++
        $q = $script:QuoteStore[$sym]
        if ($null -eq $q -or [double]$q.Price -le 0) { $res.Missing++; continue }
        $cur = [string]$q.Currency
        if ($cur -ne "EUR" -and $cur -ne $Base -and -not $script:FxFromEur.ContainsKey($cur)) { $res.Missing++; continue }
        if ([bool]$q.FromCache) { $res.Cached++ }
        $res.Value += $sh * (Convert-CurrencyValue -Amount ([double]$q.Price) -FromCurrency $cur -ToCurrency $Base)
    }
    return $res
}

function Get-GoalRows {
    # one row per depot and, with several depots, one for all together (Id "*")
    param([string]$Base)
    $rows = @()
    $sum = @{ Value = 0.0; Missing = 0; Cached = 0; Income = 0.0; Loading = 0 }
    foreach ($d in @(Get-DepotList)) {
        $h = Get-DepotHoldings -Id ([string]$d.Id)
        $v = Get-HoldingsValue -Holdings $h -Base $Base
        $f = Get-DividendForecast -Base $Base -Holdings $h
        $goal = Get-DepotGoal -Goals $script:Config.DepotGoals -Id ([string]$d.Id)
        $rows += [PSCustomObject]@{ Id = [string]$d.Id; Name = [string]$d.Name; Value = $v.Value; Missing = $v.Missing; Cached = $v.Cached; ValueGoal = $goal.Value; Income = $f.Income; Loading = $f.Loading; DividendGoal = $goal.Dividend }
        $sum.Value += $v.Value; $sum.Missing += $v.Missing; $sum.Cached += $v.Cached; $sum.Income += $f.Income; $sum.Loading += $f.Loading
    }
    if ($rows.Count -gt 1) {
        $rows += [PSCustomObject]@{ Id = "*"; Name = (Tr "Alle Depots"); Value = $sum.Value; Missing = $sum.Missing; Cached = $sum.Cached; ValueGoal = [double]$script:Config.GoalAllValue; Income = $sum.Income; Loading = $sum.Loading; DividendGoal = [double]$script:Config.GoalAllDividend }
    }
    return $rows
}

function Start-GoalDataLoad {
    # quotes for symbols that only other depots hold (the regular refresh does not
    # ask for them) and dividend histories for all depots, both in the background
    $all = @{}
    foreach ($d in @(Get-DepotList)) {
        $h = Get-DepotHoldings -Id ([string]$d.Id)
        foreach ($k in @($h.Keys)) { if ([double]$h[$k].Shares -gt 0) { $all[([string]$k).ToUpper()] = $h[$k] } }
    }
    $live = @{}
    foreach ($s in @(@($script:Portfolio.Keys) + @($script:Config.Watchlist))) { if ($s) { $live[([string]$s).ToUpper()] = $true } }
    $urls = @{}
    foreach ($s in @($all.Keys)) { if (-not $live.ContainsKey($s)) { $urls[$s] = Get-ChartUrl -Symbol $s -Interval "1h" -Range "5d" -PrePost } }
    if ($urls.Count -gt 0) {
        Start-FetchJob -Urls @($urls.Values) -MaxConcurrency 4 -Context @{ Urls = $urls } -OnComplete {
            param($Box, $Ctx)
            foreach ($s in @($Ctx.Urls.Keys)) {
                $r = Get-ChartResult $Box.Results[$Ctx.Urls[$s]]
                if ($null -eq $r) { continue }
                try { Update-QuoteFromResult -Sym $s -R $r -RsiPeriod ([int]$script:Config.RsiPeriod) }
                catch { Write-WidgetLog "Goal quote ${s}: $($_.Exception.Message)" "WARN" }
            }
            if ($null -ne $script:GoalCtl) { Update-GoalsView }
        }
    }
    Start-DividendLoad -Positions $all
}

function Update-GoalsView {
    $gc = $script:GoalCtl
    if ($null -eq $gc) { return }
    $base = [string]$script:Config.Currency
    $priv = [bool]$script:Config.PrivacyMode
    $money = { param([double]$v) Protect-Amount -Text ("{0:N0}" -f $v) -On $priv }
    $dash = [string][char]0x2013
    $rows = @(Get-GoalRows -Base $base)
    $gg = $gc.Goals
    # goal cells are only filled when the rows are new: a later refresh must not overwrite typing
    $fresh = ($gg.Rows.Count -ne $rows.Count)
    if ($fresh) {
        $gg.Rows.Clear()
        foreach ($r in $rows) {
            $i = $gg.Rows.Add()
            $gg.Rows[$i].Tag = $r.Id
            $gg.Rows[$i].Cells["Depot"].Value = $r.Name
            foreach ($pair in @(@("ValueGoal", $r.ValueGoal), @("DivGoal", $r.DividendGoal))) {
                $gg.Rows[$i].Cells[$pair[0]].Value = if ($priv) { Protect-Amount -Text "0" -On $true } elseif ([double]$pair[1] -gt 0) { ([double]$pair[1]).ToString("0.##") } else { "" }
            }
            if ($r.Id -eq "*") { $gg.Rows[$i].DefaultCellStyle.Font = $fontUiBold }
        }
    }
    $missing = 0; $cached = 0; $loading = 0
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $r = $rows[$i]; $row = $gg.Rows[$i]
        if ($r.Id -ne "*") { $missing += $r.Missing; $cached += $r.Cached; $loading += $r.Loading }
        # incomplete sums are not shown as a number: they would look like a loss
        $row.Cells["Value"].Value = if ($r.Missing -gt 0) { $dash } else { (& $money $r.Value) + $(if ($r.Cached -gt 0) { " *" } else { "" }) }
        $row.Cells["Income"].Value = (& $money $r.Income) + $(if ($r.Loading -gt 0) { " +" } else { "" })
        $saved = if ($r.Id -eq "*") { @([double]$script:Config.GoalAllValue, [double]$script:Config.GoalAllDividend) } else { $g0 = Get-DepotGoal -Goals $script:Config.DepotGoals -Id $r.Id; @($g0.Value, $g0.Dividend) }
        $pv = if ($r.Missing -gt 0) { $null } else { Get-GoalProgress -Current $r.Value -Target $saved[0] }
        $pd = Get-GoalProgress -Current $r.Income -Target $saved[1]
        foreach ($pair in @(@("ValuePct", $pv), @("DivPct", $pd))) {
            $cell = $row.Cells[$pair[0]]
            $cell.Tag = $pair[1]
            $cell.Value = if ($null -eq $pair[1]) { "" } else { "{0:N0} %" -f $pair[1].Pct }
            $cell.ToolTipText = if ($null -eq $pair[1]) { "" } elseif ($pair[1].Reached) { Tr "Ziel erreicht" } else { (Tr "es fehlen") + " " + (& $money $pair[1].Remaining) + " " + $base }
        }
    }
    $got = [double](Get-RealizedTotal -Year (Get-Date).Year -Type "Dividende")
    $info = @((Tr "In diesem Depot dieses Jahr gebucht: {0}") -f (Protect-Amount -Text ("{0:N2} {1}" -f $got, $base) -On $priv))
    if ($missing -gt 0) { $info += (Tr "{0} Position(en) ohne Kurs") -f $missing }
    if ($cached -gt 0) { $info += Tr "* mit zwischengespeicherten Kursen" }
    if ($loading -gt 0) { $info += (Tr "+ Dividendendaten fehlen noch für {0} Position(en)") -f $loading }
    $gc.Lbl3.Text = $info -join "   |   "
    $gg.ClearSelection()
    $gg.Invalidate()

    $byBroker = ($gc.Group.SelectedIndex -eq 1)
    Set-GoalsGridMode $byBroker
    $fr = if ($byBroker) { Get-BrokerFeeRows } else { Get-FeeRows }
    $gc.Grid.Rows.Clear()
    foreach ($r in @($fr.Rows)) { [void]$gc.Grid.Rows.Add([object[]]$r) }
    $gc.Note.Text = if ($byBroker) { (Tr "Beträge in {0}. Nur Käufe und Verkäufe, alle Depots. Broker vergibst du in der Transaktionshistorie.") -f $fr.Base }
                    else { (Tr "Beträge in {0}. Gebühren aus Buchungen und Cash-Konto, Zinsen aus dem Cash-Konto.") -f $fr.Base }
    if ($fr.Approx) { $gc.Note.Text += " " + (Tr "Teilweise mit heutigem Wechselkurs gerechnet (Tageskurse lädt die Analyse).") }
}

function Save-GoalsFromGrid {
    # -> "" or an error text; nothing is saved when one cell is not a number
    $gg = $script:GoalCtl.Goals
    [void]$gg.EndEdit()
    $new = @()
    foreach ($row in @($gg.Rows)) {
        $vals = @()
        foreach ($col in @("ValueGoal", "DivGoal")) {
            $t = ([string]$row.Cells[$col].Value).Trim()
            if ($t -and -not (Test-DecimalInput $t)) { return ((Tr "Bitte eine Zahl eingeben.") + " (" + [string]$row.Cells["Depot"].Value + ": " + $t + ")") }
            $vals += [math]::Max(0.0, $(if ($t) { Parse-DecimalInput $t } else { 0.0 }))
        }
        $new += ,@([string]$row.Tag, $vals[0], $vals[1])
    }
    foreach ($n in $new) {
        if ($n[0] -eq "*") { $script:Config.GoalAllValue = [double]$n[1]; $script:Config.GoalAllDividend = [double]$n[2] }
        else { $script:Config.DepotGoals = Set-DepotGoal -Goals $script:Config.DepotGoals -Id $n[0] -Value $n[1] -Dividend $n[2] }
    }
    Save-Config
    return ""
}

function Write-GoalBarCell {
    # percent cells of the goal table: number with a bar underneath
    param($Grid, $E)
    if ($E.RowIndex -lt 0 -or $E.ColumnIndex -lt 0) { return }
    $name = $Grid.Columns[$E.ColumnIndex].Name
    if ($name -ne "ValuePct" -and $name -ne "DivPct") { return }
    $prog = $Grid.Rows[$E.RowIndex].Cells[$E.ColumnIndex].Tag
    if ($null -eq $prog) { return }
    $E.PaintBackground($E.CellBounds, $false)
    $b = $E.CellBounds
    $x = $b.X + (S 6); $w = [math]::Max((S 10), $b.Width - (S 12))
    $col = if ($prog.Reached) { $colGreen } else { $script:Pal.Accent }
    $track = New-Object System.Drawing.SolidBrush($script:Pal.Input); $fill = New-Object System.Drawing.SolidBrush($col)
    try {
        $E.Graphics.FillRectangle($track, $x, ($b.Bottom - (S 7)), $w, (S 4))
        $E.Graphics.FillRectangle($fill, $x, ($b.Bottom - (S 7)), [int]($w * $prog.BarPct / 100.0), (S 4))
        $r = New-Object System.Drawing.Rectangle($x, $b.Y, $w, ($b.Height - (S 7)))
        [System.Windows.Forms.TextRenderer]::DrawText($E.Graphics, [string]$E.FormattedValue, $fontUi, $r, $script:Pal.Text, [System.Windows.Forms.TextFormatFlags]"Right, VerticalCenter")
    } finally { $track.Dispose(); $fill.Dispose() }
    $E.Handled = $true
}

function Show-GoalsCostsDialog {
    $dlg = New-DialogForm -Title "Ziele und Kosten" -W (S 760) -H (S 540) -Key "GoalsCosts2"
    $base = [string]$script:Config.Currency
    $priv = [bool]$script:Config.PrivacyMode
    [void](New-V8Label $dlg ((Tr "Ziele je Depot in {0} - in die Ziel-Spalten tippen (leer = kein Ziel)") -f $base) (S 12) (S 14) (S 342))
    $bSave = New-V8Button $dlg (Tr "Ziele speichern") (S 490) (S 8) (S 130)
    $bCalc = New-V8Button $dlg (Tr "Neu berechnen") (S 628) (S 8) (S 120)
    $bPlan = New-V8Button $dlg (Tr "Sparrechner ...") (S 360) (S 8) (S 122)
    $bPlan.Tag = $dlg
    $bPlan.Add_Click({ param($sender, $e) Show-SavingsCalcDialog -Owner $sender.Tag })
    $gg = New-V8Grid $dlg (S 12) (S 42) (S 736) (S 150) -Editable
    $gg.AllowUserToResizeRows = $false
    $gg.RowTemplate.Height = S 28
    foreach ($c in @(@("Depot", "Depot", 120), @("Value", "Depotwert", 90), @("ValueGoal", "Ziel Wert", 85), @("ValuePct", "Stand", 90), @("Income", "Div. 12 Monate", 100), @("DivGoal", "Ziel Dividenden", 95), @("DivPct", "Stand ", 90))) {
        if ($c[0] -in @("ValueGoal", "DivGoal")) { Add-V8Column $gg $c[0] $c[1] $c[2] } else { Add-V8Column $gg $c[0] $c[1] $c[2] -ReadOnly }
    }
    foreach ($n in @("Value", "ValueGoal", "Income", "DivGoal")) { $gg.Columns[$n].DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight }
    foreach ($n in @("ValueGoal", "DivGoal")) { $gg.Columns[$n].DefaultCellStyle.BackColor = $script:Pal.Input; $gg.Columns[$n].ReadOnly = $priv }
    $bSave.Enabled = (-not $priv)
    $gg.Add_CellPainting({ param($s, $e) Write-GoalBarCell -Grid $s -E $e })
    $l3 = New-V8Label $dlg "" (S 12) (S 198) (S 736) (S 32) -Muted
    [void](New-V8Label $dlg (Tr "Kosten und Zinsen je Jahr") (S 12) (S 238) (S 400))
    $cbGroup = New-V8Combo $dlg @((Tr "je Depot"), (Tr "je Broker")) (Tr "je Depot") (S 598) (S 233) (S 150)
    $cbGroup.AccessibleName = Tr "Gruppierung"
    $g = New-V8Grid $dlg (S 12) (S 262) (S 736) (S 222)
    $cols = @(@("Year", "Jahr", 50), @("Depot", "Depot", 120), @("Orders", "Orders", 50), @("OrderFees", "Ordergebühren", 90), @("AccFees", "Kontogebühren", 90), @("Fees", "Kosten gesamt", 90), @("Interest", "Zinsen", 80))
    foreach ($c in $cols) { Add-V8Column $g $c[0] $c[1] $c[2] -ReadOnly }
    foreach ($n in @("Orders", "OrderFees", "AccFees", "Fees", "Interest")) { $g.Columns[$n].DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight }
    $note = New-V8Label $dlg "" (S 12) (S 492) (S 620) (S 40) -Muted
    $no = New-V8Button $dlg (Tr "Schließen") (S 652) (S 502) (S 96)
    $no.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $dlg.CancelButton = $no
    $script:GoalCtl = @{ Dlg = $dlg; Goals = $gg; Lbl3 = $l3; Grid = $g; Note = $note; Group = $cbGroup }
    $cbGroup.Add_SelectedIndexChanged({ Update-GoalsView })
    $bSave.Add_Click({
        $err = Save-GoalsFromGrid
        if ($err) { Show-InfoBox $err (Tr "Ziele und Kosten"); return }
        Update-GoalsView
        Set-TransientStatus (Tr "Ziele gespeichert") 3
    })
    $bCalc.Add_Click({ if (-not $script:SmokeMode) { Start-GoalDataLoad }; Update-GoalsView })
    $dlg.Add_Shown({
        if (-not $script:SmokeMode) { Start-GoalDataLoad }
        Update-GoalsView
    })
    # dividend data arrives in the background: look again for a short while
    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 4000
    $script:GoalTicks = 0
    $timer.Add_Tick({ param($sender, $e) $script:GoalTicks++; if ($null -ne $script:GoalCtl -and -not $script:GoalCtl.Goals.IsCurrentCellInEditMode) { Update-GoalsView }; if ($script:GoalTicks -ge 3) { $sender.Stop() } })
    $timer.Start()
    [void]$dlg.ShowDialog($form)
    $timer.Stop(); $timer.Dispose()
    $dlg.Dispose()
    $script:GoalCtl = $null
}

# ==============================================================================
# watchlist as CSV
# ==============================================================================
function Get-WatchlistCsvRows {
    foreach ($w in @($script:Config.Watchlist)) {
        $u = ([string]$w).ToUpper()
        if (-not $u) { continue }
        $groups = @($script:Config.WatchGroups | Where-Object { $null -ne $_ -and $_.Name -and @($_.Symbols | ForEach-Object { ([string]$_).ToUpper() }) -contains $u } | ForEach-Object { [string]$_.Name })
        $ot = Get-OwnTarget $u
        [PSCustomObject]@{ Ticker = $u; Groups = $groups; Target = $(if ($null -ne $ot) { [double]$ot.Price } else { 0.0 }); Currency = $(if ($null -ne $ot) { [string]$ot.Currency } else { "" }); Note = (Get-TickerNote $u) }
    }
}

function Export-WatchlistCsv {
    param([string]$Path = "")
    if (-not $Path) {
        $sfd = New-Object System.Windows.Forms.SaveFileDialog
        $sfd.Filter = "CSV (*.csv)|*.csv"; $sfd.FileName = "TerminalWidget-Watchlist.csv"
        if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $Path = $sfd.FileName }
        $sfd.Dispose()
        if (-not $Path) { return }
    }
    try {
        $rows = @(Get-WatchlistCsvRows)
        [System.IO.File]::WriteAllText($Path, (ConvertTo-WatchlistCsv $rows), (New-Object System.Text.UTF8Encoding($true)))
        Set-TransientStatus ((Tr "{0} Ticker exportiert") -f $rows.Count) 4
    } catch { Show-InfoBox ((Tr "Export fehlgeschlagen:") + " " + $_.Exception.Message) "Watchlist" }
}

function Import-WatchlistRows {
    # only adds: nothing is removed from the watchlist or from groups; a target
    # price or note in the file replaces the one stored for that ticker
    param($Rows)
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($w in @($script:Config.Watchlist)) { if ($w) { $list.Add(([string]$w).ToUpper()) } }
    $added = 0
    foreach ($r in @($Rows)) {
        $u = [string]$r.Ticker
        if (-not $list.Contains($u)) { $list.Add($u); $added++ }
        foreach ($gr in @($r.Groups)) { $script:Config.WatchGroups = Set-WatchGroupMember -Groups @($script:Config.WatchGroups) -Group $gr -Symbol $u -In $true }
        if ([double]$r.Target -gt 0) {
            $cur = if ([string]$r.Currency) { [string]$r.Currency } else { Get-PriceCurrency $u }
            Set-OwnTarget -Sym $u -Price ([double]$r.Target) -Currency $cur
        }
        if ([string]$r.Note) { Set-TickerNote -Ticker $u -Text ([string]$r.Note) }
    }
    $script:Config.Watchlist = $list.ToArray()
    Save-Config
    return $added
}

function Import-WatchlistCsv {
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "CSV (*.csv;*.txt)|*.csv;*.txt"
    $path = ""
    if ($ofd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $path = $ofd.FileName }
    $ofd.Dispose()
    if (-not $path) { return }
    try {
        if ((Get-Item $path).Length -gt 1MB) { throw (Tr "Die Datei ist zu groß.") }
        $res = ConvertFrom-WatchlistCsv ([System.IO.File]::ReadAllText($path))
    } catch { Show-InfoBox ((Tr "Datei nicht lesbar:") + " " + $_.Exception.Message) "Watchlist"; return }
    if (@($res.Rows).Count -eq 0) { Show-InfoBox (Tr "Keine Ticker gefunden. Erwartet wird eine Kopfzeile mit der Spalte 'Ticker'.") "Watchlist"; return }
    $have = @($script:Config.Watchlist | ForEach-Object { ([string]$_).ToUpper() })
    $new = @($res.Rows | Where-Object { $have -notcontains $_.Ticker }).Count
    $msg = (Tr "{0} Zeilen: {1} neue Ticker, {2} übersprungen.`r`nZielkurse und Notizen aus der Datei ersetzen vorhandene. Es wird nichts gelöscht. Importieren?") -f @($res.Rows).Count, $new, $res.Skipped
    if (-not (Confirm-Action -Text $msg -Title "Watchlist")) { return }
    [void](Backup-DataFiles -Reason "vor_watchlist_import")
    $n = Import-WatchlistRows -Rows $res.Rows
    Update-WatchGroupCombo
    Refresh-AllMarketData
    Update-AllUiViews
    Set-TransientStatus ((Tr "{0} neue Ticker importiert") -f $n) 5
}

# ---- 20.13: depot transfer ----
function Invoke-DepotTransfer {
    # moves all bookings and the position of one ticker from the open depot to another depot
    param([string]$Ticker, [string]$TargetId)
    $srcId = [string]$script:Config.ActiveDepot
    if ($TargetId -eq $srcId) { return "Quelle und Ziel sind dasselbe Depot." }
    $dirOf = { param($id) if (-not $id) { $script:DataDir } else { Join-Path $script:DepotDir $id } }
    $tDir = & $dirOf $TargetId
    if (-not (Test-Path $tDir)) { New-Item -ItemType Directory -Path $tDir -Force | Out-Null }
    $tPortPath = Join-Path $tDir "portfolio.json"; $tTxPath = Join-Path $tDir "transactions.json"
    [void](Backup-DataFiles -Reason "vor_depotuebertrag")
    $tTx = @(Load-JsonState -Path $tTxPath -DefaultValue @() | ForEach-Object { $_ } | Where-Object { $null -ne $_ })
    $tPort = @{}
    $raw = Load-JsonState -Path $tPortPath -DefaultValue $null
    if ($null -ne $raw) { foreach ($prop in $raw.PSObject.Properties) { if ($null -ne $prop.Value) { $tPort[$prop.Name.ToUpper()] = $prop.Value } } }
    $r = Move-TickerBetweenDepots -SourceTx $script:Transactions.ToArray() -SourcePort $script:Portfolio -TargetTx $tTx -TargetPort $tPort -Ticker $Ticker -FromName (Get-DepotName $srcId)
    if ($r.Moved -eq 0 -and -not $r.HadPosition) { return "Für $Ticker gibt es weder Buchungen noch eine Position." }
    # target first; the source only changes after that was written
    Save-JsonState -Path $tTxPath -Data @($r.TargetTx)
    Save-JsonState -Path $tPortPath -Data $r.TargetPort
    $script:Transactions = New-Object System.Collections.Generic.List[PSObject]
    foreach ($t in @($r.SourceTx)) { $script:Transactions.Add($t) }
    $script:Portfolio = @{}
    foreach ($k in $r.SourcePort.Keys) { $script:Portfolio[$k] = $r.SourcePort[$k] }
    Save-Transactions
    Save-JsonState -Path $script:PortfolioPath -Data $script:Portfolio
    Write-WidgetLog ("Depot transfer: {0} ({1} bookings) from '{2}' to '{3}'" -f $Ticker, $r.Moved, (Get-DepotName $srcId), (Get-DepotName $TargetId))
    Refresh-AllMarketData
    Update-AllUiViews
    return $(if ($r.Warning) { $r.Warning } else { "" })
}

function Show-DepotTransferDialog {
    $depots = @(Get-DepotList | Where-Object { [string]$_.Id -ne [string]$script:Config.ActiveDepot })
    if ($depots.Count -eq 0) { Show-InfoBox -Text "Es gibt nur ein Depot. Lege zuerst über die Depot-Auswahl ein zweites an." -Title "Depotübertrag"; return }
    $tickers = @(@($script:Portfolio.Keys) + @($script:Transactions | ForEach-Object { $_.Ticker }) | Where-Object { $_ } | Sort-Object -Unique)
    if ($tickers.Count -eq 0) { Show-InfoBox -Text "Dieses Depot enthält keine Positionen." -Title "Depotübertrag"; return }
    $p = $script:Pal
    $sd = New-StandardDialog -Title "Depotübertrag" -Subtitle ("Von '{0}' in ein anderes Depot" -f (Get-DepotName ([string]$script:Config.ActiveDepot))) -W 420 -BodyH 76 -OkText "Übertragen"
    $dlg = $sd.Dlg
    $mk = {
        param($text, $y, $items)
        $l = New-Object System.Windows.Forms.Label; $l.SetBounds(0, ($y + (S 2)), (UiPx LabelW), (UiPx LabelH)); $l.Text = $text; $l.ForeColor = $p.Muted
        $c = New-Object System.Windows.Forms.ComboBox; $c.SetBounds((UiPx LabelW), $y, (UiPx FieldW), (UiPx InputH)); $c.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $c.BackColor = $p.Input; $c.ForeColor = $p.Text; $c.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        foreach ($i in $items) { [void]$c.Items.Add($i) }
        if ($c.Items.Count -gt 0) { $c.SelectedIndex = 0 }
        $sd.Body.Controls.Add($l); $sd.Body.Controls.Add($c)
        return $c
    }
    $cmbT = & $mk "Wertpapier" 4 $tickers
    $cmbD = & $mk "Zieldepot" (4 + (UiPx RowStep)) @($depots | ForEach-Object { $_.Name })
    $dlg.Tag.Validate = { param($t) "" }
    if ($dlg.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
        $tk = [string]$cmbT.SelectedItem
        $target = $depots[$cmbD.SelectedIndex]
        $dlg.Dispose()
        if (-not (Confirm-Action -Text ("{0} mit allen Buchungen und der Position nach '{1}' übertragen?`r`n`r`nVorher wird ein Backup angelegt." -f $tk, $target.Name) -Title "Depotübertrag")) { return }
        $msg = Invoke-DepotTransfer -Ticker $tk -TargetId ([string]$target.Id)
        if ($msg) { Show-InfoBox -Text $msg -Title "Depotübertrag" } else { Set-TransientStatus ("{0} nach '{1}' übertragen" -f $tk, $target.Name) 5 }
    } else { $dlg.Dispose() }
}

function Show-KestDialog {
    # 20.14: estimate of the Austrian capital gains tax for one year (from the realized report)
    $y = Read-TextInput -Title "Steuer-Schätzung (KESt)" -Prompt "Für welches Jahr?" -Value ([string](Get-Date).Year) -Validate { param($t) $v = 0; if (-not [int]::TryParse($t.Trim(), [ref]$v) -or $v -lt 2000 -or $v -gt 2100) { "Bitte ein Jahr wie 2026 eingeben." } else { "" } }
    if (-not $y) { return }
    $base = [string]$script:Config.Currency; if (-not $base) { $base = "EUR" }
    try {
        $fb = @{}
        foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
        $rep = Get-RealizedReport -Transactions $script:Transactions.ToArray() -Year ([int]$y) -Base $base -History (Get-FxHistoryMap) -FallbackFromEur $fb -Splits (Get-SplitMap)
        $est = Get-KestEstimate -Report $rep
        $txt = Format-KestReport -Est $est
        if (@($rep.Warnings).Count -gt 0) { $txt += "`r`n`r`nHinweise aus dem Jahresreport:`r`n  " + (@($rep.Warnings) -join "`r`n  ") }
    } catch { $txt = "Die Schätzung ging schief: " + $_.Exception.Message; Write-WidgetLog "KESt: $($_.Exception.Message)" "WARN" }
    if ($script:SmokeMode) { Write-WidgetLog ("KESt`r`n" + $txt); return }
    Show-HelpTextDialog -Title ("Steuer-Schätzung (KESt) {0}" -f $y) -Text $txt
}

# ---- menu ----
Add-BarLine $mbPort
[void](Add-BarItem $mbPort "Steuer-Schätzung (KESt) ..." { Show-KestDialog })
[void](Add-BarItem $mbPort "Position in anderes Depot übertragen ..." { Show-DepotTransferDialog })
[void](Add-BarItem $mbPort "Ziele und Kosten ..." { Show-GoalsCostsDialog })
[void](Add-BarItem $mbPort "Watchlist exportieren (CSV) ..." { Export-WatchlistCsv })
[void](Add-BarItem $mbPort "Watchlist importieren (CSV) ..." { Import-WatchlistCsv })

# ==============================================================================
# v11.4: one position in detail
# ==============================================================================
function Test-HasPosition {
    param([string]$Ticker)
    $sym = ([string]$Ticker).ToUpper()
    if (-not $sym) { return $false }
    if ($script:Portfolio.ContainsKey($sym)) { return $true }
    foreach ($t in $script:Transactions) { if (([string]$t.Ticker).ToUpper() -eq $sym) { return $true } }
    return $false
}

function Get-DepotShareOf {
    # share of one position in the depot value in percent (NaN without prices)
    param([string]$Ticker, [string]$Base)
    $sum = 0.0; $own = [double]::NaN
    foreach ($k in @($script:Portfolio.Keys)) {
        $px = Get-AnalysisPriceNow -Sym ([string]$k) -Base $Base
        if ([double]::IsNaN($px)) { continue }
        $v = [double]$script:Portfolio[$k].Shares * $px
        $sum += $v
        if (([string]$k).ToUpper() -eq $Ticker) { $own = $v }
    }
    if ($sum -le 0 -or [double]::IsNaN($own)) { return [double]::NaN }
    return $own / $sum * 100.0
}

function Update-PositionView {
    $c = $script:PosCtl
    if ($null -eq $c -or $c.Dlg.IsDisposed) { return }
    $sym = $c.Ticker
    $base = Get-AnalysisBase
    $fb = @{}
    foreach ($k in $script:FxFromEur.Keys) { $fb[$k] = [double]$script:FxFromEur[$k] }
    $pf = $script:Portfolio[$sym]
    $px = Get-AnalysisPriceNow -Sym $sym -Base $base
    $det = Get-PositionDetail -Transactions $script:Transactions.ToArray() -Ticker $sym -Base $base -History (Get-FxHistoryMap) -FallbackFromEur $fb `
        -Splits (Get-SplitMap) -PriceNow $px -PortfolioShares $(if ($null -ne $pf) { [double]$pf.Shares } else { -1.0 })
    $note = ""
    if (-not $det.HasBookings -and $null -ne $pf) {
        # no bookings: the figures of the portfolio editor (cost at today's rate)
        $det.Cost = Convert-CurrencyValue -Amount ([double]$pf.Shares * [double]$pf.AvgPrice) -FromCurrency ([string]$pf.Currency) -ToCurrency $base
        if ($det.Shares -gt 0) { $det.AvgCost = $det.Cost / $det.Shares }
        if (-not [double]::IsNaN($det.Value) -and $det.Cost -gt 0) { $det.Unreal = $det.Value - $det.Cost; $det.UnrealPct = $det.Unreal / $det.Cost * 100.0; $det.Total = $det.Unreal; $det.Pct = $det.UnrealPct }
        $note = "Keine Buchungen: Werte aus dem Portfolio-Editor, Einstand zum heutigen Wechselkurs."
    } elseif ($det.HasBookings -and $null -ne $pf -and [math]::Abs($det.BookedShares - [double]$pf.Shares) -gt 0.0001) {
        $note = "Das Portfolio zeigt eine andere Stückzahl als die Buchungen. Ergebnis und Einstand beruhen auf den Buchungen."
    }
    if ($det.Approx) { $note = ($note + " Teilweise mit heutigem statt historischem Wechselkurs gerechnet.").Trim() }
    $c.Detail = $det
    $priv = [bool]$script:Config.PrivacyMode
    $tiles = @(Get-PositionTiles -Detail $det -Base $base -Share (Get-DepotShareOf -Ticker $sym -Base $base) -Privacy $priv)
    foreach ($tl in $tiles) { $tl.Label = Tr-Status (Tr ([string]$tl.Label)); $tl.Sub = Tr-Status ([string]$tl.Sub) }
    $c.Tiles = $tiles
    $c.TilePanel.Invalidate()

    $q = $script:QuoteStore[$sym]
    $parts = @()
    if ($null -ne $q -and [double]$q.Price -gt 0) { $parts += ("{0} {1:N2} {2}  {3:+0.00;-0.00;0.00} %" -f (Tr "Kurs"), [double]$q.Price, [string]$q.Currency, [double]$q.ChangePct) }
    if ($det.FirstDate) { $parts += ("{0} {1} ({2} {3})" -f (Tr "erster Kauf"), (Format-IsoDateDe $det.FirstDate), $det.HoldDays, (Tr "Tage")) }
    $parts += ("{0} {1}" -f (Tr "Beträge in"), $base)
    $c.Head.Text = $parts -join "   ·   "
    $c.Note.Text = Tr $note

    $money = { param([double]$v) if ($priv) { Protect-Amount "0" $true } elseif ([math]::Abs($v) -lt 0.005) { "-" } else { "{0:N2}" -f $v } }
    $c.Years.Rows.Clear()
    foreach ($y in @($det.Years)) { [void]$c.Years.Rows.Add($y.Year, (& $money $y.Bought), (& $money $y.Sold), (& $money $y.Dividends), (& $money $y.Fees)) }
    $c.Brokers.Rows.Clear()
    foreach ($b in @($det.Brokers)) {
        $name = if ($b.Broker) { $b.Broker } else { Tr "ohne Angabe" }
        [void]$c.Brokers.Rows.Add($name, $(if ($priv) { Protect-Amount "0" $true } else { "{0:0.####}" -f $b.Shares }), $b.Orders, (& $money $b.Volume), (& $money $b.Fees))
    }
    $c.Bookings.Rows.Clear()
    foreach ($t in @($det.Bookings)) {
        [void]$c.Bookings.Rows.Add((Format-IsoDateDe ([string]$t.Date)), (Tr ([string]$t.Type)),
            $(if ($priv) { Protect-Amount "0" $true } elseif ([double]$t.Shares -gt 0) { "{0:0.####}" -f [double]$t.Shares } else { "-" }),
            $(if ($priv -and [string]$t.Type -eq "Dividende") { Protect-Amount "0" $true } else { "{0:N2}" -f [double]$t.Price }),
            $(if ($priv) { Protect-Amount "0" $true } else { "{0:N2}" -f [double]$t.Fee }), [string]$t.Currency, [string]$t.Broker, [string]$t.Note)
    }
    foreach ($g in @($c.Years, $c.Brokers, $c.Bookings)) { $g.ClearSelection() }
}

function Start-PositionRates {
    # historic exchange rates for the booking days (same numbers as the analysis)
    $c = $script:PosCtl
    if ($null -eq $c) { return }
    $own = @($script:Transactions | Where-Object { ([string]$_.Ticker).ToUpper() -eq $c.Ticker })
    if ($own.Count -eq 0) { return }
    $first = Get-EarliestBookingDate -Transactions $own
    if (-not $first) { return }
    $fromD = [DateTime]::ParseExact($first, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture).AddDays(-10)
    $curs = @(@($own | ForEach-Object { [string]$_.Currency }) + (Get-AnalysisBase))
    $urls = Get-AnalysisFxUrls -Currencies $curs -From $fromD.ToString("yyyy-MM-dd") -P1 ([DateTimeOffset]$fromD).ToUnixTimeSeconds() -P2 ([DateTimeOffset]((Get-Date).AddDays(1))).ToUnixTimeSeconds()
    if ($urls.Count -eq 0) { return }
    Start-FetchJob -Urls @($urls.Values) -MaxConcurrency 3 -Context @{ Fx = $urls; From = $fromD.ToString("yyyy-MM-dd") } -OnComplete {
        param($Box, $Ctx)
        Save-FxHistResults -Box $Box -FxUrls $Ctx.Fx -From $Ctx.From
        Update-PositionView
    }
}

function Show-PositionDialog {
    param([string]$Ticker, $Owner = $null)
    $sym = ([string]$Ticker).Trim().ToUpper()
    if (-not $sym -or $null -ne $script:PosCtl) { return }
    if (-not (Test-HasPosition $sym)) { Set-TransientStatus "$sym hat weder Position noch Buchungen" 4; return }
    $p = $script:Pal
    $aT = [System.Windows.Forms.AnchorStyles]::Top; $aB = [System.Windows.Forms.AnchorStyles]::Bottom
    $aL = [System.Windows.Forms.AnchorStyles]::Left; $aR = [System.Windows.Forms.AnchorStyles]::Right
    try { Ensure-SplitsLoaded -Tickers @($sym) } catch { Write-WidgetLog "Position splits: $($_.Exception.Message)" "WARN" }
    $dlg = New-DialogForm -Title "Position - $sym" -W (S 940) -H (S 600) -Key "Position"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $dlg.MaximizeBox = $true
    $dlg.MinimumSize = New-Object System.Drawing.Size((S 820), (S 520))
    $dlg.KeyPreview = $true
    $dlg.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $sender.Close() } })

    $q = $script:QuoteStore[$sym]
    $name = if ($null -ne $q -and $q.LongName -and [string]$q.LongName -ne $sym) { "$sym  ·  $($q.LongName)" } else { $sym }
    $title = New-V8Label $dlg $name (S 12) (S 10) (S 916) (S 20)
    $title.Font = $fontUiBold; $title.AutoEllipsis = $true; $title.Anchor = $aT -bor $aL -bor $aR
    $head = New-V8Label $dlg "" (S 12) (S 31) (S 916) (S 18) -Muted
    $head.AutoEllipsis = $true; $head.Anchor = $aT -bor $aL -bor $aR
    $tp = New-Object System.Windows.Forms.Panel
    $tp.SetBounds((S 12), (S 56), (S 916), (S 120)); $tp.Anchor = $aT -bor $aL -bor $aR
    Enable-DoubleBuffering -Control $tp
    $tp.Add_Paint({ param($sender, $e) Write-KpiTiles -G $e.Graphics -Panel $sender -Tiles $(if ($null -eq $script:PosCtl) { @() } else { @($script:PosCtl.Tiles | Where-Object { $null -ne $_ }) }) })
    $tp.Add_Resize({ param($sender, $e) $sender.Invalidate() })
    $dlg.Controls.Add($tp)

    $mkGrid = {
        param($Cols, [int]$X, [int]$Y, [int]$W, [int]$H, $Anchor)
        $g = New-Object System.Windows.Forms.DataGridView
        $g.SetBounds($X, $Y, $W, $H); $g.Anchor = $Anchor
        Style-DataGrid -Grid $g
        foreach ($cd in $Cols) {
            $ci = $g.Columns.Add($cd[0], (Tr $cd[1]))
            $g.Columns[$ci].FillWeight = [float](S $cd[2])
            if ($cd[3]) { $g.Columns[$ci].DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight }
        }
        $g.AutoSizeColumnsMode = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::Fill
        $dlg.Controls.Add($g)
        return $g
    }
    $lblY = New-V8Label $dlg (Tr "Je Jahr") (S 12) (S 212) (S 200)
    $lblB = New-V8Label $dlg (Tr "Je Broker") (S 482) (S 212) (S 200)
    $years = & $mkGrid @(@("Year", "Jahr", 56, $false), @("Bought", "Gekauft", 90, $true), @("Sold", "Verkauft", 90, $true), @("Divs", "Dividenden", 90, $true), @("Fees", "Gebühren", 76, $true)) (S 12) (S 232) (S 458) (S 108) ($aT -bor $aL)
    $brokers = & $mkGrid @(@("Broker", "Broker", 110, $false), @("Shares", "Stück", 70, $true), @("Orders", "Orders", 58, $true), @("Volume", "Volumen", 90, $true), @("Fees", "Gebühren", 76, $true)) (S 482) (S 232) (S 446) (S 108) ($aT -bor $aL -bor $aR)
    $lblK = New-V8Label $dlg (Tr "Buchungen") (S 12) (S 348) (S 200)
    $book = & $mkGrid @(@("Date", "Datum", 80, $false), @("Type", "Typ", 70, $false), @("Shares", "Stück", 72, $true), @("Price", "Kurs/Betrag", 90, $true), @("Fee", "Gebühr", 70, $true), @("Cur", "Whg", 46, $false), @("Broker", "Broker", 90, $false), @("Note", "Notiz", 180, $false)) (S 12) (S 368) (S 916) (S 160) ($aT -bor $aB -bor $aL -bor $aR)

    $note = New-V8Label $dlg "" (S 12) (S 534) (S 916) (S 18) -Muted
    $note.AutoEllipsis = $true; $note.Anchor = $aB -bor $aL -bor $aR
    $bChart = New-V8Button $dlg (Tr "Chart öffnen") (S 12) (S 560) (S 130)
    $bBook = New-V8Button $dlg (Tr "Buchung erfassen ...") (S 150) (S 560) (S 160)
    $bClose = New-V8Button $dlg (Tr "Schließen") (S 828) (S 560) (S 100)
    $bChart.Anchor = $aB -bor $aL; $bBook.Anchor = $aB -bor $aL; $bClose.Anchor = $aB -bor $aR
    $bClose.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.CancelButton = $bClose
    $bChart.Add_Click({
        $s0 = $script:PosCtl.Ticker
        $script:PosCtl.OpenChart = $s0
        $script:PosCtl.Dlg.Close()
    })
    $bBook.Add_Click({ Show-TransactionDialog -Ticker $script:PosCtl.Ticker; Update-PositionView })

    $script:PosCtl = @{ Dlg = $dlg; Ticker = $sym; TilePanel = $tp; Tiles = @(); Head = $head; Note = $note; Years = $years; Brokers = $brokers; Bookings = $book; Detail = $null; OpenChart = ""; Chart = $null; ViewButtons = @(); TableControls = @(); MouseX = -1; Loading = $false }
    Add-PositionChart -Dlg $dlg -TableControls @($lblY, $lblB, $lblK, $years, $brokers, $book)
    $dlg.Tag = $bClose
    $dlg.Add_Shown({ param($sender, $e) $sender.ActiveControl = $sender.Tag; Set-PositionView ([string]$script:Config.PosView); Update-PositionView; Start-PositionRates; Start-PositionHistory })   # no focus frame around a table
    try {
        [void]$dlg.ShowDialog($(if ($null -ne $Owner) { $Owner } else { $form }))
    } finally {
        $open = [string]$script:PosCtl.OpenChart
        $script:PosCtl = $null
        $dlg.Dispose()
    }
    if ($open) {
        if ($null -ne $script:AnaCtl -and -not $script:AnaCtl.Dlg.IsDisposed) { $script:AnaCtl.Dlg.Close() }
        Switch-ActiveTicker -NewTicker $open -SkipResolve $true
        if ([string]$script:Config.Layout -ne "Terminal") { Set-ActiveTab -TabName "Chart" }
    }
}
$script:PosCtl = $null

# ==============================================================================
# v11.6: savings calculator (own assumptions -> how the depot could grow)
# ==============================================================================
function Get-CalcAssumptions {
    $d = [ordered]@{ Return = 5.0; Spread = 2.0; Years = 15.0; Increase = 0.0; Inflation = 2.0 }
    $have = $script:Config.SavingsCalc
    if ($null -ne $have) {
        foreach ($k in @($d.Keys)) { if ($null -ne $have.PSObject.Properties[$k]) { $d[$k] = [double]$have.$k } }
    }
    return $d
}

function Get-CalcInput {
    param([string]$Key, [double]$Min, [double]$Max)
    $t = [string]$script:CalcCtl.Inputs[$Key].Text
    if (-not $t.Trim()) { return 0.0 }
    if (-not (Test-DecimalInput $t)) { return [double]::NaN }
    return [math]::Max($Min, [math]::Min($Max, (Parse-DecimalInput $t)))
}

function Get-CalcDateText {
    param([int]$Months)
    return (Get-Date).AddMonths($Months).ToString("MM.yyyy")
}

function Update-SavingsCalc {
    $c = $script:CalcCtl
    if ($null -eq $c -or -not $c.Ready) { return }
    $v = @{
        Start = Get-CalcInput "Start" 0 1000000000; Monthly = Get-CalcInput "Monthly" 0 10000000; Return = Get-CalcInput "Return" -50 50
        Spread = Get-CalcInput "Spread" 0 30; Years = Get-CalcInput "Years" 1 60; Increase = Get-CalcInput "Increase" -20 50
        Inflation = Get-CalcInput "Inflation" -10 50; Goal = Get-CalcInput "Goal" 0 10000000000
    }
    $bad = @($v.Keys | Where-Object { [double]::IsNaN($v[$_]) })
    if ($bad.Count -gt 0) {
        $c.Result.Text = Tr "Bitte nur Zahlen eingeben."
        $c.Series = $null; $c.Chart.Invalidate(); $c.Grid.Rows.Clear()
        return
    }
    $months = [int][math]::Max(1, [math]::Round($v.Years)) * 12
    $run = { param([double]$r) @(Get-Projection -Start $v.Start -Monthly $v.Monthly -ReturnPct $r -Months $months -IncreasePct $v.Increase -InflationPct $v.Inflation) }
    $low = & $run ($v.Return - $v.Spread); $mid = & $run $v.Return; $high = & $run ($v.Return + $v.Spread)
    $c.Series = @{ Low = $low; Mid = $mid; High = $high; Goal = $v.Goal; Months = $months; Values = $v }
    $priv = [bool]$script:Config.PrivacyMode
    $base = $c.Base
    $money = { param([double]$x) if ($priv) { Protect-Amount "0" $true } else { "{0:N0} {1}" -f $x, $base } }

    $lines = @()
    $lines += (Tr "Nach {0} Jahren bei {1:0.##} % p.a.: {2}, davon eingezahlt {3}.") -f ($months / 12), $v.Return, (& $money $mid[-1].Value), (& $money $mid[-1].PaidIn)
    if ($v.Spread -gt 0) { $lines += (Tr "Spanne von {0:0.##} % bis {1:0.##} %: {2} bis {3}. In heutiger Kaufkraft (Mitte): {4}.") -f ($v.Return - $v.Spread), ($v.Return + $v.Spread), (& $money $low[-1].Value), (& $money $high[-1].Value), (& $money $mid[-1].Real) }
    else { $lines += (Tr "In heutiger Kaufkraft: {0}.") -f (& $money $mid[-1].Real) }
    if ($v.Goal -gt 0) {
        $long = @(Get-Projection -Start $v.Start -Monthly $v.Monthly -ReturnPct $v.Return -Months 720 -IncreasePct $v.Increase)
        $hit = Get-MonthsToGoal -Series $long -Goal $v.Goal
        $need = Get-RequiredMonthly -Start $v.Start -Goal $v.Goal -ReturnPct $v.Return -Months $months -IncreasePct $v.Increase
        $when = if ($hit -eq 0) { Tr "ist schon erreicht." } elseif ($hit -lt 0) { Tr "wird so innerhalb von 60 Jahren nicht erreicht." } else { (Tr "wäre etwa {0} erreicht (in {1:0.#} Jahren).") -f (Get-CalcDateText $hit), ($hit / 12.0) }
        $lines += (Tr "Ziel {0}") -f (& $money $v.Goal) + " " + $when
        if ($need -le 0) { $lines += Tr "Für das Ziel am Ende der Laufzeit ist keine Sparrate nötig." }
        else { $lines += (Tr "Für das Ziel nach {0} Jahren wäre eine Sparrate von {1} je Monat nötig.") -f ($months / 12), (& $money $need) }
    }
    $c.Result.Text = $lines -join "`r`n"

    $c.Grid.Rows.Clear()
    foreach ($r in @(Get-ProjectionRows -Low $low -Mid $mid -High $high -StartYear (Get-Date).Year)) {
        [void]$c.Grid.Rows.Add($r.Years, $r.Year, (& $money $r.PaidIn), (& $money $r.Low), (& $money $r.Mid), (& $money $r.High), (& $money $r.Real))
    }
    $c.Grid.ClearSelection()
    $c.Chart.Invalidate()
}

function Write-SavingsCalcChart {
    param($G, [int]$W, [int]$H)
    $p = $script:Pal
    $G.Clear($p.Card)
    $c = $script:CalcCtl
    if ($null -eq $c -or $null -eq $c.Series) { return }
    $s = $c.Series
    $G.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $n = $s.Mid.Count
    if ($n -lt 2) { return }
    $top = [math]::Max([double]$s.High[-1].Value, [double]$s.Mid[-1].PaidIn)
    foreach ($pt in $s.High) { if ($pt.Value -gt $top) { $top = $pt.Value } }
    if ($s.Goal -gt 0 -and $s.Goal -le $top * 2.0) { $top = [math]::Max($top, $s.Goal) }
    if ($top -le 0) { return }
    $top *= 1.08
    $L = S 70; $R = $W - (S 14); $T = S 26; $B = $H - (S 22)
    $toX = { param([int]$i) [float]($L + ($R - $L) * ($i / [double]($n - 1))) }
    $toY = { param([double]$val) [float]($B - ($B - $T) * ([math]::Max(0.0, $val) / $top)) }
    $priv = [bool]$script:Config.PrivacyMode
    $gridPen = New-Object System.Drawing.Pen($p.Grid, [float]1)
    $muted = New-Object System.Drawing.SolidBrush($p.Muted)
    try {
        for ($k = 0; $k -le 4; $k++) {
            $val = $top * $k / 4.0
            $y = & $toY $val
            $G.DrawLine($gridPen, [float]$L, $y, [float]$R, $y)
            $lbl = if ($priv) { [string]([char]0x2022) * 3 } else { "{0:N0}" -f $val }
            $sz = $G.MeasureString($lbl, $fontAxis)
            $G.DrawString($lbl, $fontAxis, $muted, [float]($L - $sz.Width - (S 4)), [float]($y - $sz.Height / 2))
        }
        $years = ($n - 1) / 12
        $step = [int][math]::Max(1, [math]::Ceiling($years / 8.0))
        for ($yr = 0; $yr -le $years; $yr += $step) {
            $lbl = [string]((Get-Date).Year + $yr)
            $sz = $G.MeasureString($lbl, $fontAxis)
            $x = [math]::Min([float]($R - $sz.Width), [math]::Max([float]$L, [float]((& $toX ($yr * 12)) - $sz.Width / 2)))
            $G.DrawString($lbl, $fontAxis, $muted, [float]$x, [float]($B + (S 4)))
        }
        $lines = @(
            @{ S = $s.High; F = "Value"; C = $colGreen; W = 1.4; Dash = $false; N = (Tr "oben") }
            @{ S = $s.Mid; F = "Value"; C = $p.Accent; W = 2.2; Dash = $false; N = (Tr "Mitte") }
            @{ S = $s.Low; F = "Value"; C = $p.Warn; W = 1.4; Dash = $false; N = (Tr "unten") }
            @{ S = $s.Mid; F = "PaidIn"; C = $p.Muted; W = 1.3; Dash = $true; N = (Tr "Eingezahlt") }
        )
        $lx = $L
        foreach ($ln in $lines) {
            $pen = New-Object System.Drawing.Pen($ln.C, [float]$ln.W)
            if ($ln.Dash) { $pen.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash }
            $pts = New-Object System.Drawing.PointF[] $n
            for ($i = 0; $i -lt $n; $i++) { $pts[$i] = New-Object System.Drawing.PointF((& $toX $i), (& $toY ([double]$ln.S[$i].($ln.F)))) }
            $G.DrawLines($pen, $pts)
            $G.DrawLine($pen, [float]$lx, [float](S 12), [float]($lx + (S 16)), [float](S 12))
            $G.DrawString($ln.N, $fontAxis, $muted, [float]($lx + (S 20)), [float](S 5))
            $lx += (S 34) + [int]$G.MeasureString($ln.N, $fontAxis).Width
            $pen.Dispose()
        }
        if ($s.Goal -gt 0 -and $s.Goal -le $top) {
            $gp = New-Object System.Drawing.Pen($p.Text, [float]1)
            $gp.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dot
            $y = & $toY $s.Goal
            $G.DrawLine($gp, [float]$L, $y, [float]$R, $y)
            $G.DrawString((Tr "Ziel"), $fontAxis, $muted, [float]($L + (S 4)), [float]($y - (S 15)))
            $gp.Dispose()
        }
    } finally { $gridPen.Dispose(); $muted.Dispose() }
}

function Export-SavingsCalcCsv {
    param([string]$Path = "")
    $c = $script:CalcCtl
    if ($null -eq $c -or $null -eq $c.Series) { return }
    if (-not $Path) {
        $sfd = New-Object System.Windows.Forms.SaveFileDialog
        $sfd.Filter = "CSV (*.csv)|*.csv"; $sfd.FileName = "TerminalWidget-Sparrechner.csv"
        if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $Path = $sfd.FileName }
        $sfd.Dispose()
        if (-not $Path) { return }
    }
    try {
        $heads = @($c.Grid.Columns | ForEach-Object { [string]$_.HeaderText })
        $rows = foreach ($r in $c.Grid.Rows) { ,@($r.Cells | ForEach-Object { [string]$_.Value }) }
        [System.IO.File]::WriteAllText($Path, (ConvertTo-CsvText -Headers $heads -Rows @($rows)), (New-Object System.Text.UTF8Encoding($true)))
        Set-TransientStatus ((Tr "Exportiert:") + " " + [System.IO.Path]::GetFileName($Path)) 4
    } catch { Show-InfoBox ((Tr "Export fehlgeschlagen:") + " " + $_.Exception.Message) (Tr "Sparrechner") }
}

function Show-SavingsCalcDialog {
    param($Owner = $null)
    if ($null -ne $script:CalcCtl) { return }
    $p = $script:Pal
    $aT = [System.Windows.Forms.AnchorStyles]::Top; $aB = [System.Windows.Forms.AnchorStyles]::Bottom
    $aL = [System.Windows.Forms.AnchorStyles]::Left; $aR = [System.Windows.Forms.AnchorStyles]::Right
    $dlg = New-DialogForm -Title "Sparrechner" -W (S 960) -H (S 600) -Key "SavingsCalc"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $dlg.MaximizeBox = $true
    $dlg.MinimumSize = New-Object System.Drawing.Size((S 860), (S 540))
    $dlg.KeyPreview = $true
    $dlg.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $sender.Close() } })

    # prefill: depot value, active savings plans, goal of this depot
    $base = Get-AnalysisBase
    $holdings = Get-HoldingsValue -Holdings $script:Portfolio -Base $base
    $monthly = 0.0
    $amounts = Get-ActivePlanAmounts -Plans $script:SavingsPlans.ToArray()
    foreach ($cur in @($amounts.Keys)) { $monthly += Convert-CurrencyValue -Amount ([double]$amounts[$cur]) -FromCurrency ([string]$cur) -ToCurrency $base }
    $goal = [double](Get-DepotGoal -Goals $script:Config.DepotGoals -Id ([string]$script:Config.ActiveDepot)).Value
    if ($goal -gt 0 -and [string]$script:Config.Currency -ne $base) { $goal = Convert-CurrencyValue -Amount $goal -FromCurrency ([string]$script:Config.Currency) -ToCurrency $base }
    $a = Get-CalcAssumptions
    $values = [ordered]@{
        Start = "{0:0}" -f [double]$holdings.Value; Monthly = "{0:0}" -f $monthly; Goal = $(if ($goal -gt 0) { "{0:0}" -f $goal } else { "" })
        Return = "{0:0.##}" -f $a.Return; Spread = "{0:0.##}" -f $a.Spread; Years = "{0:0}" -f $a.Years; Increase = "{0:0.##}" -f $a.Increase; Inflation = "{0:0.##}" -f $a.Inflation
    }
    $inputs = @{}
    $labels = @{ Start = ((Tr "Startwert ({0})") -f $base); Monthly = ((Tr "Sparrate je Monat ({0})") -f $base); Goal = ((Tr "Ziel ({0}, optional)") -f $base)
        Return = (Tr "Rendite p.a. %"); Spread = (Tr "Spanne +/- %"); Years = (Tr "Laufzeit (Jahre)"); Increase = (Tr "Sparrate steigt p.a. %"); Inflation = (Tr "Inflation p.a. %") }
    $y = S 36
    [void](New-V8Label $dlg (Tr "Deine Annahmen") (S 12) (S 12) (S 190))
    foreach ($k in $values.Keys) {
        [void](New-V8Label $dlg $labels[$k] (S 12) $y (S 190) -Muted)
        $tb = New-Object System.Windows.Forms.TextBox
        $tb.SetBounds((S 12), ($y + (S 19)), (S 180), (S 24)); $tb.BackColor = $p.Input; $tb.ForeColor = $p.Text
        $tb.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle; $tb.Text = $values[$k]; $tb.AccessibleName = $labels[$k]
        if ([bool]$script:Config.PrivacyMode -and $k -in @("Start", "Monthly", "Goal")) { $tb.UseSystemPasswordChar = $true }
        $dlg.Controls.Add($tb)
        $inputs[$k] = $tb
        $y += S 52
    }
    $chart = New-Object System.Windows.Forms.Panel
    $chart.SetBounds((S 208), (S 12), (S 740), (S 232)); $chart.Anchor = $aT -bor $aL -bor $aR
    Enable-DoubleBuffering -Control $chart
    $chart.Add_Paint({ param($sender, $e) try { Write-SavingsCalcChart -G $e.Graphics -W $sender.ClientSize.Width -H $sender.ClientSize.Height } catch { Write-WidgetLog "Savings chart: $($_.Exception.Message)" "WARN" } })
    $chart.Add_Resize({ param($sender, $e) $sender.Invalidate() })
    $dlg.Controls.Add($chart)
    $result = New-V8Label $dlg "" (S 208) (S 252) (S 740) (S 70)
    $result.Anchor = $aT -bor $aL -bor $aR
    $grid = New-V8Grid $dlg (S 208) (S 326) (S 740) (S 196)
    $grid.Anchor = $aT -bor $aB -bor $aL -bor $aR
    foreach ($cd in @(@("Years", "Jahre", 40), @("Year", "Jahr", 46), @("Paid", "Eingezahlt", 90), @("Low", "unten", 90), @("Mid", "Mitte", 90), @("High", "oben", 90), @("Real", "Kaufkraft (Mitte)", 110))) {
        Add-V8Column $grid $cd[0] $cd[1] $cd[2] -ReadOnly
        $grid.Columns[$cd[0]].DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
        $grid.Columns[$cd[0]].HeaderCell.Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
    }
    $note = New-V8Label $dlg (Tr "Rechenbeispiel mit deinen Annahmen und gleichbleibender Rendite. Keine Vorhersage und keine Anlageberatung. Ohne Steuern und Gebühren; echte Kurse schwanken.") (S 208) (S 528) (S 740) (S 32) -Muted
    $note.Anchor = $aB -bor $aL -bor $aR
    $bCsv = New-V8Button $dlg (Tr "Als CSV speichern ...") (S 208) (S 564) (S 180)
    $bClose = New-V8Button $dlg (Tr "Schließen") (S 848) (S 564) (S 100)
    $bCsv.Anchor = $aB -bor $aL; $bClose.Anchor = $aB -bor $aR
    $bClose.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.CancelButton = $bClose
    $bCsv.Add_Click({ Export-SavingsCalcCsv })

    $hint = ""
    if ($holdings.Missing -gt 0) { $hint = (Tr "Startwert unvollständig: für {0} Positionen fehlt noch ein Kurs.") -f $holdings.Missing }
    $script:CalcCtl = @{ Dlg = $dlg; Inputs = $inputs; Chart = $chart; Result = $result; Grid = $grid; Series = $null; Base = $base; Ready = $true }
    if ($hint) { $note.Text = $hint + " " + $note.Text }
    foreach ($tb in $inputs.Values) { $tb.Add_TextChanged({ Update-SavingsCalc }) }
    $dlg.Add_Shown({ Update-SavingsCalc })
    try {
        [void]$dlg.ShowDialog($(if ($null -ne $Owner) { $Owner } else { $form }))
    } finally {
        # remember the assumptions (not the amounts)
        $keep = [ordered]@{}
        foreach ($k in @("Return", "Spread", "Years", "Increase", "Inflation")) {
            $t = [string]$inputs[$k].Text
            $keep[$k] = if ((Test-DecimalInput $t) -and $t.Trim()) { Parse-DecimalInput $t } else { (Get-CalcAssumptions)[$k] }
        }
        $script:Config.SavingsCalc = [PSCustomObject]$keep
        Save-Config
        $script:CalcCtl = $null
        $dlg.Dispose()
    }
}
$script:CalcCtl = $null
[void](Add-BarItem $mbPort "Sparrechner ..." { Show-SavingsCalcDialog })

# ==============================================================================
# v12.2: IBKR import via Flex report (read-only) into its own depot
# ==============================================================================
$script:IbkrCtl = $null

function Get-IbkrDepotId {
    # the depot created by the import; "" while there is none
    $id = [string]$script:Config.IbkrDepotId
    if ($id -and @(Get-DepotList | Where-Object { $_.Id -eq $id }).Count -gt 0) { return $id }
    return ""
}

function Get-IbkrDepotData {
    # bookings and cash entries of the IBKR depot without switching to it
    $id = Get-IbkrDepotId
    if (-not $id) { return @{ Tx = @(); Cash = @(); CashOn = $false } }
    if ([string]$script:Config.ActiveDepot -eq $id) { return @{ Tx = $script:Transactions.ToArray(); Cash = $script:Cash.Entries.ToArray(); CashOn = [bool]$script:Cash.Enabled } }
    $dir = Join-Path $script:DepotDir $id
    $tx = @(Load-JsonState -Path (Join-Path $dir "transactions.json") -DefaultValue @() | ForEach-Object { $_ } | Where-Object { $null -ne $_ })
    $raw = Load-JsonState -Path (Join-Path $dir "cash.json") -DefaultValue $null
    $cash = @(); $on = $false
    if ($null -ne $raw) { $cash = @($raw.Entries | Where-Object { $null -ne $_ }); $on = [bool]$raw.Enabled }
    return @{ Tx = $tx; Cash = $cash; CashOn = $on }
}

function Get-IbkrSymbolMap {
    # symbols the user (or the ISIN search) chose earlier: "SYMBOL@EXCHANGE" -> widget symbol
    $m = @{}
    $saved = $script:Config.IbkrSymbols
    if ($null -ne $saved -and $saved -isnot [string]) { foreach ($p in $saved.PSObject.Properties) { if ($p.Value) { $m[$p.Name] = [string]$p.Value } } }
    return $m
}

function Set-IbkrStatus {
    param([string]$Text, [switch]$Problem)
    $c = $script:IbkrCtl
    if ($null -eq $c) { return }
    $c.Status.ForeColor = if ($Problem) { $script:colRed } else { $script:Pal.Text }
    $c.Status.Text = $Text
}

function Get-IbkrStateText {
    param([string]$State)
    switch ($State) {
        "new"     { return (Tr "neu") }
        "known"   { return (Tr "schon importiert") }
        "dup"     { return (Tr "schon vorhanden (von Hand oder CSV)") }
        "nosym"   { return (Tr "Symbol eintragen") }
        "cashoff" { return (Tr "nur mit Cash-Konto") }
        default   { return $State }
    }
}

function Update-IbkrPlan {
    # report + symbols + options -> preview table
    $c = $script:IbkrCtl
    if ($null -eq $c -or $null -eq $c.Report) { return }
    $data = Get-IbkrDepotData
    $c.Plan = @(Get-IbkrImportPlan -Report $c.Report -Existing $data.Tx -ExistingCash $data.Cash -Symbols $c.Symbols -WithCash ([bool]$c.ChkCash.Checked))
    $g = $c.Grid
    $g.Rows.Clear()
    foreach ($row in $c.Plan) {
        $it = $row.Item
        $state = Get-IbkrStateText $row.State
        if ($row.Cash) {
            $ri = $g.Rows.Add([bool]$row.Use, (Format-IsoDateDe $it.Date), (Tr $it.Kind), "", "", "", ("{0:N2}" -f $it.Amount), "", $it.Currency, $state)
            $g.Rows[$ri].Cells["Sym"].ReadOnly = $true
        } else {
            $shares = if ($it.Type -eq "Dividende") { "" } else { "{0:N4}" -f $it.Shares }
            if ($it.Note) { $state += " - " + $(if ([bool]$script:Config.PrivacyMode) { Hide-AmountsInText $it.Note } else { $it.Note }) }
            $ri = $g.Rows.Add([bool]$row.Use, (Format-IsoDateDe $it.Date), (Tr $it.Type), $it.Ident, $row.Sym, $shares, ("{0:N4}" -f $it.Price), ("{0:N2}" -f $it.Fee), $it.Currency, $state)
        }
        if ($row.State -in @("known", "cashoff")) { $g.Rows[$ri].Cells["Use"].ReadOnly = $true }
        if (-not $row.Use) { $g.Rows[$ri].DefaultCellStyle.ForeColor = $script:Pal.Muted }
    }
    Update-IbkrSummary
}

function Update-IbkrSummary {
    $c = $script:IbkrCtl
    if ($null -eq $c -or $null -eq $c.Report) { return }
    $r = $c.Report
    $n = @($c.Plan | Where-Object { $_.State -eq "new" }).Count
    $open = @($c.Plan | Where-Object { $_.State -eq "nosym" }).Count
    $lines = @()
    $period = if ($r.From -and $r.To) { "{0} - {1}" -f (Format-IsoDateDe $r.From), (Format-IsoDateDe $r.To) } else { "?" }
    $lines += (Tr "Bericht {0}: {1} neu, {2} schon importiert, {3} ohne Symbol. Offene Positionen: {4}.") -f $period, $n, $r.Known, $open, @($r.Positions).Count
    if ($r.Skipped.Count -gt 0) {
        $parts = foreach ($k in @($r.Skipped.Keys | Sort-Object)) { "{0} x {1}" -f $r.Skipped[$k], $k }
        $lines += (Tr "Nicht unterstützt und ausgelassen: {0}") -f ($parts -join ", ")
    }
    foreach ($w in @($r.Warnings | Select-Object -First 3)) { $lines += $w }
    Set-IbkrStatus ($lines -join "`r`n") -Problem:(@($r.Warnings).Count -gt 0)
}

function Set-IbkrReport {
    # XML text (fetched or from a file) -> preview; $true when it could be read
    param([string]$Xml)
    $c = $script:IbkrCtl
    if ($null -eq $c) { return $false }
    $data = Get-IbkrDepotData
    $known = Get-IbkrKnownIds -Transactions $data.Tx -CashEntries $data.Cash
    $r = ConvertFrom-FlexReport -Text $Xml -KnownIds $known
    if (-not $r.Ok) { Set-IbkrStatus $r.Error -Problem; return $false }
    $c.Report = $r
    $c.Symbols = Get-IbkrSymbolMap
    # unknown exchanges: look the ISIN up once
    $need = @{}
    foreach ($it in @($r.Trades) + @($r.Positions)) {
        $key = Get-IbkrKey $it
        if (-not $c.Symbols.ContainsKey($key) -and -not (ConvertTo-IbkrSymbol $it.Ident $it.Exchange) -and (Test-Isin $it.Isin)) { $need[$key] = [string]$it.Isin }
    }
    if ($need.Count -gt 0) {
        $urls = @{}
        foreach ($k in $need.Keys) { $urls[$k] = "https://query1.finance.yahoo.com/v1/finance/search?q={0}&quotesCount=10&newsCount=0" -f $need[$k] }
        $res = Invoke-ParallelFetch -Urls @($urls.Values) -TimeoutSec 12
        foreach ($k in $need.Keys) {
            $s = Get-YahooSymbolFromSearch -Json $res[$urls[$k]]
            if ($s) { $c.Symbols[$k] = $s }
        }
    }
    $c.Compare.Visible = $false; $c.Grid.Visible = $true
    $c.ChkPos.Enabled = [bool]$r.HasPositions
    $c.ChkPos.Checked = [bool]$r.HasPositions
    $c.Import.Enabled = $true
    if ($data.CashOn) { $c.ChkCash.Checked = $true }
    Update-IbkrPlan
    return $true
}

function Stop-IbkrFetch {
    $c = $script:IbkrCtl
    if ($null -eq $c) { return }
    $c.Timer.Stop()
    if ($null -ne $c.Job -and $null -ne $c.Job.Cts) { try { $c.Job.Cts.Cancel() } catch { } }
    $c.Job = $null
    $c.Fetch.Text = Tr "Abrufen"
    $c.FileBtn.Enabled = $true
}

function Start-IbkrFetch {
    $c = $script:IbkrCtl
    if ($null -eq $c) { return }
    if ($null -ne $c.Job) { Stop-IbkrFetch; Set-IbkrStatus (Tr "Abruf abgebrochen."); return }
    $token = $c.Token.Text.Trim()
    if ($token -eq "********") { $token = Unprotect-Secret ([string]$script:Config.IbkrTokenEnc) }
    $query = $c.Query.Text.Trim()
    if ($token -notmatch '^[A-Za-z0-9]{6,}$') { Set-IbkrStatus (Tr "Bitte den Flex-Token eintragen (nur Ziffern und Buchstaben). Siehe Anleitung.") -Problem; return }
    if ($query -notmatch '^\d{3,}$') { Set-IbkrStatus (Tr "Bitte die Query-ID eintragen (eine Zahl). Siehe Anleitung.") -Problem; return }
    $script:Config.IbkrQueryId = $query
    if ($c.Remember.Checked) {
        if ($c.Token.Text.Trim() -ne "********") { $script:Config.IbkrTokenEnc = Protect-Secret $token }
    } else { $script:Config.IbkrTokenEnc = "" }
    Save-Config
    $c.Job = @{ Phase = "Send"; Attempt = 0; Token = $token; Query = $query; Ref = ""; Task = $null; Cts = $null; NextAt = (Get-Date) }
    $c.Fetch.Text = Tr "Abbrechen"
    $c.FileBtn.Enabled = $false
    $c.Import.Enabled = $false
    Set-IbkrStatus (Tr "Bericht wird bei IBKR angefordert ...")
    $c.Timer.Start()
}

function Step-IbkrFetch {
    # timer tick: send the next request when it is due, or take the answer. The window stays usable.
    $c = $script:IbkrCtl
    if ($null -eq $c -or $null -eq $c.Job) { return }
    $job = $c.Job
    try {
        if ($null -eq $job.Task) {
            if ((Get-Date) -lt $job.NextAt) { return }
            if ($null -eq $script:IbkrClient) {
                $script:IbkrClient = New-Object System.Net.Http.HttpClient
                $script:IbkrClient.Timeout = [TimeSpan]::FromSeconds(60)
            }
            $ref = if ($job.Phase -eq "Send") { $job.Query } else { $job.Ref }
            $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Get, (Get-FlexUrl -Step $job.Phase -Token $job.Token -Reference $ref))
            [void]$req.Headers.TryAddWithoutValidation("User-Agent", "TerminalWidget/$($script:AppVersion)")
            $job.Cts = New-Object System.Threading.CancellationTokenSource
            $job.Task = $script:IbkrClient.SendAsync($req, $job.Cts.Token)
            return
        }
        if (-not $job.Task.IsCompleted) { return }
        if ($job.Task.IsFaulted -or $job.Task.IsCanceled) { throw (Tr "keine Verbindung zu IBKR (Zeitüberschreitung oder kein Netz)") }
        $resp = $job.Task.Result
        if (-not $resp.IsSuccessStatusCode) { throw ("HTTP {0}" -f [int]$resp.StatusCode) }
        $text = $resp.Content.ReadAsStringAsync().Result
        $job.Task = $null
        $job.Attempt++
        $step = Get-FlexStep -Text $text -Phase $job.Phase -Attempt $job.Attempt -MaxAttempts $(if ($job.Phase -eq "Get") { 12 } else { 4 })
        switch ($step.Action) {
            "Get" {
                $job.Phase = "Get"; $job.Attempt = 0; $job.Ref = $step.Reference; $job.NextAt = (Get-Date).AddSeconds($step.Wait)
                Set-IbkrStatus (Tr "IBKR erstellt den Bericht ...")
            }
            "Retry" {
                $job.NextAt = (Get-Date).AddSeconds($step.Wait)
                Set-IbkrStatus ((Tr "Noch nicht fertig, neuer Versuch in {0} s ... {1}") -f $step.Wait, $step.Message)
            }
            "Done" {
                Stop-IbkrFetch
                Write-WidgetLog "IBKR Flex report received"
                [void](Set-IbkrReport $text)
            }
            default {
                Stop-IbkrFetch
                Write-WidgetLog ("IBKR Flex: {0}" -f (Hide-ApiKeys $step.Message)) "WARN"
                Set-IbkrStatus $step.Message -Problem
            }
        }
    } catch {
        # the request address holds the token: never log or show it
        $msg = Hide-ApiKeys ([string]$_.Exception.Message)
        if ($job.Token) { $msg = $msg.Replace([string]$job.Token, "***") }
        Stop-IbkrFetch
        Write-WidgetLog "IBKR Flex fetch failed: $msg" "WARN"
        Set-IbkrStatus ((Tr "Abruf fehlgeschlagen:") + " " + $msg) -Problem
    }
}

function Show-IbkrCompare {
    param($Rows, [bool]$Applied)
    $c = $script:IbkrCtl
    $cg = $c.Compare
    $cg.Rows.Clear()
    foreach ($x in @($Rows)) {
        $res = if ($x.Ok) { Tr "stimmt" } elseif ($Applied) { Tr "Buchungen unvollständig - Position wie bei IBKR gesetzt" } else { Tr "weicht ab" }
        $ri = $cg.Rows.Add($x.Ticker, ("{0:N4}" -f $x.Ibkr), ("{0:N4}" -f $x.Widget), ("{0:N4}" -f $x.Diff), $res)
        if (-not $x.Ok) { $cg.Rows[$ri].Cells["Result"].Style.ForeColor = $script:colRed }
    }
    $c.Grid.Visible = $false; $cg.Visible = $true
    $cg.ClearSelection()
}

function Invoke-IbkrImport {
    $c = $script:IbkrCtl
    if ($null -eq $c -or $null -eq $c.Report) { return }
    [void]$c.Grid.EndEdit()
    $r = $c.Report
    $take = New-Object System.Collections.Generic.List[object]
    for ($k = 0; $k -lt $c.Plan.Count; $k++) {
        $row = $c.Plan[$k]
        if ($row.State -in @("known", "cashoff")) { continue }
        if (-not [bool]$c.Grid.Rows[$k].Cells["Use"].Value) { continue }
        if (-not $row.Cash -and -not $row.Sym) { continue }
        $take.Add($row)
    }
    $withPos = ([bool]$r.HasPositions -and [bool]$c.ChkPos.Checked)
    if ($take.Count -eq 0 -and -not $withPos) { Set-IbkrStatus (Tr "Nichts ausgewählt.") -Problem; return }

    # always into the import's own depot, never into the others
    $id = Get-IbkrDepotId
    if (-not $id) {
        $name = "IBKR"; $n = 2
        while (@(Get-DepotList | Where-Object { $_.Name -eq $name }).Count -gt 0) { $name = "IBKR $n"; $n++ }
        $base = ConvertTo-DepotId $name
        $id = $base; $n = 2
        while (@(Get-DepotList | Where-Object { $_.Id -eq $id }).Count -gt 0 -or (Test-Path (Join-Path $script:DepotDir $id))) { $id = "{0}-{1}" -f $base, $n; $n++ }
        $script:Config.Depots = @(@($script:Config.Depots) | Where-Object { $null -ne $_ }) + @([PSCustomObject]@{ Id = $id; Name = $name })
        $script:Config.IbkrDepotId = $id
        Save-Config
        Write-WidgetLog "IBKR depot created: $name ($id)"
    }
    Switch-Depot $id
    if ([string]$script:Config.ActiveDepot -ne $id) { Set-IbkrStatus (Tr "Das IBKR-Depot konnte nicht geöffnet werden.") -Problem; return }
    [void](Backup-DataFiles -Reason "vor_ibkr_import")

    $nTx = 0; $nCash = 0
    $syms = New-Object System.Collections.Generic.HashSet[string]
    $cashRows = @($take | Where-Object { $_.Cash })
    if ($cashRows.Count -gt 0) { $script:Cash.Enabled = $true }
    foreach ($row in $take) {
        $it = $row.Item
        if ($row.Cash) {
            # kept in its own currency; the cash account converts when it shows the balance
            $script:Cash.Entries.Add([PSCustomObject]@{ Id = [Guid]::NewGuid().ToString("N"); Date = $it.Date; Kind = $it.Kind; Amount = [double]$it.Amount; Currency = [string]$it.Currency; Note = (Get-IbkrNote $it) })
            $nCash++
        } else {
            $sym = ([string]$row.Sym).ToUpper()
            $script:Transactions.Add([PSCustomObject]@{
                Id = [Guid]::NewGuid().ToString("N"); Date = $it.Date; Ticker = $sym; Type = $it.Type
                Shares = [double]$it.Shares; Price = [double]$it.Price; Fee = [double]$it.Fee; Currency = $it.Currency
                Realized = 0.0; Note = (Get-IbkrNote $it); Broker = "IBKR"
            })
            [void]$syms.Add($sym)
            $nTx++
        }
    }
    if ($nTx -gt 0) { Save-Transactions }
    if ($nCash -gt 0) { Save-CashData }

    # remember the symbols for the next import
    $map = Get-IbkrSymbolMap
    foreach ($row in $c.Plan) { if (-not $row.Cash -and $row.Sym) { $map[(Get-IbkrKey $row.Item)] = [string]$row.Sym } }
    foreach ($k in @($c.Symbols.Keys)) { if ($c.Symbols[$k]) { $map[$k] = [string]$c.Symbols[$k] } }
    $script:Config.IbkrSymbols = [PSCustomObject]$map
    Save-Config

    foreach ($s in $syms) { [void](Invoke-PositionRebuild -Ticker $s -Owner $c.Dlg -Silent) }

    # compare with IBKR before positions are taken over
    $compare = @(); $notes = @(); $applied = $false
    if ($r.HasPositions) {
        $symbolOf = { param($p) $key = Get-IbkrKey $p; if ($map[$key]) { $map[$key] } else { ConvertTo-IbkrSymbol $p.Ident $p.Exchange } }
        $compare = @(Compare-IbkrPositions -Positions $r.Positions -Transactions $script:Transactions.ToArray() -SymbolOf $symbolOf -Splits (Get-SplitMap))
    }
    if ($withPos) {
        $newest = ""
        foreach ($t in $script:Transactions) { if ([string]::CompareOrdinal([string]$t.Date, $newest) -gt 0) { $newest = [string]$t.Date } }
        if ($r.To -and [string]::CompareOrdinal($r.To, $newest) -ge 0) {
            $target = Get-IbkrTargetPositions -Positions $r.Positions -Symbols $map
            $keep = @{}
            foreach ($s in $target.Map.Keys) {
                $t = $target.Map[$s]
                $old = if ($script:Portfolio.ContainsKey($s)) { $script:Portfolio[$s] } else { $null }
                $script:Portfolio[$s] = [PSCustomObject]@{
                    Ticker = $s; Shares = [double]$t.Shares; AvgPrice = [double]$t.AvgPrice; Currency = [string]$t.Currency
                    BuyAmount = $(if ($null -ne $old) { [double]$old.BuyAmount } else { 0.0 })
                    TargetAvg = $(if ($null -ne $old) { [double]$old.TargetAvg } else { 0.0 })
                }
                $keep[$s] = $true
            }
            # sold or transferred away: only instruments that came from IBKR
            if ($target.Skipped.Count -eq 0) {
                $fromIbkr = @($script:Transactions | Where-Object { [string]$_.Note -match 'IBKR #' } | ForEach-Object { ([string]$_.Ticker).ToUpper() } | Sort-Object -Unique)
                foreach ($s in $fromIbkr) { if (-not $keep.ContainsKey($s) -and $script:Portfolio.ContainsKey($s)) { [void]$script:Portfolio.Remove($s) } }
            }
            foreach ($s in $target.Skipped) { $notes += (Tr "Position nicht übernommen -") + " " + $s }
            Save-JsonState -Path $script:PortfolioPath -Data $script:Portfolio
            $applied = $true
        } else {
            $notes += Tr "Positionen nicht übernommen: der Bericht ist älter als die neueste Buchung."
        }
    }
    Write-WidgetLog ("IBKR import: {0} bookings, {1} cash entries, positions applied: {2}" -f $nTx, $nCash, $applied)
    $c.Imported += $nTx + $nCash

    $lines = @((Tr "Importiert ins Depot '{0}': {1} Buchungen, {2} Cash-Bewegungen.") -f (Get-DepotName $id), $nTx, $nCash)
    if ($r.HasPositions) {
        $bad = @($compare | Where-Object { -not $_.Ok }).Count
        $lines += (Tr "Abgleich der Buchungen mit IBKR: {0} von {1} Werten stimmen.") -f ($compare.Count - $bad), $compare.Count
        if ($bad -gt 0) { $lines += Tr "Abweichungen kommen meist von Käufen vor dem Berichtszeitraum, Überträgen oder Kapitalmaßnahmen." }
        Show-IbkrCompare -Rows $compare -Applied $applied
    }
    $lines += $notes | Select-Object -First 3
    $c.Import.Enabled = $false
    Set-IbkrStatus ($lines -join "`r`n") -Problem:($notes.Count -gt 0)
    Refresh-AllMarketData
    Update-AllUiViews
}

function Show-IbkrHelpDialog {
    param($Owner = $null)
    $steps = @(
        (Tr "So richtest du den Zugang im IBKR Client Portal ein (Menünamen können leicht abweichen):"),
        "",
        (Tr "1. Performance & Reports > Flex Queries öffnen."),
        (Tr "2. Bei 'Activity Flex Query' auf + klicken und einen Namen vergeben, z. B. TerminalWidget."),
        (Tr "3. Diese Abschnitte hinzufügen, jeweils alle Felder auswählen:"),
        (Tr "     - Account Information"),
        (Tr "     - Trades (Executions)"),
        (Tr "     - Cash Transactions (Dividenden, Payment in Lieu, Quellensteuer, Ein-/Auszahlungen, Zinsen, Gebühren; Detail)"),
        (Tr "     - Open Positions (Summary)"),
        (Tr "4. Format: XML. Zeitraum: Last 365 Calendar Days. Datumsformat: yyyyMMdd."),
        (Tr "5. Speichern und die Query-ID (eine Zahl) notieren."),
        (Tr "6. Auf derselben Seite den Flex Web Service einschalten und einen Token erzeugen. Eine längere Gültigkeit wählen (höchstens 1 Jahr), sonst läuft er schnell ab."),
        (Tr "7. Query-ID und Token hier eintragen und 'Abrufen' klicken."),
        "",
        (Tr "Der Token kann nur Berichte abrufen, nicht handeln. Trotzdem wie ein Passwort behandeln: niemandem schicken. Das Widget speichert ihn verschlüsselt (nur dein Windows-Konto) und sendet ihn nur an interactivebrokers.com."),
        "",
        (Tr "Älter als 365 Tage: die Query im Client Portal mit eigenem Zeitraum ausführen (je höchstens ein Jahr), als XML speichern und hier mit 'XML-Datei laden' importieren. Doppelte Zeilen werden erkannt."),
        (Tr "Der Bericht ist nicht live: heutige Trades erscheinen meist erst am nächsten Tag.")
    )
    $dlg = New-DialogForm -Title "IBKR einrichten" -W (S 640) -H (S 520)
    $dlg.KeyPreview = $true
    $dlg.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $sender.Close() } })
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.SetBounds((S 12), (S 12), (S 616), (S 456)); $tb.Multiline = $true; $tb.ReadOnly = $true; $tb.WordWrap = $true
    $tb.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
    $tb.BackColor = $script:Pal.Input; $tb.ForeColor = $script:Pal.Text; $tb.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $tb.Text = $steps -join "`r`n"
    $tb.Select(0, 0); $tb.TabStop = $false
    $dlg.Controls.Add($tb)
    $b = New-V8Button $dlg (Tr "Schließen") (S 528) (S 480) (S 100)
    $b.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.CancelButton = $b; $dlg.ActiveControl = $b
    if ($env:TW_SMOKE_TEST) { return $dlg }
    [void]$dlg.ShowDialog($(if ($null -ne $Owner) { $Owner } else { $form }))
    $dlg.Dispose()
}

function Show-IbkrImportDialog {
    if ($null -ne $script:IbkrCtl) { return }
    $p = $script:Pal
    $aT = [System.Windows.Forms.AnchorStyles]::Top; $aB = [System.Windows.Forms.AnchorStyles]::Bottom
    $aL = [System.Windows.Forms.AnchorStyles]::Left; $aR = [System.Windows.Forms.AnchorStyles]::Right
    $dlg = New-DialogForm -Title "IBKR-Import (nur lesen)" -W (S 980) -H (S 640) -Key "IbkrImport"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $dlg.MaximizeBox = $true
    $dlg.MinimumSize = New-Object System.Drawing.Size((S 940), (S 520))

    [void](New-V8Label $dlg (Tr "Flex-Token") (S 12) (S 15) (S 76))
    $tTok = New-V8Text $dlg $(if ([string]$script:Config.IbkrTokenEnc) { "********" } else { "" }) (S 90) (S 12) (S 190)
    $tTok.UseSystemPasswordChar = $true; $tTok.AccessibleName = "Flex-Token"
    [void](New-V8Label $dlg (Tr "Query-ID") (S 292) (S 15) (S 66))
    $tQ = New-V8Text $dlg ([string]$script:Config.IbkrQueryId) (S 360) (S 12) (S 96)
    $tQ.AccessibleName = "Query-ID"
    $bFetch = New-V8Button $dlg (Tr "Abrufen") (S 468) (S 10) (S 100)
    $bFile = New-V8Button $dlg (Tr "XML-Datei laden ...") (S 576) (S 10) (S 150)
    $bHelp = New-V8Button $dlg (Tr "Anleitung") (S 734) (S 10) (S 100)
    $bForget = New-V8Button $dlg (Tr "Token löschen") (S 842) (S 10) (S 126)
    $chkMem = New-Object System.Windows.Forms.CheckBox
    $chkMem.SetBounds((S 90), (S 42), (S 600), (S 22)); $chkMem.Text = Tr "Token verschlüsselt speichern (nur dieses Windows-Konto)"
    $chkMem.Checked = $true; $chkMem.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $dlg.Controls.Add($chkMem)

    $status = New-V8Label $dlg "" (S 12) (S 68) (S 956) (S 76)
    $status.Anchor = $aT -bor $aL -bor $aR
    $status.Text = Tr "Nur lesen: das Widget holt einen Bericht und kann bei IBKR nichts ändern oder handeln. Gebucht wird in ein eigenes IBKR-Depot, erst nach 'Importieren'."

    $g = New-V8Grid $dlg (S 12) (S 148) (S 956) (S 412) -Editable
    $g.Anchor = $aT -bor $aB -bor $aL -bor $aR
    $g.EditMode = [System.Windows.Forms.DataGridViewEditMode]::EditOnKeystrokeOrF2
    Add-V8Column $g "Use" "" 26 -Kind "check"
    foreach ($cd in @(@("Date", "Datum", 74), @("Type", "Art", 72), @("Ident", "IBKR-Symbol", 76), @("Sym", "Symbol", 80), @("Shares", "Stück", 68), @("Price", "Kurs / Betrag", 84), @("Fee", "Kosten", 60), @("Cur", "Whg", 40), @("State", "Status", 190))) {
        Add-V8Column $g $cd[0] $cd[1] $cd[2]
        $g.Columns[$cd[0]].ReadOnly = ($cd[0] -ne "Sym")
    }
    $g.Columns["Sym"].DefaultCellStyle.ForeColor = $p.Accent
    foreach ($n in @("Shares", "Price", "Fee")) {
        $g.Columns[$n].DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
        $g.Columns[$n].HeaderCell.Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
    }
    $cg = New-V8Grid $dlg (S 12) (S 148) (S 956) (S 412)
    $cg.Anchor = $g.Anchor; $cg.Visible = $false
    foreach ($cd in @(@("Ticker", "Symbol", 80), @("Ibkr", "Stück laut IBKR", 100), @("Mine", "Stück aus Buchungen", 110), @("Diff", "Stück Differenz", 100), @("Result", "Ergebnis", 320))) { Add-V8Column $cg $cd[0] $cd[1] $cd[2] -ReadOnly }
    foreach ($n in @("Ibkr", "Mine", "Diff")) {
        $cg.Columns[$n].DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
        $cg.Columns[$n].HeaderCell.Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
    }

    $chkPos = New-Object System.Windows.Forms.CheckBox
    $chkPos.SetBounds((S 12), (S 570), (S 560), (S 22)); $chkPos.Anchor = $aB -bor $aL
    $chkPos.Text = Tr "Positionen wie bei IBKR setzen (Stück und Einstand aus dem Bericht)"
    $chkPos.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat; $chkPos.Enabled = $false
    $dlg.Controls.Add($chkPos)
    $chkCash = New-Object System.Windows.Forms.CheckBox
    $chkCash.SetBounds((S 12), (S 596), (S 700), (S 22)); $chkCash.Anchor = $aB -bor $aL
    $chkCash.Text = Tr "Cash mitführen: Ein-/Auszahlungen, Zinsen, Gebühren (Saldo stimmt nur mit voller Kontohistorie)"
    $chkCash.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $dlg.Controls.Add($chkCash)
    $bImp = New-V8Button $dlg (Tr "Importieren") (S 758) (S 590) (S 102)
    Style-FlatButton -Btn $bImp -BgColor $p.Accent -FgColor $p.OnAccent -BorderColor $p.Accent
    $bImp.Enabled = $false; $bImp.Anchor = $aB -bor $aR
    $bClose = New-V8Button $dlg (Tr "Schließen") (S 868) (S 590) (S 100)
    $bClose.Anchor = $aB -bor $aR; $bClose.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.CancelButton = $bClose

    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 300
    $timer.Add_Tick({ Step-IbkrFetch })
    $script:IbkrCtl = @{ Dlg = $dlg; Token = $tTok; Query = $tQ; Remember = $chkMem; Fetch = $bFetch; FileBtn = $bFile; Status = $status; Grid = $g; Compare = $cg; ChkPos = $chkPos; ChkCash = $chkCash; Import = $bImp; Report = $null; Plan = @(); Symbols = @{}; Job = $null; Timer = $timer; Imported = 0 }
    Enable-PrivacyMask $g
    Enable-PrivacyMask $cg

    $bFetch.Add_Click({ Start-IbkrFetch })
    $bHelp.Add_Click({ Show-IbkrHelpDialog -Owner $script:IbkrCtl.Dlg })
    $bForget.Add_Click({
        $script:Config.IbkrTokenEnc = ""; Save-Config
        $script:IbkrCtl.Token.Text = ""
        Set-IbkrStatus (Tr "Gespeicherter Token gelöscht. Im Client Portal kannst du ihn zusätzlich ungültig machen.")
    })
    $bFile.Add_Click({
        $ofd = New-Object System.Windows.Forms.OpenFileDialog
        $ofd.Filter = "IBKR Flex XML (*.xml)|*.xml|*.*|*.*"
        if ($ofd.ShowDialog($script:IbkrCtl.Dlg) -ne [System.Windows.Forms.DialogResult]::OK) { return }
        try { [void](Set-IbkrReport ([System.IO.File]::ReadAllText($ofd.FileName))) }
        catch { Write-WidgetLog "IBKR file: $($_.Exception.Message)" "WARN"; Set-IbkrStatus ((Tr "Datei konnte nicht gelesen werden:") + " " + $_.Exception.Message) -Problem }
    })
    $chkCash.Add_CheckedChanged({ if ($null -ne $script:IbkrCtl.Report -and $script:IbkrCtl.Import.Enabled) { Update-IbkrPlan } })
    $g.Add_CellEndEdit({
        param($sender, $e)
        if ($e.RowIndex -lt 0 -or $sender.Columns[$e.ColumnIndex].Name -ne "Sym") { return }
        $ctl = $script:IbkrCtl
        $row = $ctl.Plan[$e.RowIndex]
        if ($row.Cash) { return }
        $v = ([string]$sender.Rows[$e.RowIndex].Cells["Sym"].Value).Trim().ToUpper()
        $key = Get-IbkrKey $row.Item
        if ($v) { $ctl.Symbols[$key] = $v }
        # the same instrument everywhere in the table
        for ($k = 0; $k -lt $ctl.Plan.Count; $k++) {
            $other = $ctl.Plan[$k]
            if ($other.Cash -or (Get-IbkrKey $other.Item) -ne $key -or $other.State -eq "known") { continue }
            $other.Sym = $v
            $sender.Rows[$k].Cells["Sym"].Value = $v
            if ($other.State -eq "nosym" -and $v) {
                $other.State = "new"; $other.Use = $true
                $sender.Rows[$k].Cells["Use"].Value = $true
                $sender.Rows[$k].Cells["State"].Value = Get-IbkrStateText "new"
                $sender.Rows[$k].DefaultCellStyle.ForeColor = $script:Pal.Text
            }
        }
        Update-IbkrSummary
    })
    $bImp.Add_Click({
        try { Invoke-IbkrImport }
        catch { Write-WidgetLog "IBKR import failed: $($_.Exception.Message)" "ERROR"; Set-IbkrStatus ((Tr "Import fehlgeschlagen:") + " " + $_.Exception.Message) -Problem }
    })
    try {
        [void]$dlg.ShowDialog($form)
    } finally {
        Stop-IbkrFetch
        $timer.Dispose()
        $n = [int]$script:IbkrCtl.Imported
        $script:IbkrCtl = $null
        $dlg.Dispose()
        if ($n -gt 0) { Set-TransientStatus ((Tr "IBKR: {0} Einträge importiert") -f $n) 5 }
    }
}
$script:IbkrClient = $null
[void](Add-BarItem $mbPort "IBKR-Import (nur lesen) ..." { Show-IbkrImportDialog })

# ------------------------------------------------------------------------------
# 12.8: booking check - errors and gaps in the bookings, with the next step
# ------------------------------------------------------------------------------
$script:CheckCtl = $null

function Update-BookingCheck {
    $c = $script:CheckCtl
    if ($null -eq $c -or $c.Dlg.IsDisposed) { return }
    $txs = $script:Transactions.ToArray()
    $syms = @($txs | Where-Object { $_.Type -in @("Kauf", "Verkauf") -and $_.Ticker } | ForEach-Object { ([string]$_.Ticker).ToUpper() } | Sort-Object -Unique)
    try { if ($syms.Count -gt 0) { Ensure-SplitsLoaded -Tickers $syms } } catch { Write-WidgetLog "Booking check splits: $($_.Exception.Message)" "WARN" }
    $noSplits = @($syms | Where-Object { -not $script:SplitCache.ContainsKey($_) -or -not [bool]$script:SplitCache[$_].Full })
    $all = @(Test-Bookings -Transactions $txs -Portfolio $script:Portfolio -Splits (Get-SplitMap))
    $hidden = @($script:Config.CheckHidden | ForEach-Object { [string]$_ })
    $showHidden = [bool]$c.ShowHidden.Checked
    $private = [bool]$script:Config.PrivacyMode
    $tr = { param($s) Tr $s }
    $names = @{ error = (Tr "Fehler"); warn = (Tr "Warnung"); info = (Tr "Hinweis") }
    $g = $c.Grid
    $g.Rows.Clear()
    $count = @{ error = 0; warn = 0; info = 0 }
    $nHidden = 0
    $c.Findings = New-Object System.Collections.Generic.List[object]
    foreach ($f in $all) {
        $key = Get-FindingKey $f
        $isHidden = $hidden -contains $key
        if ($isHidden) { $nHidden++; if (-not $showHidden) { continue } } else { $count[$f.Level]++ }
        $date = if ($f.Date -match '^(\d{4})-(\d\d)-(\d\d)$') { "{0}.{1}.{2}" -f $Matches[3], $Matches[2], $Matches[1] } else { [string]$f.Date }
        $level = $names[$f.Level]
        if ($isHidden) { $level = (Tr "ausgeblendet") }
        $i = $g.Rows.Add($level, $f.Ticker, $date, (Format-FindingText -Finding $f -Private $private -Translate $tr), (Tr $f.Hint))
        $row = $g.Rows[$i]
        $row.Tag = $c.Findings.Count
        $c.Findings.Add([PSCustomObject]@{ Finding = $f; Key = $key; Hidden = $isHidden })
        if ($isHidden) { $row.DefaultCellStyle.ForeColor = $script:Pal.Muted }
        elseif ($f.Level -eq "error") { $row.Cells["Level"].Style.ForeColor = $script:colRed }
        elseif ($f.Level -eq "warn") { $row.Cells["Level"].Style.ForeColor = $script:Pal.Accent }
    }
    $nBook = @($txs).Count
    $sum = (Tr "Fehler: {0}   Warnungen: {1}   Hinweise: {2}   (Buchungen: {3}, Positionen: {4})") -f $count.error, $count.warn, $count.info, $nBook, $script:Portfolio.Count
    if (($count.error + $count.warn + $count.info) -eq 0) { $sum = (Tr "Keine offenen Auffälligkeiten ({0} Buchungen, {1} Positionen).") -f $nBook, $script:Portfolio.Count }
    if ($nHidden -gt 0) { $sum += "   " + ((Tr "Ausgeblendet: {0}") -f $nHidden) }
    $c.Summary.Text = $sum
    $c.Splits.Text = if ($noSplits.Count -gt 0) { (Tr "Aktiensplits nicht geladen für {0}: Befunde zu Stückzahlen können dort falsch sein.") -f ($noSplits -join ", ") } else { "" }
    $g.ClearSelection()
    if ($g.Rows.Count -gt 0) { $g.Rows[0].Selected = $true }
    Update-BookingCheckDetail
}

function Get-SelectedFinding {
    $c = $script:CheckCtl
    if ($null -eq $c -or $c.Grid.SelectedRows.Count -eq 0) { return $null }
    $ix = $c.Grid.SelectedRows[0].Tag
    if ($null -eq $ix -or [int]$ix -ge $c.Findings.Count) { return $null }
    return $c.Findings[[int]$ix]
}

function Update-BookingCheckDetail {
    $c = $script:CheckCtl
    if ($null -eq $c) { return }
    $s = Get-SelectedFinding
    $has = $null -ne $s
    $c.Detail.Text = if ($has) {
        $r = $c.Grid.SelectedRows[0]
        "{0} {1}: {2}`r`n{3}: {4}" -f $r.Cells["Ticker"].Value, $r.Cells["Date"].Value, $r.Cells["Problem"].Value, (Tr "Was tun"), $r.Cells["Hint"].Value
    } else { "" }
    $c.BtnPos.Enabled = $has -and (Test-HasPosition $s.Finding.Ticker)
    $c.BtnHist.Enabled = $has
    $c.BtnRebuild.Enabled = $has -and @($script:Transactions | Where-Object { ([string]$_.Ticker) -eq $s.Finding.Ticker -and $_.Type -in @("Kauf", "Verkauf") }).Count -gt 0
    $c.BtnHide.Enabled = $has
    $c.BtnHide.Text = if ($has -and $s.Hidden) { Tr "Wieder einblenden" } else { Tr "Ist in Ordnung" }
}

function Set-FindingHidden {
    param([string]$Key, [bool]$Hidden)
    $list = @($script:Config.CheckHidden | ForEach-Object { [string]$_ } | Where-Object { $_ -and $_ -ne $Key })
    if ($Hidden) { $list += $Key }
    $script:Config.CheckHidden = @($list)
    Save-Config
}

function Show-BookingCheck {
    if ($null -ne $script:CheckCtl) { return }
    $aT = [System.Windows.Forms.AnchorStyles]::Top; $aB = [System.Windows.Forms.AnchorStyles]::Bottom
    $aL = [System.Windows.Forms.AnchorStyles]::Left; $aR = [System.Windows.Forms.AnchorStyles]::Right
    $dlg = New-DialogForm -Title "Buchungsprüfung" -W (S 960) -H (S 520) -Key "BookingCheck"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $dlg.MaximizeBox = $true
    $dlg.MinimumSize = New-Object System.Drawing.Size((S 880), (S 440))
    $dlg.KeyPreview = $true
    $dlg.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $sender.Close() } })
    $lblSum = New-V8Label $dlg "" (S 12) (S 12) (S 700) (S 20)
    $lblSum.Font = $fontUiBold
    $lblSum.Anchor = $aT -bor $aL -bor $aR
    $chk = New-Object System.Windows.Forms.CheckBox
    $chk.SetBounds((S 748), (S 10), (S 200), (S 24)); $chk.Text = Tr "Ausgeblendete zeigen"; $chk.ForeColor = $script:Pal.Text
    $chk.Anchor = $aT -bor $aR
    $dlg.Controls.Add($chk)
    $lblSplit = New-V8Label $dlg "" (S 12) (S 36) (S 936) (S 18)
    $lblSplit.ForeColor = $script:Pal.Accent
    $lblSplit.Anchor = $aT -bor $aL -bor $aR
    $grid = New-V8Grid $dlg (S 12) (S 58) (S 936) (S 346)
    $grid.Anchor = $aT -bor $aB -bor $aL -bor $aR
    foreach ($cd in @(@("Level", "Stufe", 90), @("Ticker", "Symbol", 76), @("Date", "Datum", 90), @("Problem", "Befund", 380), @("Hint", "Was tun", 300))) { Add-V8Column $grid $cd[0] $cd[1] $cd[2] -ReadOnly }
    # long findings wrap instead of being cut off
    foreach ($n in @("Problem", "Hint")) { $grid.Columns[$n].DefaultCellStyle.WrapMode = [System.Windows.Forms.DataGridViewTriState]::True }
    $grid.AutoSizeRowsMode = [System.Windows.Forms.DataGridViewAutoSizeRowsMode]::AllCells
    $grid.DefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(0, (S 4), 0, (S 4))
    $detail = New-V8Label $dlg "" (S 12) (S 410) (S 936) (S 56) -Muted
    $detail.Anchor = $aB -bor $aL -bor $aR
    $bPos = New-V8Button $dlg (Tr "Position öffnen") (S 12) (S 478) (S 140)
    $bHist = New-V8Button $dlg (Tr "Buchungen anzeigen") (S 160) (S 478) (S 160)
    $bReb = New-V8Button $dlg (Tr "Position neu berechnen") (S 328) (S 478) (S 180)
    $bHide = New-V8Button $dlg (Tr "Ist in Ordnung") (S 516) (S 478) (S 150)
    $bAgain = New-V8Button $dlg (Tr "Neu prüfen") (S 674) (S 478) (S 120)
    foreach ($b in @($bPos, $bHist, $bReb, $bHide, $bAgain)) { $b.Anchor = $aB -bor $aL }
    $bClose = New-V8Button $dlg (Tr "Schließen") (S 848) (S 478) (S 100)
    $bClose.Anchor = $aB -bor $aR
    $bClose.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.CancelButton = $bClose

    $script:CheckCtl = @{ Dlg = $dlg; Grid = $grid; Summary = $lblSum; Splits = $lblSplit; Detail = $detail; ShowHidden = $chk
        BtnPos = $bPos; BtnHist = $bHist; BtnRebuild = $bReb; BtnHide = $bHide; Findings = $null }
    $grid.Add_SelectionChanged({ Update-BookingCheckDetail })
    $chk.Add_CheckedChanged({ Update-BookingCheck })
    $bAgain.Add_Click({ Update-BookingCheck })
    $bPos.Add_Click({ $s = Get-SelectedFinding; if ($null -ne $s) { Show-PositionDialog -Ticker $s.Finding.Ticker -Owner $script:CheckCtl.Dlg; Update-BookingCheck } })
    $grid.Add_CellDoubleClick({ param($sender, $e) if ($e.RowIndex -ge 0 -and $script:CheckCtl.BtnPos.Enabled) { $script:CheckCtl.BtnPos.PerformClick() } })
    $bHist.Add_Click({ $s = Get-SelectedFinding; if ($null -ne $s) { Show-TransactionHistory -Ticker $s.Finding.Ticker; Update-BookingCheck } })
    $bReb.Add_Click({ $s = Get-SelectedFinding; if ($null -ne $s) { if (Invoke-PositionRebuild -Ticker $s.Finding.Ticker -Owner $script:CheckCtl.Dlg) { Update-AllUiViews; Update-BookingCheck } } })
    $bHide.Add_Click({ $s = Get-SelectedFinding; if ($null -ne $s) { Set-FindingHidden -Key $s.Key -Hidden (-not $s.Hidden); Update-BookingCheck } })
    Enable-PrivacyMask $dlg
    $dlg.Add_Shown({ Update-BookingCheck })
    try {
        $owner = if ($null -ne $script:FsForm -and -not $script:FsForm.IsDisposed) { $script:FsForm } else { $form }
        [void]$dlg.ShowDialog($owner)
    } finally {
        $script:CheckCtl = $null
        $dlg.Dispose()
    }
}
[void](Add-BarItem $mbPort "Buchungsprüfung (AUDIT) ..." { Show-BookingCheck })
[void](Add-BarItem $mbPort "Stand an einem Tag ..." { [void](Invoke-TerminalCommand "STICHTAG") })
[void](Add-BarItem $mbPort "Ergebnis in einem Zeitraum ..." { [void](Invoke-TerminalCommand "ZEITRAUM") })
