# TerminalWidget UI part 12f (taskbar glance, 13.4) - dot-sourced by TerminalWidget.ps1 in order, same scope as the main script.
# Keep UTF-8 with BOM.
# A small panel next to the taskbar. It draws only data that is already loaded.

$script:Gl = $null
$script:GlanceClosedAt = [DateTime]::MinValue
$script:LastLiveTitle = ""

function Get-GlanceChoices { return @("Value", "Movers", "Alerts", "Dates", "News", "Markets") }
function Get-GlanceDefaults { return @("Value", "Movers", "Alerts", "Dates") }
function Get-GlanceBlockName {
    param([string]$Id)
    switch ($Id) { "Value" { return (Tr "Depotwert") } "Movers" { return (Tr "Heute am stärksten") } "Alerts" { return (Tr "Alarme") } "Dates" { return (Tr "Nächste Termine") } "News" { return (Tr "Neueste Meldungen") } "Markets" { return (Tr "Börsen und Währungen") } }
    return $Id
}

function Update-LiveTitle {
    param([string]$Symbol, [string]$PriceText, [double]$Pct)
    $title = $script:AppTitle
    if ([bool]$script:Config.LiveTitle) {
        $depot = [double]::NaN
        if ($script:Portfolio.Count -gt 0) {
            $pt = Get-PortfolioDayTotals -Currency ([string]$script:Config.Currency)
            if ($pt.Ok) { $depot = [double]$pt.DayPct }
        }
        $title = Get-LiveTitle -Ticker $Symbol -PriceText $PriceText -TickerPct $Pct -DepotPct $depot -AppTitle $script:AppTitle -DepotWord (Tr "Depot")
    }
    if ($title -ne $script:LastLiveTitle) { $form.Text = $title; $script:LastLiveTitle = $title }
}

function Get-GlanceModel {
    $d = Get-OverviewData
    $rows = [math]::Max(3, [math]::Min(10, [int]$script:Config.GlanceRows))
    $alerts = @(Get-AlertOverviewRows | Where-Object { $_.Status -in @("Active", "Hit") })
    return [PSCustomObject]@{
        Data = $d
        Blocks = @(Get-SectionList -Saved $script:Config.GlanceSections -Choices (Get-GlanceChoices) -Default (Get-GlanceDefaults))
        # v16.4: movers / dates / news per block: depot, watchlist or both
        Movers = @(Get-GlanceMovers -Positions $(if ([string]$script:Config.GlanceMoversScope -eq "Watch") { @() } else { $d.Positions }) -Watch $(if ([string]$script:Config.GlanceMoversScope -eq "Depot") { @() } else { $d.Watch }) -Count $rows)
        # hit ones first (they want attention), then the closest ones
        Alerts = @(@($alerts | Where-Object { $_.Status -eq "Hit" }) + @($alerts | Where-Object { $_.Status -eq "Active" }) | Select-Object -First 4)
        HitCount = @($alerts | Where-Object { $_.Status -eq "Hit" }).Count
        ActiveCount = @($alerts | Where-Object { $_.Status -eq "Active" }).Count
        Dates = @(Select-GlanceDates -Dates $d.Dates -Held @($script:Portfolio.Keys) -DepotFirst ([bool]$script:Config.GlanceDatesDepotFirst) | Select-Object -First 3)
        News = @($(if ([bool]$script:Config.GlanceNewsDepot) { @($d.News | Where-Object { @(@($_.Syms) | Where-Object { $script:Portfolio.ContainsKey(([string]$_).ToUpper()) }).Count -gt 0 }) } else { $d.News }) | Select-Object -First 3)
        Markets = @(Get-GlanceMarkets)
    }
}

function Get-GlanceBlockHeight {
    param([string]$Id, $M)
    switch ($Id) {
        "Value"  { return $(if ($M.Data.Positions.Count -gt 0) { S 118 } else { S 48 }) }
        "Movers" { return ((S 24) + [math]::Max(1, $M.Movers.Count) * (S 26)) }
        "Alerts" { return ((S 24) + [math]::Max(1, $M.Alerts.Count) * (S 22)) }
        "Dates"  { return ((S 24) + [math]::Max(1, $M.Dates.Count) * (S 22)) }
        "News"   { return ((S 24) + [math]::Max(1, $M.News.Count) * (S 36)) }
        "Markets" { return ((S 24) + [math]::Max(1, $M.Markets.Count) * (S 22)) }
    }
    return 0
}

function Get-GlanceHeight {
    param($M)
    $h = (S 12) + (S 38)   # top margin and button bar
    foreach ($b in $M.Blocks) { $h += (Get-GlanceBlockHeight -Id $b -M $M) + (S 6) }
    return $h
}

function Add-GlHit {
    param([int]$X, [int]$Y, [int]$W, [int]$H, [string]$Kind, $Arg = $null)
    $script:Gl.Hits.Add([PSCustomObject]@{ R = (New-Object System.Drawing.Rectangle($X, $Y, $W, $H)); Kind = $Kind; Arg = $Arg })
    if ($script:Gl.Mouse.X -ge $X -and $script:Gl.Mouse.X -lt ($X + $W) -and $script:Gl.Mouse.Y -ge $Y -and $script:Gl.Mouse.Y -lt ($Y + $H)) {
        $br = New-Object System.Drawing.SolidBrush($script:Pal.Hover)
        Fill-RoundedRect $script:Gl.G $br (New-Object System.Drawing.RectangleF([float]$X, [float]$Y, [float]$W, [float]$H)) ([float](S 6)) $null 0
        $br.Dispose()
    }
}

function Write-Glance {
    param($G, [int]$W, [int]$H)
    $gl = $script:Gl
    if ($null -eq $gl) { return }
    $p = $script:Pal; $m = $gl.Model; $d = $m.Data
    $priv = [bool]$script:Config.PrivacyMode
    $G.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $G.Clear($p.Card)
    $gl.G = $G
    $gl.Hits.Clear()
    $x = S 14; $iw = $W - (S 28); $y = S 12
    foreach ($b in $m.Blocks) {
        $bh = Get-GlanceBlockHeight -Id $b -M $m
        if ($b -eq "Value") {
            Write-OvText $G ((Tr "Depotwert") + "  " + [char]0x00B7 + "  " + (Get-DepotName ([string]$script:Config.ActiveDepot))) $fontUi $p.Muted $x $y $iw (S 18)
            if ($d.Positions.Count -eq 0) { Write-OvText $G (Tr "Noch keine Positionen") $fontUiBold $p.Text $x ($y + (S 22)) $iw (S 20) }
            else {
                Write-OvText $G (Protect-Amount -Text ("{0:N2} {1}" -f $d.Total, $d.Base) -On $priv) $gl.FontBig $p.Text $x ($y + (S 18)) $iw (S 38)
                Write-OvPill $G $d.DayPct $x ($y + (S 60)) (S 78) (S 22)
                Write-OvText $G ((Protect-Amount -Text ("{0:+#,##0.00;-#,##0.00;0.00} {1}" -f $d.Day, $d.Base) -On $priv) + "  " + (Tr "heute")) $fontUi $(if ($d.Day -ge 0) { $colGreen } else { $colRed }) ($x + (S 88)) ($y + (S 60)) ($iw - (S 88)) (S 22)
                $v = @($d.Trend)
                if ($v.Count -ge 2) { Draw-MiniSparkline -g $G -Rect (New-Object System.Drawing.Rectangle($x, ($y + (S 88)), $iw, (S 26))) -Values ([double[]]$v) -Neutral }
                if ($d.Missing -gt 0) { Write-OvText $G ((Tr "{0} ohne Kurs: zum Einstand gerechnet") -f $d.Missing) $fontUi $p.Warn $x ($y + (S 96)) $iw (S 18) }
            }
        } else {
            $title = Get-GlanceBlockName $b
            if ($b -eq "Alerts") { $title = "{0}  ({1} {2}, {3} {4})" -f $title, $m.HitCount, (Tr "ausgelöst"), $m.ActiveCount, (Tr "aktiv") }
            Write-OvText $G $title $fontUiBold $p.Muted $x $y $iw (S 20)
            $ry = $y + (S 24)
            $empty = ""
            if ($b -eq "Movers") {
                foreach ($it in $m.Movers) {
                    Add-GlHit ($x - (S 6)) $ry ($iw + (S 12)) (S 26) "Ticker" $it.Sym
                    Write-OvText $G $it.Sym $fontUiBold $p.Text $x $ry (S 100) (S 26)
                    $money = if (-not $it.Held) { Tr "Watchlist" } elseif ([double]::IsNaN($it.Money)) { "" } else { Protect-Amount -Text ("{0:+#,##0;-#,##0;0} {1}" -f $it.Money, $d.Base) -On $priv }
                    Write-OvText $G $money $fontUi $p.Muted ($x + (S 104)) $ry ($iw - (S 190)) (S 26) "Right"
                    Write-OvPill $G $it.Pct ($x + $iw - (S 78)) ($ry + (S 3)) (S 78) (S 20)
                    $ry += S 26
                }
                if ($m.Movers.Count -eq 0) { $empty = Tr "Noch keine Kurse" }
            } elseif ($b -eq "Alerts") {
                foreach ($it in $m.Alerts) {
                    $sym = [string]$it.Alert.Ticker
                    Add-GlHit ($x - (S 6)) $ry ($iw + (S 12)) (S 22) "Ticker" $sym
                    $hit = ($it.Status -eq "Hit")
                    Write-OvText $G $sym $fontUiBold $(if ($hit) { $p.Warn } else { $p.Text }) $x $ry (S 76) (S 22)
                    Write-OvText $G ([string]$it.What) $fontUi $p.Muted ($x + (S 80)) $ry ($iw - (S 160)) (S 22)
                    Write-OvText $G $(if ($hit) { Tr "ausgelöst" } else { [string]$it.Gap }) $fontUiBold $(if ($hit) { $p.Warn } else { $p.Accent }) ($x + $iw - (S 78)) $ry (S 78) (S 22) "Right"
                    $ry += S 22
                }
                if ($m.Alerts.Count -eq 0) { $empty = Tr "Keine aktiven Alarme" }
            } elseif ($b -eq "Dates") {
                foreach ($it in $m.Dates) {
                    Add-GlHit ($x - (S 6)) $ry ($iw + (S 12)) (S 22) "Ticker" $it.Ticker
                    $when = if ($it.Days -eq 0) { Tr "heute" } elseif ($it.Days -eq 1) { Tr "morgen" } else { (Tr "in {0} T") -f $it.Days }
                    $isWl = -not $script:Portfolio.ContainsKey(([string]$it.Ticker).ToUpper())
                    Write-OvText $G $it.Ticker $fontUiBold $(if ($isWl) { $p.Muted } else { $p.Text }) $x $ry (S 76) (S 22)
                    Write-OvText $G ((Tr $it.Kind) + $(if ($isWl) { "  (" + (Tr "Watchlist") + ")" } else { "" })) $fontUi $p.Muted ($x + (S 80)) $ry ($iw - (S 160)) (S 22)
                    Write-OvText $G $when $fontUiBold $(if ($it.Days -le 7) { $p.Warn } else { $p.Muted }) ($x + $iw - (S 78)) $ry (S 78) (S 22) "Right"
                    $ry += S 22
                }
                if ($m.Dates.Count -eq 0) { $empty = Tr "Keine Termine in 45 Tagen bekannt" }
            } elseif ($b -eq "News") {
                foreach ($it in $m.News) {
                    Add-GlHit ($x - (S 6)) $ry ($iw + (S 12)) (S 36) "News" $it
                    Write-OvText $G ([string]$it.Title) $fontUi $p.Text $x $ry $iw (S 18)
                    Write-OvText $G ("{0}  {1}  {2}" -f (@($it.Syms) -join " "), [char]0x00B7, ([DateTime]$it.Time).ToString("dd.MM. HH:mm")) $fontUi $p.Muted $x ($ry + (S 17)) $iw (S 18)
                    $ry += S 36
                }
                if ($m.News.Count -eq 0) { $empty = Tr "Noch keine Meldungen geladen (Tab News)" }
            } elseif ($b -eq "Markets") {
                foreach ($it in $m.Markets) {
                    Write-OvText $G $it.Name $fontUiBold $p.Text $x $ry (S 120) (S 22)
                    Write-OvText $G $it.Info $fontUi $p.Muted ($x + (S 124)) $ry ($iw - (S 210)) (S 22)
                    Write-OvText $G $it.State $fontUiBold $(if ($it.Open) { $colGreen } else { $p.Muted }) ($x + $iw - (S 86)) $ry (S 86) (S 22) "Right"
                    $ry += S 22
                }
                if ($m.Markets.Count -eq 0) { $empty = Tr "Noch keine Kurse" }
            }
            if ($empty) { Write-OvText $G $empty $fontUi $p.Muted $x $ry $iw (S 22) }
        }
        $y += $bh + (S 6)
    }
    # button bar
    $buttons = @(@("Open", (Tr "Öffnen")), @("Dashboard", (Tr "Dashboard")), @("Privacy", $(if ($priv) { Tr "Beträge zeigen" } else { Tr "Privat" })), @("Setup", (Tr "Anpassen")))
    $bw = [int](($W - (S 16)) / $buttons.Count)
    $by = $H - (S 36)
    $pen = New-Object System.Drawing.Pen($p.Border, 1)
    $G.DrawLine($pen, 0, ($by - (S 4)), $W, ($by - (S 4)))
    for ($i = 0; $i -lt $buttons.Count; $i++) {
        $bx = (S 8) + $i * $bw
        Add-GlHit $bx $by $bw (S 30) $buttons[$i][0] $null
        Write-OvText $G $buttons[$i][1] $fontUiBold $p.Accent $bx $by $bw (S 30) "Center"
    }
    $G.DrawRectangle($pen, 0, 0, ($W - 1), ($H - 1))
    $pen.Dispose()
}

function Update-GlanceBounds {
    # new model, new height, and back to the corner next to the taskbar
    $gl = $script:Gl
    if ($null -eq $gl) { return }
    $gl.Model = Get-GlanceModel
    $scr = [System.Windows.Forms.Screen]::FromPoint($gl.Anchor)
    $wa = $scr.WorkingArea; $bo = $scr.Bounds
    $w = S ([math]::Max(300, [math]::Min(520, [int]$script:Config.GlanceWidth)))
    $h = [math]::Min((Get-GlanceHeight $gl.Model), $wa.Height - (S 16))
    $gl.Form.TopMost = [bool]$script:Config.GlanceTopMost
    $gl.Form.Opacity = [math]::Max(0.6, [math]::Min(1.0, [double]$script:Config.GlanceOpacity / 100.0))
    $pos = Get-FlyoutPosition -Bounds @{ X = $bo.X; Y = $bo.Y; W = $bo.Width; H = $bo.Height } -Work @{ X = $wa.X; Y = $wa.Y; W = $wa.Width; H = $wa.Height } -W $w -H $h -Margin (S 8)
    $gl.Form.SetBounds($pos.X, $pos.Y, $w, $h)
    $gl.Form.Invalidate()
}

function Set-GlanceSections {
    param([string[]]$List)
    $script:Config.GlanceSections = @($List)
    Save-Config
    Update-GlanceBounds
}

function New-GlanceMenu {
    # which blocks, in which order, how many rows
    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $cur = @($script:Gl.Model.Blocks)
    foreach ($id in @($cur + @(Get-GlanceChoices | Where-Object { $cur -notcontains $_ }))) {
        $it = New-Object System.Windows.Forms.ToolStripMenuItem((Get-GlanceBlockName $id))
        $it.Checked = ($cur -contains $id); $it.Tag = $id
        $show = New-Object System.Windows.Forms.ToolStripMenuItem($(if ($it.Checked) { Tr "Ausblenden" } else { Tr "Einblenden" }))
        $show.Tag = $id
        $show.Add_Click({ param($sender, $e) Set-GlanceSections (Switch-SectionItem -List $script:Gl.Model.Blocks -Name ([string]$sender.Tag) -Choices (Get-GlanceChoices)) })
        [void]$it.DropDownItems.Add($show)
        if ($it.Checked) {
            foreach ($mv in @(@((Tr "Nach oben"), -1), @((Tr "Nach unten"), 1))) {
                $mi = New-Object System.Windows.Forms.ToolStripMenuItem($mv[0])
                $mi.Tag = @($id, [int]$mv[1])
                $mi.Add_Click({ param($sender, $e) Set-GlanceSections (Move-SectionItem -List $script:Gl.Model.Blocks -Name ([string]$sender.Tag[0]) -By ([int]$sender.Tag[1])) })
                [void]$it.DropDownItems.Add($mi)
            }
        }
        [void]$menu.Items.Add($it)
    }
    [void]$menu.Items.Add("-")
    $rowsItem = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Zeilen bei den Bewegungen"))
    foreach ($n in @(3, 5, 8, 10)) {
        $mi = New-Object System.Windows.Forms.ToolStripMenuItem([string]$n)
        $mi.Tag = $n; $mi.Checked = ([int]$script:Config.GlanceRows -eq $n)
        $mi.Add_Click({ param($sender, $e) $script:Config.GlanceRows = [int]$sender.Tag; Save-Config; Update-GlanceBounds })
        [void]$rowsItem.DropDownItems.Add($mi)
    }
    [void]$menu.Items.Add($rowsItem)
    # v16.4: more options - width, what the blocks show, window behaviour
    $opt = { param($Parent, [string]$Text, [string]$Key, $Value, $Current)
        $mi = New-Object System.Windows.Forms.ToolStripMenuItem($Text); $mi.Tag = @($Key, $Value); $mi.Checked = ([string]$Current -eq [string]$Value)
        $mi.Add_Click({ param($sender, $e) $script:Config.([string]$sender.Tag[0]) = $sender.Tag[1]; Save-Config; Update-GlanceBounds })
        [void]$Parent.DropDownItems.Add($mi) }
    $wItem = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Breite"))
    foreach ($wv in @(@((Tr "Schmal"), 320), @((Tr "Normal"), 360), @((Tr "Breit"), 440), @((Tr "Sehr breit"), 520))) { & $opt $wItem $wv[0] "GlanceWidth" $wv[1] ([int]$script:Config.GlanceWidth) }
    [void]$menu.Items.Add($wItem)
    $cItem = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Inhalt"))
    $mvItem = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Heute am stärksten"))
    foreach ($sv in @(@((Tr "Depot und Watchlist"), "All"), @((Tr "Nur Depot"), "Depot"), @((Tr "Nur Watchlist"), "Watch"))) { & $opt $mvItem $sv[0] "GlanceMoversScope" $sv[1] ([string]$script:Config.GlanceMoversScope) }
    [void]$cItem.DropDownItems.Add($mvItem)
    foreach ($tg in @(@((Tr "Termine: Depot zuerst"), "GlanceDatesDepotFirst"), @((Tr "Meldungen: nur Depot"), "GlanceNewsDepot"))) {
        $mi = New-Object System.Windows.Forms.ToolStripMenuItem($tg[0]); $mi.Tag = $tg[1]; $mi.Checked = [bool]$script:Config.($tg[1])
        $mi.Add_Click({ param($sender, $e) $script:Config.([string]$sender.Tag) = -not [bool]$script:Config.([string]$sender.Tag); Save-Config; Update-GlanceBounds })
        [void]$cItem.DropDownItems.Add($mi)
    }
    [void]$menu.Items.Add($cItem)
    $fItem = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Fenster"))
    foreach ($tg in @(@((Tr "Immer im Vordergrund"), "GlanceTopMost"), @((Tr "Öffnen, wenn die Maus auf dem Tray-Symbol ruht"), "GlanceHover"))) {
        $mi = New-Object System.Windows.Forms.ToolStripMenuItem($tg[0]); $mi.Tag = $tg[1]; $mi.Checked = [bool]$script:Config.($tg[1])
        $mi.Add_Click({ param($sender, $e) $script:Config.([string]$sender.Tag) = -not [bool]$script:Config.([string]$sender.Tag); Save-Config; Update-GlanceBounds })
        [void]$fItem.DropDownItems.Add($mi)
    }
    $oItem = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Deckkraft"))
    foreach ($ov in @(100, 95, 90, 80, 70)) { & $opt $oItem ("{0} %" -f $ov) "GlanceOpacity" $ov ([int]$script:Config.GlanceOpacity) }
    [void]$fItem.DropDownItems.Add($oItem)
    [void]$menu.Items.Add($fItem)
    $pin = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Offen lassen (bis Esc)"))
    $pin.Checked = [bool]$script:Gl.Pinned
    $pin.Add_Click({ $script:Gl.Pinned = -not $script:Gl.Pinned })
    [void]$menu.Items.Add($pin)
    return $menu
}

function Close-Glance {
    if ($null -ne $script:Gl -and -not $script:Gl.Form.IsDisposed) { $script:Gl.Form.Close() }
}

function Invoke-GlanceClick {
    param([System.Drawing.Point]$At)
    $gl = $script:Gl
    if ($null -eq $gl) { return "" }
    foreach ($h in $gl.Hits.ToArray()) {
        if (-not $h.R.Contains($At)) { continue }
        switch ($h.Kind) {
            "Ticker"    { Close-Glance; Show-MainWindow; Switch-ActiveTicker -NewTicker ([string]$h.Arg) -SkipResolve $true; if (-not [bool]$script:Config.CompactMode) { Set-ActiveTab -TabName "Chart" } }
            "News"      { Open-NewsItem $h.Arg }
            "Open"      { Close-Glance; Show-MainWindow }
            "Dashboard" { Close-Glance; Show-MainWindow; Show-OverviewDialog }
            "Privacy"   { Set-PrivacyMode (-not [bool]$script:Config.PrivacyMode); Update-GlanceBounds }
            "Setup"     { $gl.MenuOpen = $true; $menu = New-GlanceMenu; $menu.Add_Closed({ if ($null -ne $script:Gl) { $script:Gl.MenuOpen = $false } }); $menu.Show($gl.Form, $At) }
        }
        return $h.Kind
    }
    return ""
}

function Show-Glance {
    if ($null -ne $script:Gl) { Close-Glance; return }
    $f = New-Object System.Windows.Forms.Form
    $f.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $f.ShowInTaskbar = $false
    $f.TopMost = $true
    $f.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
    $f.KeyPreview = $true
    $f.Text = Tr "Kurzblick"
    Enable-DoubleBuffering -Control $f
    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 5000
    $timer.Add_Tick({ if ($null -ne $script:Gl -and -not $script:Gl.MenuOpen) { Update-GlanceBounds } })
    $script:Gl = @{
        Form = $f; Hits = (New-Object System.Collections.Generic.List[object]); Mouse = (New-Object System.Drawing.Point(-1, -1)); Over = -1
        FontBig = (New-Object System.Drawing.Font("Segoe UI Semibold", 19)); Model = $null; G = $null; Pinned = $false; MenuOpen = $false
        Anchor = [System.Windows.Forms.Cursor]::Position; Timer = $timer
    }
    $f.Add_Paint({ param($sender, $e) try { Write-Glance -G $e.Graphics -W $sender.ClientSize.Width -H $sender.ClientSize.Height } catch { Write-WidgetLog "Glance: $($_.Exception.Message)" "WARN" } })
    $f.Add_MouseMove({
        param($sender, $e)
        $gl = $script:Gl
        if ($null -eq $gl) { return }
        $gl.Mouse = $e.Location
        $over = -1
        for ($i = 0; $i -lt $gl.Hits.Count; $i++) { if ($gl.Hits[$i].R.Contains($e.Location)) { $over = $i; break } }
        if ($over -ne $gl.Over) { $gl.Over = $over; $sender.Cursor = if ($over -ge 0) { [System.Windows.Forms.Cursors]::Hand } else { [System.Windows.Forms.Cursors]::Default }; $sender.Invalidate() }
    })
    $f.Add_MouseClick({
        param($sender, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) { $script:Gl.MenuOpen = $true; $menu = New-GlanceMenu; $menu.Add_Closed({ if ($null -ne $script:Gl) { $script:Gl.MenuOpen = $false } }); $menu.Show($sender, $e.Location) }
        else { [void](Invoke-GlanceClick -At $e.Location) }
    })
    $f.Add_KeyDown({
        param($sender, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $sender.Close() }
        elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F9) { Set-PrivacyMode (-not [bool]$script:Config.PrivacyMode); Update-GlanceBounds }
    })
    $f.Add_Deactivate({ if ($null -ne $script:Gl -and -not $script:Gl.Pinned -and -not $script:Gl.MenuOpen) { Close-Glance } })
    $f.Add_FormClosed({
        param($sender, $e)
        if ($null -ne $script:Gl) { $script:Gl.Timer.Stop(); $script:Gl.Timer.Dispose(); $script:Gl.FontBig.Dispose(); $script:Gl = $null }
        $script:GlanceClosedAt = Get-Date
    })
    Update-GlanceBounds
    $f.Show()
    $f.Activate()
    $timer.Start()
}

# one click on the tray icon: the glance (a click on the icon first deactivates an
# open glance, so a click right after closing must not open it again)
$trayIcon.Add_MouseClick({
    param($sender, $e)
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left -or -not [bool]$script:Config.TrayClickGlance) { return }
    if (((Get-Date) - $script:GlanceClosedAt).TotalMilliseconds -lt 350) { return }
    Show-Glance
})
$trayIcon.Add_DoubleClick({ Close-Glance })
# v16.4: optionally open when the pointer rests on the tray icon (about half a second)
$script:GlanceHoverAt = [DateTime]::MinValue
$script:GlanceHoverTimer = New-Object System.Windows.Forms.Timer
$script:GlanceHoverTimer.Interval = 600
$script:GlanceHoverTimer.Add_Tick({
    $script:GlanceHoverTimer.Stop()
    if (-not [bool]$script:Config.GlanceHover -or $null -ne $script:Gl) { return }
    if (((Get-Date) - $script:GlanceHoverAt).TotalMilliseconds -gt 900) { return }   # the pointer left the icon
    if (((Get-Date) - $script:GlanceClosedAt).TotalSeconds -lt 2) { return }
    Show-Glance
})
$trayIcon.Add_MouseMove({
    if (-not [bool]$script:Config.GlanceHover -or $null -ne $script:Gl) { return }
    $script:GlanceHoverAt = Get-Date
    if (-not $script:GlanceHoverTimer.Enabled) { $script:GlanceHoverTimer.Start() }
})

$miTrayGlance = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Kurzblick"))
$miTrayGlance.Add_Click({ Show-Glance })
$trayMenu.Items.Insert(1, $miTrayGlance)
[void](Add-BarItem $mbView "Kurzblick an der Taskleiste (BLICK)" { Show-Glance })
