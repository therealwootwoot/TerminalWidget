# v20.3 – Woche in 15 Min oder 1 Std

Punkt B aus `claude/next-steps-after-v20.1.1.md`: ruhigeres Wochenbild.

## Neu
- **Kerzengröße der Woche:** Im Fenster Handel, Seite Marken, erscheinen bei "Woche" links neben Tag / Woche / Monat drei Knöpfe: **5 Min**, **15 Min** (Standard) und **1 Std**. Die Wahl wird gespeichert.
- Die großen Kerzen werden aus den 5-Minuten-Kerzen gebaut (Eröffnung, Hoch, Tief, Schluss, Volumen). Sie beginnen mit der Börseneröffnung, bei US-Werten also 9:30-10:30, 10:30-11:30 ... und die letzte Stunde 15:30-16:00.
- Wochenhoch/-tief und Vorwoche ändern sich nicht: Sie kommen weiter aus den 5-Minuten-Kerzen und den Tageskerzen.
- **Replay:** Die Auswahl hat jetzt "Tag", "Woche 5 Min", "Woche 15 Min" und "Woche 1 Std". Der abgespielte Tag wird nur aus den schon sichtbaren Kerzen zusammengesetzt, die laufende Kerze wächst also Schritt für Schritt (keine späteren Kurse).
- Die Reiter des Fensters sind 16 px schmaler, damit der Umschalter Platz hat.

## Nicht getestet
Nur Syntaxprüfung, Pester und CI, nicht von Hand auf Windows.
