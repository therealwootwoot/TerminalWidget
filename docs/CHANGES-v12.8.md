# v12.8 – Buchungsprüfung

Neues Fenster **Portfolio → Buchungsprüfung (AUDIT)**. Es sucht in den Buchungen des Depots nach Fehlern und Lücken.
Geändert wird dabei nichts von selbst.

## Was geprüft wird

- **Fehler:** Verkauf größer als der Bestand (Aktiensplits werden berücksichtigt), Datum in der Zukunft oder nicht lesbar,
  Stück oder Kurs 0, Dividende ohne Betrag
- **Warnungen:** wahrscheinlich doppelt gebucht, Portfolio und Buchungen ergeben verschiedene Stückzahlen,
  mehrere Währungen je Wertpapier, Position in anderer Währung als gebucht, Abzug größer als die Dividende
- **Hinweise:** Position ohne Kaufbuchung, Dividende ohne Bestand (bis 90 Tage nach dem Komplettverkauf ist sie normal)

Zwei gleiche Zeilen mit verschiedenen IBKR-Nummern gelten als echte Teilausführungen und werden nicht gemeldet.

## Was man damit tun kann

- Zu jedem Befund steht ein Vorschlag dabei.
- **Position öffnen**, **Buchungen anzeigen** (auf das Symbol gefiltert) und **Position neu berechnen** (mit Vorschau)
- **Ist in Ordnung** blendet einen geprüften Befund dauerhaft aus; mit „Ausgeblendete zeigen“ holst du ihn zurück.
  Gespeichert wird nur eine Prüfsumme, kein Symbol und kein Betrag. Ändert sich der Befund, erscheint er wieder.
- Im Privatmodus (F9) sind Stückzahlen und Beträge verdeckt.

## Grenzen

- Ein „doppelt gebucht?“ ist ein Verdacht: Zwei Teilkäufe zum selben Kurs am selben Tag sehen genauso aus.
- Können Aktiensplits nicht geladen werden (offline), sagt das Fenster, für welche Symbole.
- Geprüft wird das aktive Depot.
