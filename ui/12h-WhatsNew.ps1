# 15.0: "what's new" - shown once after an update, reachable any time via the help menu (NEU)

function Show-WhatsNew {
    param([string]$Since = "")
    # v17.0: at most the 8 newest entries, so the window fits on the screen
    $items = @(Get-WhatsNewItems -Since $Since -Current $script:AppVersion | Select-Object -Last 8)
    if ($items.Count -eq 0) { return }
    $p = $script:Pal
    $rowH = 56
    $sd = New-StandardDialog -Title (Tr "Was ist neu") -Subtitle ((Tr "Version {0}") -f $script:AppVersion) -W 640 -BodyH ($items.Count * $rowH) -OkText "Dashboard" -CancelText "Schließen"
    $dlg = $sd.Dlg
    $y = 0
    foreach ($it in $items) {
        [void](New-V8Label $sd.Body (Tr $it.Title) 0 $y (S 480) (S 18))
        $sd.Body.Controls[$sd.Body.Controls.Count - 1].Font = $fontUiBold
        [void](New-V8Label $sd.Body (Tr $it.Text) 0 ($y + (S 18)) (S 500) (S 34) -Muted)
        if ($it.Open) {
            $b = New-V8Button $sd.Body (Tr "Ansehen") (S 512) ($y + (S 8)) (S 92)
            $b.Tag = [string]$it.Open
            $b.Add_Click({ param($sender, $e) $script:WhatsNewOpen = [string]$sender.Tag; $sender.FindForm().Close() })
        }
        $y += S $rowH
    }
    $script:WhatsNewOpen = ""
    $res = $dlg.ShowDialog($form)
    $dlg.Dispose()
    $target = $script:WhatsNewOpen
    if (-not $target -and $res -eq [System.Windows.Forms.DialogResult]::OK) { $target = "Dashboard" }
    switch ($target) {
        "Glance"    { Show-Glance }
        "Dashboard" { Show-OverviewDialog }
        "Analysis"  { Show-AnalysisDialog }
        "Intraday"  { Show-IntradayWindow }
    }
}

function Invoke-WhatsNewOnce {
    # a brand new user gets the welcome tour instead; both paths remember the version
    if ([string]$script:Config.LastSeenVersion -eq [string]$script:AppVersion) { return }
    $since = [string]$script:Config.LastSeenVersion
    $isUpdate = [bool]$script:Config.FirstRunDone
    $script:Config.LastSeenVersion = [string]$script:AppVersion
    Save-JsonState -Path $script:ConfigPath -Data $script:Config
    if ($isUpdate) { Show-WhatsNew -Since $since }
}
