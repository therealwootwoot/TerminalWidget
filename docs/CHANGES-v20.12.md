# v20.12 – Swing-Feinschliff und Tray-Countdown (2026-12-05)

## Swing
- Auswertung (Swing): neue Zeile **Längste Verlustserie** und Zahl der offenen Trades (`Get-SwingStats.LossStreak`, nach Ausstiegsdatum).
- Hinweis: Eine Nachschärfung nach echter Benutzung ist nicht möglich, weil der Swing-Modus noch nicht von Hand genutzt wurde. Banner und Filter bleiben deshalb unverändert.

## Tray (Idee I9)
- Das Tray-Symbol zeigt neben dem Tages-Prozent im Tooltip einen **Countdown**: "schließt 2h 05m" (Börse offen) oder "öffnet 14h 30m" (zu, Vorbörse). Nur wenn der Text in die 63 Zeichen des Tooltips passt. `Get-MarketCountdownText` in `core\01-Market.ps1`.

## Schon vorhanden (Roadmap-Ideen, nichts zu tun)
I1 (Renditemethode, 15.4), I2 (Doppelte Buchungen, 15.1 und Import), I3 (Risiko: Werte unter 3 Monaten ausgeblendet), I6 (Tageswerte `snapshots.json`, Kalender, Dividenden 12 Monate, 15.4/15.6), Mitarbeiteraktien (15.2).

## Nicht getestet
CI (Pester, Parse-Check); Tooltip nicht von Hand auf Windows.
