# v20.7 – Fenster Handel: schneller bedienen, besseres Journal, übersichtlicher (2026-12-02)

Die drei Pakete aus der Durchsicht des Fensters Handel (Lernen).

## Bedienung
| Was | Wie |
|---|---|
| Seiten wechseln | **Strg+1** Marken, **Strg+2** Risikorechner, **Strg+3** Scanner, **Strg+4** Journal, **Strg+5** Lernen (auch mit dem Ziffernblock) |
| Replay | **Leertaste** Start/Pause, **Pfeil rechts** eine Kerze weiter, **Pos1** an den Anfang, **L** Long, **S** Short, **C** Schließen |
| Risikorechner folgt dem Wert | Beim Wechsel in den Rechner übernimmt er Symbol, Währung und Kurs des unter Marken gewählten Werts. Hast du selbst ein anderes Symbol eingetippt, bleibt es stehen. |

## Journal
| Was | Wie |
|---|---|
| Zeitraum | Neue Auswahl rechts oben: Alles, Heute, Diese Woche (Mo–So), Dieser Monat. Gilt für Tabelle, Zusammenfassung, Setup-/Stundentabelle und Kurve; maßgeblich ist das Einstiegsdatum. |
| Sortieren | Klick auf einen Spaltenkopf sortiert, zweiter Klick dreht um. Zahlen nach Wert, Datum nach Datum, "-" und "offen" ans Ende. Die Sortierung bleibt beim Aktualisieren. |
| Zusammenfassung | Zwei Zeilen statt einer, damit nichts mehr abgeschnitten wird |

## Look
- Risikorechner: Abschnittstitel **Trade**, **Geld und Regeln**, **Ergebnis**; das Ergebnis steht auf einer Karte.
- Scanner: Titel über der Alarmliste.
- Marken: Platzhalter "Symbol + Enter" im Eingabefeld.
- Neue Elemente haben Erklärungen beim Darüberfahren, die Reiter und Replay-Knöpfe nennen ihre Taste.

Technik: `Select-JournalPeriod` und `Compare-JournalSortValue` in core\13-Trading.ps1 mit Pester-Tests.

## Nicht getestet
Nur Syntaxprüfung, Pester und CI, nicht von Hand auf Windows.
