# TerminalWidget UI part 12e (Overview screen, V10.0) - dot-sourced by TerminalWidget.ps1 in order, same scope as the main script.
# Keep UTF-8 with BOM.
# One painted canvas: everything is drawn from the data that is already loaded
# (quotes, 5-day sparklines, news). Opening it sends no extra requests.

$script:Ov = $null

function Get-OverviewData {
    $base = [string]$script:Config.Currency
    $pos = @()
    foreach ($k in @($script:Portfolio.Keys)) {
        $sym = ([string]$k).ToUpper()
        $pf = $script:Portfolio[$k]
        $sh = [double]$pf.Shares
        if ($sh -le 0) { continue }
        $cost = $sh * (Convert-CurrencyValue -Amount ([double]$pf.AvgPrice) -FromCurrency ([string]$pf.Currency) -ToCurrency $base)
        $q = $script:QuoteStore[$sym]
        $live = ($null -ne $q -and [double]$q.Price -gt 0)
        $price = 0.0; $val = $cost; $day = [double]::NaN; $dayPct = [double]::NaN
        if ($live) {
            $price = Convert-CurrencyValue -Amount ([double]$q.Price) -FromCurrency ([string]$q.Currency) -ToCurrency $base
            $val = $sh * $price
            if ([double]$q.PrevClose -gt 0) {
                $day = $val - $sh * (Convert-CurrencyValue -Amount ([double]$q.PrevClose) -FromCurrency ([string]$q.Currency) -ToCurrency $base)
                $dayPct = [double]$q.ChangePct
            }
        }
        $pos += [PSCustomObject]@{ Sym = $sym; Shares = $sh; Price = $price; Value = $val; Cost = $cost; Day = $day; DayPct = $dayPct; Live = $live; Cached = ($live -and [bool]$q.FromCache); Spark = $script:SparklineStore[$sym] }
    }
    $total = 0.0; $cost = 0.0; $day = 0.0; $prev = 0.0; $missing = 0; $cached = 0
    foreach ($p0 in $pos) {
        $total += $p0.Value; $cost += $p0.Cost
        if (-not $p0.Live) { $missing++ }
        if ($p0.Cached) { $cached++ }
        if (-not [double]::IsNaN($p0.Day)) { $day += $p0.Day; $prev += $p0.Value - $p0.Day }
    }
    $trendIn = @($pos | Where-Object { $_.Live -and $null -ne $_.Spark -and @($_.Spark).Count -ge 2 })
    $trend = @()
    # only with every position: a partial sum would look like a loss or gain
    if ($pos.Count -gt 0 -and $trendIn.Count -eq $pos.Count) {
        $trend = @(Get-CombinedTrend -Series @($trendIn | ForEach-Object { @{ EndValue = $_.Value; Values = [double[]]$_.Spark } }) -Points 60)
    }
    $held = @{}; foreach ($p0 in $pos) { $held[$p0.Sym] = $true }
    $watch = @()
    foreach ($w in @($script:Config.Watchlist)) {
        $u = ([string]$w).ToUpper()
        if (-not $u -or $held.ContainsKey($u)) { continue }
        $q = $script:QuoteStore[$u]
        if ($null -eq $q -or [double]$q.Price -le 0) { continue }
        $watch += [PSCustomObject]@{ Sym = $u; Price = [double]$q.Price; Currency = [string]$q.Currency; DayPct = [double]$q.ChangePct; Spark = $script:SparklineStore[$u] }
    }
    return [PSCustomObject]@{
        Base = $base; Positions = @($pos | Sort-Object Value -Descending); Total = $total; Cost = $cost
        Day = $day; DayPct = $(if ($prev -gt 0) { $day / $prev * 100.0 } else { [double]::NaN })
        Missing = $missing; Cached = $cached; Trend = $trend
        Watch = @($watch | Sort-Object @{ Expression = { [math]::Abs($_.DayPct) }; Descending = $true })
        Dates = @(Get-EventCalendar -Events $script:Events -Symbols @(@($script:Portfolio.Keys) + @($script:Config.Watchlist)) -Days 45)
        Goal = $(if ($missing -eq 0 -and $cached -eq 0) { Get-GoalProgress -Current $total -Target (Get-DepotGoal -Goals $script:Config.DepotGoals -Id ([string]$script:Config.ActiveDepot)).Value } else { $null })
        News = @($script:NewsItems | Where-Object { $null -ne $_ -and $_.Title } | Sort-Object Time -Descending | Select-Object -First 12)
    }
}

function Write-OvText {
    param($G, [string]$Text, $Font, $Color, [int]$X, [int]$Y, [int]$W, [int]$H, [string]$Align = "Left")
    if ($W -le 0 -or $H -le 0) { return }
    $tf = [System.Windows.Forms.TextFormatFlags]
    $fl = $tf::VerticalCenter -bor $tf::SingleLine -bor $tf::EndEllipsis -bor $tf::NoPrefix -bor $tf::NoPadding
    if ($Align -eq "Right") { $fl = $fl -bor $tf::Right } elseif ($Align -eq "Center") { $fl = $fl -bor $tf::HorizontalCenter }
    [System.Windows.Forms.TextRenderer]::DrawText($G, $Text, $Font, (New-Object System.Drawing.Rectangle($X, $Y, $W, $H)), $Color, $fl)
}

function Write-OvCard {
    param($G, [System.Drawing.Rectangle]$R, [string]$Title = "", [string]$Note = "")
    $p = $script:Pal
    $br = New-Object System.Drawing.SolidBrush($p.Card)
    $pen = New-Object System.Drawing.Pen((Get-MixColor -A $p.Border -B $p.Card -T 0.7), 1)
    Fill-RoundedRect $G $br (New-Object System.Drawing.RectangleF([float]$R.X, [float]$R.Y, [float]($R.Width - 1), [float]($R.Height - 1))) ([float](S 12)) $pen 0
    $br.Dispose(); $pen.Dispose()
    if ($Title) { Write-OvText $G $Title $fontUiBold $p.Text ($R.X + (S 16)) ($R.Y + (S 10)) ($R.Width - (S 32)) (S 20) }
    if ($Note) { Write-OvText $G $Note $fontUi $p.Muted ($R.X + [int]($R.Width / 3)) ($R.Y + (S 10)) ($R.Width - [int]($R.Width / 3) - (S 16)) (S 20) "Right" }
}

function Write-OvPill {
    # coloured percentage on a soft background of the same colour
    param($G, [double]$Pct, [int]$X, [int]$Y, [int]$W, [int]$H)
    $p = $script:Pal
    $nan = [double]::IsNaN($Pct)
    $col = if ($nan) { $p.Muted } elseif ($Pct -ge 0) { $colGreen } else { $colRed }
    $br = New-Object System.Drawing.SolidBrush((Get-MixColor -A $col -B $p.Card -T 0.16))
    Fill-RoundedRect $G $br (New-Object System.Drawing.RectangleF([float]$X, [float]$Y, [float]$W, [float]$H)) ([float]($H / 2)) $null 0
    $br.Dispose()
    $txt = if ($nan) { "-" } else { "{0:+0.00;-0.00;0.00}%" -f $Pct }
    Write-OvText $G $txt $fontUiBold $col $X $Y $W $H "Center"
}

function Add-OvHit {
    param([int]$X, [int]$Y, [int]$W, [int]$H, [string]$Kind, $Arg = $null)
    $script:Ov.Hits.Add([PSCustomObject]@{ R = (New-Object System.Drawing.Rectangle($X, $Y, $W, $H)); Kind = $Kind; Arg = $Arg })
}

function Write-OvHover {
    param($G, [int]$X, [int]$Y, [int]$W, [int]$H)
    $m = $script:Ov.Mouse
    if ($m.X -ge $X -and $m.X -lt ($X + $W) -and $m.Y -ge $Y -and $m.Y -lt ($Y + $H)) {
        $br = New-Object System.Drawing.SolidBrush((Get-MixColor -A $script:Pal.Hover -B $script:Pal.Card -T 0.6))
        Fill-RoundedRect $G $br (New-Object System.Drawing.RectangleF([float]$X, [float]$Y, [float]$W, [float]$H)) ([float](S 6)) $null 0
        $br.Dispose()
    }
}

function Write-OvHero {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal
    $priv = [bool]$script:Config.PrivacyMode
    Write-OvCard $G $R
    $x = $R.X + (S 20)
    Write-OvText $G ("{0}  ·  {1}" -f (Tr "Depotwert"), (Get-DepotName ([string]$script:Config.ActiveDepot))) $fontUi $p.Muted $x ($R.Y + (S 14)) (S 300) (S 18)
    # v15.1: findings of the booking check are shown at the top (a double buy doubled all period results in 15.0)
    $issues = Get-DashIssueCount
    if ($issues -gt 0) {
        $hx = $x + [System.Windows.Forms.TextRenderer]::MeasureText(("{0}  ·  {1}" -f (Tr "Depotwert"), (Get-DepotName ([string]$script:Config.ActiveDepot))), $fontUi).Width + (S 14)
        $ht = "⚠ " + ((Tr "{0} Befund(e) in der Buchungsprüfung - Zahlen können falsch sein") -f $issues)
        $hw = [System.Windows.Forms.TextRenderer]::MeasureText($ht, $fontUi).Width + (S 6)
        Write-OvHover $G $hx ($R.Y + (S 12)) $hw (S 22)
        Write-OvText $G $ht $fontUi $p.Warn $hx ($R.Y + (S 14)) $hw (S 18)
        Add-OvHit $hx ($R.Y + (S 12)) $hw (S 22) "Audit" ""
    }
    if ($D.Positions.Count -eq 0) {
        Write-OvText $G (Tr "Noch keine Positionen") $script:Ov.FontBig $p.Text $x ($R.Y + (S 40)) ($R.Width - (S 40)) (S 46)
        Write-OvText $G (Tr "Im Tab Portfolio eine Position anlegen oder eine CSV-Datei importieren.") $fontUi $p.Muted $x ($R.Y + (S 92)) ($R.Width - (S 40)) (S 18)
        return
    }
    $left = [math]::Min((S 380), [int]($R.Width * 0.46))
    Write-OvText $G (Protect-Amount -Text ("{0:N2} {1}" -f $D.Total, $D.Base) -On $priv) $script:Ov.FontBig $p.Text $x ($R.Y + (S 34)) $left (S 48)
    Write-OvPill $G $D.DayPct $x ($R.Y + (S 90)) (S 82) (S 24)
    $dayCol = if ($D.Day -ge 0) { $colGreen } else { $colRed }
    Write-OvText $G ((Protect-Amount -Text ("{0:+#,##0.00;-#,##0.00;0.00} {1}" -f $D.Day, $D.Base) -On $priv) + "  " + (Tr "heute")) $fontUi $dayCol ($x + (S 92)) ($R.Y + (S 90)) ($left - (S 92)) (S 24)
    # v15.4: "Gesamt" was the book gain only; now named so, with realized / dividends / discount beside it
    $pl = $D.Total - $D.Cost
    $sp = if ($null -ne $script:Ov -and $null -ne $script:Ov.Deep -and $null -ne $script:Ov.Deep.Split) { $script:Ov.Deep.Split } else { $null }
    $sepD = [bool]$script:Config.DiscountSeparate -and $null -ne $sp -and $sp.DiscOpen -gt 0
    if ($sepD) { $pl -= $sp.DiscOpen }
    $plBase = if ($sepD) { $D.Cost + $sp.DiscOpen } else { $D.Cost }
    $plPct = if ($plBase -gt 0) { $pl / $plBase * 100.0 } else { 0.0 }
    $plTxt = "{0}: {1}  ({2:+0.0;-0.0;0.0}%)" -f (Tr "Buchgewinn"), (Protect-Amount -Text ("{0:+#,##0.00;-#,##0.00;0.00} {1}" -f $pl, $D.Base) -On $priv), $plPct
    $parts = @()
    if ($null -ne $sp) {
        $fmtA = { param([double]$v) Protect-Amount -Text ("{0:+#,##0;-#,##0;0}" -f $v) -On $priv }
        if ([math]::Abs($sp.Realized) -ge 0.5) { $parts += "{0} {1}" -f (Tr "realisiert"), (& $fmtA $sp.Realized) }
        if ([math]::Abs($sp.Dividends) -ge 0.5) { $parts += "{0} {1}" -f (Tr "Dividenden"), (& $fmtA $sp.Dividends) }
        if ($sp.DiscAll -ge 0.5) { $parts += $(if ($sepD) { "{0} {1}" -f (Tr "Rabatt"), (& $fmtA $sp.DiscAll) } else { "{0} {1}" -f (Tr "davon Rabatt"), (& $fmtA $sp.DiscAll) }) }
    }
    Write-OvText $G $plTxt $fontUi $(if ($pl -ge 0) { $colGreen } else { $colRed }) $x ($R.Y + (S 120)) $left (S 18)
    $extra = 0
    if ($parts.Count -gt 0) { Write-OvText $G ($parts -join "  ·  ") $fontUi $p.Muted $x ($R.Y + (S 140)) $left (S 18); $extra = S 20 }
    # goal of the active depot (Portfolio > Ziele und Kosten); only with live prices for everything
    if ($null -ne $D.Goal) {
        $gy = $R.Y + (S 142) + $extra; $gw = [math]::Min((S 260), $left - (S 90))
        $tb = New-Object System.Drawing.SolidBrush($p.Input); $G.FillRectangle($tb, $x, ($gy + (S 6)), $gw, (S 5)); $tb.Dispose()
        $fb = New-Object System.Drawing.SolidBrush($(if ($D.Goal.Reached) { $colGreen } else { $p.Accent })); $G.FillRectangle($fb, $x, ($gy + (S 6)), [int]($gw * $D.Goal.BarPct / 100.0), (S 5)); $fb.Dispose()
        Write-OvText $G ((Tr "Ziel {0:N0}%") -f $D.Goal.Pct) $fontUi $p.Muted ($x + $gw + (S 8)) $gy (S 90) (S 16)
    }
    if ($D.Missing -gt 0) { Write-OvText $G ((Tr "{0} ohne Kurs: zum Einstand gerechnet") -f $D.Missing) $fontUi $p.Warn $x ($R.Y + (S 142) + $extra) $left (S 16) }
    elseif ($D.Cached -gt 0) { Write-OvText $G (Tr "Gespeicherte Kurse, Aktualisierung läuft") $fontUi $p.Warn $x ($R.Y + (S 142) + $extra) $left (S 16) }

    # v15.6: the chart range is selectable (chips top right); 5 days = intraday line with today's share counts,
    # longer ranges = value history from the bookings (stored daily values preferred) with the money put in as a dashed line
    $cx = $x + $left + (S 16); $cw = $R.Right - $cx - (S 16)
    if ($cw -lt (S 160)) { return }
    $cy = $R.Y + (S 40); $ch = $R.Height - (S 54)
    $rng = [string]$script:Config.DashHeroRange
    if (-not $rng) { $rng = "5D" }
    $chips = @(@("5D", "5T"), @("1M", "1M"), @("3M", "3M"), @("YTD", "YTD"), @("1Y", "1J"), @("MAX", "Max"))
    $chW = S 40; $chX = $R.Right - (S 16) - $chips.Count * ($chW + (S 4))
    foreach ($c in $chips) {
        $on = ($c[0] -eq $rng)
        $rr = New-Object System.Drawing.RectangleF([float]$chX, [float]($R.Y + (S 10)), [float]$chW, [float](S 22))
        $bb = New-Object System.Drawing.SolidBrush($(if ($on) { Get-MixColor -A $p.Accent -B $p.Card -T 0.7 } else { $p.Card }))
        Fill-RoundedRect $G $bb $rr ([float](S 6)) $null 0; $bb.Dispose()
        Write-OvText $G (Tr $c[1]) $fontUi $(if ($on) { $p.Accent } else { $p.Muted }) $chX ($R.Y + (S 12)) $chW (S 18) "Center"
        Add-OvHit $chX ($R.Y + (S 10)) $chW (S 22) "HeroRange" $c[0]
        $chX += $chW + (S 4)
    }
    $lblW = $R.Right - (S 16) - $chips.Count * ($chW + (S 4)) - $cx - (S 8)
    $inv = $null; $col = $colGreen; $lbl = ""
    if ($rng -eq "5D") {
        $v = @($D.Trend)
        $lbl = Tr "5 Tage (heutige Stückzahlen)"
        if ($v.Count -ge 2 -and [double]$v[0] -gt 0) { $lbl = "{0}  {1:+0.00;-0.00;0.00}%" -f $lbl, (([double]$v[$v.Count - 1] / [double]$v[0] - 1.0) * 100.0) }
        if ($v.Count -lt 2) { Write-OvText $G $lbl $fontUi $p.Muted $cx ($R.Y + (S 14)) $lblW (S 18) "Right"; Write-OvText $G (Tr "Verlauf erscheint, sobald alle Kurse geladen sind") $fontUi $p.Muted $cx $cy $cw $ch "Center"; return }
        if ($v[$v.Count - 1] -lt $v[0]) { $col = $colRed }
    } else {
        $sr = if ($null -ne $script:Ov -and $null -ne $script:Ov.Deep) { $script:Ov.Deep.Series } else { $null }
        if ($null -eq $sr -or @($sr.Dates).Count -lt 2) { Write-OvText $G (Get-DashWaitText) $fontUi $p.Muted $cx $cy $cw $ch "Center"; return }
        $from = Get-HeroRangeStart -Range $rng
        $dts = [string[]]$sr.Dates
        $i0 = if ($from) { [math]::Max(0, (Get-DateIndex -Dates $dts -Date $from)) } else { 0 }
        $snap = Read-DepotSnapshots
        $mg = Merge-DailySnapshots -Dates $dts -Value ([double[]]$sr.Value) -Snapshots $(if ($snap.Currency -eq [string]$script:Ov.Deep.Base) { $snap.Days } else { @{} })
        $v = @(for ($k = $i0; $k -lt $dts.Count; $k++) { [double]$mg.Value[$k] })
        $inv = @(for ($k = $i0; $k -lt $dts.Count; $k++) { [double]$sr.Invested[$k] })
        if ($v.Count -lt 2) { Write-OvText $G (Get-DashWaitText) $fontUi $p.Muted $cx $cy $cw $ch "Center"; return }
        $twr = Get-TwrBetween -Dates $dts -Value ([double[]]$mg.Value) -Invested ([double[]]$sr.Invested) -Dividends ([double[]]$sr.Dividends) -From $dts[$i0] -To $dts[$dts.Count - 1]
        $nReal = @(for ($k = $i0; $k -lt $dts.Count; $k++) { if (-not $mg.Rebuilt[$k]) { 1 } }).Count
        $lbl = "{0} - {1}" -f ([DateTime]::ParseExact($dts[$i0], "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture).ToString("dd.MM.yy")), (Tr "heute")
        if (-not [double]::IsNaN($twr)) { $lbl += "  {0:+0.00;-0.00;0.00}% {1}" -f $twr, (Tr "zeitgew."); if ($twr -lt 0) { $col = $colRed } }
        if ($nReal -lt $v.Count) { $lbl += "  ·  " + (Tr "teils nachgerechnet") }
    }
    Write-OvText $G $lbl $fontUi $p.Muted $cx ($R.Y + (S 14)) $lblW (S 18) "Right"
    $all = @($v) + $(if ($null -ne $inv) { @($inv | Where-Object { $_ -gt 0 }) } else { @() })
    $min = ($all | Measure-Object -Minimum).Minimum; $max = ($all | Measure-Object -Maximum).Maximum
    $span = if (($max - $min) -gt 0) { $max - $min } else { 1.0 }
    $toPts = {
        param($arr)
        $pp = New-Object System.Drawing.PointF[] $arr.Count
        for ($i = 0; $i -lt $arr.Count; $i++) {
            $pp[$i] = New-Object System.Drawing.PointF([float]($cx + $cw * $i / ($arr.Count - 1)), [float]($cy + $ch - (S 4) - ([double]$arr[$i] - $min) / $span * ($ch - (S 10))))
        }
        return ,$pp
    }
    $pts = & $toPts $v
    $area = New-Object System.Drawing.PointF[] ($v.Count + 2)
    [Array]::Copy($pts, $area, $v.Count)
    $area[$v.Count] = New-Object System.Drawing.PointF([float]($cx + $cw), [float]($cy + $ch))
    $area[$v.Count + 1] = New-Object System.Drawing.PointF([float]$cx, [float]($cy + $ch))
    $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.Rectangle($cx, ($cy - 1), $cw, ($ch + 2))), [System.Drawing.Color]::FromArgb(70, $col), [System.Drawing.Color]::FromArgb(0, $col), [single]90)
    $G.FillPolygon($grad, $area); $grad.Dispose()
    if ($null -ne $inv -and $inv.Count -eq $v.Count -and @($inv | Where-Object { $_ -gt 0 }).Count -ge 2) {
        $ipts = & $toPts $inv
        $ip = New-Object System.Drawing.Pen($p.Muted, [single](S 1)); $ip.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash
        $G.DrawLines($ip, $ipts); $ip.Dispose()
    }
    $pen = New-Object System.Drawing.Pen($col, [single](S 2)); $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $G.DrawLines($pen, $pts); $pen.Dispose()
}

function Write-OvPositions {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal
    $priv = [bool]$script:Config.PrivacyMode
    Write-OvCard $G $R (Tr "Depot heute") (Tr "nach Wert")
    $rowH = S 34
    $y = $R.Y + (S 38)
    $fit = [math]::Max(0, [int][math]::Floor(($R.Bottom - (S 8) - $y) / $rowH))
    $list = @($D.Positions)
    if ($list.Count -gt $fit) { $fit = [math]::Max(0, $fit - 1) }
    $wide = ($R.Width -ge (S 470))
    foreach ($it in @($list | Select-Object -First $fit)) {
        $x = $R.X + (S 8); $w = $R.Width - (S 16)
        Write-OvHover $G $x $y $w $rowH
        Add-OvHit $x $y $w $rowH "Ticker" $it.Sym
        Write-OvText $G $it.Sym $fontUiBold $p.Text ($x + (S 8)) $y (S 84) $rowH
        $cx = $x + (S 96)
        if ($wide -and $null -ne $it.Spark) { Draw-MiniSparkline -g $G -Rect (New-Object System.Drawing.Rectangle($cx, ($y + (S 4)), (S 90), ($rowH - (S 8)))) -Values $it.Spark -Neutral; $cx += S 100 }
        $pillW = S 80
        $valW = $x + $w - $pillW - (S 20) - $cx
        Write-OvText $G (Protect-Amount -Text ("{0:N2} {1}" -f $it.Value, $D.Base) -On $priv) $fontUi $p.Text $cx ($y + (S 2)) $valW (S 18) "Right"
        $wt = if ($D.Total -gt 0) { $it.Value / $D.Total } else { 0.0 }
        $bw = [math]::Max(0, [math]::Min((S 130), $valW - (S 8)))
        if ($bw -gt 0) {
            $bx = $cx + $valW - $bw
            $tr = New-Object System.Drawing.SolidBrush($p.Input); $G.FillRectangle($tr, $bx, ($y + (S 24)), $bw, (S 3)); $tr.Dispose()
            $fb = New-Object System.Drawing.SolidBrush($p.Accent); $G.FillRectangle($fb, $bx, ($y + (S 24)), [int]($bw * $wt), (S 3)); $fb.Dispose()
        }
        Write-OvPill $G $it.DayPct ($x + $w - $pillW - (S 6)) ($y + (S 6)) $pillW (S 22)
        $y += $rowH
    }
    if ($list.Count -gt $fit) { Write-OvText $G ((Tr "+ {0} weitere im Portfolio-Tab") -f ($list.Count - $fit)) $fontUi $p.Muted ($R.X + (S 16)) $y ($R.Width - (S 32)) (S 24) }
    if ($list.Count -eq 0) { Write-OvText $G (Tr "Keine Positionen") $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center" }
}

function Write-OvAllocation {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal
    Write-OvCard $G $R (Tr "Aufteilung")
    # v15.6: grouped by position, currency, sector, country or broker (chips in the header)
    $dim = [string]$script:Config.DashAllocDim
    if (-not $dim) { $dim = "Position" }
    $dims = @(@("Position", "Pos."), @("Currency", "Whg"), @("Sector", "Sektor"), @("Country", "Land"), @("Broker", "Broker"))
    $chX = $R.Right - (S 12)
    for ($k = $dims.Count - 1; $k -ge 0; $k--) {
        $t = Tr $dims[$k][1]
        $tw = [System.Windows.Forms.TextRenderer]::MeasureText($t, $fontUi).Width + (S 10)
        $chX -= $tw
        $on = ($dims[$k][0] -eq $dim)
        if ($on) { $bb = New-Object System.Drawing.SolidBrush((Get-MixColor -A $p.Accent -B $p.Card -T 0.7)); Fill-RoundedRect $G $bb (New-Object System.Drawing.RectangleF([float]$chX, [float]($R.Y + (S 9)), [float]$tw, [float](S 20))) ([float](S 6)) $null 0; $bb.Dispose() }
        Write-OvText $G $t $fontUi $(if ($on) { $p.Accent } else { $p.Muted }) $chX ($R.Y + (S 10)) $tw (S 18) "Center"
        Add-OvHit $chX ($R.Y + (S 9)) $tw (S 20) "AllocDim" $dims[$k][0]
        $chX -= S 2
    }
    $items = @(foreach ($ps in @($D.Positions)) { @{ Name = (Get-DashAllocKey -Sym $ps.Sym -Dim $dim); Value = $ps.Value } })
    $grp = @{}
    foreach ($it in $items) { $k0 = if ($it.Name) { [string]$it.Name } else { Tr "Unbekannt" }; if (-not $grp.ContainsKey($k0)) { $grp[$k0] = 0.0 }; $grp[$k0] += [double]$it.Value }
    $slices = @(Get-AllocationSlices -Items @($grp.Keys | ForEach-Object { @{ Name = $_; Value = $grp[$_] } }) -MaxSlices 6 -OtherName (Tr "Übrige"))
    # 20.3.2: the warning line gets its own room below the donut (it overlapped the ring)
    $warnH = 0
    if ($slices.Count -gt 0 -and $slices[0].Pct -ge 50 -and $slices[0].Name -ne (Tr "Unbekannt")) {
        $warnH = S 24
        Write-OvText $G ("⚠ " + ((Tr "Klumpen: {0} ist {1:N0}% des Depots") -f $slices[0].Name, $slices[0].Pct)) $fontUi $p.Warn ($R.X + (S 14)) ($R.Bottom - (S 24)) ($R.Width - (S 28)) (S 18)
    }
    if ($slices.Count -eq 0) { Write-OvText $G (Tr "Keine Positionen") $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center"; return }
    $size = [math]::Max((S 60), [math]::Min([int]($R.Width * 0.46), $R.Height - (S 58) - $warnH))
    $dx = $R.X + (S 18); $dy = $R.Y + (S 40) + [int](($R.Height - (S 52) - $warnH - $size) / 2)
    $pal = @(Get-SeriesPalette -Count 7)
    $ring = [math]::Max((S 10), [int]($size * 0.16))
    $arc = New-Object System.Drawing.Rectangle(($dx + [int]($ring / 2)), ($dy + [int]($ring / 2)), ($size - $ring), ($size - $ring))
    $a = -90.0
    for ($i = 0; $i -lt $slices.Count; $i++) {
        $sw = 360.0 * $slices[$i].Pct / 100.0
        $gapA = if ($slices.Count -gt 1 -and $sw -gt 4) { 1.6 } else { 0.0 }
        $pen = New-Object System.Drawing.Pen($pal[$i % $pal.Count], [single]$ring)
        $G.DrawArc($pen, $arc, [single]$a, [single][math]::Max(0.4, $sw - $gapA)); $pen.Dispose()
        $a += $sw
    }
    $cnt = if ($dim -eq "Position") { $D.Positions.Count } else { $grp.Count }
    $cntTxt = switch ($dim) { "Currency" { "Währungen" } "Sector" { "Sektoren" } "Country" { "Länder" } "Broker" { "Broker" } default { "Positionen" } }
    Write-OvText $G ([string]$cnt) $script:Ov.FontMid $p.Text $dx ($dy + [int]($size / 2) - (S 20)) $size (S 24) "Center"
    Write-OvText $G (Tr $cntTxt) $fontUi $p.Muted $dx ($dy + [int]($size / 2) + (S 4)) $size (S 16) "Center"
    $lx = $dx + $size + (S 18); $lw = $R.Right - $lx - (S 14)
    $ly = $R.Y + (S 40) + [int](($R.Height - (S 52) - $slices.Count * (S 22)) / 2)
    for ($i = 0; $i -lt $slices.Count; $i++) {
        $b = New-Object System.Drawing.SolidBrush($pal[$i % $pal.Count]); $G.FillEllipse($b, $lx, ($ly + (S 6)), (S 9), (S 9)); $b.Dispose()
        Write-OvText $G $slices[$i].Name $fontUi $p.Text ($lx + (S 16)) $ly ($lw - (S 66)) (S 22)
        Write-OvText $G ("{0:N1}%" -f $slices[$i].Pct) $fontUi $p.Muted ($lx + $lw - (S 52)) $ly (S 52) (S 22) "Right"
        $ly += S 22
    }
}

function Write-OvWatch {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal
    Write-OvCard $G $R (Tr "Watchlist in Bewegung") ""
    $rowH = S 28; $y = $R.Y + (S 38)
    $fit = [math]::Max(0, [int][math]::Floor(($R.Bottom - (S 8) - $y) / $rowH))
    foreach ($it in @($D.Watch | Select-Object -First $fit)) {
        $x = $R.X + (S 8); $w = $R.Width - (S 16)
        Write-OvHover $G $x $y $w $rowH
        Add-OvHit $x $y $w $rowH "Ticker" $it.Sym
        Write-OvText $G $it.Sym $fontUiBold $p.Text ($x + (S 8)) $y (S 84) $rowH
        if ($w -ge (S 330) -and $null -ne $it.Spark) { Draw-MiniSparkline -g $G -Rect (New-Object System.Drawing.Rectangle(($x + (S 96)), ($y + (S 3)), (S 70), ($rowH - (S 6)))) -Values $it.Spark -Neutral }
        $nameEnd = if ($w -ge (S 330)) { S 172 } else { S 96 }
        if ($w - (S 92) - $nameEnd -ge (S 70)) { Write-OvText $G ("{0:N2} {1}" -f $it.Price, $it.Currency) $fontUi $p.Muted ($x + $nameEnd) $y ($w - (S 96) - $nameEnd) $rowH "Right" }
        Write-OvPill $G $it.DayPct ($x + $w - (S 86)) ($y + (S 4)) (S 80) (S 20)
        $y += $rowH
    }
    if ($D.Watch.Count -eq 0) { Write-OvText $G (Tr "Noch keine Kurse") $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center" }
}

function Write-OvDates {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal
    Write-OvCard $G $R (Tr "Nächste Termine")
    $rowH = S 40; $y = $R.Y + (S 38)
    $fit = [math]::Max(0, [int][math]::Floor(($R.Bottom - (S 8) - $y) / $rowH))
    foreach ($it in @($D.Dates | Select-Object -First $fit)) {
        $x = $R.X + (S 8); $w = $R.Width - (S 16)
        Write-OvHover $G $x $y $w $rowH
        Add-OvHit $x $y $w $rowH "Ticker" $it.Ticker
        $when = if ($it.Days -eq 0) { Tr "heute" } elseif ($it.Days -eq 1) { Tr "morgen" } else { (Tr "in {0} T") -f $it.Days }
        $soon = ($it.Days -le 7 -and $it.Kind -eq "Quartalszahlen")
        Write-OvText $G $it.Ticker $fontUiBold $p.Text ($x + (S 8)) ($y + (S 2)) ($w - (S 90)) (S 20)
        Write-OvText $G $when $fontUiBold $(if ($soon) { $p.Warn } else { $p.Muted }) ($x + $w - (S 84)) ($y + (S 2)) (S 76) (S 20) "Right"
        Write-OvText $G ("{0}  ·  {1}" -f (Tr $it.Kind), (Format-IsoDateDe $it.Date)) $fontUi $p.Muted ($x + (S 8)) ($y + (S 20)) ($w - (S 16)) (S 18)
        $y += $rowH
    }
    if ($D.Dates.Count -eq 0) { Write-OvText $G (Tr "Keine Termine in 45 Tagen bekannt") $fontUi $p.Muted ($R.X + (S 8)) $R.Y ($R.Width - (S 16)) $R.Height "Center" }
}

function Write-OvNews {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal
    Write-OvCard $G $R (Tr "Neueste Meldungen")
    $rowH = S 40; $y = $R.Y + (S 38)
    $fit = [math]::Max(0, [int][math]::Floor(($R.Bottom - (S 8) - $y) / $rowH))
    foreach ($it in @($D.News | Select-Object -First $fit)) {
        $x = $R.X + (S 8); $w = $R.Width - (S 16)
        Write-OvHover $G $x $y $w $rowH
        Add-OvHit $x $y $w $rowH "News" $it
        Write-OvText $G ([string]$it.Title) $fontUi $p.Text ($x + (S 8)) ($y + (S 2)) ($w - (S 16)) (S 20)
        $meta = "{0}  ·  {1}  ·  {2}" -f (@($it.Syms) -join " "), [string]$it.Publisher, ([DateTime]$it.Time).ToString("dd.MM. HH:mm")
        Write-OvText $G $meta $fontUi $p.Muted ($x + (S 8)) ($y + (S 20)) ($w - (S 16)) (S 18)
        $y += $rowH
    }
    if ($D.News.Count -eq 0) { Write-OvText $G (Tr "Noch keine Meldungen geladen (Tab News)") $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center" }
}

# ---- 13.6: dashboard blocks ----
function Get-DashChoices { return @("Value", "Periods", "Positions", "Allocation", "Months", "Movers", "Calendar", "DivPlan", "Watch", "Alerts", "Dates", "Income", "Risk", "Records", "Health", "News") }

function Get-DashBlockInfo {
    # name, default width (twelfths), minimum height, share of spare height
    param([string]$Id)
    switch ($Id) {
        "Value"      { return @{ Name = "Depotwert"; Span = 12; MinH = 184; Grow = 0.0 } }
        "Periods"    { return @{ Name = "Ergebnis nach Zeitraum"; Span = 12; MinH = 116; Grow = 0.0 } }
        # v15.6: with few positions these blocks stay as small as their content instead of filling the screen
        "Positions"  { $n = @($script:Portfolio.Keys).Count; return @{ Name = "Depot heute"; Span = 7; MinH = [math]::Max(150, [math]::Min(250, 60 + $n * 34)); Grow = $(if ($n -le 4) { 0.0 } else { 1.0 }) } }
        "Allocation" { $n = @($script:Portfolio.Keys).Count; return @{ Name = "Aufteilung"; Span = 5; MinH = 220; Grow = $(if ($n -le 4) { 0.0 } else { 1.0 }) } }
        "Months"     { return @{ Name = "Rendite je Monat"; Span = 7; MinH = 200; Grow = 0.5 } }
        "Movers"     { return @{ Name = "Beitrag im Zeitraum"; Span = 5; MinH = 200; Grow = 0.5 } }
        "Watch"      { return @{ Name = "Watchlist in Bewegung"; Span = 4; MinH = 190; Grow = 0.7 } }
        "Alerts"     { return @{ Name = "Alarme"; Span = 4; MinH = 190; Grow = 0.7 } }
        "Dates"      { return @{ Name = "Nächste Termine"; Span = 4; MinH = 190; Grow = 0.7 } }
        "Income"     { return @{ Name = "Gebuchte Dividenden"; Span = 4; MinH = 170; Grow = 0.2 } }
        "Risk"       { return @{ Name = "Risiko auf einen Blick"; Span = 4; MinH = 170; Grow = 0.2 } }
        "Records"    { return @{ Name = "Rekorde"; Span = 4; MinH = 204; Grow = 0.2 } }
        "Health"     { return @{ Name = "Datenzustand"; Span = 4; MinH = 170; Grow = 0.2 } }
        "News"       { return @{ Name = "Neueste Meldungen"; Span = 12; MinH = 200; Grow = 0.5 } }
        "Calendar"   { return @{ Name = "Kalender (Tagesrenditen)"; Span = 8; MinH = 190; Grow = 0.2 } }
        "DivPlan"    { return @{ Name = "Dividenden nächste 12 Monate"; Span = 4; MinH = 190; Grow = 0.2 } }
    }
    return @{ Name = $Id; Span = 6; MinH = 160; Grow = 0.0 }
}

function Get-DashBlocks { return @(Get-SectionList -Saved $script:Config.DashBlocks -Choices (Get-DashChoices)) }

function Start-DashHistoryLoad {
    # daily closes since the first booking and exchange rates, shared with the analysis window
    $txs = $script:Transactions.ToArray()
    $first = Get-EarliestBookingDate -Transactions @($txs | Where-Object { [string]$_.Type -in @("Kauf", "Verkauf", "Dividende") })
    if (-not $first) { return }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $fromD = [DateTime]::ParseExact($first, "yyyy-MM-dd", $inv).AddDays(-10)
    $from = $fromD.ToString("yyyy-MM-dd")
    $p1 = ([DateTimeOffset]$fromD).ToUnixTimeSeconds()
    $p2 = ([DateTimeOffset]((Get-Date).AddDays(1))).ToUnixTimeSeconds()
    $urls = @{}
    $bsym = [string]$script:Config.AnalysisBenchmark
    foreach ($s in @(@(Get-AnalysisSymbols) + @($bsym) | Where-Object { $_ } | Select-Object -Unique)) {
        $h = $script:AnaHist[$s]
        if ($null -ne $h -and ((Get-Date) - $h.At).TotalMinutes -lt 30 -and [string]::CompareOrdinal([string]$h.From, $from) -le 0) { continue }
        $urls[$s] = "https://query1.finance.yahoo.com/v8/finance/chart/{0}?interval=1d&period1={1}&period2={2}&events=div%7Csplit" -f [Uri]::EscapeDataString($s), $p1, $p2
    }
    $curs = @($txs | ForEach-Object { Get-NormalizedCurrencyCode ([string]$_.Currency) }) + @(Get-AnalysisBase)
    foreach ($k in $script:Portfolio.Keys) { $curs += Get-InstrumentCurrency ([string]$k) }
    foreach ($s in @($script:AnaHist.Keys)) { $curs += [string]$script:AnaHist[$s].Hist.Currency }
    $fxUrls = Get-AnalysisFxUrls -Currencies @($curs | Sort-Object -Unique) -From $from -P1 $p1 -P2 $p2
    if (($urls.Count + $fxUrls.Count) -eq 0) { return }
    if ($null -ne $script:Ov) { $script:Ov.Loading = $true }
    Start-FetchJob -Urls (@($urls.Values) + @($fxUrls.Values)) -MaxConcurrency 4 -Context @{ Urls = $urls; Fx = $fxUrls; From = $from; P1 = $p1; P2 = $p2 } -OnComplete {
        param($Box, $Ctx)
        foreach ($s in @($Ctx.Urls.Keys)) {
            $h = ConvertFrom-YahooDailyHistory -Json $Box.Results[$Ctx.Urls[$s]]
            if ($null -eq $h) { continue }
            $script:AnaHist[$s] = @{ Hist = $h; At = (Get-Date); From = $Ctx.From }
            $old = $script:SplitCache[$s]
            if ($null -eq $old -or -not [bool]$old.Full) { $script:SplitCache[$s] = @{ Splits = @($h.Splits); ToYear = (Get-Date).Year } }
        }
        Save-FxHistResults -Box $Box -FxUrls $Ctx.Fx -From $Ctx.From
        if ($null -eq $script:Ov) { return }
        $more = Get-AnalysisFxUrls -Currencies @(@($script:AnaHist.Keys) | ForEach-Object { [string]$script:AnaHist[$_].Hist.Currency }) -From $Ctx.From -P1 $Ctx.P1 -P2 $Ctx.P2
        $done = { $script:Ov.Loading = $false; Update-DashDeep; $script:Ov.Canvas.Invalidate() }
        if ($more.Count -eq 0) { & $done; return }
        Start-FetchJob -Urls @($more.Values) -MaxConcurrency 3 -Context @{ Fx = $more; From = $Ctx.From } -OnComplete {
            param($Box2, $Ctx2)
            Save-FxHistResults -Box $Box2 -FxUrls $Ctx2.Fx -From $Ctx2.From
            if ($null -ne $script:Ov) { $script:Ov.Loading = $false; Update-DashDeep; $script:Ov.Canvas.Invalidate() }
        }
    }
}

function Update-DashDeep {
    # everything that needs the price history; computed once, not on every repaint
    if ($null -eq $script:Ov) { return }
    $deep = @{ Periods = @{}; Compare = @{}; Records = $null; Bench = [string]$script:Config.AnalysisBenchmark; Months = @(); Drawdown = $null; Dividends = $null; Findings = $null }
    $txs = $script:Transactions.ToArray()
    if ($txs.Count -gt 0) {
        try {
            $base = Get-AnalysisBase
            $fx = Get-FxHistoryMap; $fb = Get-AnalysisFallbackFx; $splits = Get-SplitMap
            $prices = Get-AnalysisPriceMap
            $ledger = Get-PortfolioLedger -Transactions $txs -Base $base -History $fx -FallbackFromEur $fb -Splits $splits
            $deep.Dividends = Get-DividendSums -Ledger $ledger
            $deep.Split = Get-ResultSplit -Ledger $ledger
            $deep.Base = $base
            if ($prices.Count -gt 0) {
                # the benchmark must not count as a holding
                $own = @{}; foreach ($k in $prices.Keys) { if ($k -ne $deep.Bench -or $script:Portfolio.ContainsKey($k)) { $own[$k] = $prices[$k] } }
                $prices = $own
                foreach ($rg in @(Get-DashRanges)) {
                    $deep.Periods[$rg.Id] = Get-PeriodResult -Transactions $txs -Prices $prices -Base $base -History $fx -FallbackFromEur $fb -Splits $splits -From $rg.From -To $rg.To
                }
                $series = Get-PortfolioValueSeries -Transactions $txs -Prices $prices -Base $base -History $fx -FallbackFromEur $fb
                $deep.Series = $series
                if ($null -ne $series) {
                    $deep.DayRet = Get-DailyReturnMap -Dates $series.Dates -Value $series.Value -Invested $series.Invested -Dividends $series.Dividends
                    $deep.Months = @(Get-MonthlyReturns -Dates $series.Dates -Value $series.Value -Invested $series.Invested -Dividends $series.Dividends | Select-Object -Last 12)
                    $bh = if ($deep.Bench -and $null -ne $script:AnaHist[$deep.Bench]) { $script:AnaHist[$deep.Bench].Hist } else { $null }
                    foreach ($rg in @(Get-DashRanges)) {
                        $mine = Get-TwrBetween -Dates $series.Dates -Value $series.Value -Invested $series.Invested -Dividends $series.Dividends -From $rg.From -To $rg.To
                        $idx = [double]::NaN
                        if ($null -ne $bh) {
                            $i0 = Get-DateIndex -Dates ([string[]]$bh.Dates) -Date $rg.From
                            $i1 = Get-DateIndex -Dates ([string[]]$bh.Dates) -Date $rg.To
                            if ($i0 -ge 0 -and $i1 -gt $i0) {
                                $v0 = (Convert-AmountOnDate -Amount ([double]$bh.Closes[$i0]) -From ([string]$bh.Currency) -To $base -Date $rg.From -History $fx -FallbackFromEur $fb).Value
                                $v1 = (Convert-AmountOnDate -Amount ([double]$bh.Closes[$i1]) -From ([string]$bh.Currency) -To $base -Date $rg.To -History $fx -FallbackFromEur $fb).Value
                                if ($v0 -gt 0) { $idx = ($v1 / $v0 - 1.0) * 100.0 }
                            }
                        }
                        $deep.Compare[$rg.Id] = @{ Mine = $mine; Index = $idx }
                    }
                    $deep.Records = Get-ReturnRecords -Dates $series.Dates -Value $series.Value -Invested $series.Invested -Dividends $series.Dividends
                    $deep.Drawdown = Get-DrawdownStats -Dates $series.Dates -Value $series.Value -Invested $series.Invested -Dividends $series.Dividends
                }
            }
        } catch { Write-WidgetLog "Dashboard history: $($_.Exception.Message)" "WARN" }
    }
    try { $deep.Findings = @(Test-Bookings -Transactions $txs -Portfolio $script:Portfolio -Splits (Get-SplitMap) | Where-Object { @($script:Config.CheckHidden) -notcontains (Get-FindingKey $_) }) }
    catch { Write-WidgetLog "Dashboard booking check: $($_.Exception.Message)" "WARN" }
    $script:Ov.Deep = $deep
}

function Get-DashWaitText {
    if ($script:Transactions.Count -eq 0) { return (Tr "Braucht Buchungen (Portfolio-Tab)") }
    if ($script:Ov.Loading) { return (Tr "Kursverläufe werden geladen ...") }
    return (Tr "Kein Kursverlauf verfügbar")
}

function Write-DashPeriods {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal; $priv = [bool]$script:Config.PrivacyMode; $deep = $script:Ov.Deep
    $ranges = @(Get-DashRanges)
    $gap = S 10; $w = [int](($R.Width - 3 * $gap) / 4)
    for ($i = 0; $i -lt $ranges.Count; $i++) {
        $rg = $ranges[$i]
        $x = $R.X + $i * ($w + $gap)
        $card = New-Object System.Drawing.Rectangle($x, $R.Y, $w, $R.Height)
        Write-OvCard $G $card
        Add-OvHit $x $R.Y $w $R.Height "Period" $rg.Id
        if ([string]$script:Config.DashPeriod -eq $rg.Id) {
            $b = New-Object System.Drawing.SolidBrush($p.Accent); $G.FillRectangle($b, ($x + (S 14)), ($R.Y + $R.Height - (S 5)), ($w - (S 28)), (S 3)); $b.Dispose()
        }
        Write-OvText $G (Tr $rg.Label) $fontUi $p.Muted ($x + (S 14)) ($R.Y + (S 10)) ($w - (S 28)) (S 18)
        $res = if ($null -ne $deep) { $deep.Periods[$rg.Id] } else { $null }
        if ($null -eq $res -or @($res.Rows).Count -eq 0) { Write-OvText $G (Get-DashWaitText) $fontUi $p.Muted ($x + (S 14)) ($R.Y + (S 34)) ($w - (S 28)) (S 40); continue }
        # v15.4: the big number is the time-weighted return (buys and sells taken out, comparable with the index);
        # the money result stays below it. Without a value history the old figure is used.
        $cmp = $deep.Compare[$rg.Id]
        $twr = if ($null -ne $cmp -and -not [double]::IsNaN([double]$cmp.Mine)) { [double]$cmp.Mine } else { [double]::NaN }
        $big = if (-not [double]::IsNaN($twr)) { $twr } else { [double]$res.Pct }
        $col = if ($(if ([double]::IsNaN($big)) { $res.Result } else { $big }) -ge 0) { $colGreen } else { $colRed }
        $pct = if ([double]::IsNaN($big)) { "-" } else { "{0:+0.00;-0.00;0.00}%" -f $big }
        Write-OvText $G $pct $script:Ov.FontMid $col ($x + (S 14)) ($R.Y + (S 32)) ($w - (S 28)) (S 28)
        $amt = Protect-Amount -Text ("{0:+#,##0;-#,##0;0} {1}" -f $res.Result, $deep.Base) -On $priv
        if (@($res.Missing).Count -gt 0) { $amt += "  *" }
        Write-OvText $G $amt $fontUi $p.Text ($x + (S 14)) ($R.Y + (S 62)) ($w - (S 28)) (S 20)
        if ([bool]$script:Config.DashCompare -and $null -ne $cmp -and -not [double]::IsNaN($cmp.Mine) -and -not [double]::IsNaN($cmp.Index)) {
            $txt = (Tr "Index {0:+0.0;-0.0;0.0}%  ·  {1:+0.0;-0.0;0.0} Pkt.") -f $cmp.Index, ($cmp.Mine - $cmp.Index)
            Write-OvText $G $txt $fontUi $(if ($cmp.Mine -ge $cmp.Index) { $colGreen } else { $colRed }) ($x + (S 14)) ($R.Y + (S 84)) ($w - (S 22)) (S 18)
        } elseif ([double]::IsNaN($twr) -and $null -ne $deep.Compare -and $deep.Compare.Count -gt 0) {
            Write-OvText $G (Tr "Ergebnis / Einsatz (kein Verlauf)") $fontUi $p.Muted ($x + (S 14)) ($R.Y + (S 84)) ($w - (S 22)) (S 18)
        }
    }
}

function Write-DashMonths {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal; $deep = $script:Ov.Deep
    Write-OvCard $G $R (Tr "Rendite je Monat") (Tr "zeitgewichtet")
    $months = if ($null -ne $deep) { @($deep.Months | Where-Object { $null -ne $_ -and -not [double]::IsNaN([double]$_.Pct) -and -not [double]::IsInfinity([double]$_.Pct) }) } else { @() }
    if ($months.Count -eq 0) { Write-OvText $G (Get-DashWaitText) $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center"; return }
    $maxAbs = 1.0; foreach ($m in $months) { $maxAbs = [math]::Max($maxAbs, [math]::Abs($m.Pct)) }
    $hasNeg = @($months | Where-Object { $_.Pct -lt 0 }).Count -gt 0
    $top = $R.Y + (S 54); $bottom = $R.Bottom - (S 30)
    if ($hasNeg) { $bottom -= S 16 }
    $negShare = 0.0; $scale = ($bottom - $top) / $maxAbs
    if ($hasNeg) {
        $minV = 0.0; $maxV = 0.0
        foreach ($m in $months) { $minV = [math]::Min($minV, $m.Pct); $maxV = [math]::Max($maxV, $m.Pct) }
        $negShare = -$minV / ($maxV - $minV)
        $scale = ($bottom - $top) / [math]::Max(0.5, $maxV - $minV)
    }
    $zero = [int]($bottom - ($bottom - $top) * $negShare)
    # v15.1: few months start at the left with wider bars instead of one thin bar at the far right
    $slots = [math]::Max(6, [math]::Min(12, $months.Count))
    $slot = ($R.Width - (S 28)) / [double]$slots
    $x0 = $R.X + (S 14)
    $pen = New-Object System.Drawing.Pen($p.Border, 1); $G.DrawLine($pen, ($R.X + (S 14)), $zero, ($R.Right - (S 14)), $zero); $pen.Dispose()
    for ($i = 0; $i -lt $months.Count; $i++) {
        $m = $months[$i]
        $sx = [int]($x0 + $i * $slot); $bw = [math]::Max(3, [math]::Min((S 44), [int]($slot - (S 8))))
        $bx = $sx + [int](($slot - $bw) / 2) - (S 4)
        $h = [math]::Max(1, [int]([math]::Abs($m.Pct) * $scale))
        $y = if ($m.Pct -ge 0) { $zero - $h } else { $zero + 1 }
        $col = if ($m.Pct -ge 0) { $colGreen } else { $colRed }
        $b = New-Object System.Drawing.SolidBrush($col); $G.FillRectangle($b, ($bx + (S 4)), $y, $bw, $h); $b.Dispose()
        $ly = if ($m.Pct -ge 0) { $y - (S 16) } else { $y + $h }
        if ($slot -ge (S 34)) { Write-OvText $G ("{0:+0.0;-0.0;0.0}" -f $m.Pct) $fontUi $col $sx $ly ([int]$slot) (S 16) "Center" }
        Write-OvText $G ((New-Object DateTime($m.Year, $m.Month, 1)).ToString("MMM")) $fontUi $p.Muted $sx ($R.Bottom - (S 24)) ([int]$slot) (S 18) "Center"
    }
}

function Write-DashMovers {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal; $priv = [bool]$script:Config.PrivacyMode; $deep = $script:Ov.Deep
    $sel = @(Get-DashRanges | Where-Object { $_.Id -eq [string]$script:Config.DashPeriod }) + @(Get-DashRanges)[2]
    $sel = $sel[0]
    Write-OvCard $G $R (Tr "Beitrag im Zeitraum") (Tr $sel.Label)
    $res = if ($null -ne $deep) { $deep.Periods[$sel.Id] } else { $null }
    if ($null -eq $res -or @($res.Rows).Count -eq 0) { Write-OvText $G (Get-DashWaitText) $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center"; return }
    $rowH = S 26; $y = $R.Y + (S 38)
    $fit = [math]::Max(1, [int][math]::Floor(($R.Bottom - (S 8) - $y) / $rowH))
    $all = @($res.Rows)
    $show = $all
    if ($all.Count -gt $fit) { $up = [int][math]::Ceiling($fit / 2.0); $show = @($all | Select-Object -First $up) + @($all | Select-Object -Last ($fit - $up)) }
    $maxAbs = 0.01; foreach ($x in $show) { $maxAbs = [math]::Max($maxAbs, [math]::Abs($x.Result)) }
    foreach ($it in $show) {
        $x = $R.X + (S 8); $w = $R.Width - (S 16)
        Write-OvHover $G $x $y $w $rowH
        Add-OvHit $x $y $w $rowH "Position" $it.Ticker
        $col = if ($it.Result -ge 0) { $colGreen } else { $colRed }
        Write-OvText $G $it.Ticker $fontUiBold $p.Text ($x + (S 8)) $y (S 74) $rowH
        $barW = $w - (S 186)
        if ($barW -gt (S 20)) {
            $b = New-Object System.Drawing.SolidBrush((Get-MixColor -A $col -B $p.Card -T 0.55))
            $G.FillRectangle($b, ($x + (S 86)), ($y + (S 9)), [math]::Max(2, [int]($barW * [math]::Abs($it.Result) / $maxAbs)), (S 8)); $b.Dispose()
        }
        # privacy: the share of the whole result is not an amount
        $txt = if ($priv) { if ([double]::IsNaN($it.Pct)) { "-" } else { "{0:+0.0;-0.0;0.0}%" -f $it.Pct } } else { "{0:+#,##0;-#,##0;0} {1}" -f $it.Result, $deep.Base }
        Write-OvText $G $txt $fontUiBold $col ($x + $w - (S 100)) $y (S 92) $rowH "Right"
        $y += $rowH
    }
}

function Write-DashAlerts {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal
    $all = @(Get-AlertOverviewRows | Where-Object { $_.Status -in @("Active", "Hit") })
    $list = @(@($all | Where-Object { $_.Status -eq "Hit" }) + @($all | Where-Object { $_.Status -eq "Active" }))
    Write-OvCard $G $R (Tr "Alarme") ("{0} {1}" -f $list.Count, (Tr "aktiv"))
    $rowH = S 40; $y = $R.Y + (S 38)
    $fit = [math]::Max(0, [int][math]::Floor(($R.Bottom - (S 8) - $y) / $rowH))
    foreach ($it in @($list | Select-Object -First $fit)) {
        $x = $R.X + (S 8); $w = $R.Width - (S 16); $hit = ($it.Status -eq "Hit")
        Write-OvHover $G $x $y $w $rowH
        Add-OvHit $x $y $w $rowH "Ticker" ([string]$it.Alert.Ticker)
        Write-OvText $G ([string]$it.Alert.Ticker) $fontUiBold $p.Text ($x + (S 8)) ($y + (S 2)) ($w - (S 100)) (S 20)
        Write-OvText $G $(if ($hit) { Tr "ausgelöst" } else { [string]$it.Gap }) $fontUiBold $(if ($hit) { $p.Warn } else { $p.Accent }) ($x + $w - (S 94)) ($y + (S 2)) (S 86) (S 20) "Right"
        Write-OvText $G ([string]$it.What) $fontUi $p.Muted ($x + (S 8)) ($y + (S 20)) ($w - (S 16)) (S 18)
        $y += $rowH
    }
    if ($list.Count -eq 0) { Write-OvText $G (Tr "Keine aktiven Alarme") $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center" }
}

function Write-DashLines {
    # label / value rows of the small cards; Rows: @(label, value, color, hitKind)
    param($G, [System.Drawing.Rectangle]$R, $Rows)
    $p = $script:Pal
    $y = $R.Y + (S 40)
    foreach ($row in @($Rows)) {
        if ($y + (S 22) -gt $R.Bottom - (S 4)) { break }
        if ($row.Count -ge 4 -and $row[3]) { Write-OvHover $G ($R.X + (S 8)) $y ($R.Width - (S 16)) (S 24); Add-OvHit ($R.X + (S 8)) $y ($R.Width - (S 16)) (S 24) $row[3] $null }
        Write-OvText $G ([string]$row[0]) $fontUi $p.Muted ($R.X + (S 16)) $y ($R.Width - (S 150)) (S 24)
        $col = if ($null -ne $row[2]) { $row[2] } else { $p.Text }
        Write-OvText $G ([string]$row[1]) $fontUiBold $col ($R.Right - (S 134)) $y (S 118) (S 24) "Right"
        $y += S 25
    }
}

function Write-DashIncome {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal; $priv = [bool]$script:Config.PrivacyMode; $deep = $script:Ov.Deep
    Write-OvCard $G $R (Tr "Gebuchte Dividenden")
    $s = if ($null -ne $deep) { $deep.Dividends } else { $null }
    if ($null -eq $s -or ($s.ThisYear + $s.LastYear + $s.Last12) -eq 0) { Write-OvText $G (Tr "Noch keine Dividenden gebucht") $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center"; return }
    $f = { param($v) Protect-Amount -Text ("{0:N2} {1}" -f $v, $deep.Base) -On $priv }
    $rows = @(
        , @((Tr "Dieses Jahr"), (& $f $s.ThisYear), $null)
        , @((Tr "Vorjahr bis heute"), (& $f $s.LastYearToDate), $null)
        , @((Tr "Vorjahr gesamt"), (& $f $s.LastYear), $null)
        , @((Tr "Letzte 12 Monate"), (& $f $s.Last12), $null)
    )
    if ($s.LastYearToDate -gt 0) {
        $chg = ($s.ThisYear / $s.LastYearToDate - 1.0) * 100.0
        $rows += , @((Tr "Gegenüber Vorjahr"), ("{0:+0.0;-0.0;0.0}%" -f $chg), $(if ($chg -ge 0) { $colGreen } else { $colRed }))
    }
    Write-DashLines $G $R $rows
}

function Write-DashRisk {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal; $deep = $script:Ov.Deep
    Write-OvCard $G $R (Tr "Risiko auf einen Blick")
    $rows = @()
    $c = Get-ConcentrationStats -Values ([double[]]@($D.Positions | ForEach-Object { $_.Value }))
    if ($null -ne $c) {
        $rows += , @((Tr "Größte Position"), ("{0:N1}%" -f $c.Top1), $(if ($c.Top1 -ge 35) { $p.Warn } else { $null }))
        $rows += , @((Tr "Größte 3 zusammen"), ("{0:N1}%" -f $c.Top3), $null)
        $rows += , @((Tr "Wirksame Positionen"), ((Tr "{0:N1} von {1}") -f $c.Effective, $c.Count), $null)
    }
    if ($null -ne $deep -and $null -ne $deep.Drawdown) {
        $rows += , @((Tr "Abstand zum Hoch"), ("{0:N1}%" -f $deep.Drawdown.Current), $(if ($deep.Drawdown.Current -lt -0.05) { $colRed } else { $colGreen }))
        $rows += , @((Tr "Größter Rückgang"), ("{0:N1}%" -f $deep.Drawdown.Max), $colRed)
    }
    if ($rows.Count -eq 0) { Write-OvText $G (Tr "Keine Positionen") $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center"; return }
    Write-DashLines $G $R $rows
}

function Write-DashRecords {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal; $deep = $script:Ov.Deep
    Write-OvCard $G $R (Tr "Rekorde")
    $rec = if ($null -ne $deep) { $deep.Records } else { $null }
    if ($null -eq $rec) { Write-OvText $G (Get-DashWaitText) $fontUi $p.Muted $R.X $R.Y $R.Width $R.Height "Center"; return }
    $day = { param($x) "{0}  {1:+0.0;-0.0;0.0}%" -f (Format-IsoDateDe $x.Date), $x.Pct }
    $mon = { param($x) "{0:00}.{1}  {2:+0.0;-0.0;0.0}%" -f $x.Month, $x.Year, $x.Pct }
    $rows = @(
        , @((Tr "Bester Tag"), (& $day $rec.BestDay), $colGreen)
        , @((Tr "Schwächster Tag"), (& $day $rec.WorstDay), $colRed)
    )
    if ($null -ne $rec.BestMonth) { $rows += , @((Tr "Bester Monat"), (& $mon $rec.BestMonth), $colGreen); $rows += , @((Tr "Schwächster Monat"), (& $mon $rec.WorstMonth), $colRed) }
    $rows += , @((Tr "Tage im Plus"), ("{0:N0}%" -f $rec.UpShare), $null)
    $rows += , @((Tr "Aktuelle Serie"), ((Tr $(if ($rec.Streak -ge 0) { "{0} Tage im Plus" } else { "{0} Tage im Minus" })) -f [math]::Abs($rec.Streak)), $(if ($rec.Streak -ge 0) { $colGreen } else { $colRed }))
    Write-DashLines $G $R $rows
}

function Set-DashView {
    param($View)
    $script:Config.DashSpans = @($View.Spans | Where-Object { $_ })
    Set-DashBlocks @($View.Blocks | Where-Object { $_ })
}

function Write-DashHealth {
    param($G, [System.Drawing.Rectangle]$R, $D)
    $p = $script:Pal; $deep = $script:Ov.Deep
    Write-OvCard $G $R (Tr "Datenzustand")
    $rows = @()
    if ($null -ne $deep -and $null -ne $deep.Findings) {
        $err = @($deep.Findings | Where-Object { $_.Level -eq "error" }).Count
        $wrn = @($deep.Findings | Where-Object { $_.Level -eq "warn" }).Count
        $rows += , @((Tr "Buchungen: Fehler"), [string]$err, $(if ($err) { $colRed } else { $colGreen }), "Audit")
        $rows += , @((Tr "Buchungen: Warnungen"), [string]$wrn, $(if ($wrn) { $p.Warn } else { $colGreen }), "Audit")
    }
    $quotes = $D.Missing + $D.Cached
    $rows += , @((Tr "Positionen ohne frischen Kurs"), [string]$quotes, $(if ($quotes) { $p.Warn } else { $colGreen }))
    $mh = Get-MirrorHealth -Dir ([string]$script:Config.MirrorDir) -Last ([string]$script:Config.MirrorLast) -ErrorText ([string]$script:Config.MirrorError)
    $rows += , @((Tr "Zweitkopie"), $(if ($mh.State -eq "OK") { Tr "in Ordnung" } elseif ($mh.State -eq "INFO") { Tr "nicht eingerichtet" } else { Tr "prüfen" }), $(if ($mh.State -eq "OK") { $colGreen } elseif ($mh.State -eq "INFO") { $p.Muted } else { $p.Warn }), "Mirror")
    Write-DashLines $G $R $rows
}

function Write-Overview {
    param($G, [int]$W, [int]$H)
    $ov = $script:Ov
    if ($null -eq $ov) { return }
    $G.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $G.Clear($script:Pal.BodyBg)
    $ov.Hits.Clear()
    $ov.Cards.Clear()
    $d = Get-OverviewData
    $lay = Get-DashViewLayout -W $W -H $H
    foreach ($id in @(Get-DashBlocks)) {
        $r0 = $lay.Rects[$id]
        if ($null -eq $r0) { continue }
        $rect = New-Object System.Drawing.Rectangle($r0.X, $r0.Y, $r0.W, $r0.H)
        $ov.Cards[$id] = $rect
        # v15.1: one broken block must not stop the others; it shows a short note instead
        try {
        switch ($id) {
            "Value"      { Write-OvHero $G $rect $d }
            "Periods"    { Write-DashPeriods $G $rect $d }
            "Positions"  { Write-OvPositions $G $rect $d }
            "Allocation" { Write-OvAllocation $G $rect $d }
            "Months"     { Write-DashMonths $G $rect $d }
            "Movers"     { Write-DashMovers $G $rect $d }
            "Watch"      { Write-OvWatch $G $rect $d }
            "Alerts"     { Write-DashAlerts $G $rect $d }
            "Dates"      { Write-OvDates $G $rect $d }
            "Income"     { Write-DashIncome $G $rect $d }
            "Risk"       { Write-DashRisk $G $rect $d }
            "Records"    { Write-DashRecords $G $rect $d }
            "Health"     { Write-DashHealth $G $rect $d }
            "News"       { Write-OvNews $G $rect $d }
            "Calendar"   { Write-DashCalendar $G $rect $d }
            "DivPlan"    { Write-DashDivPlan $G $rect $d }
        }
        } catch {
            Write-WidgetLog "Dashboard block ${id}: $($_.Exception.Message)" "WARN"
            try { Write-OvCard $G $rect (Tr (Get-DashBlockInfo $id).Name); Write-OvText $G (Tr "Block konnte nicht gezeichnet werden (Details im Log)") $fontUi $script:Pal.Warn $rect.X $rect.Y $rect.Width $rect.Height "Center" } catch { }
        }
    }
}

function Get-DashViewLayout {
    param([int]$W, [int]$H)
    $blocks = @(foreach ($id in @(Get-DashBlocks)) {
        $i = Get-DashBlockInfo $id
        @{ Id = $id; Span = (Get-BlockSpan -Saved $script:Config.DashSpans -Id $id -Default $i.Span); MinH = (S $i.MinH); Grow = $i.Grow }
    })
    return (Get-DashLayout -Blocks $blocks -Width $W -Height $H -Margin (S 14) -Gap (S 12))
}

function Update-DashSize {
    # the canvas is as wide as the window and as tall as its blocks need (then it scrolls)
    $ov = $script:Ov
    if ($null -eq $ov -or $null -eq $ov.Scroll) { return }
    $h = $ov.Scroll.ClientSize.Height
    $w = $ov.Scroll.ClientSize.Width
    if ($ov.Scroll.VerticalScroll.Visible) { $w += [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth }
    $need = (Get-DashViewLayout -W $w -H $h).TotalH
    # v15.1: never wider than the visible area - a canvas a few pixels too wide made a horizontal
    # scroll offset that cut off the left edge of the cards
    if ($need -gt $h) { $w -= [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth }
    $w = [math]::Max((S 200), $w)
    $ov.Canvas.Location = New-Object System.Drawing.Point(0, $ov.Canvas.Location.Y)
    $ov.Canvas.Size = New-Object System.Drawing.Size($w, [math]::Max($h, $need))
    $ov.Scroll.HorizontalScroll.Value = 0
    $ov.Canvas.Invalidate()
}

function Set-DashBlocks {
    param([string[]]$List)
    $script:Config.DashBlocks = @($List)
    Save-Config
    Update-DashSize
}

function New-DashMenu {
    # right click on a block: width, order, hide; always: add blocks, reset
    param([string]$Id)
    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $add = { param($Parent, [string]$Text, $Tag, [scriptblock]$Click, [bool]$Checked = $false)
        $it = New-Object System.Windows.Forms.ToolStripMenuItem($Text); $it.Tag = $Tag; $it.Checked = $Checked
        if ($null -ne $Click) { $it.Add_Click($Click) }
        [void]$Parent.Add($it); return $it }
    if ($Id) {
        $info = Get-DashBlockInfo $Id
        $head = & $add $menu.Items (Tr $info.Name) $null $null
        $head.Enabled = $false
        $cur = Get-BlockSpan -Saved $script:Config.DashSpans -Id $Id -Default $info.Span
        foreach ($sz in @(@("Breite: ein Drittel", 4), @("Breite: halb", 6), @("Breite: zwei Drittel", 8), @("Breite: ganz", 12))) {
            if ($Id -eq "Periods" -and $sz[1] -lt 12) { continue }
            [void](& $add $menu.Items (Tr $sz[0]) @($Id, [int]$sz[1]) { param($sender, $e) $script:Config.DashSpans = @(Set-BlockSpan -Saved $script:Config.DashSpans -Id ([string]$sender.Tag[0]) -Span ([int]$sender.Tag[1])); Save-Config; Update-DashSize } ($cur -eq $sz[1]))
        }
        [void](& $add $menu.Items (Tr "Weiter nach vorn") @($Id, -1) { param($sender, $e) Set-DashBlocks (Move-SectionItem -List (Get-DashBlocks) -Name ([string]$sender.Tag[0]) -By ([int]$sender.Tag[1])) })
        [void](& $add $menu.Items (Tr "Weiter nach hinten") @($Id, 1) { param($sender, $e) Set-DashBlocks (Move-SectionItem -List (Get-DashBlocks) -Name ([string]$sender.Tag[0]) -By ([int]$sender.Tag[1])) })
        [void](& $add $menu.Items (Tr "Ausblenden") $Id { param($sender, $e) Set-DashBlocks (Switch-SectionItem -List (Get-DashBlocks) -Name ([string]$sender.Tag) -Choices (Get-DashChoices)) })
        [void]$menu.Items.Add("-")
    }
    $shown = @(Get-DashBlocks)
    $blocks = & $add $menu.Items (Tr "Blöcke") $null $null
    foreach ($b in @(Get-DashChoices)) {
        [void](& $add $blocks.DropDownItems (Tr (Get-DashBlockInfo $b).Name) $b { param($sender, $e) Set-DashBlocks (Switch-SectionItem -List (Get-DashBlocks) -Name ([string]$sender.Tag) -Choices (Get-DashChoices)) } ($shown -contains $b))
    }
    $views = & $add $menu.Items (Tr "Ansichten") $null $null
    foreach ($v in @(Get-DashPresets)) { [void](& $add $views.DropDownItems (Tr $v.Name) $v { param($sender, $e) Set-DashView $sender.Tag }) }
    $own = @($script:Config.DashViews | Where-Object { $null -ne $_ -and $_.Name })
    if ($own.Count -gt 0) {
        [void]$views.DropDownItems.Add("-")
        foreach ($v in $own) { [void](& $add $views.DropDownItems ([string]$v.Name) $v { param($sender, $e) Set-DashView $sender.Tag }) }
    }
    [void]$views.DropDownItems.Add("-")
    [void](& $add $views.DropDownItems (Tr "Aktuelle Ansicht speichern ...") $null {
        $name = Read-TextInput -Title (Tr "Ansicht speichern") -Prompt (Tr "Name der Ansicht")
        if ($name) { $script:Config.DashViews = @(Set-SavedView -Views $script:Config.DashViews -Name $name -Blocks @(Get-DashBlocks) -Spans @($script:Config.DashSpans)); Save-Config }
    })
    if ($own.Count -gt 0) {
        $del = & $add $views.DropDownItems (Tr "Eigene Ansicht löschen") $null $null
        foreach ($v in $own) { [void](& $add $del.DropDownItems ([string]$v.Name) ([string]$v.Name) { param($sender, $e) $script:Config.DashViews = @($script:Config.DashViews | Where-Object { [string]$_.Name -ne [string]$sender.Tag }); Save-Config }) }
    }
    [void](& $add $menu.Items (Tr "Vergleich mit dem Index zeigen") $null { $script:Config.DashCompare = -not [bool]$script:Config.DashCompare; Save-Config; $script:Ov.Canvas.Invalidate() } ([bool]$script:Config.DashCompare))
    [void](& $add $menu.Items (Tr "Standard wiederherstellen") $null { $script:Config.DashSpans = @(); Set-DashBlocks @() })
    return $menu
}

function Invoke-OverviewClick {
    param([System.Drawing.Point]$At)
    $ov = $script:Ov
    if ($null -eq $ov) { return "" }
    foreach ($h in $ov.Hits.ToArray()) {
        if (-not $h.R.Contains($At)) { continue }
        if ($h.Kind -eq "Ticker") { $ov.Pick = [string]$h.Arg; $ov.Dlg.Close() }
        elseif ($h.Kind -eq "Period") { $script:Config.DashPeriod = [string]$h.Arg; Save-Config; $ov.Canvas.Invalidate() }
        elseif ($h.Kind -eq "AllocDim") { $script:Config.DashAllocDim = [string]$h.Arg; Save-Config; $ov.Canvas.Invalidate() }
        elseif ($h.Kind -eq "HeroRange") { $script:Config.DashHeroRange = [string]$h.Arg; Save-Config; $ov.Canvas.Invalidate() }
        elseif ($h.Kind -eq "Position") { Show-PositionDialog ([string]$h.Arg) }
        elseif ($h.Kind -eq "Audit") { Show-BookingCheck; Update-DashDeep; $ov.Canvas.Invalidate() }
        elseif ($h.Kind -eq "Mirror") { Show-MirrorDialog; $ov.Canvas.Invalidate() }
        elseif ($h.Kind -eq "News") { Open-NewsItem $h.Arg }
        return $h.Kind
    }
    return ""
}

function Set-OverviewOnStart {
    param([bool]$On)
    $script:Config.OverviewOnStart = $On
    Save-Config
}

function Show-OverviewDialog {
    if ($null -ne $script:Ov) { return }
    $dlg = New-DialogForm -Title "Dashboard" -W (S 1100) -H (S 760) -Key "Dashboard"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $dlg.MaximizeBox = $true
    $dlg.KeyPreview = $true
    $wa = [System.Windows.Forms.Screen]::FromControl($form).WorkingArea
    $dlg.MinimumSize = New-Object System.Drawing.Size([math]::Min((S 820), $wa.Width), [math]::Min((S 580), $wa.Height))
    $dlg.ClientSize = New-Object System.Drawing.Size([math]::Min((S 1100), ($wa.Width - (S 24))), [math]::Min((S 760), ($wa.Height - (S 48))))
    if ([bool]$script:Config.DashMaximized) { $dlg.WindowState = [System.Windows.Forms.FormWindowState]::Maximized }
    $scroll = New-Object System.Windows.Forms.Panel
    $scroll.Dock = [System.Windows.Forms.DockStyle]::Fill
    $scroll.AutoScroll = $true
    $scroll.HorizontalScroll.Enabled = $false
    $cv = New-Object System.Windows.Forms.Panel
    Enable-DoubleBuffering -Control $cv
    $scroll.Controls.Add($cv)
    $bar = New-Object System.Windows.Forms.Panel
    $bar.Dock = [System.Windows.Forms.DockStyle]::Top
    $bar.Height = S 36
    $bar.BackColor = $script:Pal.HeaderBg
    $x = S 10
    foreach ($def in @(@("Anpassen", 110, "Setup"), @("Privat (F9)", 110, "Privacy"), @("Neu laden", 100, "Reload"), @("Analyse", 100, "Analysis"))) {
        $bt = New-Object System.Windows.Forms.Button
        $bt.SetBounds($x, (S 5), (S $def[1]), (S 26)); $bt.Text = Tr $def[0]; $bt.Font = $fontUi; $bt.Tag = $def[2]
        Style-FlatButton -Btn $bt -BgColor $script:Pal.Card -FgColor $script:Pal.Text -BorderColor $script:Pal.Border
        $bt.Add_Click({
            param($sender, $e)
            switch ([string]$sender.Tag) {
                "Setup"    { (New-DashMenu "").Show($sender, (New-Object System.Drawing.Point(0, $sender.Height))) }
                "Privacy"  { Set-PrivacyMode (-not [bool]$script:Config.PrivacyMode); $script:Ov.Canvas.Invalidate() }
                "Reload"   { $script:AnaHist.Clear(); $script:Ov.Deep = $null; Start-DashHistoryLoad; Update-DashDeep; $script:Ov.Canvas.Invalidate() }
                "Analysis" { Show-AnalysisDialog; Update-DashDeep; $script:Ov.Canvas.Invalidate() }
            }
        })
        $bar.Controls.Add($bt)
        $x += (S $def[1]) + (S 8)
    }
    $dlg.Controls.Add($scroll)
    $dlg.Controls.Add($bar)
    $script:Ov = @{
        Dlg = $dlg; Canvas = $cv; Hits = (New-Object System.Collections.Generic.List[object]); Mouse = (New-Object System.Drawing.Point(-1, -1))
        Cards = @{}; Scroll = $scroll; Deep = $null; Loading = $false
        FontBig = $fontUiHero; FontMid = $fontUiHeading; Pick = ""; Over = -1
    }
    $cv.Add_Paint({ param($sender, $e) try { Write-Overview -G $e.Graphics -W $sender.ClientSize.Width -H $sender.ClientSize.Height } catch { Write-WidgetLog "Overview: $($_.Exception.Message)" "WARN" } })
    $scroll.Add_Resize({ Update-DashSize })
    $dlg.Add_Shown({ param($sender, $e) $sender.ActiveControl = $null; Update-DashSize; Update-DashDeep; Start-DashHistoryLoad; if (@(Get-DashBlocks) -contains "DivPlan") { try { Start-DividendLoad } catch { } }; $script:Ov.Canvas.Invalidate() })
    $cv.Add_MouseMove({
        param($sender, $e)
        $ov = $script:Ov
        if ($null -eq $ov) { return }
        $ov.Mouse = $e.Location
        $over = -1
        for ($i = 0; $i -lt $ov.Hits.Count; $i++) { if ($ov.Hits[$i].R.Contains($e.Location)) { $over = $i; break } }
        # repaint only when the pointer reaches another row
        if ($over -ne $ov.Over) {
            $ov.Over = $over
            $sender.Cursor = if ($over -ge 0) { [System.Windows.Forms.Cursors]::Hand } else { [System.Windows.Forms.Cursors]::Default }
            $sender.Invalidate()
        }
    })
    $cv.Add_MouseClick({
        param($sender, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { [void](Invoke-OverviewClick -At $e.Location) }
        elseif ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
            $id = ""
            foreach ($k in @($script:Ov.Cards.Keys)) { if ($script:Ov.Cards[$k].Contains($e.Location)) { $id = $k } }
            (New-DashMenu $id).Show($sender, $e.Location)
        }
    })
    $dlg.Add_KeyDown({
        param($sender, $e)
        if ($e.KeyCode -in @([System.Windows.Forms.Keys]::Escape, [System.Windows.Forms.Keys]::F6)) { $sender.Close() }
        elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F9) { Set-PrivacyMode (-not [bool]$script:Config.PrivacyMode); $script:Ov.Canvas.Invalidate() }
    })
    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 5000
    $timer.Add_Tick({ if ($null -ne $script:Ov) { $script:Ov.Canvas.Invalidate() } })
    $timer.Start()
    $pick = ""
    try {
        [void]$dlg.ShowDialog($form)
        $pick = [string]$script:Ov.Pick
    } finally {
        $timer.Stop(); $timer.Dispose()
        $max = ($dlg.WindowState -eq [System.Windows.Forms.FormWindowState]::Maximized)
        if (-not $env:TW_SMOKE_TEST -and [bool]$script:Config.DashMaximized -ne $max) { $script:Config.DashMaximized = $max; Save-Config }
        # 20.2: FontBig / FontMid are the shared fonts now, they stay
        $script:Ov = $null
        $dlg.Dispose()
    }
    if ($pick) { Switch-ActiveTicker -NewTicker $pick -SkipResolve $true; Set-ActiveTab -TabName "Chart" }
}

# ---- menu: first entry of "Ansicht" ----
$miOverview = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Dashboard"))
$miOverview.ShortcutKeyDisplayString = "F6"
$miOverview.Add_Click({ Show-OverviewDialog })
$mbView.DropDownItems.Insert(0, $miOverview)
$script:MbOverviewStart = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Dashboard beim Start öffnen"))
$script:MbOverviewStart.Add_Click({ Set-OverviewOnStart (-not [bool]$script:Config.OverviewOnStart) })
$mbView.DropDownItems.Insert(1, $script:MbOverviewStart)
$mbView.DropDownItems.Insert(2, (New-Object System.Windows.Forms.ToolStripSeparator))
$mbView.Add_DropDownOpening({ $script:MbOverviewStart.Checked = [bool]$script:Config.OverviewOnStart })
# tray: reachable while the widget is hidden
$miTrayOverview = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Dashboard (F6)"))
$miTrayOverview.Add_Click({ if (-not $form.Visible) { $form.Show() }; Show-OverviewDialog })
$trayMenu.Items.Insert(1, $miTrayOverview)
