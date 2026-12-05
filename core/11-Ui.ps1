# ==============================================================================
# core\11-Ui.ps1
# UI logic without controls: layouts, themes, design tokens, UI rules, glossary,
# command line, colour rules, shortcuts, dashboard layout
# ------------------------------------------------------------------------------
# Part of the pure logic (no UI, no network, no config access). Loaded in order
# by TerminalWidget.Core.ps1; functions only, plus a few $script: caches.
# Encoding: UTF-8 with BOM. Must stay Windows PowerShell 5.1 compatible.
# ==============================================================================

# v4.0 additions

# Layouts and themes. "Ticker" and "Compact" are the small bars; "Standard" is
# the tabbed window; "Terminal" shows the chart and the lists at the same time.
function Get-LayoutNames {
    return @("Ticker", "Compact", "Standard", "Terminal")
}

function Get-NextLayout {
    # L key: Ticker -> Compact -> Standard -> Terminal -> Ticker (unknown -> Standard)
    param([string]$Current)
    $list = @(Get-LayoutNames)
    $i = [array]::IndexOf($list, [string]$Current)
    if ($i -lt 0) { return "Standard" }
    return $list[($i + 1) % $list.Count]
}

function Test-CompactLayout {
    # Small bars: no tabs, no views, fixed window size
    param([string]$Layout)
    return ([string]$Layout -in @("Ticker", "Compact"))
}

function Get-ThemeNames {
    return @("Dark", "OLED", "Light", "Terminal", "Graphite", "Contrast")   # v5.7: Contrast = high contrast
}

function Get-NextTheme {
    param([string]$Current)
    $list = @(Get-ThemeNames)
    $i = [array]::IndexOf($list, [string]$Current)
    return $list[($i + 1) % $list.Count]
}

function Get-TerminalLayoutRects {
    # Geometry of the Terminal layout: chart on top, the list panels below.
    # Both lists side by side when they fit (PanelMinW each), otherwise only
    # the one picked by ActiveBottom. Rects are @(x, y, w, h); $null = hidden.
    param(
        [int]$X, [int]$Y, [int]$W, [int]$H,
        [double]$ChartPct = 55,
        [bool]$ShowWatch = $true,
        [bool]$ShowPortfolio = $true,
        [string]$ActiveBottom = "Watchlist",
        [int]$PanelMinW = 756,
        [int]$Gap = 8,
        [int]$MinBottomH = 300,
        [int]$MinChartH = 160,
        [string]$Full = "",
        [double]$SplitPct = 50
    )
    # v4.9: ActiveBottom "News" puts the news tab below the chart, full width
    $out = [PSCustomObject]@{ Chart = $null; Watchlist = $null; Portfolio = $null; News = $null; SideBySide = $false }
    # v4.9.5: one list as a full page (the chart and the other lists hidden)
    if ($Full -in @("Watchlist", "Portfolio", "News")) {
        $out.$Full = @($X, $Y, $W, $H)
        return $out
    }
    $bottom = New-Object System.Collections.Generic.List[string]
    if ($ShowWatch) { $bottom.Add("Watchlist") }
    if ($ShowPortfolio) { $bottom.Add("Portfolio") }
    $newsOn = ([string]$ActiveBottom -eq "News")
    if (($bottom.Count -eq 0 -and -not $newsOn) -or $H -lt ($MinChartH + $Gap + 40)) {
        $out.Chart = @($X, $Y, $W, $H)
        return $out
    }
    $pct = [math]::Max(20.0, [math]::Min(85.0, $ChartPct))
    $chartH = [int][math]::Round($H * $pct / 100.0)
    $bottomH = $H - $chartH - $Gap
    if ($bottomH -lt $MinBottomH) {
        $bottomH = [math]::Min($MinBottomH, $H - $MinChartH - $Gap)
        $chartH = $H - $bottomH - $Gap
    }
    $out.Chart = @($X, $Y, $W, $chartH)
    $by = $Y + $chartH + $Gap
    if ($newsOn) {
        $out.News = @($X, $by, $W, $bottomH)
        return $out
    }
    if ($bottom.Count -eq 2 -and $W -ge (2 * $PanelMinW + $Gap)) {
        # v5.0: the divider between the two lists can be dragged (SplitPct = watchlist share)
        $sp = [math]::Max(25.0, [math]::Min(75.0, $SplitPct))
        $half = [int][math]::Floor(($W - $Gap) * $sp / 100.0)
        $half = [math]::Max($PanelMinW, [math]::Min($W - $Gap - $PanelMinW, $half))
        $out.Watchlist = @($X, $by, $half, $bottomH)
        $out.Portfolio = @(($X + $half + $Gap), $by, ($W - $half - $Gap), $bottomH)
        $out.SideBySide = $true
        return $out
    }
    $pick = if ($bottom.Contains([string]$ActiveBottom)) { [string]$ActiveBottom } else { $bottom[0] }
    if ($pick -eq "Watchlist") { $out.Watchlist = @($X, $by, $W, $bottomH) } else { $out.Portfolio = @($X, $by, $W, $bottomH) }
    return $out
}

# Hover explanations (glossary). Keys are referenced by the UI (Set-Tip -Key)
# and by the chart legend; the test file checks that every key used exists.
function Get-TooltipModes {
    # Stored value -> label
    return [ordered]@{ "Off" = "Aus"; "Short" = "Kurz"; "Long" = "Ausführlich" }
}

$script:GlossaryCache = $null

function Get-GlossaryEntries {
    # built once (tooltips and the chart legend look terms up all the time)
    if ($null -ne $script:GlossaryCache) { return $script:GlossaryCache }
    $e = New-Object System.Collections.Generic.List[PSObject]
    $add = { param($K, $T, $S, $L) $e.Add([PSCustomObject]@{ Key = $K; Term = $T; Short = $S; Long = $L }) }
    & $add "PRICE" "Kurs" "Letzter Kurs in der Anzeigewährung." "Letzter gehandelter Kurs der regulären Börsensitzung, umgerechnet in die Anzeigewährung (Taste W). Ein Kurs aus Vor- oder Nachbörse steht darunter separat. Doppelklick kopiert den Kurs."
    & $add "DAYCHG" "Tagesänderung" "Veränderung seit dem letzten Schlusskurs." "Veränderung gegenüber dem Schlusskurs des letzten Handelstags, in Prozent und darunter absolut in der Anzeigewährung. Grün = gestiegen, rot = gefallen."
    & $add "EXT" "Vor-/Nachbörse (Pre/Post)" "Handel außerhalb der regulären Börsenzeiten." "Handel vor der Eröffnung (Pre) und nach dem Schluss (Post), bei US-Aktien 4:00-9:30 und 16:00-20:00 New Yorker Zeit. Wenig Umsatz, daher größere Sprünge. Im 1D-Chart grau hinterlegt (Taste E)."
    & $add "MARKET" "Marktstatus" "Offen / Pre / Post / Zu / 24/7 mit Countdown." "Zeigt, ob die Börse des Tickers gerade handelt, und wie lange noch bzw. bis zur nächsten Eröffnung. Feiertage von NYSE/Nasdaq, Xetra, SIX, LSE und Wiener Börse werden berücksichtigt. Maus darüber zeigt die Handelszeiten in deiner Ortszeit."
    & $add "RSI" "RSI (Relative Strength Index)" "Stärke der Anstiege vs. Rückgänge, Skala 0-100." "Vergleicht über N Perioden (Standard 14) die durchschnittlichen Anstiege mit den durchschnittlichen Rückgängen. Über 70 gilt als überkauft, unter 30 als überverkauft. Das sind Hinweise auf eine starke Bewegung, keine Kauf- oder Verkaufssignale. In Watchlist und Alarmen auf Stundenbasis."
    & $add "SMA" "SMA (gleitender Durchschnitt)" "Durchschnitt der letzten N Schlusskurse." "Simple Moving Average: Mittelwert der letzten N Schlusskurse. Die schnelle Linie (z. B. 20) reagiert früher, die langsame (z. B. 50) zeigt den übergeordneten Trend. Kreuzt der Kurs die Linie, dreht oft das kurzfristige Bild. Perioden in den Einstellungen (Taste M)."
    & $add "VWAP" "VWAP" "Volumengewichteter Durchschnittskurs des Tages." "Volume Weighted Average Price: Durchschnittskurs aller Umsätze des Tages, gewichtet mit dem Volumen. Startet jeden Handelstag neu und zählt nur die reguläre Sitzung. Liegt der Kurs darüber, liegen die meisten heutigen Käufer im Plus. Nur in 1D und 5D (Taste A)."
    & $add "BB" "Bollinger-Bänder" "SMA plus/minus 2 Standardabweichungen." "Ein Band um den schnellen SMA im Abstand von zwei Standardabweichungen. Breite Bänder = hohe Schwankung, enge Bänder = ruhiger Markt, oft vor einer größeren Bewegung. Ein Kurs am Band ist extrem im Verhältnis zur jüngsten Schwankung (Taste B)."
    & $add "VOL" "Volumen" "Gehandelte Stück je Kerze." "Anzahl gehandelter Stück pro Kerze, unten im Chart. Grün = die Kerze schloss höher als sie eröffnete, rot = tiefer. Hohes Volumen bestätigt eine Bewegung, niedriges macht sie weniger aussagekräftig (Taste V)."
    & $add "CANDLE" "Kerzenchart" "Eröffnung, Hoch, Tief und Schluss je Periode." "Jede Kerze zeigt Eröffnung, Hoch, Tief und Schluss (OHLC) einer Periode. Grüner Körper = Schluss über Eröffnung, roter = darunter. Die dünnen Dochte reichen bis zum Hoch und Tief (Taste K)."
    & $add "TF" "Zeitraum" "1D bis 1Y; bestimmt die Kerzengröße." "1D: 2-Minuten-Kerzen, 5D: 15 Minuten, 1M: Stunden, 3M bis 1Y: Tage. Tasten 1-6 oder Mausrad über dem Chart wechseln den Zeitraum."
    & $add "PREVCLOSE" "Vortagesschluss" "Gestrichelte Linie im 1D-Chart." "Schlusskurs des letzten Handelstags. Die Tagesänderung bezieht sich auf diese Linie."
    & $add "RANGE" "Zeitraum-Badge" "Tief/Hoch und Veränderung im sichtbaren Bereich." "L = tiefster, H = höchster Kurs im sichtbaren Bereich. Dahinter die Veränderung seit dessen Beginn, im 1D-Chart seit dem Vortagesschluss."
    & $add "COMPARE" "Vergleich" "Zweiter Ticker als %-Linie." "Ein zweiter Ticker (z. B. ein Index) als Prozentlinie, auf den ersten sichtbaren Kurs normiert. So siehst du, ob sich dein Wert besser oder schlechter entwickelt hat (Taste X)."
    & $add "LEVELS" "EK- und Alarmlinien" "Dein Einstandskurs und Preisalarme im Chart." "Einstandskurs (EK) der Position und Preisalarme als waagrechte Linien. Liegen sie außerhalb des sichtbaren Bereichs, zeigt ein Pfeil am Rand die Richtung. Rechtsklick in den Chart legt einen Alarm auf diesem Kurs an."
    & $add "ZOOM" "Zoom" "Strg+Rad zoomt, Umschalt+Rad verschiebt, Z = alles." "Strg + Mausrad zoomt um die Mausposition, Umschalt + Mausrad verschiebt den Ausschnitt, Z setzt zurück. Indikatoren werden auf der ganzen Reihe gerechnet und bleiben korrekt."
    & $add "MEASURE" "Messen" "Linke Maustaste ziehen misst eine Strecke." "Mit gedrückter linker Maustaste von einem Punkt zum anderen ziehen: zeigt Differenz, Prozent, Anzahl Kerzen und Dauer. Esc löscht die Messung."
    & $add "EK" "Einstandskurs (EK)" "Durchschnittlicher Kaufpreis je Stück." "Durchschnittlicher Kaufpreis je Stück inklusive Kaufgebühren (Durchschnittskostenmethode). Ein Nachkauf verschiebt den EK, ein Verkauf ändert ihn nicht."
    & $add "PNL" "G/V gesamt" "Gewinn/Verlust der offenen Position." "(Kurs - EK) x Stück, in der Anzeigewährung. Das ist ein Buchgewinn bzw. -verlust: erst ein Verkauf macht ihn real."
    & $add "WEIGHT" "Anteil" "Gewicht der Position am Depotwert." "Wert der Position geteilt durch den Depotwert. Hohe Anteile einzelner Werte bedeuten ein Klumpenrisiko."
    & $add "DAYPCT" "Tag %" "Tagesänderung des Kurses." "Kursänderung seit dem letzten Schlusskurs in Prozent."
    & $add "REALIZED" "Realisiert" "Gewinn/Verlust aus Verkäufen und Dividenden." "Verkäufe: (Verkaufskurs - EK) x Stück - Gebühren. Dividenden: Betrag nach Gebühren/Quellensteuer. Die Summe im Depot ist zum aktuellen Wechselkurs umgerechnet; der Jahresreport rechnet mit dem Kurs am Buchungstag."
    & $add "NACHKAUF" "Nachkauf-Simulation" "Was ein Nachkauf mit deinem EK macht." "Gib einen Betrag ein: du siehst, wie viele Stück du zum aktuellen Kurs bekommst und wie sich dein durchschnittlicher Einstandskurs ändert."
    & $add "TARGETEK" "Ziel-EK" "Kapital, das für einen gewünschten EK nötig wäre." "Gib einen gewünschten neuen Einstandskurs ein: du siehst, wie viel Kapital du zum aktuellen Kurs nachkaufen müsstest. Geht nur, wenn der Ziel-EK zwischen aktuellem EK und Kurs liegt."
    & $add "SPARK" "5-Tage-Trend" "Verlauf der letzten 5 Tage." "Mini-Chart aus Stundenkursen der letzten 5 Handelstage, nur reguläre Sitzung. Grün = höher als vor 5 Tagen."
    & $add "HIGH52" "52W-H" "Abstand zum 52-Wochen-Hoch." "Wie weit der Kurs unter dem höchsten Kurs der letzten 52 Wochen liegt. -20 % heißt: 20 % unter dem Jahreshoch."
    & $add "ALERTCOND" "Alarm-Bedingung" "Wann der Alarm auslöst." "Kurs >= / <=: Kurs in Anzeigewährung. Tag% >= / <=: Tagesänderung in %. RSI >= / <=: RSI auf Stundenbasis. > SMA / < SMA: Kurs kreuzt den schnellen SMA (Stundenbasis), kein Wert nötig. Trailing %: Rückgang vom höchsten Kurs seit dem Anlegen. EK% >= / <=: Gewinn/Verlust zum Einstand der Position. 52W Hoch / Tief: Kurs erreicht das 52-Wochen-Hoch/-Tief (Zahl = erlaubter Abstand in %). Volumen x: Volumen ist ein Vielfaches des Üblichen zur gleichen Uhrzeit. Depot >= / <= und Depot Tag%: ganzes Portfolio (Ticker egal)."
    & $add "REARM" "Wieder scharf (Re-Arm)" "Alarm nach einer Wartezeit erneut aktivieren." "Einmalig: der Alarm bleibt nach dem Auslösen aus. R 15m bis R 1T: der Alarm wird wieder scharf, sobald die Wartezeit um ist UND die Bedingung nicht mehr erfüllt ist, damit er nicht bei jeder Aktualisierung erneut auslöst."
    & $add "FX" "Wechselkurse" "Umrechnung über die EUR-Kurse von Yahoo." "Alle Beträge werden über EUR-Kurse von Yahoo (z. B. EURUSD=X) umgerechnet. 'Fallback' bedeutet: es gibt noch keinen Live-Kurs, ein fester Ersatzkurs wird verwendet und die Werte sind ungenau."
    & $add "STAND" "Stand" "Zeit der letzten erfolgreichen Aktualisierung." "Uhrzeit der letzten erfolgreichen Datenabfrage. Gelb = älter als zwei Intervalle, rot = offline oder sehr alt."
    & $add "CACHE" "Kurs aus dem Cache" "Beim Start gespeicherter Kurs, noch nicht aktuell." "Damit das Fenster nicht leer startet, werden die zuletzt bekannten Kurse angezeigt (grau). Sie werden beim ersten erfolgreichen Abruf ersetzt."
    & $add "REFRESH" "Aktualisierung" "Wie oft Kurse geladen werden." "Intervall für den aktiven Ticker, Portfolio und aktive Alarme. Ticker, die nur in der Watchlist stehen, und Wechselkurse werden seltener geladen (Einstellungen)."
    & $add "LAYOUT" "Layout" "Ticker, Compact, Standard oder Terminal." "Ticker: nur Kurs und Mini-Chart, rahmenlos. Compact: Leiste mit Marktstatus und Laufband. Standard: Fenster mit Tabs Chart / Portfolio / Watch & Alarm. Terminal: Chart oben, Watchlist und Portfolio gleichzeitig darunter. Taste L wechselt, C springt zwischen Compact und dem großen Layout."
    & $add "THEME" "Theme" "Farbschema: Dark, OLED, Light, Terminal." "Dark, OLED (schwarz für OLED-Bildschirme), Light und Terminal (Bernstein auf Schwarz). Taste T wechselt."
    & $add "PIN" "Immer im Vordergrund" "Fenster bleibt über anderen Fenstern." "Das Widget bleibt über allen anderen Fenstern sichtbar."
    & $add "TX" "Transaktion" "Kauf, Verkauf oder Dividende buchen." "Kauf erhöht den Bestand und verschiebt den EK (inkl. Gebühren). Verkauf verringert ihn und speichert den realisierten G/V. Dividende speichert den Betrag nach Abzügen."
    & $add "REPORT" "Jahresreport" "Realisierte G/V und Dividenden eines Jahres." "Realisierte Gewinne, Verluste und Dividenden eines Jahres in einer Basiswährung, jeweils mit dem Wechselkurs am Buchungstag. Der EK wird in der Basiswährung als gleitender Durchschnitt geführt. Hilfsrechnung für die Steuererklärung, keine Steuerberatung."
    & $add "REBUILD" "Position neu berechnen" "Bestand und EK aus den Buchungen neu rechnen." "Spielt alle Käufe und Verkäufe eines Tickers in Datumsreihenfolge nach (Durchschnittskosten) und ersetzt danach Bestand und EK, mit Vorschau."
    & $add "RATELIMIT" "Rate-Limit" "Yahoo bremst bei zu vielen Abfragen." "Bei zu vielen Anfragen antwortet Yahoo mit HTTP 429. Das Widget pausiert dann automatisch und versucht es später wieder."
    & $add "OPACITY" "Deckkraft" "Durchsichtigkeit des Fensters." "100 % = undurchsichtig. Niedrigere Werte lassen das Widget über anderen Fenstern durchscheinen."
    & $add "TOOLTIPS" "Erklärungen" "Wie ausführlich die Hinweise beim Darüberfahren sind." "Aus: keine Hinweise. Kurz: eine Zeile. Ausführlich: mit Erklärung des Begriffs. Die Verzögerung bestimmt, wie lange die Maus stillstehen muss. Taste G öffnet das Glossar."
    & $add "HOLIDAY" "Börsenfeiertag" "An diesem Tag wird nicht gehandelt." "Regelbasierte Feiertagskalender (inkl. Ostern) für NYSE/Nasdaq, Xetra, SIX, LSE und Wiener Börse. Verkürzte Handelstage kommen von Yahoo."
    & $add "BACKUP" "Backup" "Kopie deiner Daten." "Kopie von Einstellungen, Portfolio, Alarmen und Transaktionen im Datenordner unter backups. Die letzten 10 werden behalten."
    # v4.1: portfolio analytics
    & $add "SHARPE" "Sharpe-Quote" "Rendite über dem risikolosen Zins je Einheit Schwankung." "(Rendite p.a. - risikoloser Zins) / Volatilität p.a. Über 1 gilt als gut, unter 0 heißt: weniger als der sichere Zins. Hängt stark vom gewählten Zeitraum ab."
    & $add "DRAWDOWN" "Max. Drawdown" "Größter Rückgang vom bisherigen Hoch bis zum folgenden Tief." "Zeigt, wie viel ein Depot zwischenzeitlich verloren hat, bevor es sich erholt hat - aus der zeitgewichteten Wertentwicklung (Einzahlungen herausgerechnet)."
    & $add "VOLA" "Volatilität" "Schwankung der Tagesrenditen, aufs Jahr hochgerechnet." "Standardabweichung der Tagesrenditen mal Wurzel der Handelstage pro Jahr. 15 % heißt grob: in zwei von drei Jahren liegt das Ergebnis innerhalb von ±15 % um den Durchschnitt."
    & $add "BETA" "Beta" "Wie stark das Depot mit der Benchmark mitgeht." "1 = bewegt sich im Schnitt wie die Benchmark, 1,5 = um 50 % stärker, 0,5 = halb so stark. Aus den Tagesrenditen im gewählten Zeitraum."
    & $add "REBAL" "Rebalancing" "Zurück zu den gewünschten Anteilen kaufen / verkaufen." "Für Positionen mit Ziel-Anteil rechnet das Widget aus, wie viel zu kaufen oder zu verkaufen wäre. 'Nur kaufen' verteilt neues Geld (und Cash) auf die untergewichteten Positionen, ohne zu verkaufen."
    & $add "CASH" "Cash-Konto" "Kontostand des Depots, bewegt durch Käufe, Verkäufe, Dividenden und Einzahlungen." "Beim Einschalten trägst du den heutigen Kontostand ein. Danach ziehen neue Käufe Kurs x Stück + Gebühr ab, Verkäufe bringen den Erlös, Dividenden den Nettobetrag. Ein- und Auszahlungen, Zinsen und Gebühren bucht man im Cash-Fenster."
    & $add "XIRR" "Rendite p.a. (XIRR)" "Geldgewichtete Jahresrendite deiner Ein- und Auszahlungen." "Interner Zinsfuß: die Jahresrendite, die alle Käufe (Auszahlungen), Verkäufe und Dividenden (Einzahlungen) plus den heutigen Wert genau ausgleicht. Berücksichtigt, wann wie viel Geld investiert war. Bei weniger als 30 Tagen Haltedauer nicht aussagekräftig und daher ausgeblendet."
    & $add "NETINVEST" "Netto investiert" "Käufe minus Verkaufserlöse, zum Kurs am Buchungstag." "Summe aller Käufe inklusive Gebühren minus aller Verkaufserlöse, jeweils mit dem Wechselkurs am Buchungstag in die Basiswährung umgerechnet. Liegt die Wertkurve darüber, bist du insgesamt im Plus."
    & $add "BENCHMARK" "Benchmark (Schattendepot)" "Was dein Geld im Vergleichsindex gemacht hätte." "Jeder Kauf und Verkauf deines Depots wird zum selben Tag mit demselben Betrag im Vergleichs-ETF (Standard: iShares Core MSCI World, EUNL.DE) nachgespielt. So vergleichst du fair: gleiche Beträge, gleiche Zeitpunkte. Thesaurierende ETFs enthalten ihre Ausschüttungen im Kurs."
    & $add "UNREALIZED" "Unrealisiert" "Buchgewinn/-verlust der offenen Stücke." "Heutiger Wert minus Einstand der noch gehaltenen Stücke, beides in der Basiswährung. Der Einstand ist der gleitende Durchschnitt zum Wechselkurs am Kauftag, Währungsgewinne sind also enthalten."
    & $add "TOTALRET" "Gesamtergebnis" "Unrealisiert + realisiert + Dividenden." "Alles, was die Position bisher gebracht hat: Buchgewinn der offenen Stücke, realisierte Gewinne/Verluste aus Verkäufen und Dividenden nach Abzügen. Die Prozentzahl bezieht sich auf alle Käufe (inkl. Gebühren)."
    & $add "ALLOCATION" "Aufteilung" "Wie sich dein Depotwert verteilt." "Depotwert nach Position, Währung, Sektor oder Land. Sektor und Land kommen von Yahoo und lassen sich je Position überschreiben (Spalten rechts). ETFs und Fonds werden als eigene Gruppe gezählt, weil sie selbst gestreut sind."
    & $add "CONCENTRATION" "Klumpenrisiko" "Zu großer Anteil in einer Gruppe." "Eine Gruppe (eine Aktie, eine Währung, ein Sektor, ein Land) hat mehr Anteil am Depot als die eingestellte Schwelle (Standard 20 %). Kein Fehler, aber ein Hinweis: ein Rückschlag dort trifft das ganze Depot stark."
    & $add "SPLIT" "Aktiensplit" "Mehr Stück zum geringeren Kurs, Wert unverändert." "Bei einem Split (z. B. NVIDIA 10:1 im Juni 2024) wird jede Aktie in mehrere geteilt. Historische Kurse von Yahoo sind bereits angepasst; Buchungen vor dem Split rechnet das Widget automatisch mit dem Split-Verhältnis um."
    # v4.2: dividends, events, buy dates
    & $add "DIVYIELD" "Dividendenrendite" "Erwartete Jahresdividende / aktueller Kurs." "Erwartete Dividende der nächsten 12 Monate je Aktie geteilt durch den aktuellen Kurs. Brutto, also vor Quellensteuer und KESt. Eine hohe Rendite kann auch heißen, dass der Kurs stark gefallen ist oder eine Kürzung droht."
    & $add "YOC" "Rendite auf Einstand" "Erwartete Jahresdividende / dein Kaufkurs." "Yield on Cost: erwartete Jahresdividende je Aktie geteilt durch deinen durchschnittlichen Einstandskurs. Steigt mit jeder Dividendenerhöhung, auch wenn der Kurs mitsteigt."
    & $add "EXDATE" "Ex-Tag" "Ab diesem Tag ohne Dividende gehandelt." "Wer die Aktie am Tag vor dem Ex-Tag (Schluss) hält, bekommt die Dividende. Am Ex-Tag fällt der Kurs ungefähr um die Dividende. Die Auszahlung (Zahltag) folgt meist einige Tage bis Wochen später. Mit ~ markierte Tage sind aus dem Rhythmus der letzten Zahlungen geschätzt."
    & $add "DIVFORECAST" "Dividendenprognose" "Erwartete Zahlungen der nächsten 12 Monate." "Die Zahlungen des letzten Jahres, um ein Jahr verschoben, mal deine Stückzahl, in der Basiswährung zum heutigen Wechselkurs. Nach Ex-Tag in Monate einsortiert. Eine Schätzung: Kürzungen, Erhöhungen und Sonderdividenden sind nicht enthalten, Steuern nicht abgezogen."
    & $add "EARNINGS" "Quartalszahlen" "Termin der nächsten Geschäftszahlen." "An diesem Tag veröffentlicht das Unternehmen seine Quartals- oder Jahreszahlen, oft vor Börsenbeginn oder nach Börsenschluss. Der Kurs schwankt dann meist stärker als sonst. Termin von Yahoo, manchmal noch vorläufig (Zeitraum)."
    & $add "TRAIL" "Trailing Stop" "Alarm, wenn der Kurs um X % vom Höchststand fällt." "Der Alarm merkt sich den höchsten Kurs seit dem Anlegen (bzw. seit dem letzten Wieder-scharf-Schalten). Fällt der Kurs um die eingestellten Prozent unter dieses Hoch, löst er aus. Steigt der Kurs, wandert die Stopp-Marke mit nach oben - Gewinne laufen lassen, Verluste begrenzen. Es wird nichts verkauft, nur gemeldet."
    & $add "RELVOL" "Relatives Volumen" "Heutiges Volumen im Vergleich zum Üblichen." "Umsatz heute bis jetzt geteilt durch den durchschnittlichen Umsatz der letzten Tage bis zur gleichen Uhrzeit (Stundenkerzen, nur reguläre Sitzung). 2x = doppelt so viel gehandelt wie sonst - oft ein Zeichen für Nachrichten."
    & $add "EXPIRY" "Gültig bis" "Alarm läuft automatisch ab." "Nach diesem Tag wird der Alarm nicht mehr geprüft und in der Liste als abgelaufen (EXP) angezeigt. Doppelklick schaltet ihn wieder scharf, Entf löscht ihn."
    & $add "QUIET" "Ruhezeit" "In dieser Zeit kein Ton und kein Handy-Push." "Alarme werden weiter geprüft und im Verlauf protokolliert, aber zwischen Beginn und Ende gibt es keinen Ton und keine Push-Nachricht (die Sprechblase am PC erscheint still). Über Mitternacht möglich, z. B. 22:00 bis 07:00. Gleiche Zeiten = keine Ruhezeit."
    & $add "PUSH" "Handy-Push" "Alarme aufs Handy schicken (ntfy oder Telegram)." "ntfy: kostenlose App ntfy installieren, dasselbe Thema (Topic) abonnieren wie hier eingetragen - fertig, kein Konto nötig. Das Thema ist wie ein Passwort: wer es kennt, liest mit, darum ein zufälliges nehmen. Telegram: bei @BotFather einen Bot anlegen, den Token hier eintragen, dem Bot eine Nachricht schreiben und 'Chat-ID holen' klicken. Der Token wird mit Windows (DPAPI) verschlüsselt gespeichert."
    & $add "ALERTLOG" "Alarm-Verlauf" "Liste aller ausgelösten Alarme." "Jeder Treffer wird mit Zeit, Ticker, Wert und Notiz gespeichert (die letzten 500), auch während der Ruhezeit. Ob ein Push verschickt wurde, steht in der letzten Spalte."
    & $add "EMA" "EMA" "Exponentieller gleitender Durchschnitt." "Wie der SMA ein Durchschnitt der letzten Kurse, aber neuere Kurse zählen stärker. Reagiert dadurch schneller auf Trendwechsel, schwankt aber auch mehr. Umschalten SMA/EMA in den Einstellungen (Indikatoren)."
    & $add "MACD" "MACD" "Trendfolge-Indikator aus zwei EMAs (12 / 26) und Signallinie (9)." "MACD-Linie = EMA12 minus EMA26 (blau), Signallinie = EMA9 der MACD-Linie (orange), Balken = Abstand beider. Kreuzt die MACD-Linie die Signallinie von unten, gilt das als Kaufsignal, von oben als Verkaufssignal. Über null = Aufwärtstrend. Statt RSI im unteren Feld: Einstellungen oder Befehl IND MACD."
    & $add "COLORS" "Farben Plus / Minus" "Farben für steigende und fallende Werte." "Standard: Grün / Rot. Farbenblind: Blau / Orange - gut unterscheidbar bei Rot-Grün-Schwäche. Pfeile ▲▼ zeigen die Richtung zusätzlich ohne Farbe."
    & $add "HOTKEY" "Globales Tastenkürzel" "Holt das Widget aus jedem Programm nach vorne." "Funktioniert systemweit, auch wenn ein anderes Fenster aktiv ist: einmal drücken = Widget zeigen, nochmal = verstecken. Schaltet auch 'Durchklicken' wieder aus. Format: Ctrl+Alt+W, Strg+Umschalt+F9, Win+Space."
    & $add "OPENING" "Anfangsbestand" "Nachgetragener Kauf für Stück ohne Buchung." "Für Stück, die im Portfolio-Editor eingetragen, aber nie als Kauf gebucht wurden, wird mit deinem Kaufdatum ein Kauf nachgebucht. Der Kurs wird so gewählt, dass dein EK gleich bleibt. Die Position selbst ändert sich nicht; Wertentwicklung, XIRR und Jahresreport können sie dann mitrechnen."
    $script:GlossaryCache = $e.ToArray()
    return $script:GlossaryCache
}

function Get-GlossaryEntry {
    param([string]$Key)
    foreach ($g in (Get-GlossaryEntries)) { if ($g.Key -eq $Key) { return $g } }
    return $null
}

function Get-TooltipText {
    # Text for a control tooltip. Off: "". Short: the control's own text (or
    # the term's short explanation). Long: plus the full explanation.
    param([string]$Text, [string]$Key, [string]$Mode = "Short")
    if ($Mode -eq "Off") { return "" }
    $g = if ($Key) { Get-GlossaryEntry $Key } else { $null }
    if ($Mode -eq "Long" -and $null -ne $g) {
        $head = if ($Text) { $Text + "`r`n`r`n" } else { "" }
        return ($head + $g.Term + ": " + $g.Long)
    }
    if ($Text) { return $Text }
    if ($null -ne $g) { return ($g.Term + ": " + $g.Short) }
    return ""
}

# v4.4: terminal command line, news, event calendar, update check
function Get-TerminalFunctions {
    # Function words: Scope "G" = without ticker, "T" = after a ticker, "GT" = both
    return [ordered]@{
        "GP"     = @{ Scope = "T";  Desc = "Chart (optional Zeitraum: GP 1Y)" }
        "DES"    = @{ Scope = "T";  Desc = "Beschreibung: Profil, Kennzahlen, Termine, Position" }
        "POS"    = @{ Scope = "T";  Desc = "Position im Detail: Ergebnis, Dividenden, Gebühren, Broker, Buchungen" }
        "TA"     = @{ Scope = "T";  Desc = "Ticker-Analyse: technische Signale, Unterstützung / Widerstand, Kennzahlen" }
        "FA"     = @{ Scope = "T";  Desc = "Ticker-Analyse: Kennzahlen (KGV, Margen, Wachstum ...) im Vergleich" }
        "N"      = @{ Scope = "GT"; Desc = "Nachrichten (ohne Ticker: News-Tab)" }
        "NEWS"   = @{ Scope = "G";  Desc = "News-Tab: NEWS / NEWS DEPOT / NEWS WATCH / NEWS <Ticker>" }
        "DVD"    = @{ Scope = "GT"; Desc = "Dividenden (ohne Ticker: Depot-Dividenden)" }
        "EE"     = @{ Scope = "GT"; Desc = "Termine: Quartalszahlen, Ex-Tag, Zahltag" }
        "ALRT"   = @{ Scope = "GT"; Desc = "Alarm anlegen: NVDA ALRT >= 150 / TRAIL 8 / 52H / VOL 2 (ohne Ticker: Alarmliste)" }
        "WL"     = @{ Scope = "T";  Desc = "Zur Watchlist hinzufügen" }
        "NOTE"   = @{ Scope = "T";  Desc = "Notiz zum Ticker (Kaufgrund, These)" }
        "PEER"   = @{ Scope = "T";  Desc = "Eigene Vergleichsgruppe: NVDA PEER AMD INTC (PEER - = wieder Sektor)" }
        "CMP"    = @{ Scope = "GT"; Desc = "Vergleich im Chart (CMP ohne Ticker = aus)" }
        "TX"     = @{ Scope = "GT"; Desc = "Transaktion erfassen / Historie" }
        "PORT"   = @{ Scope = "G";  Desc = "Portfolio" }
        "ANA"    = @{ Scope = "G";  Desc = "Portfolio-Analyse" }
        "CAL"    = @{ Scope = "G";  Desc = "Terminkalender (Portfolio + Watchlist)" }
        "TOP"    = @{ Scope = "G";  Desc = "Gewinner / Verlierer heute" }
        "FX"     = @{ Scope = "G";  Desc = "Wechselkurse" }
        "LOG"    = @{ Scope = "G";  Desc = "Alarm-Verlauf" }
        "REP"    = @{ Scope = "G";  Desc = "Jahresreport" }
        "TF"     = @{ Scope = "G";  Desc = "Zeitraum: TF 1D / 5D / 1M / 3M / 6M / 1Y" }
        "LAYOUT" = @{ Scope = "G";  Desc = "Layout: LAYOUT TERMINAL / STANDARD / COMPACT / TICKER, LAYOUT SAVE <Name>, LAYOUT DEL <Name>" }
        "THEME"  = @{ Scope = "G";  Desc = "Theme wechseln (THEME <Name>)" }
        "STYLE"  = @{ Scope = "G";  Desc = "Design umschalten: STYLE / STYLE FRESH / STYLE REFINED" }
        "SET"    = @{ Scope = "G";  Desc = "Einstellungen (SET <Suchwort> springt zur Einstellung)" }
        "MENU"   = @{ Scope = "G";  Desc = "Menüeintrag ausführen (MENU <Name>)" }
        "HEALTH" = @{ Scope = "G";  Desc = "Zustand prüfen: Datendateien, Backups, Datenquelle, Schriften" }
        "IMG"    = @{ Scope = "G";  Desc = "Bild: IMG = Chart in die Zwischenablage, IMG SAVE, IMG WIN (ganzes Fenster)" }
        "PROV"   = @{ Scope = "G";  Desc = "Datenquellen testen: was liefern deine Twelve-Data- / Finnhub-Schlüssel?" }
        "QUELLEN" = @{ Scope = "G"; Desc = "Datenquellen: welche Quelle antwortet, welche hat Fehler und seit wann" }
        "DIAG"   = @{ Scope = "G";  Desc = "Diagnose als ZIP exportieren (Log, Einstellungen ohne Zugangsdaten, Zustand)" }
        "PUSH"   = @{ Scope = "G";  Desc = "Handy-Push einrichten" }
        "GLOS"   = @{ Scope = "G";  Desc = "Glossar" }
        "HELP"   = @{ Scope = "G";  Desc = "Tastenkürzel und Befehle" }
        "ABOUT"  = @{ Scope = "G";  Desc = "Version, Pfade, Update-Prüfung" }
        "PF"     = @{ Scope = "G";  Desc = "Depot wechseln: PF <Name> (ohne Name: neues Depot)" }
        "IMP"    = @{ Scope = "G";  Desc = "Broker-CSV importieren" }
        "BAK"    = @{ Scope = "G";  Desc = "Backup wiederherstellen" }
        "IND"    = @{ Scope = "G";  Desc = "Indikatoren: IND MACD / RSI / EMA / SMA" }
        "CT"     = @{ Scope = "G";  Desc = "Durchklicken an/aus (Maus geht durchs Fenster)" }
        "PRIV"   = @{ Scope = "G";  Desc = "Privat-Modus: Beträge ausblenden (PRIV ON / OFF, Taste F9)" }
        "DRAW"   = @{ Scope = "G";  Desc = "Im Chart zeichnen: DRAW H (Linie) / T (Trendlinie) / F (Fibonacci) / CLEAR" }
        "CASH"   = @{ Scope = "G";  Desc = "Cash-Konto des Depots (Einzahlung, Auszahlung, Kontostand)" }
        "SPAR"   = @{ Scope = "G";  Desc = "Sparpläne (monatliche Käufe automatisch buchen)" }
        "REBAL"  = @{ Scope = "G";  Desc = "Zielgewichte und Rebalancing-Vorschlag" }
        "INTRA"  = @{ Scope = "G";  Desc = "Handel-Lernfenster (Tag, Woche, Monat): Marken, Risikorechner, Scanner, Journal, Replay" }
        "HANDEL" = @{ Scope = "G";  Desc = "wie INTRA: das Handel-Lernfenster" }
        "RISK"   = @{ Scope = "G";  Desc = "Risiko: Drawdown, Volatilität, Sharpe, Beta, Korrelation" }
        "IBKR"   = @{ Scope = "G";  Desc = "IBKR-Import: Trades, Dividenden und Positionen per Flex-Bericht holen (nur lesen)" }
        "FXE"    = @{ Scope = "G";  Desc = "Währungseffekt: welcher Teil des Ergebnisses kommt vom Kurs, welcher vom Wechselkurs" }
        "STICHTAG" = @{ Scope = "G";  Desc = "Depot an einem früheren Tag: Bestand, Wert und Gewinn" }
        "ZEITRAUM" = @{ Scope = "G";  Desc = "Ergebnis zwischen zwei Tagen: Kursentwicklung, Käufe, Verkäufe, Dividenden" }
        "BLICK"  = @{ Scope = "G";  Desc = "Kurzblick an der Taskleiste: Depot heute, stärkste Bewegungen, Alarme, Termine" }
        "KOPIE"  = @{ Scope = "G";  Desc = "Zweitkopie: tägliche Sicherung zusätzlich in einen Ordner deiner Wahl" }
        "AUDIT"  = @{ Scope = "G";  Desc = "Buchungsprüfung: Fehler und Lücken in den Buchungen finden" }
        "TRADES" = @{ Scope = "G";  Desc = "Alle Verkäufe ausgewertet: Trefferquote, Haltedauer, Kurs seit dem Verkauf" }
        "MONAT"  = @{ Scope = "G";  Desc = "Rendite je Monat und Jahr (zeitgewichtet), Depot, Benchmark oder Abstand" }
        "HEAT"   = @{ Scope = "G";  Desc = "Heatmap des Depots (Größe = Anteil, Farbe = Tag %)" }
        "FULL"   = @{ Scope = "G";  Desc = "Liste als ganze Seite (Terminal): FULL PORT / FULL WATCH / FULL NEWS, FULL = zurück" }
        "TOUR"   = @{ Scope = "G";  Desc = "Kurze Einführung" }
        "SCALE"  = @{ Scope = "G";  Desc = "Preisachse: SCALE LOG / SCALE LIN" }
        "BAR"    = @{ Scope = "G";  Desc = "Was die Compact-/Ticker-Leiste zeigt" }
    }
}

function ConvertFrom-TerminalCommand {
    # "NVDA GP 1Y" -> @{ Kind = "Ticker"; Ticker = "NVDA"; Func = "GP"; Args = @("1Y") }
    # "CAL"        -> @{ Kind = "Global"; Func = "CAL" }
    # "NVDA"       -> @{ Kind = "Ticker"; Ticker = "NVDA"; Func = "" }
    param([string]$Text)
    $r = @{ Kind = "Empty"; Ticker = ""; Func = ""; Args = @(); Error = "" }
    $tok = @(([string]$Text).Trim() -split '\s+' | Where-Object { $_ })
    if ($tok.Count -eq 0) { return $r }
    $fn = Get-TerminalFunctions
    $t0 = $tok[0].ToUpperInvariant()
    if ($fn.Contains($t0) -and $fn[$t0].Scope -like "*G*") {
        $r.Kind = "Global"; $r.Func = $t0
        $r.Args = @($tok | Select-Object -Skip 1)
        return $r
    }
    if ($fn.Contains($t0)) { $r.Kind = "Error"; $r.Error = "$t0 braucht einen Ticker davor, z. B. NVDA $t0"; return $r }
    if ($t0 -notmatch '^[A-Z0-9\^][A-Z0-9\.\-=\^]{0,19}$') { $r.Kind = "Error"; $r.Error = "Unbekannter Befehl oder Ticker: $($tok[0])"; return $r }
    $r.Kind = "Ticker"; $r.Ticker = $t0
    if ($tok.Count -ge 2) {
        $t1 = $tok[1].ToUpperInvariant()
        if (-not $fn.Contains($t1) -or $fn[$t1].Scope -notlike "*T*") { $r.Kind = "Error"; $r.Error = "Unbekannte Funktion '$($tok[1])' - nach dem Ticker z. B. GP, DES, N, DVD, EE, ALRT, WL"; return $r }
        $r.Func = $t1
        $r.Args = @($tok | Select-Object -Skip 2)
    }
    return $r
}

function Get-CommandSuggestions {
    # Autocomplete: @(@{ Text; Desc }) for what has been typed so far
    # v5.3: Extra = settings and menu entries @(@{ Text; Desc; Search }); they
    # are offered when the typed words appear in Search ("SET <words>" = settings only)
    param([string]$Text, [string[]]$Tickers = @(), [string[]]$Recent = @(), [int]$Max = 12, [string[]]$Depots = @(), [string[]]$Layouts = @(), $Extra = @())
    $out = New-Object System.Collections.Generic.List[PSObject]
    $seen = New-Object System.Collections.Generic.HashSet[string]
    $add = {
        param([string]$T, [string]$D)
        if ($out.Count -lt $Max -and $seen.Add($T)) { $out.Add([PSCustomObject]@{ Text = $T; Desc = $D }) }
    }
    $fn = Get-TerminalFunctions
    $raw = [string]$Text
    $tx = $raw.TrimStart().ToUpperInvariant()
    $tok = @($tx -split '\s+' | Where-Object { $_ })
    $endsSpace = $raw.EndsWith(" ")
    if ($tok.Count -eq 0) {
        foreach ($r in @($Recent)) { & $add ([string]$r) "zuletzt" }
        foreach ($k in $fn.Keys) { if ($fn[$k].Scope -like "*G*") { & $add $k $fn[$k].Desc } }
        return $out.ToArray()
    }
    $addExtra = {
        param([string]$Q, [string]$Prefix = "")
        if (-not $Q.Trim()) { return }
        foreach ($x in @($Extra)) {
            if ($null -eq $x) { continue }
            if ($Prefix -and -not ([string]$x.Text).ToUpperInvariant().StartsWith($Prefix)) { continue }
            if (Test-SettingMatch -Text ([string]$x.Text + " " + [string]$x.Search) -Query $Q) { & $add ([string]$x.Text) ([string]$x.Desc) }
        }
    }
    if ($tok.Count -eq 1 -and -not $endsSpace) {
        foreach ($r in @($Recent)) { if (([string]$r).ToUpperInvariant().StartsWith($tx)) { & $add ([string]$r) "zuletzt" } }
        foreach ($k in $fn.Keys) { if ($k.StartsWith($tx) -and $fn[$k].Scope -like "*G*") { & $add $k $fn[$k].Desc } }
        foreach ($t in @($Tickers)) { if (([string]$t).ToUpperInvariant().StartsWith($tx)) { & $add ([string]$t).ToUpperInvariant() "Ticker öffnen" } }
        if ($tx.Length -ge 3) { & $addExtra $tx }
        return $out.ToArray()
    }
    $first = $tok[0]
    if ($first -in @("SET", "MENU")) {
        $rest = (@($tok | Select-Object -Skip 1) -join " ")
        & $addExtra $rest ($first + " ")
        if ($out.Count -eq 0 -and -not $rest) { & $add $first $fn[$first].Desc }
        return $out.ToArray()
    }
    if ($fn.Contains($first) -and $fn[$first].Scope -like "*G*") {
        $opts = switch ($first) {
            "TF"     { @("1D", "5D", "1M", "3M", "6M", "1Y") }
            "LAYOUT" { @("TERMINAL", "STANDARD", "COMPACT", "TICKER") + @($Layouts | ForEach-Object { ([string]$_).ToUpperInvariant() }) + @("SAVE") }
            "IND"    { @("MACD", "RSI", "EMA", "SMA") }
            "SCALE"  { @("LOG", "LIN") }
            "PF"     { @($Depots | ForEach-Object { ([string]$_).ToUpperInvariant() }) }
            default  { @() }
        }
        $part = if ($tok.Count -ge 2 -and -not $endsSpace) { $tok[1] } else { "" }
        foreach ($o in $opts) { if ($o.StartsWith($part)) { & $add ("{0} {1}" -f $first, $o) $fn[$first].Desc } }
        return $out.ToArray()
    }
    # ticker + function
    $part = if ($tok.Count -ge 2 -and -not $endsSpace) { $tok[1] } else { "" }
    if ($tok.Count -eq 1 -or ($tok.Count -eq 2 -and -not $endsSpace)) {
        foreach ($k in $fn.Keys) { if ($fn[$k].Scope -like "*T*" -and $k.StartsWith($part)) { & $add ("{0} {1}" -f $first, $k) $fn[$k].Desc } }
    }
    if ($tok.Count -ge 2 -and $tok[1] -eq "ALRT") {
        foreach ($ex in @(">= ", "<= ", "TRAIL 8", "TAG- 3", "TAG+ 3", "EK+ 20", "EK- 10", "52H", "52L", "VOL 2", "RSI+ 70", "RSI- 30", "SMA+", "SMA-")) {
            & $add ("{0} ALRT {1}" -f $first, $ex).TrimEnd() "Alarm"
        }
    }
    if ($tok.Count -ge 2 -and $tok[1] -eq "GP") {
        foreach ($o in @("1D", "5D", "1M", "3M", "6M", "1Y")) { & $add ("{0} GP {1}" -f $first, $o) "Chart" }
    }
    # free words that are no ticker command ("zebra zeilen") -> settings / menus
    if (-not $fn.Contains($first) -and ($tok.Count -lt 2 -or -not $fn.Contains($tok[1]))) { & $addExtra $tx }
    return $out.ToArray()
}

function Add-RecentCommand {
    param([string[]]$Recent, [string]$Command, [int]$Max = 20)
    $c = ([string]$Command).Trim().ToUpperInvariant()
    if (-not $c) { return @($Recent) }
    $list = @($c) + @(@($Recent) | Where-Object { $_ -and ([string]$_).ToUpperInvariant() -ne $c })
    return @($list | Select-Object -First $Max)
}

function ConvertFrom-HexColor {
    # "#3B82F6" / "3b82f6" -> @(r, g, b), $null if invalid
    param([string]$Hex)
    $h = ([string]$Hex).Trim().TrimStart('#')
    if ($h -notmatch '^[0-9A-Fa-f]{6}$') { return $null }
    return @([Convert]::ToInt32($h.Substring(0, 2), 16), [Convert]::ToInt32($h.Substring(2, 2), 16), [Convert]::ToInt32($h.Substring(4, 2), 16))
}

function ConvertTo-HexColor {
    param([int]$R, [int]$G, [int]$B)
    return ("#{0:X2}{1:X2}{2:X2}" -f $R, $G, $B)
}

function Get-UpDownSchemes {
    # Up / down colours; "Farbenblind" = blue / orange (deuteranopia-safe)
    return [ordered]@{
        "Standard"    = @{ Up = "#10B981"; Down = "#F43F5E" }
        "Farbenblind" = @{ Up = "#3B82F6"; Down = "#F97316" }
        "Klassisch"   = @{ Up = "#22C55E"; Down = "#EF4444" }
        "Terminal"    = @{ Up = "#00E676"; Down = "#FF5252" }
    }
}

function Get-UpDownColors {
    # Scheme name (or "Eigene" with hex values) -> @{ Up = @(r,g,b); Down = @(r,g,b) }
    param([string]$Scheme, [string]$UpHex = "", [string]$DownHex = "")
    $all = Get-UpDownSchemes
    $u = $null; $d = $null
    if ($Scheme -eq "Eigene") { $u = ConvertFrom-HexColor $UpHex; $d = ConvertFrom-HexColor $DownHex }
    if ($null -eq $u -or $null -eq $d) {
        $sc = if ($all.Contains($Scheme)) { $all[$Scheme] } else { $all["Standard"] }
        $u = ConvertFrom-HexColor $sc.Up; $d = ConvertFrom-HexColor $sc.Down
    }
    return @{ Up = $u; Down = $d }
}

# Look and feel (v4.9)
function Get-MonoFontNames {
    # Fonts offered for numbers and tickers (all fixed-width)
    return @("Consolas", "Cascadia Mono", "Cascadia Code", "Lucida Console")
}

function Resolve-MonoFont {
    # The wanted font if it is offered and installed, else Consolas
    param([string]$Wanted, [string[]]$Installed = @())
    if ($Wanted -and (Get-MonoFontNames) -contains $Wanted -and @($Installed) -contains $Wanted) { return $Wanted }
    return "Consolas"
}

function Get-FontScaleSteps { return @(90, 100, 110, 120) }

function Get-ScaledFontSize {
    # Base size in pt * scale %, rounded to 0.5 pt; unknown scales count as 100
    param([double]$Base, [int]$ScalePct = 100)
    if ((Get-FontScaleSteps) -notcontains $ScalePct) { $ScalePct = 100 }
    return [math]::Round($Base * $ScalePct / 100.0 * 2, [System.MidpointRounding]::AwayFromZero) / 2.0
}

function Get-WindowCornerPref {
    # DWMWA_WINDOW_CORNER_PREFERENCE (33): 1 = square, 2 = round, 3 = small round.
    # Windows 11 rounds normal windows itself; borderless strips need asking.
    # The fullscreen chart stays square.
    param([string]$Kind = "Window", [bool]$Round = $true)
    if (-not $Round -or $Kind -eq "Fullscreen") { return 1 }
    if ($Kind -eq "Strip") { return 3 }
    return 2
}

function ConvertFrom-HotkeyText {
    # "Ctrl+Alt+W" -> @{ Mods = MOD_* bits; Key = virtual key code; Text } or $null
    # MOD_ALT 1, MOD_CONTROL 2, MOD_SHIFT 4, MOD_WIN 8
    param([string]$Text)
    $parts = @(([string]$Text) -split '\+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($parts.Count -lt 2) { return $null }
    $mods = 0
    $names = @()
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        switch ($parts[$i].ToUpperInvariant()) {
            { $_ -in @("CTRL", "STRG", "CONTROL") } { $mods = $mods -bor 2; $names += "Strg" }
            "ALT" { $mods = $mods -bor 1; $names += "Alt" }
            { $_ -in @("SHIFT", "UMSCHALT") } { $mods = $mods -bor 4; $names += "Umschalt" }
            { $_ -in @("WIN", "WINDOWS") } { $mods = $mods -bor 8; $names += "Win" }
            default { return $null }
        }
    }
    if ($mods -eq 0) { return $null }
    $k = $parts[$parts.Count - 1].ToUpperInvariant()
    $vk = 0
    if ($k -match '^[A-Z0-9]$') { $vk = [int][char]$k }
    elseif ($k -match '^F([1-9]|1[0-2])$') { $vk = 0x6F + [int]$Matches[1] }
    elseif ($k -eq "SPACE" -or $k -eq "LEERTASTE") { $vk = 0x20 }
    else { return $null }
    return @{ Mods = $mods; Key = $vk; Text = (($names + $k) -join "+") }
}

function ConvertTo-GridLayout {
    # Columns (Name, DisplayIndex, FillWeight, Visible) -> storable list
    param([array]$Columns)
    return @($Columns | ForEach-Object { [PSCustomObject]@{ Name = [string]$_.Name; Index = [int]$_.DisplayIndex; Weight = [double]$_.FillWeight; Visible = [bool]$_.Visible } })
}

function Get-SnappedPosition {
    # Snaps a window rectangle to the edges of the working area within $Dist pixels
    param([int]$X, [int]$Y, [int]$W, [int]$H, [int]$AreaLeft, [int]$AreaTop, [int]$AreaRight, [int]$AreaBottom, [int]$Dist = 16)
    $nx = $X; $ny = $Y
    if ([math]::Abs($X - $AreaLeft) -le $Dist) { $nx = $AreaLeft }
    elseif ([math]::Abs(($X + $W) - $AreaRight) -le $Dist) { $nx = $AreaRight - $W }
    if ([math]::Abs($Y - $AreaTop) -le $Dist) { $ny = $AreaTop }
    elseif ([math]::Abs(($Y + $H) - $AreaBottom) -le $Dist) { $ny = $AreaBottom - $H }
    return @{ X = $nx; Y = $ny; Moved = ($nx -ne $X -or $ny -ne $Y) }
}

function Test-UndoValid {
    param($Undo, [DateTime]$Now = (Get-Date))
    return ($null -ne $Undo -and $null -ne $Undo.Until -and $Now -le [DateTime]$Undo.Until)
}

function Get-TreemapRects {
    # Squarified treemap: values -> @(x, y, w, h) per value (input order).
    # Zero / negative values get an empty rect.
    param([double[]]$Values, [double]$X, [double]$Y, [double]$W, [double]$H)
    $n = @($Values).Count
    $rects = New-Object 'object[]' $n
    for ($i = 0; $i -lt $n; $i++) { $rects[$i] = @(0.0, 0.0, 0.0, 0.0) }
    $idx = @(0..($n - 1) | Where-Object { $n -gt 0 -and [double]$Values[$_] -gt 0 } | Sort-Object -Property @{ Expression = { [double]$Values[$_] }; Descending = $true }, @{ Expression = { [int]$_ }; Descending = $false })   # stable on 5.1 too
    $total = 0.0; foreach ($i in $idx) { $total += [double]$Values[$i] }
    if ($idx.Count -eq 0 -or $total -le 0 -or $W -le 0 -or $H -le 0) { return ,$rects }
    $scale = ($W * $H) / $total
    $rx = $X; $ry = $Y; $rw = $W; $rh = $H
    $worst = {
        param($Areas, [double]$Side)
        $s = 0.0; $mx = 0.0; $mn = [double]::MaxValue
        foreach ($a in $Areas) { $s += $a; if ($a -gt $mx) { $mx = $a }; if ($a -lt $mn) { $mn = $a } }
        if ($s -le 0 -or $Side -le 0) { return [double]::MaxValue }
        return [math]::Max(($Side * $Side * $mx) / ($s * $s), ($s * $s) / ($Side * $Side * $mn))
    }
    $pos = 0
    while ($pos -lt $idx.Count) {
        $side = [math]::Min($rw, $rh)
        $row = New-Object System.Collections.Generic.List[int]
        $areas = New-Object System.Collections.Generic.List[double]
        $row.Add($idx[$pos]); $areas.Add([double]$Values[$idx[$pos]] * $scale); $pos++
        while ($pos -lt $idx.Count) {
            $cand = New-Object System.Collections.Generic.List[double]
            $cand.AddRange($areas)
            $cand.Add([double]$Values[$idx[$pos]] * $scale)
            if ((& $worst $cand $side) -le (& $worst $areas $side)) { $row.Add($idx[$pos]); $areas.Add([double]$Values[$idx[$pos]] * $scale); $pos++ } else { break }
        }
        $sumA = 0.0; foreach ($a in $areas) { $sumA += $a }
        if ($rw -ge $rh) {
            # column on the left
            $cw = if ($rh -gt 0) { $sumA / $rh } else { 0.0 }
            $yy = $ry
            for ($k = 0; $k -lt $row.Count; $k++) { $hh = if ($cw -gt 0) { $areas[$k] / $cw } else { 0.0 }; $rects[$row[$k]] = @($rx, $yy, $cw, $hh); $yy += $hh }
            $rx += $cw; $rw -= $cw
        } else {
            # row on top
            $chh = if ($rw -gt 0) { $sumA / $rw } else { 0.0 }
            $xx = $rx
            for ($k = 0; $k -lt $row.Count; $k++) { $ww = if ($chh -gt 0) { $areas[$k] / $chh } else { 0.0 }; $rects[$row[$k]] = @($xx, $ry, $ww, $chh); $xx += $ww }
            $ry += $chh; $rh -= $chh
        }
    }
    return ,$rects
}

# v5.0 Stage C: workspace (dividers, watchlist groups, settings search)
function Get-DragPct {
    # Divider dragged to Pos inside a span starting at Start with Length -> % (clamped)
    param([double]$Pos, [double]$Start, [double]$Length, [double]$Min = 20, [double]$Max = 80)
    if ($Length -le 0) { return [math]::Round(($Min + $Max) / 2) }
    $p = ($Pos - $Start) / $Length * 100.0
    return [math]::Round([math]::Max($Min, [math]::Min($Max, $p)))
}

function Get-WatchGroupSymbols {
    # Watchlist (in its order) limited to a group; "" = all
    param([string[]]$Watchlist, $Groups, [string]$Group = "")
    $wl = @(@($Watchlist) | Where-Object { $_ } | ForEach-Object { ([string]$_).ToUpperInvariant() })
    if (-not $Group) { return $wl }
    $g = @(@($Groups) | Where-Object { $null -ne $_ -and [string]$_.Name -eq $Group })
    if ($g.Count -eq 0) { return $wl }
    $set = New-Object System.Collections.Generic.HashSet[string]
    foreach ($s in @($g[0].Symbols)) { if ($s) { [void]$set.Add(([string]$s).ToUpperInvariant()) } }
    return @($wl | Where-Object { $set.Contains($_) })
}

function ConvertTo-FlatWatchGroups {
    # v8.0: before 8.0 the group list could be saved as a list inside a list
    # (and the next change then merged the groups). Returns a flat, clean list.
    param($Groups)
    $out = @()
    $stack = New-Object System.Collections.Generic.Stack[object]
    $stack.Push($Groups)
    while ($stack.Count -gt 0) {
        $g = $stack.Pop()
        if ($null -eq $g) { continue }
        if ($g -is [System.Array]) { for ($i = $g.Count - 1; $i -ge 0; $i--) { $stack.Push($g[$i]) }; continue }
        if ($g.Name) { $out += [PSCustomObject]@{ Name = [string]$g.Name; Symbols = @(@($g.Symbols) | Where-Object { $_ } | ForEach-Object { ([string]$_).ToUpperInvariant() }) } }
    }
    return ,$out
}

function Set-WatchGroupMember {
    # Adds (In = $true) or removes a ticker in a group; a new name creates the
    # group. Returns the new group list (name order kept, empty groups stay).
    param($Groups, [string]$Group, [string]$Symbol, [bool]$In = $true)
    $out = @()
    $found = $false
    $s = ([string]$Symbol).Trim().ToUpperInvariant()
    foreach ($g in @($Groups)) {
        if ($null -eq $g -or -not $g.Name) { continue }
        $syms = @(@($g.Symbols) | Where-Object { $_ } | ForEach-Object { ([string]$_).ToUpperInvariant() })
        if ([string]$g.Name -eq $Group) {
            $found = $true
            $syms = @($syms | Where-Object { $_ -ne $s })
            if ($In -and $s) { $syms += $s }
        }
        $out += [PSCustomObject]@{ Name = [string]$g.Name; Symbols = @($syms) }
    }
    if (-not $found -and $Group -and $In) { $out += [PSCustomObject]@{ Name = $Group; Symbols = @($(if ($s) { $s })) } }
    return ,$out
}

function ConvertTo-SearchKey {
    # lower case, umlauts and ß folded, so "uber" finds "Über"
    param([string]$Text)
    $t = ([string]$Text).ToLowerInvariant()
    return ($t -replace 'ä', 'a' -replace 'ö', 'o' -replace 'ü', 'u' -replace 'ß', 'ss')
}

function Test-SettingMatch {
    # Settings search: every word of the query must appear in the text
    param([string]$Text, [string]$Query)
    $q = (ConvertTo-SearchKey $Query).Trim()
    if (-not $q) { return $false }
    $t = ConvertTo-SearchKey $Text
    foreach ($w in ($q -split '\s+')) { if ($w -and -not $t.Contains($w)) { return $false } }
    return $true
}

# v5.2: design - style (Refined / Fresh), row density, ticker bar speed,
# Windows accent colour
function Get-UiSpec {
    param([string]$Style = "Fresh", [string]$Density = "Normal")
    # v16.6: only Fresh is left; "Refined" (old saved value) is still understood here for the tests of old data
    $fresh = ($Style -ne "Refined")
    $row = switch ($Density) { "Compact" { 21 } "Comfortable" { 30 } default { 25 } }
    if ($fresh) { $row += 2 }
    return [PSCustomObject]@{
        Style      = $(if ($fresh) { "Fresh" } else { "Refined" })
        Fresh      = $fresh
        BtnRadius  = $(if ($fresh) { 8 } else { 4 })
        CardRadius = $(if ($fresh) { 10 } else { 0 })
        Gap        = $(if ($fresh) { 12 } else { 8 })
        RowH       = $row
        HeaderH    = $(if ($fresh) { 30 } else { 26 })
        FillAlpha  = $(if ($fresh) { 95 } else { 64 })
        LineWidth  = $(if ($fresh) { 2.2 } else { 1.9 })
        CellPad    = $(if ($fresh) { 4 } else { 2 })
    }
}

function Get-UiStyles { return @("Fresh") }   # v16.6: the second style "Refined" was removed

# V7.0: design tokens - scales, accent states, contrast
function Get-DesignScale {
    # One scale for the whole widget (before DPI scaling). Everything is a multiple of 4.
    return [PSCustomObject]@{
        Space  = [PSCustomObject]@{ XS = 4; S = 8; M = 12; L = 16; XL = 24 }
        Radius = [PSCustomObject]@{ S = 4; M = 8; L = 12 }
        # 20.2: font steps of the shared UI rules (points). Caption = hints, Body = everything, Large = text boxes to read,
        # Title = dialog and section titles, Heading = big inputs, Display / Hero = key numbers on dashboards
        Font   = [PSCustomObject]@{ Caption = 7.5; Body = 8.5; BodyStrong = 8.5; Large = 10.0; Title = 11.0; Heading = 14.0; Display = 19.0; Hero = 24.0 }
        Motion = [PSCustomObject]@{ Fast = 80; Normal = 120; Slow = 150 }   # milliseconds, at most 150
    }
}

function Get-UiRules {
    # 20.2 (stage 8): the shared rules for every window, before DPI scaling (multiply with S).
    # Sizes are on the 4 px grid; docs\UI-Regeln.md explains them.
    $sc = Get-DesignScale
    return [PSCustomObject]@{
        Margin   = 12    # distance from a window or page edge
        Gap      = 8     # between controls in a row
        XsGap    = 4     # between the parts of one segmented switch
        RowStep  = 32    # one form row: input 24 + gap 8
        Section  = 16    # between groups
        ButtonH  = 28
        InputH   = 24
        LabelH   = 20
        CheckH   = 24
        BannerH  = 28
        StatusH  = 20
        LabelW   = 128   # label in front of an input
        FieldW   = 152   # input of a form row
        ButtonW  = 96    # OK / Cancel
        WideW    = 160   # button with a longer text
        TabW     = 128   # page tab
        SegmentW = 64    # one part of a segmented switch (Tag / Woche / Monat)
        Font     = $sc.Font
    }
}

function Get-UiButtonRoleTokens {
    # 20.2: colour tokens (Get-TokenMap names) of a button role. Bg, Fg, Border.
    # Primary = the one main action, Secondary = everything else, Tab / Segment = page tabs and switches.
    param([string]$Role = "Secondary")
    switch ($Role) {
        "Primary"       { return [PSCustomObject]@{ Bg = "accent"; Fg = "accent.text"; Border = "accent" } }
        "TabActive"     { return [PSCustomObject]@{ Bg = "accent"; Fg = "accent.text"; Border = "accent" } }
        "SegmentActive" { return [PSCustomObject]@{ Bg = "accent.subtle"; Fg = "text.primary"; Border = "accent" } }
        "Tab"           { return [PSCustomObject]@{ Bg = "surface.card"; Fg = "text.primary"; Border = "border.strong" } }
        "Segment"       { return [PSCustomObject]@{ Bg = "surface.card"; Fg = "text.muted"; Border = "border.strong" } }
        default         { return [PSCustomObject]@{ Bg = "surface.raised"; Fg = "text.primary"; Border = "border.strong" } }
    }
}

function Get-ReadableTextRgb {
    # 20.2: black or white text, whichever has more contrast on the given background
    param([int[]]$Rgb)
    $white = @(255, 255, 255); $black = @(0, 0, 0)
    if ((Get-ContrastRatio -A $Rgb -B $white) -ge (Get-ContrastRatio -A $Rgb -B $black)) { return $white }
    return $black
}

function Get-UiRowPositions {
    # 20.2: left edges of controls placed in one row, from X, with the rule gap between them
    param([int]$X = 0, [int[]]$Widths = @(), [int]$Gap = 8)
    $out = @(); $cur = $X
    foreach ($w in $Widths) { $out += $cur; $cur += $w + $Gap }
    return ,$out
}

function ConvertTo-GridPx {
    # Rounds a size to the 4 px grid; after DPI scaling the grid step is 4 * Scale
    param([double]$Value, [double]$Scale = 1.0)
    $step = 4.0 * $Scale
    if ($step -le 0) { return [int][math]::Round($Value) }
    $n = [math]::Round($Value / $step, [System.MidpointRounding]::AwayFromZero)
    return [int][math]::Round($n * $step)
}

function Get-RelativeLuminance {
    # WCAG relative luminance of an sRGB colour (R, G, B = 0..255)
    param([int[]]$Rgb)
    $lin = @()
    foreach ($v in @($Rgb[0], $Rgb[1], $Rgb[2])) {
        $s = $v / 255.0
        if ($s -le 0.03928) { $lin += ($s / 12.92) } else { $lin += [math]::Pow((($s + 0.055) / 1.055), 2.4) }
    }
    return (0.2126 * $lin[0] + 0.7152 * $lin[1] + 0.0722 * $lin[2])
}

function Get-ContrastRatio {
    # WCAG contrast ratio, 1 .. 21
    param([int[]]$A, [int[]]$B)
    $la = Get-RelativeLuminance -Rgb $A
    $lb = Get-RelativeLuminance -Rgb $B
    $hi = [math]::Max($la, $lb)
    $lo = [math]::Min($la, $lb)
    return (($hi + 0.05) / ($lo + 0.05))
}

function Get-MixRgb {
    # T = share of A (0..1)
    param([int[]]$A, [int[]]$B, [double]$T)
    return @(
        [int]($B[0] + ($A[0] - $B[0]) * $T),
        [int]($B[1] + ($A[1] - $B[1]) * $T),
        [int]($B[2] + ($A[2] - $B[2]) * $T)
    )
}

function Get-AccentStates {
    # Hover / pressed / subtle-background colours and the text colour on top of
    # the accent, all derived from the base accent, so any Windows accent works.
    param([int[]]$Rgb, [int[]]$Surface = @(24, 24, 27), [bool]$DarkSurface = $true)
    $white = @(255, 255, 255)
    $black = @(0, 0, 0)
    if ($DarkSurface) {
        $hover   = Get-MixRgb -A $white -B $Rgb -T 0.15
        $pressed = Get-MixRgb -A $black -B $Rgb -T 0.20
    }
    else {
        $hover   = Get-MixRgb -A $black -B $Rgb -T 0.12
        $pressed = Get-MixRgb -A $black -B $Rgb -T 0.25
    }
    $subtle = Get-MixRgb -A $Rgb -B $Surface -T 0.18
    $onAccent = $black
    if ((Get-ContrastRatio -A $Rgb -B $white) -ge (Get-ContrastRatio -A $Rgb -B $black)) { $onAccent = $white }
    return [PSCustomObject]@{ Hover = $hover; Pressed = $pressed; Subtle = $subtle; OnAccent = $onAccent }
}

function Get-PollNote {
    # v7.3: why data is refreshed less often than selected ("" = normal polling)
    param([bool]$AllClosed, [int]$ClosedMinutes, [int]$RefreshSec, $BackoffUntil = $null, [DateTime]$Now = (Get-Date))
    if ($null -ne $BackoffUntil -and [DateTime]$BackoffUntil -gt $Now) { return ("Yahoo-Pause bis {0:HH:mm}" -f [DateTime]$BackoffUntil) }
    if ($AllClosed -and $ClosedMinutes -gt 0 -and ($ClosedMinutes * 60) -gt $RefreshSec) { return "Märkte zu - Abfrage alle $ClosedMinutes min" }
    return ""
}

function Get-ShortMarketText {
    # v7.3: shorter market status for narrow windows
    param([string]$Text)
    return (([string]$Text) -replace ' - (öffnet in|zu in|Handel in|Ende in|opens in|closes in|trading in|ends in) ', ' · ' -replace ' - (öffnet|opens) ', ' · ')
}

function Get-WatchPanelWidths {
    # v7.5: watchlist view widths in design pixels. Alarm column 252..420; a 260 px detail
    # panel only when the list keeps at least 560 px next to it.
    param([int]$ViewW, [bool]$WantDetail = $true)
    $alarm = [int][math]::Floor($ViewW * 0.28)
    $alarm = [math]::Max(252, [math]::Min(420, $alarm))
    $alarm = [math]::Max(252, [math]::Min($alarm, $ViewW - 504))   # list: at least 480
    $can = (($ViewW - $alarm - 260 - 32) -ge 640)
    $detail = if ($can -and $WantDetail) { 260 } else { 0 }
    $grid = $ViewW - $alarm - 24 - $(if ($detail -gt 0) { $detail + 8 } else { 0 })
    return [PSCustomObject]@{ Grid = [int]$grid; Detail = [int]$detail; Alarm = [int]$alarm; CanDetail = [bool]$can }
}

function Get-TickerDetailLines {
    # v7.5: text lines for the watchlist detail panel (prices in the quote currency)
    param([string]$Symbol, $Quote = $null, $Position = $null, [string]$Note = "", [bool]$Privacy = $false)
    $dots = [string][char]0x2022 * 3
    $out = @($Symbol)
    if ($null -eq $Quote) { $out += "Noch keine Kursdaten." }
    else {
        $cur = [string]$Quote.Currency
        if ($Quote.LongName -and [string]$Quote.LongName -ne $Symbol) { $out += [string]$Quote.LongName }
        $out += ""
        $out += ("Kurs      {0:N2} {1}" -f [double]$Quote.Price, $cur)
        $out += ("Tag       {0:+0.00;-0.00;0.00} %" -f [double]$Quote.ChangePct)
        if ([double]$Quote.PrevClose -gt 0) { $out += ("Vortag    {0:N2}" -f [double]$Quote.PrevClose) }
        if ([double]$Quote.ExtPrice -gt 0) { $out += ("Ext       {0:N2} ({1:+0.00;-0.00;0.00} %)" -f [double]$Quote.ExtPrice, [double]$Quote.ExtPct) }
        if ([double]$Quote.High52 -gt 0 -and [double]$Quote.Low52 -gt 0) {
            $out += ("52W Hoch  {0:N2} ({1:+0.0;-0.0;0.0} %)" -f [double]$Quote.High52, (([double]$Quote.Price - [double]$Quote.High52) / [double]$Quote.High52 * 100.0))
            $out += ("52W Tief  {0:N2}" -f [double]$Quote.Low52)
        }
        if ($null -ne $Quote.Rsi14 -and -not [double]::IsNaN([double]$Quote.Rsi14)) { $out += ("RSI 1h    {0:N1}" -f [double]$Quote.Rsi14) }
    }
    if ($null -ne $Position -and [double]$Position.Shares -gt 0) {
        $out += ""
        $out += "Position"
        $out += ("Stück     {0}" -f $(if ($Privacy) { $dots } else { "{0:N2}" -f [double]$Position.Shares }))
        $out += ("EK        {0:N2} {1}" -f [double]$Position.AvgPrice, [string]$Position.Currency)
    }
    if ($Note.Trim()) { $out += ""; $out += "Notiz"; $out += $Note.Trim() }
    return $out
}

function Get-StatusBarParts {
    # V7.0: the pieces of the status bar at the bottom of the window
    param([double]$AgeSec = [double]::NaN, [string]$Stand = "", [string]$Market = "", [bool]$Privacy = $false, [int]$ReqPerMin = -1, [string]$PollNote = "")
    $parts = @()
    if ($Stand) {
        $a = ""
        if (-not [double]::IsNaN($AgeSec)) {
            if ($AgeSec -lt 90) { $a = " (vor {0:N0} s)" -f $AgeSec } else { $a = " (vor {0:N0} min)" -f [math]::Floor($AgeSec / 60) }
        }
        $parts += ("Stand " + $Stand + $a)
    }
    else { $parts += "Noch keine Daten" }
    if ($Market) { $parts += $Market }
    if ($PollNote) { $parts += $PollNote }
    if ($ReqPerMin -ge 0) { $parts += ("{0} Abfragen/min" -f $ReqPerMin) }
    if ($Privacy) { $parts += "Privat-Modus" }
    return $parts
}

function Get-ChipLayout {
    # V7.0: how many chips fit into one row; the rest goes behind a "more" chip.
    # Returns Shown (number of chips), Overflow ($true = a "more" chip is needed) and X (left edge of each shown chip).
    param([int[]]$Widths, [int]$Available, [int]$Gap = 6, [int]$AddWidth = 26, [int]$MoreWidth = 34)
    $n = @($Widths).Count
    $total = 0
    foreach ($w in @($Widths)) { $total += ([int]$w + $Gap) }
    $x = @()
    if ($n -eq 0) { return [PSCustomObject]@{ Shown = 0; Overflow = $false; X = @() } }
    if (($total + $AddWidth) -le $Available) {
        $pos = 0
        foreach ($w in @($Widths)) { $x += $pos; $pos += ([int]$w + $Gap) }
        return [PSCustomObject]@{ Shown = $n; Overflow = $false; X = $x }
    }
    $cap = $Available - ($MoreWidth + $Gap + $AddWidth + $Gap)
    $pos = 0
    $shown = 0
    foreach ($w in @($Widths)) {
        if ($shown -gt 0 -and ($pos + [int]$w) -gt $cap) { break }
        $x += $pos
        $pos += ([int]$w + $Gap)
        $shown++
    }
    return [PSCustomObject]@{ Shown = $shown; Overflow = ($shown -lt $n); X = $x }
}

function Get-AnalysisKpiTiles {
    # V7.0: the key figures at the top of the Analyse "Wertentwicklung" page.
    # Kind = up / down / flat decides the colour (green / red only for gains / losses).
    param([double]$Value, [double]$Invested, [double]$Dividends, [double]$Xirr, [string]$Base = "EUR", [double]$WindowResult = [double]::NaN, [string]$RangeLabel = "", [string]$XirrNote = "")
    $res = $Value + $Dividends - $Invested
    $kindOf = { param([double]$x) if ([double]::IsNaN($x) -or [math]::Abs($x) -lt 0.005) { return "flat" } elseif ($x -gt 0) { return "up" } else { return "down" } }
    $pct = [double]::NaN
    if ($Invested -gt 0) { $pct = $res / $Invested * 100.0 }
    $tiles = @()
    $tiles += [PSCustomObject]@{ Id = "Value"; Label = "Depotwert"; Text = ("{0:N0} {1}" -f $Value, $Base); Sub = ("Investiert {0:N0}" -f $Invested); Kind = "flat" }
    $tiles += [PSCustomObject]@{ Id = "Result"; Label = "Ergebnis"; Text = ("{0:+#,##0;-#,##0;0} {1}" -f $res, $Base); Sub = $(if ([double]::IsNaN($pct)) { "" } else { "{0:+0.0;-0.0;0.0} % auf Einsatz" -f $pct }); Kind = (& $kindOf $res) }
    $tiles += [PSCustomObject]@{ Id = "Xirr"; Label = "Rendite p.a."; Text = $(if ([double]::IsNaN($Xirr)) { "-" } else { "{0:+0.0;-0.0;0.0} %" -f ($Xirr * 100.0) }); Sub = $(if ($XirrNote) { $XirrNote } else { "XIRR" }); Kind = (& $kindOf $Xirr) }
    $tiles += [PSCustomObject]@{ Id = "Div"; Label = "Dividenden"; Text = ("{0:N0} {1}" -f $Dividends, $Base); Sub = "bisher erhalten"; Kind = "flat" }
    if (-not [double]::IsNaN($WindowResult)) {
        $tiles += [PSCustomObject]@{ Id = "Window"; Label = $(if ($RangeLabel) { "Im Zeitraum ($RangeLabel)" } else { "Im Zeitraum" }); Text = ("{0:+#,##0;-#,##0;0} {1}" -f $WindowResult, $Base); Sub = ""; Kind = (& $kindOf $WindowResult) }
    }
    return $tiles
}

# ---- more analysis tiles (v11.0) ---------------------------------------------
function Get-AnalysisExtraTiles {
    # further key figures; NaN / empty values show "-" so the tiles keep their place.
    # BestWorst: @{ Ticker; Pct } of the held positions. BenchDiff in points p.a.
    param([string]$Base = "EUR", [double]$Unreal = [double]::NaN, [double]$Realized = [double]::NaN,
          [double]$DividendsYear = [double]::NaN, [int]$Year = 0, [double]$Fees = [double]::NaN,
          [double]$Vol = [double]::NaN, [double]$MaxDrawdown = [double]::NaN, [double]$Sharpe = [double]::NaN,
          [double]$BenchDiff = [double]::NaN, $Positions = @(), [string]$RangeLabel = "")
    $kindOf = { param([double]$x) if ([double]::IsNaN($x) -or [math]::Abs($x) -lt 0.005) { return "flat" } elseif ($x -gt 0) { return "up" } else { return "down" } }
    $num = { param([double]$x, [string]$f, [string]$tail = "") if ([double]::IsNaN($x)) { "-" } else { ($f -f $x) + $tail } }
    $span = if ($RangeLabel) { "Zeitraum: $RangeLabel" } else { "" }
    $tile = { param($id, $label, $text, $sub, $kind) [PSCustomObject]@{ Id = $id; Label = $label; Text = $text; Sub = $sub; Kind = $kind } }
    $held = @(@($Positions) | Where-Object { $null -ne $_ -and -not [double]::IsNaN([double]$_.Pct) } | Sort-Object { [double]$_.Pct })
    $out = @()
    $out += & $tile "Unreal" "Buchgewinn" (& $num $Unreal "{0:+#,##0;-#,##0;0}" " $Base") "offene Positionen" (& $kindOf $Unreal)
    $out += & $tile "Real" "Realisiert" (& $num $Realized "{0:+#,##0;-#,##0;0}" " $Base") "aus Verkäufen" (& $kindOf $Realized)
    $out += & $tile "DivYear" $(if ($Year -gt 0) { "Dividenden $Year" } else { "Dividenden im Jahr" }) (& $num $DividendsYear "{0:N0}" " $Base") "seit 1. Januar" "flat"
    $out += & $tile "Fees" "Gebühren" (& $num $Fees "{0:N0}" " $Base") "Orders und Konto, gesamt" "flat"
    $out += & $tile "Vola" "Schwankung p.a." (& $num $Vol "{0:0.0}" " %") $span "flat"
    $out += & $tile "Drawdown" "Größter Rückgang" (& $num $MaxDrawdown "{0:0.0}" " %") $span $(if (-not [double]::IsNaN($MaxDrawdown) -and $MaxDrawdown -lt -0.05) { "down" } else { "flat" })
    $out += & $tile "Sharpe" "Sharpe" (& $num $Sharpe "{0:0.00}") $span "flat"
    $out += & $tile "Bench" "Gegen Benchmark" (& $num $BenchDiff "{0:+0.0;-0.0;0.0}" " Pkt.") "Rendite p.a." (& $kindOf $BenchDiff)
    foreach ($pair in @(@("Best", "Beste Position", -1), @("Worst", "Schwächste Position", 0))) {
        if ($held.Count -eq 0) { $out += & $tile $pair[0] $pair[1] "-" "" "flat"; continue }
        $p = $held[$pair[2]]
        $out += & $tile $pair[0] $pair[1] ("{0}  {1:+0.0;-0.0;0.0} %" -f $p.Ticker, [double]$p.Pct) "Gesamtergebnis" (& $kindOf ([double]$p.Pct))
    }
    return $out
}

function Protect-KpiTiles {
    # privacy mode: money tiles show dots, percentages and ratios stay
    param($Tiles, [bool]$On = $false)
    if (-not $On) { return $Tiles }
    return @(foreach ($t in @($Tiles)) {
        if ([string]$t.Id -notin @("Value", "Result", "Div", "Window", "Unreal", "Real", "DivYear", "Fees")) { $t; continue }
        $sub = [string]$t.Sub
        if ([string]$t.Id -eq "Value") { $sub = "Investiert " + (Protect-Amount "0" $true) }
        [PSCustomObject]@{ Id = $t.Id; Label = $t.Label; Text = (Protect-Amount ([string]$t.Text) $true); Sub = $sub; Kind = $t.Kind }
    })
}

function ConvertTo-EnglishStatus {
    # texts that are put together at run time (status lines, tiles) -> English
    param([string]$Text)
    if (-not $Text) { return $Text }
    $t = $Text
    foreach ($r in @(
        @('Teilweise veraltete Daten \((\d+) Fehler\)', 'Some data is out of date ($1 errors)'),
        @('Offline / API nicht erreichbar', 'Offline / API not reachable'), @('Rate-Limit: Pause bis', 'Rate limit: paused until'),
        @('Gebuchte Positionen, Basiswährung', 'Booked positions, base currency'),
        @('^Stand (?=\d)', 'As of '),
        @('\(vor (\S+) (s|min)\)', '($1 $2 ago)'),
        @('Märkte zu - Abfrage alle (\d+) min', 'Markets closed - polling every $1 min'),
        @('(\d+) Abfragen/min', '$1 requests/min'),
        @('Yahoo-Pause bis', 'Yahoo pause until'), @('Noch keine Daten', 'No data yet'), @('Privat-Modus', 'Privacy mode'),
        @('Handel 24/7', 'Trading 24/7'), @('Offen - zu in', 'Open - closes in'), @('Handel in', 'trading in'), @('Ende in', 'ends in'),
        @('öffnet in', 'opens in'), @('öffnet', 'opens'), @('Feiertag', 'Holiday'), @('^Offen$', 'Open'), @('(^|\u25CF )Zu(?=$| )', '$1Closed'),
        @('^je Stück ', 'per share '), @(' Stück$', ' shares'), @(' auf Einstand$', ' on cost'), @(' auf alle Käufe$', ' on all buys'),
        @('^ab 30 Tagen$', 'from 30 days'), @('^12 Monate ', '12 months '), @('^letzte 12 Monate$', 'last 12 months'), @('^nach Wert$', 'by value'),
        @('^Investiert ', 'Invested '), @('% auf Einsatz', '% on invested'), @('^Dividenden (\d{4})$', 'Dividends $1'),
        @('^Im Zeitraum', 'In period'), @('\(gesamt\)', '(all)'), @('\((\d) Jahre\)', '($1 years)'), @('\(1 Jahr\)', '(1 year)'), @('\((\d+) Monate\)', '($1 months)'),
        @('^Zeitraum: gesamt', 'Period: all'), @('^Zeitraum: 1 Jahr', 'Period: 1 year'), @('^Zeitraum: (\d) Jahre', 'Period: $1 years'), @('^Zeitraum: (\d+) Monate', 'Period: $1 months'),
        @('^bisher erhalten$', 'received so far'), @('^seit 1\. Januar$', 'since 1 January'), @('^offene Positionen$', 'open positions'),
        @('^aus Verkäufen$', 'from sales'), @('^Orders und Konto, gesamt$', 'orders and account, all'), @('^Gesamtergebnis$', 'total result'),
        @('^Rendite p\.a\.$', 'Return p.a.'), @(' Pkt\.$', ' pts'),
        @('gleiche Käufe/Verkäufe wären (.+?) wert', 'the same buys / sales would be worth $1'),
        @('-> Depot (\S+) Prozentpunkte p\.a\. besser', '-> portfolio $1 points p.a. better'),
        @('-> Depot (\S+) Prozentpunkte p\.a\. schlechter', '-> portfolio $1 points p.a. worse'),
        @('Stand der Werte: Tagesschlusskurse und Wechselkurs-Verlauf bis (\S+?)\. Das Hauptfenster rechnet mit aktuellen Kursen und kann abweichen\.', 'Values as of $1: daily closes and exchange rate history. The main window uses current prices and may differ.'),
        @('Akt\. Wert:', 'Value now:'), @('Aktueller Marktkurs:', 'Market price:'), @('G/V:', 'P/L:')
    )) { $t = $t -creplace $r[0], $r[1] }
    return $t
}

function Get-TileGrid {
    # places Count tiles in as few rows as possible (at most PerRowMax each)
    # -> @{ Rows; Height; Rects = @{ X; Y; W; H } }
    param([int]$Count, [int]$Width, [int]$RowHeight, [int]$Gap, [int]$PerRowMax = 6)
    if ($Count -le 0 -or $Width -le 0) { return [PSCustomObject]@{ Rows = 1; Height = $RowHeight; Rects = @() } }
    $rows = [int][math]::Ceiling($Count / [double]$PerRowMax)
    $per = [int][math]::Ceiling($Count / [double]$rows)
    $w = [int][math]::Floor(($Width - ($per - 1) * $Gap) / [double]$per)
    $rects = @(for ($i = 0; $i -lt $Count; $i++) {
        $r = [int][math]::Floor($i / [double]$per); $c = $i - $r * $per
        [PSCustomObject]@{ X = $c * ($w + $Gap); Y = $r * ($RowHeight + $Gap); W = $w; H = $RowHeight }
    })
    return [PSCustomObject]@{ Rows = $rows; Height = $rows * $RowHeight + ($rows - 1) * $Gap; Rects = $rects }
}

function Get-DonutSlices {
    # V7.1: slices of the allocation donut. Small shares are merged into "Rest".
    # Start / Sweep in degrees, clockwise from 12 o'clock (GDI+ angle = Start - 90).
    param($Items, [double]$MinPct = 3.0, [int]$MaxSlices = 8)
    $list = @($Items | Where-Object { $null -ne $_ -and [double]$_.Value -gt 0 } | Sort-Object { [double]$_.Value } -Descending)
    $total = 0.0
    foreach ($i in $list) { $total += [double]$i.Value }
    if ($list.Count -eq 0 -or $total -le 0) { return @() }
    $keep = @(); $rest = 0.0
    foreach ($i in $list) {
        $pct = [double]$i.Value / $total * 100.0
        $full = ($list.Count -gt $MaxSlices -and $keep.Count -ge ($MaxSlices - 1))
        if ($pct -lt $MinPct -or $full) { $rest += [double]$i.Value } else { $keep += [PSCustomObject]@{ Name = [string]$i.Name; Value = [double]$i.Value } }
    }
    if ($rest -gt 0) { $keep += [PSCustomObject]@{ Name = "Rest"; Value = $rest } }
    $out = @(); $angle = 0.0
    foreach ($k in $keep) {
        $sw = $k.Value / $total * 360.0
        $out += [PSCustomObject]@{ Name = $k.Name; Value = $k.Value; Pct = ($k.Value / $total * 100.0); Start = $angle; Sweep = $sw }
        $angle += $sw
    }
    return $out
}

function Get-DotPlotLayout {
    # V7.1: position of one value among peer values on a 0..1 axis (dot plot). Rank 1 = lowest.
    param([double]$Value, [double[]]$Peers)
    $ps = @($Peers | Where-Object { -not [double]::IsNaN($_) })
    $all = $ps + @($Value)
    $min = ($all | Measure-Object -Minimum).Minimum
    $max = ($all | Measure-Object -Maximum).Maximum
    $span = $max - $min
    $pos = { param([double]$x) if ($span -le 0) { return 0.5 } else { return ($x - $min) / $span } }
    $sorted = @($all | Sort-Object)
    $n = $sorted.Count
    if ($n % 2 -eq 1) { $median = $sorted[[int](($n - 1) / 2)] } else { $median = ($sorted[$n / 2 - 1] + $sorted[$n / 2]) / 2.0 }
    $rank = 1
    foreach ($p in $ps) { if ($p -lt $Value) { $rank++ } }
    return [PSCustomObject]@{ Min = $min; Max = $max; Pos = (& $pos $Value); PeerPos = @($ps | ForEach-Object { & $pos $_ }); Median = $median; MedianPos = (& $pos $median); Rank = $rank; Count = $n }
}

function Get-ValuationBand {
    # V7.1: fair-value band from the history of one multiple (e.g. P/E) and the current earnings per share.
    # Low / Mid / High = 20th / 50th / 80th percentile of the multiple * EPS. State compares the price with the band.
    param([double[]]$Multiples, [double]$Eps, [double]$Price)
    $m = @($Multiples | Where-Object { -not [double]::IsNaN($_) -and $_ -gt 0 } | Sort-Object)
    if ($m.Count -lt 5 -or $Eps -le 0) { return $null }
    $pct = { param([double]$q) $idx = ($m.Count - 1) * $q; $lo = [math]::Floor($idx); $hi = [math]::Ceiling($idx); return $m[[int]$lo] + ($m[[int]$hi] - $m[[int]$lo]) * ($idx - $lo) }
    $low = (& $pct 0.2) * $Eps; $mid = (& $pct 0.5) * $Eps; $high = (& $pct 0.8) * $Eps
    $state = "fair"
    if ($Price -lt $low) { $state = "cheap" } elseif ($Price -gt $high) { $state = "expensive" }
    return [PSCustomObject]@{ Low = $low; Mid = $mid; High = $high; State = $state }
}

function Get-PaneLayout {
    # V7.1: heights of the chart (main) and the indicator panes below it. Divider = share of the main chart
    # (clamped); the panes share the rest equally, each at least MinPane px.
    param([int]$Total, [int]$PaneCount, [double]$Divider = 0.7, [int]$MinPane = 48)
    if ($PaneCount -le 0) { return [PSCustomObject]@{ Main = $Total; Pane = 0; Count = 0; DividerY = $Total } }
    $d = [math]::Min(0.85, [math]::Max(0.35, $Divider))
    $main = [int][math]::Round($Total * $d)
    $pane = [int][math]::Floor(($Total - $main) / $PaneCount)
    if ($pane -lt $MinPane) { $pane = $MinPane; $main = [math]::Max(0, $Total - $pane * $PaneCount) }
    return [PSCustomObject]@{ Main = $main; Pane = $pane; Count = $PaneCount; DividerY = $main }
}

function Get-SegmentLayout {
    # V7.1: widths of the segments of a segmented control, proportional to the text, summing to Width.
    param([string[]]$Labels, [int]$Width, [int]$Pad = 16, [int]$CharPx = 7)
    $n = @($Labels).Count
    if ($n -eq 0) { return @() }
    $raw = @($Labels | ForEach-Object { $_.Length * $CharPx + 2 * $Pad })
    $sum = ($raw | Measure-Object -Sum).Sum
    $out = @(); $used = 0
    for ($i = 0; $i -lt $n; $i++) {
        if ($i -eq $n - 1) { $w = $Width - $used } else { $w = [int][math]::Floor($raw[$i] / $sum * $Width) }
        $out += [PSCustomObject]@{ X = $used; W = $w }
        $used += $w
    }
    return $out
}

function Get-RollValues {
    # V7.1: intermediate values of a number roll-over (ease-out); the last value is exactly To
    param([double]$From, [double]$To, [int]$Steps = 6)
    if ($Steps -lt 1) { return @($To) }
    $out = @()
    for ($i = 1; $i -le $Steps; $i++) {
        $t = $i / [double]$Steps
        $e = 1.0 - [math]::Pow(1.0 - $t, 3)
        $out += ($From + ($To - $From) * $e)
    }
    $out[$out.Count - 1] = $To
    return $out
}

function Get-TokenMap {
    # Token name -> key of the palette ($script:Pal). Drawing code asks for tokens only.
    return [ordered]@{
        "surface.window"  = "BodyBg"
        "surface.header"  = "HeaderBg"
        "surface.panel"   = "PanelBg"
        "surface.card"    = "Card"
        "surface.raised"  = "Input"
        "surface.hover"   = "Hover"
        "border.subtle"   = "Grid"
        "border.strong"   = "Border"
        "text.primary"    = "Text"
        "text.muted"      = "Muted"
        "text.disabled"   = "Disabled"
        "accent"          = "Accent"
        "accent.hover"    = "AccentHover"
        "accent.pressed"  = "AccentPressed"
        "accent.subtle"   = "AccentSubtle"
        "accent.text"     = "OnAccent"
        "warning"         = "Warn"
        "busy"            = "Busy"
        "mark"            = "Mark"
        "series.violet"   = "Violet"
        "series.pink"     = "Pink"
        "series.cyan"     = "Cyan"
        "series.lime"     = "Lime"
        "series.blue"     = "Blue"
        "series.neutral"  = "Neutral"
    }
}

function Get-RowDensities { return @("Compact", "Normal", "Comfortable") }

function Get-TapeSpeeds { return @("Slow", "Normal", "Fast") }

function Get-TapeStep {
    # pixels per 30 ms tick (before DPI scaling)
    param([string]$Speed)
    switch ($Speed) { "Slow" { return 0.5 } "Fast" { return 2.0 } default { return 1.0 } }
}

function ConvertFrom-AbgrDword {
    # HKCU\Software\Microsoft\Windows\DWM\AccentColor is 0xAABBGGRR; the
    # registry hands it to PowerShell as a (possibly negative) Int32
    param([long]$Value)
    $v = $Value -band 0xFFFFFFFFL
    return @([int]($v -band 0xFF), [int](($v -shr 8) -band 0xFF), [int](($v -shr 16) -band 0xFF))
}

function ConvertTo-StoredFund {
    # v5.1: fundamentals as plain numbers (NaN -> null, so the JSON stays valid)
    param($F)
    if ($null -eq $F) { return $null }
    $o = [ordered]@{}
    # (loop variable must not be $f: PowerShell names are case-insensitive)
    foreach ($fd in (Get-FundamentalFields)) {
        $pp = $F.PSObject.Properties[$fd[0]]
        $x = [double]::NaN
        if ($null -ne $pp -and $null -ne $pp.Value -and [string]$pp.Value -ne "") { try { $x = [double]$pp.Value } catch { } }
        $o[$fd[0]] = if ([double]::IsNaN($x) -or [double]::IsInfinity($x)) { $null } else { $x }
    }
    $o["Currency"] = [string]$F.Currency
    return [PSCustomObject]$o
}

# ---- colour rules ------------------------------------------------------------
function Get-ColorRuleFields {
    return [ordered]@{
        "DayPct"    = "Tagesänderung %"
        "DayAbsPct" = "Tagesänderung % (egal welche Richtung)"
        "Near"      = "Abstand zu Alarm / Zielkurs %"
        "Rsi"       = "RSI (1h)"
        "TotalPct"  = "Gewinn / Verlust zum Einstand %"
        "High52Pct" = "Abstand zum 52W-Hoch %"
    }
}

function New-ColorRule {
    param([string]$Id, [string]$Name, [string]$Field, [string]$Op, [double]$Value, [string]$Color, [bool]$On = $false)
    return [PSCustomObject]@{ Id = $Id; Name = $Name; On = $On; Field = $Field; Op = $Op; Value = $Value; Color = $Color }
}

function Get-DefaultColorRules {
    # ready-made rules, all off until the user switches them on
    return @(
        (New-ColorRule "bigmove" "Große Tagesbewegung" "DayAbsPct" ">=" 3 "#F59E0B")
        (New-ColorRule "near" "Nahe Alarm oder Zielkurs" "Near" "<=" 2 "#A855F7")
        (New-ColorRule "rsihigh" "RSI überkauft" "Rsi" ">=" 70 "#F43F5E")
        (New-ColorRule "rsilow" "RSI überverkauft" "Rsi" "<=" 30 "#10B981")
        (New-ColorRule "gain" "Position im Gewinn" "TotalPct" ">=" 10 "#10B981")
        (New-ColorRule "loss" "Position im Verlust" "TotalPct" "<=" -10 "#F43F5E")
    )
}

function Get-MatchingColorRule {
    # First switched-on rule that matches the facts of one row, else $null.
    # Facts: hashtable field -> number; missing / NaN values never match.
    param($Rules, [hashtable]$Facts)
    foreach ($r in @($Rules)) {
        if ($null -eq $r -or -not [bool]$r.On) { continue }
        $f = [string]$r.Field
        if (-not $Facts.ContainsKey($f) -or $null -eq $Facts[$f]) { continue }
        $v = [double]$Facts[$f]
        if ([double]::IsNaN($v)) { continue }
        $t = [double]$r.Value
        if (([string]$r.Op -eq ">=" -and $v -ge $t) -or ([string]$r.Op -eq "<=" -and $v -le $t)) { return $r }
    }
    return $null
}

# ---- own themes --------------------------------------------------------------
function Get-ThemeColorKeys {
    return [ordered]@{
        HeaderBg = "Kopfzeile"; BodyBg = "Hintergrund"; PanelBg = "Flächen"; Card = "Karten und Listen"; Input = "Eingabefelder"
        Hover = "Maus darüber"; Grid = "Gitterlinien"; Border = "Rahmen"; Text = "Schrift"; Muted = "Schrift gedämpft"; Accent = "Akzent"; Warn = "Hinweis"
    }
}

function ConvertFrom-ThemeData {
    # Theme object (own config or imported file) -> clean @{ Name; Base; Colors }
    # or $null. Unknown keys and broken colours are dropped, not guessed.
    param($Data)
    if ($null -eq $Data) { return $null }
    $name = ([string]$Data.Name).Trim()
    if (-not $name -or $name.Length -gt 30 -or @(Get-ThemeNames) -contains $name) { return $null }
    $base = [string]$Data.Base
    if (@(Get-ThemeNames) -notcontains $base) { $base = "Dark" }
    $colors = [ordered]@{}
    if ($null -ne $Data.Colors) {
        foreach ($k in (Get-ThemeColorKeys).Keys) {
            $p = $Data.Colors.PSObject.Properties[$k]
            $v = if ($null -ne $p) { [string]$p.Value } elseif ($Data.Colors -is [System.Collections.IDictionary]) { [string]$Data.Colors[$k] } else { "" }
            $rgb = ConvertFrom-HexColor $v
            if ($null -ne $rgb) { $colors[$k] = ConvertTo-HexColor $rgb[0] $rgb[1] $rgb[2] }
        }
    }
    return [PSCustomObject]@{ Name = $name; Base = $base; Colors = [PSCustomObject]$colors }
}

# ---- own shortcuts -----------------------------------------------------------
function ConvertTo-ShortcutText {
    # "ctrl + shift+a" -> "Strg+Shift+A"; "" when not allowed.
    # Allowed: optional Strg / Alt / Shift plus A-Z, 0-9 or F1-F12.
    param([string]$Text)
    $parts = @(([string]$Text) -split '\+' | ForEach-Object { $_.Trim().ToUpperInvariant() } | Where-Object { $_ })
    if ($parts.Count -eq 0) { return "" }
    $key = $parts[$parts.Count - 1]
    if ($key -notmatch '^([A-Z]|[0-9]|F([1-9]|1[0-2]))$') { return "" }
    $c = $false; $a = $false; $s = $false
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        switch -regex ($parts[$i]) {
            '^(CTRL|STRG|CONTROL)$' { $c = $true }
            '^ALT$'                 { $a = $true }
            '^(SHIFT|UMSCHALT)$'    { $s = $true }
            default                 { return "" }
        }
    }
    $out = @()
    if ($c) { $out += "Strg" }
    if ($a) { $out += "Alt" }
    if ($s) { $out += "Shift" }
    $out += $key
    $t = $out -join "+"
    # keys the widget or Windows need
    if ($t -in @("Strg+C", "Strg+V", "Strg+X", "Strg+Z", "Strg+Y", "Strg+A", "Strg+K", "Alt+F4", "F10")) { return "" }
    # plain digits switch the time range
    if ($t -match '^[0-9]$') { return "" }
    return $t
}

function Get-KeyShortcutText {
    # the same text form for a pressed key
    param([string]$KeyName, [bool]$Ctrl, [bool]$Alt, [bool]$Shift)
    $k = [string]$KeyName
    if ($k -match '^D([0-9])$') { $k = $Matches[1] }
    if ($k -notmatch '^([A-Z]|[0-9]|F([1-9]|1[0-2]))$') { return "" }
    $p = @()
    if ($Ctrl) { $p += "Strg" }
    if ($Alt) { $p += "Alt" }
    if ($Shift) { $p += "Shift" }
    $p += $k.ToUpperInvariant()
    return ($p -join "+")
}

function Select-OrderedIds {
    # Chosen ids in the chosen order (unknown ones dropped, no doubles);
    # an empty choice means all available in their normal order
    param([string[]]$Available, [string[]]$Chosen, [switch]$EmptyIsNone)
    $out = @()
    foreach ($c in @($Chosen)) { if ($c -and @($Available) -contains $c -and $out -notcontains $c) { $out += $c } }
    if ($out.Count -eq 0 -and -not $EmptyIsNone) { return @($Available) }
    return $out
}

# ---- 9.0: chart tags ---------------------------------------------------------
function Get-FreeTagX {
    # Left edge for a tag so that it does not cover the tags in $Used
    # (@{X;Y;W;H}). Moves left only; never past $MinX.
    param([double]$X, [double]$Y, [double]$Width, [double]$Height, $Used = @(), [double]$MinX = 0, [double]$Gap = 4)
    $x0 = $X
    for ($guard = 0; $guard -lt 50; $guard++) {
        $hit = $null
        foreach ($u in @($Used)) {
            if ($null -eq $u) { continue }
            if ($x0 -lt ($u.X + $u.W) -and ($x0 + $Width) -gt $u.X -and $Y -lt ($u.Y + $u.H) -and ($Y + $Height) -gt $u.Y) { $hit = $u; break }
        }
        if ($null -eq $hit) { return $x0 }
        $next = $hit.X - $Width - $Gap
        if ($next -lt $MinX) { return [math]::Max($MinX, $x0) }
        $x0 = $next
    }
    return $x0
}

function Get-FittedWidths {
    # Widths for a row of buttons: text width + padding when there is room
    # (never stretched further), otherwise all shrink by the same factor.
    param([double[]]$Natural, [double]$Available, [double]$Gap = 4, [double]$Pad = 16)
    if ($null -eq $Natural -or $Natural.Count -eq 0) { return @() }
    $want = @($Natural | ForEach-Object { $_ + $Pad })
    $sum = 0.0; foreach ($w in $want) { $sum += $w }
    $room = $Available - $Gap * ($Natural.Count - 1)
    $f = if ($sum -gt $room -and $sum -gt 0) { [math]::Max(0.0, $room / $sum) } else { 1.0 }
    return @($want | ForEach-Object { [int][math]::Floor($_ * $f) })
}

# ---- 13.4: taskbar glance, live window title, selectable blocks ----
function Get-SectionList {
    # The user's chosen blocks, in his order. Unknown and double names are
    # dropped. Nothing saved (or nothing valid) = the default list.
    param($Saved, [string[]]$Choices, [string[]]$Default = @())
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($s in @($Saved)) {
        $hit = @($Choices | Where-Object { $_ -eq [string]$s })
        if ($hit.Count -gt 0 -and -not $out.Contains($hit[0])) { $out.Add($hit[0]) }
    }
    if ($out.Count -eq 0) { return @($(if (@($Default).Count) { $Default } else { $Choices })) }
    return @($out.ToArray())
}

function Switch-SectionItem {
    # Turn one block on (appended at the end) or off. The last block stays.
    param($List, [string]$Name, [string[]]$Choices)
    $cur = @(Get-SectionList -Saved $List -Choices $Choices)
    if ($cur -contains $Name) {
        if ($cur.Count -le 1) { return $cur }
        return @($cur | Where-Object { $_ -ne $Name })
    }
    if ($Choices -notcontains $Name) { return $cur }
    return @($cur) + @($Name)
}

function Move-SectionItem {
    # Move one block up (-1) or down (+1) in the user's order
    param([string[]]$List, [string]$Name, [int]$By)
    $l = New-Object System.Collections.Generic.List[string]
    foreach ($x in @($List)) { $l.Add($x) }
    $i = $l.IndexOf($Name)
    if ($i -lt 0) { return @($l.ToArray()) }
    $j = [math]::Max(0, [math]::Min($l.Count - 1, $i + $By))
    $l.RemoveAt($i); $l.Insert($j, $Name)
    return @($l.ToArray())
}

function Get-FlyoutPosition {
    # A panel next to the taskbar: Windows can have it on any of the four
    # sides; the working area tells which one. Bounds/Work: @{X;Y;W;H}
    param($Bounds, $Work, [int]$W, [int]$H, [int]$Margin = 8)
    $x = $Work.X + $Work.W - $W - $Margin
    $y = $Work.Y + $Work.H - $H - $Margin
    if ($Work.Y -gt $Bounds.Y) { $y = $Work.Y + $Margin }        # taskbar on top
    elseif ($Work.X -gt $Bounds.X) { $x = $Work.X + $Margin }    # taskbar left
    return [PSCustomObject]@{ X = [int][math]::Max($Work.X, $x); Y = [int][math]::Max($Work.Y, $y) }
}

function Get-LiveTitle {
    # Window title (also the text on the taskbar button). Percentages only,
    # so it is safe in privacy mode. NaN = unknown, left out.
    param([string]$Ticker, [string]$PriceText, [double]$TickerPct = [double]::NaN, [double]$DepotPct = [double]::NaN, [string]$AppTitle, [string]$DepotWord = "Depot")
    $inv = [System.Globalization.CultureInfo]::CurrentCulture
    $parts = @()
    if (-not [double]::IsNaN($DepotPct)) { $parts += [string]::Format($inv, "{0} {1:+0.00;-0.00;0.00}%", $DepotWord, $DepotPct) }
    if ($Ticker -and $PriceText) {
        $t = "$Ticker $PriceText"
        if (-not [double]::IsNaN($TickerPct)) { $t += [string]::Format($inv, " {0:+0.00;-0.00;0.00}%", $TickerPct) }
        $parts += $t
    }
    if ($parts.Count -eq 0) { return $AppTitle }
    $lead = if (-not [double]::IsNaN($DepotPct)) { $DepotPct } else { $TickerPct }
    $arrow = switch (Get-DirectionKey -Pct $lead) { "up" { [string][char]0x25B2 + " " } "down" { [string][char]0x25BC + " " } default { "" } }
    return ($arrow + ($parts -join ([string][char]0x20 + [char]0x00B7 + " ")) + " - " + $AppTitle)
}

function Get-GlanceMovers {
    # Today's biggest moves, up or down, over positions and watchlist
    param($Positions, $Watch, [int]$Count = 5)
    $all = @()
    foreach ($p in @($Positions)) { if ($null -ne $p -and $p.Live -and -not [double]::IsNaN([double]$p.DayPct)) { $all += [PSCustomObject]@{ Sym = $p.Sym; Pct = [double]$p.DayPct; Held = $true; Money = [double]$p.Day } } }
    foreach ($w in @($Watch)) { if ($null -ne $w) { $all += [PSCustomObject]@{ Sym = $w.Sym; Pct = [double]$w.DayPct; Held = $false; Money = [double]::NaN } } }
    return @($all | Sort-Object @{ Expression = { [math]::Abs($_.Pct) }; Descending = $true }, @{ Expression = { $_.Sym } } | Select-Object -First $Count)
}

# ---- 13.6: dashboard (periods, block layout, concentration, drawdown, income) ----
function Get-DashRanges {
    # -> the periods of the dashboard; "From" counts from the end of that day
    param([DateTime]$Today = (Get-Date))
    $t = $Today.Date
    $monday = $t.AddDays(-((([int]$t.DayOfWeek) + 6) % 7))
    $f = { param([DateTime]$d) $d.ToString("yyyy-MM-dd") }
    return @(
        [PSCustomObject]@{ Id = "Week"; Label = "Diese Woche"; From = (& $f $monday.AddDays(-1)); To = (& $f $t) }
        [PSCustomObject]@{ Id = "Month"; Label = "Dieser Monat"; From = (& $f (New-Object DateTime($t.Year, $t.Month, 1)).AddDays(-1)); To = (& $f $t) }
        [PSCustomObject]@{ Id = "YTD"; Label = "Seit Jahresbeginn"; From = (& $f (New-Object DateTime(($t.Year - 1), 12, 31))); To = (& $f $t) }
        [PSCustomObject]@{ Id = "Year"; Label = "12 Monate"; From = (& $f $t.AddYears(-1)); To = (& $f $t) }
    )
}

function Get-BlockSpan {
    # width of a block in twelfths; Saved: "Id:span"
    param($Saved, [string]$Id, [int]$Default)
    foreach ($s in @($Saved)) {
        $p = ([string]$s) -split ':'
        if ($p.Count -eq 2 -and $p[0] -eq $Id) {
            $n = 0
            if ([int]::TryParse($p[1], [ref]$n) -and $n -ge 3 -and $n -le 12) { return $n }
        }
    }
    return $Default
}

function Set-BlockSpan {
    param($Saved, [string]$Id, [int]$Span)
    $keep = @(@($Saved) | Where-Object { $_ -and (([string]$_) -split ':')[0] -ne $Id })
    if ($Span -gt 0) { $keep += "{0}:{1}" -f $Id, $Span }
    return @($keep)
}

function Get-DashLayout {
    # Blocks in order, each @{ Id; Span (3..12 of 12); MinH; Grow }, packed into
    # rows. The last block of a row takes the width that is left. Rows share
    # spare height by Grow; if the window is too low, TotalH is larger than Height.
    param($Blocks, [int]$Width, [int]$Height, [int]$Margin = 14, [int]$Gap = 12)
    $rows = New-Object System.Collections.Generic.List[object]
    $cur = New-Object System.Collections.Generic.List[object]
    $used = 0
    foreach ($b in @($Blocks)) {
        $sp = [math]::Max(1, [math]::Min(12, [int]$b.Span))
        if ($used + $sp -gt 12 -and $cur.Count -gt 0) { $rows.Add($cur.ToArray()); $cur.Clear(); $used = 0 }
        $cur.Add($b); $used += $sp
    }
    if ($cur.Count -gt 0) { $rows.Add($cur.ToArray()) }
    $minH = @(); $grow = @()
    foreach ($r in $rows) {
        $h = 0; $g = 0.0
        foreach ($b in @($r)) { $h = [math]::Max($h, [int]$b.MinH); $g = [math]::Max($g, [double]$b.Grow) }
        $minH += $h; $grow += $g
    }
    $need = 2 * $Margin + $Gap * [math]::Max(0, $rows.Count - 1)
    foreach ($h in $minH) { $need += $h }
    $spare = [math]::Max(0, $Height - $need)
    $sumG = 0.0; foreach ($g in $grow) { $sumG += $g }
    $rects = @{}
    $y = $Margin
    $inner = $Width - 2 * $Margin
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $r = @($rows[$i])
        $h = [int]$minH[$i] + $(if ($sumG -gt 0) { [int][math]::Floor($spare * $grow[$i] / $sumG) } else { 0 })
        $unit = ($inner - $Gap * ($r.Count - 1))
        $total = 0; foreach ($b in $r) { $total += [math]::Max(1, [math]::Min(12, [int]$b.Span)) }
        $x = $Margin
        for ($k = 0; $k -lt $r.Count; $k++) {
            $w = if ($k -eq $r.Count - 1) { $Margin + $inner - $x } else { [int][math]::Floor($unit * [math]::Max(1, [math]::Min(12, [int]$r[$k].Span)) / $total) }
            $rects[[string]$r[$k].Id] = [PSCustomObject]@{ X = $x; Y = $y; W = $w; H = $h }
            $x += $w + $Gap
        }
        $y += $h + $Gap
    }
    $totalH = if ($rows.Count -gt 0) { $y - $Gap + $Margin } else { 2 * $Margin }
    return [PSCustomObject]@{ Rects = $rects; TotalH = [int]$totalH; Rows = $rows.Count }
}

function Get-DashPresets {
    return @(
        [PSCustomObject]@{ Name = "Kompakt"; Blocks = @("Value", "Periods", "Positions", "Alerts", "Dates"); Spans = @("Positions:12", "Alerts:6", "Dates:6") }
        [PSCustomObject]@{ Name = "Anleger"; Blocks = @("Value", "Periods", "Months", "Movers", "Allocation", "Risk", "Income", "Records"); Spans = @("Allocation:4") }
        [PSCustomObject]@{ Name = "Alles"; Blocks = @(); Spans = @() }
    )
}

function Set-SavedView {
    # add or replace a named dashboard view; empty name = no change
    param($Views, [string]$Name, [string[]]$Blocks, [string[]]$Spans)
    $n = ([string]$Name).Trim()
    if (-not $n) { return @($Views) }
    $keep = @(@($Views) | Where-Object { $null -ne $_ -and [string]$_.Name -and [string]$_.Name -ne $n })
    $keep += [PSCustomObject]@{ Name = $n; Blocks = @($Blocks); Spans = @($Spans) }
    return @($keep)
}

function Select-GlanceDates {
    # v16.4: upcoming dates, those of held positions first (each group keeps its date order)
    param($Dates, [string[]]$Held = @(), [bool]$DepotFirst = $true)
    $all = @($Dates | Where-Object { $null -ne $_ })
    if (-not $DepotFirst) { return $all }
    $h = @($Held | ForEach-Object { ([string]$_).ToUpper() })
    return @(@($all | Where-Object { $h -contains ([string]$_.Ticker).ToUpper() }) + @($all | Where-Object { $h -notcontains ([string]$_.Ticker).ToUpper() }))
}
