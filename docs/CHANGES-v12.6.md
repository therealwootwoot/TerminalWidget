# Version 12.6: Währungseffekt

Wer in Euro rechnet und US-Aktien hält, sieht jetzt, **welcher Teil des Gewinns vom Aktienkurs kommt und welcher vom Wechselkurs**.

**Öffnen:** Portfolio-Analyse > **Rendite** > **Anzeigen: Währungseffekt**, oder Befehl **FXE**.

## Was die Tabelle zeigt
- Je offener Position: durchschnittlicher Wechselkurs deiner Käufe, Wechselkurs heute und seine Änderung
- **Kursgewinn**: Kursänderung, umgerechnet zum durchschnittlichen Wechselkurs deiner Käufe
- **Währungsgewinn**: Änderung des Wechselkurses, angewendet auf den heutigen Wert
- Beide zusammen ergeben genau den unrealisierten Gewinn. Den gemeinsamen Anteil (Kurs und Wechselkurs ändern sich gleichzeitig) zählt diese Rechnung zur Währung; andere Programme teilen ihn anders auf.
- Summenzeile mit beiden Anteilen in Prozent vom Einstand
- Im **Gesamtbericht (HTML)** enthalten, sobald eine Fremdwährung dabei ist

## Grenzen
- Nur offene Positionen mit Buchungen. Gerechnet wird mit den **gebuchten** Stückzahlen. Bei lückenhafter Historie (z. B. IBKR-Import ohne ältere Käufe) deckt die Tabelle nur den gebuchten Teil ab.
- Nicht enthalten: Positionen ohne Kurs oder Wechselkurs und solche mit Käufen in zwei Währungen. Sie werden unter der Tabelle genannt.
- Maßgeblich ist die **Buchungswährung**. Ein ETF, den du in Euro kaufst, zeigt keinen Währungseffekt, auch wenn er US-Aktien enthält.
- **~** = ein historischer Wechselkurs fehlte, stattdessen wurde der heutige verwendet.
- Dividenden und bereits verkaufte Stücke zählen hier nicht.
