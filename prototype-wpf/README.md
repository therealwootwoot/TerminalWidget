# TerminalWidget – C# / WPF-Prototyp

Ein Vergleichs-Prototyp, **kein Ersatz** für das Widget: ein Fenster, bis zu 10 Symbole, ein Chart.
Er handelt nicht und ändert keine Daten des Widgets.

## Starten

- Fertige EXE: GitHub → Actions → "Prototype" → neuester grüner Lauf → Artefakt `TerminalWidgetPrototype`.
  Die EXE ist nicht signiert, Windows SmartScreen kann deshalb warnen.
- Selbst bauen: .NET-10-SDK installieren, `build.bat` ausführen, dann `out\TerminalWidgetPrototype.exe`.
- `--demo` zeigt erfundene Kurse (ohne Internet).

## Inhalt

- Kurse: dieselbe Yahoo-Chart-Quelle wie das Widget, 5-Minuten-Kerzen, alle 30 s, höchstens 4 Abfragen
  gleichzeitig, 10 s Zeitlimit, Pause bei Drosselung. Laden und Auswerten laufen im Hintergrund.
- Chart: Kerzen (außerbörslich blass), Volumen, VWAP, Vortagesschluss, Fadenkreuz mit Werten.
- Symbole: eigene Liste; beim ersten Start wird die Intraday-Liste des Widgets gelesen, falls vorhanden.
- Design: Fluent-Thema von WPF (dunkel) mit den Farben des Widget-Themas "Midnight".

## Vergleich mit v18 (privater PC)

| Prüfen | Prototyp | Widget v18 | Hinweis |
|---|---|---|---|
| Zeit bis zum Fenster | Statuszeile / `startup.log` | `startup-times.log` | Neustart-Werte und zweiten Start getrennt notieren |
| Zeit bis zu den Kursen | Statuszeile | beobachten | zur gleichen Tageszeit |
| Bedienung während des Ladens | "längste UI-Pause" | beobachten | Fenster verschieben, Symbole wechseln |
| Aussehen | | | auch bei anderer Bildschirmskalierung |

`startup.log` und die eigene Symbolliste liegen in `%LOCALAPPDATA%\TerminalWidgetPrototype`.

**Fair vergleichen:** Der Prototyp kann viel weniger als das Widget. Ein schnellerer Start zeigt deshalb
nicht allein, dass C# schneller ist.

## Nicht enthalten

Levels außer VWAP und Vortagesschluss, Rechner, Scanner, Alarme, Journal, Tray, Einstellungen,
andere Datenquellen, Englisch.

## Aufbau

`Core` (Daten und Berechnung, ohne Oberfläche), `Tests` (`dotnet run --project Tests`), `App` (WPF).
Keine Fremdpakete.

## Version 2 (2026-12-04)

- Marken-Tabelle und Linien im Chart: Vortageshoch/-tief/-schluss, klassische Pivots, Eröffnungsspanne (15 min),
  Tageshoch/-tief, VWAP. Formeln wie im Widget; der Vortag kommt aus den Börsenzeit-Kerzen der 5-Tage-Abfrage
  (das Widget nimmt Tageskerzen), kleine Abweichungen sind möglich.
- Jede Abfrage lädt jetzt 5 Tage statt 1 Tag (mehr Daten, dafür Vortagesmarken). Die Statuszeile zeigt
  "Laden zuletzt / beste": die beste Zeit ist praktisch die Netzwerk-Untergrenze bei 10 Symbolen.
- Anzeigefehler behoben (abgeschnittene Zeit links, überlagerte Preisbeschriftung oben).
