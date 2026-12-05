# v20.11 – Oberfläche, Rest von Etappe 8 (2026-12-05)

## Neu
- **Esc schließt jedes Fenster**, das über die gemeinsame Dialog-Vorlage entsteht und noch keine eigene Esc-Taste hatte (`Set-DialogEscape` in `ui\07-Events.ps1`). Fenster mit Abbrechen-Knopf oder eigener Tastenbehandlung bleiben unverändert; eine offene Auswahlliste schließt zuerst die Liste.

## Bewusst nicht gemacht
Große Umbauten einzelner Fenster (Hauptfenster, Charts, Menüs) wurden **übersprungen**: ohne Bildschirmfotos der Fenster ist ein Umbau der Maße zu riskant (überlappende Bedienelemente würde die CI nicht sehen). Die Regeln aus `docs\UI-Regeln.md` bleiben unverändert; ein Umbau lässt sich mit Fotos in einem eigenen Schritt nachholen.

## Prüfen (David)
Irgendein Dialog (z. B. Über, Kalender, Marktbewegungen): Esc schließt ihn.

## Nicht getestet
CI (Pester, Parse-Check, Kurzlauf mit Bildern); nicht von Hand auf Windows.
