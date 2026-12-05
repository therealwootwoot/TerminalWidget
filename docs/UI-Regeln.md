# Gemeinsame UI-Regeln (ab 20.2, Etappe 8)

Eine Quelle für Größen, Schrift und Farben. Neue Fenster und Änderungen halten sich daran; die CI prüft einen Teil davon (Pester, Block "Shared UI rules").

## Wo die Regeln stehen
| Was | Wo |
|---|---|
| Größen und Schriftstufen | `Get-UiRules` in `TerminalWidget.Core.ps1` (vor der DPI-Skalierung) |
| Farben | Design-Tokens (`Get-TokenMap`, `Get-Token`) |
| Knopf-Rollen | `Get-UiButtonRoleTokens` (Core), `Set-UiButtonRole` (ui\03-Theme.ps1) |
| Warnbalken | `Set-UiBanner` (ui\03-Theme.ps1) |
| Schriften | `$fontUi*`, `$fontMono*` in ui\03-Theme.ps1 |
| Pixel mit Skalierung | `UiPx <Name>` (z. B. `UiPx Margin`), sonst `S <px>` |

## Abstände und Größen (4-px-Raster)
| Regel | px |
|---|---|
| Rand zum Fenster / zur Seite | 12 (Dialoge mit Titel: 16) |
| Abstand zwischen Bedienelementen | 8 |
| Zwischen den Teilen eines Umschalters | 4 |
| Zwischen Gruppen | 16 |
| Formularzeile | 32 (Eingabe 24 + 8) |
| Knopf / Eingabe / Beschriftung / Haken | 28 / 24 / 20 / 24 hoch |
| Beschriftung vor Eingabe, Eingabe | 128, 152 breit |
| OK / Abbrechen | 96 breit, Hauptknopf rechts |
| Seitenreiter, Segment | 128, 64 breit |

Beschriftungen stehen 2 px tiefer als ihre Eingabe (mittig). Eingaben in einer Knopfzeile ebenso.

## Schrift (Punkt)
Caption 7,5 (Hinweise, Statuszeile) · Body 8,5 (alles) · Large 10 (Lesetexte) · Title 11 (Dialog- und Seitentitel) · Heading 14 (große Eingaben) · Display 19 · Hero 24 (Kennzahlen). Zahlen in der Mono-Schrift aus den Einstellungen.

Keine eigenen `New-Object System.Drawing.Font(...)` in den ui-Teilen; Ausnahmen: Startbild (läuft vor dem Design) und die Symbolschrift.

## Farben und Knöpfe
- Nur Tokens aus der Palette, keine festen Farben wie `Color::White`.
- **Primary** (Akzent, Text in `accent.text`): die eine Hauptaktion eines Fensters (Speichern, Start, Ins Journal).
- **Secondary**: alle anderen Knöpfe.
- **Tab / TabActive**: Seitenreiter; aktiv in Akzent.
- **Segment / SegmentActive**: Umschalter wie Tag / Woche / Monat; aktiv mit Akzent-Rand und leichtem Akzent-Hintergrund.
- Text auf farbigen Flächen wählt Schwarz oder Weiß nach Kontrast (`Get-ReadableTextRgb`).

## Geprüft durch die CI
- Alle Größen von `Get-UiRules` liegen im 4-px-Raster, Schriftstufen steigen.
- Jede Knopf-Rolle nutzt bekannte Tokens.
- Keine eigenen Schriften und keine festen Farbnamen in ui\ (bis auf die Ausnahmen).
- Akzent-Knöpfe nutzen nicht mehr die Kopfzeilenfarbe als Text.
- Die Bedienelemente des Fensters Handel liegen im 4-px-Raster.

## Noch offen
Hauptfenster, Charts und Menüs folgen nach Bildschirmfotos; dort sind die Maße noch die alten. Seit 20.11 schließt Esc jedes Fenster der Dialog-Vorlage.
