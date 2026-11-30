# ==============================================================================
# v15.1 - v17.0: additions after the joint test of 15.0 (2026-11-30).
# Pure logic lives in TerminalWidget.Core.ps1 (section "v15.1+"); this part holds UI glue.
# ==============================================================================

function Get-BookedShares {
    # share count of one ticker from its bookings (splits applied); NaN when there is no booking
    param([string]$Ticker)
    $sym = $Ticker.ToUpper()
    $txs = @($script:Transactions.ToArray() | Where-Object { $null -ne $_ -and ([string]$_.Ticker).ToUpper() -eq $sym })
    if ($txs.Count -eq 0) { return [double]::NaN }
    return (Get-BookedShareCount -Transactions $txs -Ticker $sym -Splits (Get-SplitMap))
}

function Test-ShareMismatchAfterBooking {
    # v15.1: after a buy / sell / editor save, say at once when portfolio and bookings disagree
    # (in 15.0 a buy booked twice doubled every period result without any visible hint)
    param([string]$Ticker)
    try {
        $sym = $Ticker.ToUpper()
        $bk = Get-BookedShares -Ticker $sym
        if ([double]::IsNaN($bk)) { return }
        $pf = if ($script:Portfolio.ContainsKey($sym)) { [double]$script:Portfolio[$sym].Shares } else { 0.0 }
        if ([math]::Abs($pf - $bk) -le (0.0001 * [math]::Max(1.0, [math]::Abs($pf)))) { return }
        $msg = (Tr "{0}: Portfolio {1:N4} Stück, Buchungen {2:N4} Stück. Bitte in der Buchungsprüfung ansehen (z. B. doppelte Buchung).") -f $sym, $pf, $bk
        Write-WidgetLog $msg "WARN"
        Show-Toast -Text $msg -Seconds 10
    } catch { Write-WidgetLog "Share check: $($_.Exception.Message)" "WARN" }
}

function Get-DashIssueCount {
    # errors and warnings of the booking check (hidden ones excluded) for the dashboard header
    $deep = if ($null -ne $script:Ov) { $script:Ov.Deep } else { $null }
    if ($null -eq $deep -or $null -eq $deep.Findings) { return 0 }
    return @($deep.Findings | Where-Object { $_.Level -in @("error", "warn") }).Count
}

foreach ($pair in @(
    @('Block konnte nicht gezeichnet werden (Details im Log)', 'Block could not be drawn (details in the log)'),
    @('{0}: Portfolio {1:N4} Stück, Buchungen {2:N4} Stück. Bitte in der Buchungsprüfung ansehen (z. B. doppelte Buchung).', '{0}: portfolio {1:N4} shares, bookings {2:N4} shares. Please check the booking check (e.g. a booking entered twice).'),
    @('{0} Befund(e) in der Buchungsprüfung - Zahlen können falsch sein', '{0} finding(s) in the booking check - numbers may be wrong'),
    @('Buch.', 'booked'),
    @('Portfolio und Buchungen ergeben verschiedene Stückzahlen. Wert rechnet mit dem Portfolio, Einstand und G/V mit den Buchungen. Bitte in der Buchungsprüfung ansehen.', 'Portfolio and bookings give different share counts. Value uses the portfolio, cost and P/L use the bookings. Please check the booking check.'),
    @('zu kurz', 'too short'),
    @("Es gibt schon eine ähnliche Buchung: {0} {1} {2:N4} Stück am {3}.`r`n`r`nTrotzdem buchen?", "There is already a similar booking: {0} {1} {2:N4} shares on {3}.`r`n`r`nBook anyway?"),
    @('Doppelte Buchung?', 'Duplicate booking?'),
    @('Noch zu wenig Verlauf für Jahreswerte (unter 3 Monaten): diese Zeilen sind ausgeblendet.', 'Not enough history for yearly values yet (under 3 months): these rows are hidden.')
)) { if (-not $script:EnText.ContainsKey($pair[0])) { $script:EnText[$pair[0]] = $pair[1] } }
