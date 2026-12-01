# TerminalWidget UI part 12g (price chart in the position window, 13.8) - dot-sourced by TerminalWidget.ps1 in order, same scope as the main script.
# Keep UTF-8 with BOM.

function Start-PositionHistory {
    # daily closes from before the first booking, at least three years
    $c = $script:PosCtl
    if ($null -eq $c) { return }
    $sym = $c.Ticker
    $own = @($script:Transactions | Where-Object { ([string]$_.Ticker).ToUpper() -eq $sym })
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $fromD = (Get-Date).Date.AddYears(-3)
    $first = if ($own.Count) { Get-EarliestBookingDate -Transactions $own } else { "" }
    if ($first) { $d = [DateTime]::ParseExact($first, "yyyy-MM-dd", $inv).AddDays(-30); if ($d -lt $fromD) { $fromD = $d } }
    $from = $fromD.ToString("yyyy-MM-dd")
    $h = $script:AnaHist[$sym]
    if ($null -ne $h -and ((Get-Date) - $h.At).TotalMinutes -lt 30 -and [string]::CompareOrdinal([string]$h.From, $from) -le 0) { return }
    $url = "https://query1.finance.yahoo.com/v8/finance/chart/{0}?interval=1d&period1={1}&period2={2}&events=div%7Csplit" -f [Uri]::EscapeDataString($sym), ([DateTimeOffset]$fromD).ToUnixTimeSeconds(), ([DateTimeOffset]((Get-Date).AddDays(1))).ToUnixTimeSeconds()
    $c.Loading = $true
    Start-FetchJob -Urls @($url) -MaxConcurrency 1 -Context @{ Url = $url; Sym = $sym; From = $from } -OnComplete {
        param($Box, $Ctx)
        $h = ConvertFrom-YahooDailyHistory -Json $Box.Results[$Ctx.Url]
        if ($null -ne $h) { $script:AnaHist[$Ctx.Sym] = @{ Hist = $h; At = (Get-Date); From = $Ctx.From } }
        if ($null -ne $script:PosCtl) { $script:PosCtl.Loading = $false; $script:PosCtl.Chart.Invalidate() }
    }
}

function Get-PositionRangeMonths {
    param([string]$Id)
    switch ($Id) { "3M" { return 3 } "1Y" { return 12 } "3Y" { return 36 } default { return 0 } }
}

function Get-PositionLevels {
    # horizontal lines: the own price target and the price alerts of this symbol, in the currency of the chart
    param([string]$Sym, [string]$Currency)
    $out = @()
    $own = Get-OwnTarget $Sym
    if ($null -ne $own) { $out += [PSCustomObject]@{ Price = [double](Convert-CurrencyValue -Amount ([double]$own.Price) -FromCurrency ([string]$own.Currency) -ToCurrency $Currency); Label = (Tr "Zielkurs"); Kind = "Target" } }
    foreach ($a in @($script:Alerts.ToArray())) {
        if (([string]$a.Ticker).ToUpper() -ne $Sym -or (Get-AlertKind ([string]$a.Condition)) -ne "PRICE") { continue }
        if ((Get-AlertStatusName -Alert $a) -notin @("Active", "Hit")) { continue }
        $out += [PSCustomObject]@{ Price = [double](Convert-CurrencyValue -Amount ([double]$a.TargetPrice) -FromCurrency ([string]$a.Currency) -ToCurrency $Currency); Label = ("{0} {1}" -f (Tr "Alarm"), [string]$a.Condition); Kind = "Alert" }
    }
    return $out
}

function Write-PositionChart {
    param($G, [int]$W, [int]$H)
    $c = $script:PosCtl
    $p = $script:Pal
    $G.Clear($p.Card)
    if ($null -eq $c) { return }
    $entry = $script:AnaHist[$c.Ticker]
    if ($null -eq $entry -or $null -eq $entry.Hist -or $entry.Hist.Closes.Count -lt 2) {
        $msg = if ($c.Loading) { Tr "Kursverläufe werden geladen ..." } else { Tr "Kein Kursverlauf verfügbar" }
        Write-OvText $G $msg $fontUi $p.Muted 0 0 $W $H "Center"
        return
    }
    $G.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $hist = $entry.Hist
    $dates = [string[]]$hist.Dates; $closes = [double[]]$hist.Closes
    $cur = [string]$hist.Currency
    $own = @($script:Transactions | Where-Object { ([string]$_.Ticker).ToUpper() -eq $c.Ticker })
    $data = Get-PositionChartData -Bookings $own -Ticker $c.Ticker -Currency $cur -Splits (Get-SplitMap) -History (Get-FxHistoryMap) -FallbackFromEur (Get-AnalysisFallbackFx)
    $showAvg = [bool]$script:Config.PosChartAvg
    $showMarks = [bool]$script:Config.PosChartMarks
    $i0 = Get-RangeStartIndex -Dates $dates -Months (Get-PositionRangeMonths ([string]$script:Config.PosChartRange))
    $i1 = $closes.Count - 1
    $n = $i1 - $i0 + 1
    # average cost per day of the range
    $avg = New-Object double[] $n
    $k = 0; $a = [double]::NaN
    for ($i = 0; $i -lt $n; $i++) {
        while ($k -lt $data.Steps.Count -and [string]::CompareOrdinal([string]$data.Steps[$k].Date, $dates[$i0 + $i]) -le 0) { $a = [double]$data.Steps[$k].Avg; $k++ }
        $avg[$i] = $a
    }
    $lo = [double]::MaxValue; $hi = [double]::MinValue
    for ($i = 0; $i -lt $n; $i++) {
        $v = $closes[$i0 + $i]; if ($v -lt $lo) { $lo = $v }; if ($v -gt $hi) { $hi = $v }
        if ($showAvg -and -not [double]::IsNaN($avg[$i])) { if ($avg[$i] -lt $lo) { $lo = $avg[$i] }; if ($avg[$i] -gt $hi) { $hi = $avg[$i] } }
    }
    if ($showMarks) { foreach ($m in $data.Markers) { if ($m.Kind -ne "D" -and [string]::CompareOrdinal([string]$m.Date, $dates[$i0]) -ge 0) { if ($m.Price -lt $lo) { $lo = $m.Price }; if ($m.Price -gt $hi) { $hi = $m.Price } } } }
    # lines near the price widen the scale; far ones would flatten the chart and are left out
    $levels = @()
    if ([bool]$script:Config.PosChartLevels) {
        $span = [math]::Max(0.01, $hi - $lo)
        $levels = @(Get-PositionLevels -Sym $c.Ticker -Currency $cur | Where-Object { $_.Price -gt ($lo - $span * 0.5) -and $_.Price -lt ($hi + $span * 0.5) })
        foreach ($lv in $levels) { if ($lv.Price -lt $lo) { $lo = $lv.Price }; if ($lv.Price -gt $hi) { $hi = $lv.Price } }
    }
    $pad = [math]::Max(0.01, ($hi - $lo) * 0.08); $lo -= $pad; $hi += $pad
    $L = S 12; $R = $W - (S 70); $T = S 30; $B = $H - (S 24)
    if ($R - $L -lt 50 -or $B - $T -lt 50) { return }
    $toX = { param([int]$i) [float]($L + ($R - $L) * ($i / [double][math]::Max(1, $n - 1))) }
    $toY = { param([double]$v) [float]($B - ($B - $T) * (($v - $lo) / ($hi - $lo))) }
    $gridPen = New-Object System.Drawing.Pen($p.Grid, 1)
    foreach ($q in 0..4) {
        $v = $lo + ($hi - $lo) * $q / 4.0; $y = & $toY $v
        $G.DrawLine($gridPen, [float]$L, $y, [float]$R, $y)
        Write-OvText $G ("{0:N2}" -f $v) $fontUi $p.Muted ($R + (S 6)) ([int]$y - (S 9)) (S 62) (S 18)
    }
    $gridPen.Dispose()
    $lastX = -1000
    for ($q = 0; $q -le 4; $q++) {
        $i = [int](($n - 1) * $q / 4)
        $x = [int](& $toX $i)
        $tx = [math]::Max($L, [math]::Min($R - (S 70), $x - (S 35)))
        if ($tx -lt $lastX + (S 74)) { continue }
        $lastX = $tx
        Write-OvText $G (Format-IsoDateDe $dates[$i0 + $i]) $fontUi $p.Muted $tx ($B + (S 3)) (S 70) (S 18) "Center"
    }
    $pts = New-Object System.Drawing.PointF[] $n
    for ($i = 0; $i -lt $n; $i++) { $pts[$i] = New-Object System.Drawing.PointF((& $toX $i), (& $toY $closes[$i0 + $i])) }
    $area = New-Object System.Drawing.PointF[] ($n + 2)
    [Array]::Copy($pts, $area, $n)
    $area[$n] = New-Object System.Drawing.PointF([float]$R, [float]$B)
    $area[$n + 1] = New-Object System.Drawing.PointF([float]$L, [float]$B)
    $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.Rectangle($L, ($T - 1), ($R - $L), ($B - $T + 2))), [System.Drawing.Color]::FromArgb(55, $p.Accent), [System.Drawing.Color]::FromArgb(0, $p.Accent), [single]90)
    $G.FillPolygon($grad, $area); $grad.Dispose()
    $pen = New-Object System.Drawing.Pen($p.Accent, [single](S 2)); $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $G.DrawLines($pen, $pts); $pen.Dispose()
    if ($showAvg) {
        $ap = New-Object System.Drawing.Pen($p.Warn, [single](S 2)); $ap.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash
        for ($i = 1; $i -lt $n; $i++) {
            if ([double]::IsNaN($avg[$i - 1]) -or [double]::IsNaN($avg[$i])) { continue }
            $G.DrawLine($ap, (& $toX ($i - 1)), (& $toY $avg[$i - 1]), (& $toX $i), (& $toY $avg[$i - 1]))
            if ($avg[$i] -ne $avg[$i - 1]) { $G.DrawLine($ap, (& $toX $i), (& $toY $avg[$i - 1]), (& $toX $i), (& $toY $avg[$i])) }
        }
        $ap.Dispose()
    }
    foreach ($lv in $levels) {
        $col = if ($lv.Kind -eq "Target") { $colGreen } else { $p.Muted }
        $y = & $toY $lv.Price
        $lp = New-Object System.Drawing.Pen($col, 1); $lp.DashStyle = [System.Drawing.Drawing2D.DashStyle]::DashDot
        $G.DrawLine($lp, [float]$L, $y, [float]$R, $y); $lp.Dispose()
        Write-OvText $G ("{0} {1:N2}" -f $lv.Label, $lv.Price) $fontUi $col ($L + (S 4)) ([int]$y - (S 17)) (S 220) (S 16)
    }
    $marks = @{}
    if ($showMarks) {
        $gb = New-Object System.Drawing.SolidBrush($colGreen); $rb = New-Object System.Drawing.SolidBrush($colRed); $db = New-Object System.Drawing.SolidBrush($p.Text)
        $edge = New-Object System.Drawing.Pen($p.Card, 1)
        foreach ($m in $data.Markers) {
            if ([string]::CompareOrdinal([string]$m.Date, $dates[$i0]) -lt 0) { continue }
            $idx = (Get-DateIndex -Dates $dates -Date ([string]$m.Date)) - $i0
            if ($idx -lt 0) { continue }
            if (-not $marks.ContainsKey($idx)) { $marks[$idx] = New-Object System.Collections.Generic.List[object] }
            $marks[$idx].Add($m)
            $x = & $toX $idx; $s = [float](S 6)
            if ($m.Kind -eq "D") { $G.FillEllipse($db, [float]($x - $s / 2), [float]($B - $s - 2), $s, $s); continue }
            $y = & $toY $m.Price
            $dir = if ($m.Kind -eq "B") { 1 } else { -1 }
            $tri = [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF($x, $y)), (New-Object System.Drawing.PointF(($x - $s), ($y + 1.7 * $s * $dir))), (New-Object System.Drawing.PointF(($x + $s), ($y + 1.7 * $s * $dir))))
            $G.FillPolygon($(if ($m.Kind -eq "B") { $gb } else { $rb }), $tri); $G.DrawPolygon($edge, $tri)
        }
        $gb.Dispose(); $rb.Dispose(); $db.Dispose(); $edge.Dispose()
    }
    # head line: the pointed day, else the range
    $priv = [bool]$script:Config.PrivacyMode
    $hover = -1
    if ($c.MouseX -ge $L -and $c.MouseX -le $R) { $hover = [int][math]::Round(($c.MouseX - $L) / [double]($R - $L) * ($n - 1)) }
    $at = if ($hover -ge 0) { $hover } else { $n - 1 }
    $chg = if ($closes[$i0] -gt 0) { ($closes[$i0 + $at] / $closes[$i0] - 1.0) * 100.0 } else { 0.0 }
    $head = "{0}   {1:N2} {2}   {3} {4:+0.0;-0.0;0.0}%" -f (Format-IsoDateDe $dates[$i0 + $at]), $closes[$i0 + $at], $cur, (Tr "seit Beginn des Ausschnitts"), $chg
    if (-not [double]::IsNaN($avg[$at]) -and $avg[$at] -gt 0) { $head += "   {0} {1:N2} ({2:+0.0;-0.0;0.0}%)" -f (Tr "Einstand"), $avg[$at], (($closes[$i0 + $at] / $avg[$at] - 1.0) * 100.0) }
    if ($hover -ge 0) {
        $x = & $toX $hover
        $cp = New-Object System.Drawing.Pen($p.Muted, 1); $cp.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dot
        $G.DrawLine($cp, $x, [float]$T, $x, [float]$B); $cp.Dispose()
        $dot = New-Object System.Drawing.SolidBrush($p.Accent); $G.FillEllipse($dot, [float]($x - (S 4)), [float]((& $toY $closes[$i0 + $hover]) - (S 4)), [float](S 8), [float](S 8)); $dot.Dispose()
        # bookings within two days of the pointer
        $lines = @()
        foreach ($j in ($hover - 2)..($hover + 2)) {
            if (-not $marks.ContainsKey($j)) { continue }
            foreach ($m in $marks[$j]) {
                $bk = $m.Booking   # not $t: names ignore case, $T is the top edge of the chart
                $what = if ($m.Kind -eq "D") { "{0} {1}" -f (Tr "Dividende"), (Protect-Amount -Text ("{0:N2} {1}" -f [double]$bk.Price, [string]$bk.Currency) -On $priv) }
                        else { "{0} {1} x {2:N2} {3}" -f (Tr ([string]$bk.Type)), (Protect-Amount -Text ("{0:0.####}" -f [double]$bk.Shares) -On $priv), [double]$bk.Price, [string]$bk.Currency }
                $lines += "{0}  {1}" -f (Format-IsoDateDe ([string]$m.Date)), $what
            }
        }
        if ($lines.Count -gt 0) {
            $lines = @($lines | Select-Object -First 6)
            $bw = S 250; $bh = (S 8) + $lines.Count * (S 18)
            $bx = if ($x + $bw + (S 12) -lt $R) { [int]$x + (S 10) } else { [int]$x - $bw - (S 10) }
            $bg = New-Object System.Drawing.SolidBrush($p.HeaderBg); $bp = New-Object System.Drawing.Pen($p.Border, 1)
            Fill-RoundedRect $G $bg (New-Object System.Drawing.RectangleF([float]$bx, [float]($T + (S 6)), [float]$bw, [float]$bh)) ([float](S 6)) $bp 0
            $bg.Dispose(); $bp.Dispose()
            $ly = $T + (S 10)
            foreach ($ln in $lines) { Write-OvText $G $ln $fontUi $p.Text ($bx + (S 8)) $ly ($bw - (S 16)) (S 18); $ly += S 18 }
        }
    }
    Write-OvText $G $head $fontUiBold $p.Text $L (S 4) ($W - 2 * $L) (S 20)
}

function Set-PositionView {
    # "Chart" or "Tables"
    param([string]$View)
    $c = $script:PosCtl
    if ($null -eq $c) { return }
    $script:Config.PosView = $View
    $isChart = ($View -ne "Tables")
    foreach ($x in $c.TableControls) { $x.Visible = -not $isChart }
    $c.Chart.Visible = $isChart
    foreach ($b in $c.ViewButtons) {
        $on = if ([string]$b.Tag -eq "V:Chart") { $isChart } elseif ([string]$b.Tag -eq "V:Tables") { -not $isChart } else { ([string]$b.Tag -eq ("R:" + $script:Config.PosChartRange)) }
        if (([string]$b.Tag).StartsWith("R:")) { $b.Visible = $isChart }
        if ($on) { Style-FlatButton -Btn $b -BgColor $script:Pal.Accent -FgColor $script:Pal.HeaderBg -BorderColor $script:Pal.Accent }
        else { Style-FlatButton -Btn $b -BgColor $script:Pal.Card -FgColor $script:Pal.Text -BorderColor $script:Pal.Border }
    }
    $c.Chart.Invalidate()
}

function Add-PositionChart {
    # called while the position window is built: switch "chart / tables" plus the chart itself
    param($Dlg, [array]$TableControls)
    $aT = [System.Windows.Forms.AnchorStyles]::Top; $aB = [System.Windows.Forms.AnchorStyles]::Bottom
    $aL = [System.Windows.Forms.AnchorStyles]::Left; $aR = [System.Windows.Forms.AnchorStyles]::Right
    $buttons = @()
    foreach ($def in @(@("V:Chart", "Kursverlauf", 12, 110, $false), @("V:Tables", "Buchungen und Summen", 126, 170, $false), @("R:3M", "3 M", 700, 52, $true), @("R:1Y", "1 J", 756, 52, $true), @("R:3Y", "3 J", 812, 52, $true), @("R:Max", "Alles", 868, 60, $true))) {
        $b = New-Object System.Windows.Forms.Button
        $b.SetBounds((S $def[2]), (S 182), (S $def[3]), (S 24)); $b.Font = $fontUi; $b.Text = Tr $def[1]; $b.Tag = $def[0]
        $b.Anchor = $aT -bor $(if ($def[4]) { $aR } else { $aL })
        $b.Add_Click({
            param($sender, $e)
            $tag = [string]$sender.Tag
            if ($tag.StartsWith("R:")) { $script:Config.PosChartRange = $tag.Substring(2); Set-PositionView "Chart" } else { Set-PositionView $tag.Substring(2) }
            Save-Config
        })
        $Dlg.Controls.Add($b)
        $buttons += $b
    }
    $pn = New-Object System.Windows.Forms.Panel
    $pn.SetBounds((S 12), (S 212), (S 916), (S 316)); $pn.Anchor = $aT -bor $aB -bor $aL -bor $aR
    Enable-DoubleBuffering -Control $pn
    $pn.Add_Paint({ param($sender, $e) try { Write-PositionChart -G $e.Graphics -W $sender.ClientSize.Width -H $sender.ClientSize.Height } catch { Write-WidgetLog "Position chart: $($_.Exception.Message)" "WARN" } })
    $pn.Add_Resize({ param($sender, $e) $sender.Invalidate() })
    $pn.Add_MouseMove({ param($sender, $e) if ($null -ne $script:PosCtl -and $script:PosCtl.MouseX -ne $e.X) { $script:PosCtl.MouseX = $e.X; $sender.Invalidate() } })
    $pn.Add_MouseLeave({ param($sender, $e) if ($null -ne $script:PosCtl) { $script:PosCtl.MouseX = -1; $sender.Invalidate() } })
    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    foreach ($def in @(@("PosChartAvg", "Einstandslinie zeigen"), @("PosChartMarks", "Käufe, Verkäufe, Dividenden zeigen"), @("PosChartLevels", "Zielkurs und Kursalarme zeigen"))) {
        $it = New-Object System.Windows.Forms.ToolStripMenuItem((Tr $def[1])); $it.Tag = $def[0]
        $it.Add_Click({ param($sender, $e) $key = [string]$sender.Tag; $script:Config.$key = -not [bool]$script:Config.$key; Save-Config; $script:PosCtl.Chart.Invalidate() })
        [void]$menu.Items.Add($it)
    }
    [void]$menu.Items.Add("-")
    $own = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Eigenen Zielkurs setzen ..."))
    $own.Add_Click({ Show-OwnTargetDialog $script:PosCtl.Ticker; $script:PosCtl.Chart.Invalidate() })
    [void]$menu.Items.Add($own)
    $menu.Add_Opening({ param($sender, $e) foreach ($it in $sender.Items) { if ($it -is [System.Windows.Forms.ToolStripMenuItem] -and $it.Tag) { $it.Checked = [bool]$script:Config.([string]$it.Tag) } } })
    $pn.ContextMenuStrip = $menu
    $Dlg.Controls.Add($pn)
    $script:PosCtl.Chart = $pn
    $script:PosCtl.ViewButtons = $buttons
    $script:PosCtl.TableControls = $TableControls
}
