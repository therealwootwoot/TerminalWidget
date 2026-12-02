# v20.3.1 – Korrekturen nach der Durchsicht von 20.1.1

Durchsicht von Chart, Werte hinzufügen, ATR-Stop, Setup-Vorlagen und Replay als Woche auf Namens- und Variablenfehler (wie `$Slot`/`$slot` in 20.0). Als 20.3.1 gezählt, weil 20.2 und 20.3 schon davor liegen.

## Gefunden und behoben
| Bereich | Fehler | Folge | Behoben |
|---|---|---|---|
| Replay / Marken | Wochenhoch/-tief und Monatshoch/-tief rechneten mit allen Tageskerzen ab Wochen- bzw. Monatsbeginn **ohne Ende** (`"9999-12-31"`). Im Replay enthalten die Tageskerzen auch die Tage nach dem abgespielten Tag. | Spätere Kurse in diesen Werten (Regel des Replays verletzt). Sichtbar wäre es in Tabelle oder Alarm gewesen; im Replay werden sie heute nicht gezeichnet. | Obergrenze ist jetzt der Sitzungstag; Test mit einem Ausreißer nach dem Tag. |
| Termine im Chart | Es wurden nur Termine **innerhalb** der gezeigten Kerzen gezeichnet. Das Widget speichert aber meist den **nächsten** Termin, der nach der letzten Kerze liegt. | Die Termin-Linien erschienen fast nie. | Termine der nächsten 14 Tage stehen rechts oben ("Zahlen 05.12."); nicht im Replay. |
| Setup-Vorlage | "(keine Vorlage)" entfernte die Checklisten-Punkte, ließ aber das Setup-Wort der Vorlage stehen. | Journal-Eintrag mit falschem Setup. | Das Wort wird mit geleert, wenn es noch das der Vorlage ist (ein selbst getipptes bleibt). |
| Replay als Woche | Die Auswahl wurde über den Text "Woche" erkannt. | Wäre bei übersetzter Liste stumm auf "Tag" gefallen. | Schon in 20.3 auf die Position umgestellt. |

## Geprüft, ohne Fehler
- Werte hinzufügen: Liste aus Depot und Beobachtung, Grenze 10, Meldungen bei voller Liste.
- ATR-Stop: ATR(14) ohne den laufenden Tag, Einstieg aus dem Kurs, wenn leer; Long/Short richtig.
- Chart-Etiketten, Ausreißer-Filter, Monatskerze aus den Live-Kerzen.
- Variablennamen: keine weiteren Fälle, in denen zwei Schreibweisen eines Namens (PowerShell unterscheidet nicht) verschiedene Dinge meinen.

## Nicht getestet
Nur Syntaxprüfung, Pester und CI, nicht von Hand auf Windows.
