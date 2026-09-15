# TalkRemind 0.1.0 — Testfallliste

Für den ersten vollständigen manuellen Test der veröffentlichten Version:
https://github.com/4IngoJ/TalkRemind-releases/releases/tag/v0.1.0

Vorher keine ältere Testversion im Weg haben: falls `/Applications/TalkRemind.app` schon existiert (beim Bauen dieser Version dorthin installiert), einfach durch die aus der DMG gezogene Version ersetzen — der Lizenz-/Einstellungs-Zustand liegt in Schlüsselbund/UserDefaults und bleibt dabei erhalten.

## 1. Installation

- [ ] DMG öffnet ohne Gatekeeper-Warnung ("Apple konnte nicht überprüfen …")
- [ ] Fenster zeigt TalkRemind-Symbol + Pfeil auf Programme-Ordner
- [ ] App in den Programme-Ordner ziehen, von dort starten — startet ohne Warnung
- [ ] Menüleistensymbol erscheint oben rechts, kein Dock-Symbol (reine Menüleisten-App)

## 2. Onboarding (nur beim allerersten Start)

- [ ] Seite 1 (Willkommen) zeigt Text in der Systemsprache
- [ ] Seite 2: "Berechtigung erteilen…" öffnet Systemeinstellungen → Bedienungshilfen; nach Erteilen zeigt die Seite "✓ Erteilt"
- [ ] Seite 3: Diktier-App wird korrekt erkannt (falls installiert), "Jetzt testen" reagiert auf tatsächliches Diktieren
- [ ] Seite 4: Hinweisstil auswählbar, Beschreibungstexte lesbar
- [ ] Fortschrittspunkte unten zeigen die aktuelle Seite an
- [ ] "Fertig" schließt das Fenster, App läuft im Hintergrund weiter

## 3. Hinweise (die vier Stile testen über Menü → „Hinweisstil testen")

- [ ] **Dezent**: nur das Menüleistensymbol ändert sich kurz
- [ ] **Merklich**: Feld erscheint oben mittig, 3 Sekunden, zeigt Mikrofon-Icon + Hinweistext + Hotkey-Badge + "esc"-Hinweis unten rechts
- [ ] **Textfield**: schmaler Streifen unter der Schreibmarke (in einem Textfeld testen, z. B. Notizen)
- [ ] **ScreenBlock**: Bildschirm verdunkelt sich, Text lesbar, löst sich nach 10 s von selbst, sofort per Klick oder Esc schließbar
- [ ] Esc während Merklich/Textfield sichtbar ist: schläfert die App für diese Anwendung 30 Minuten ein; zweites Esc kurz danach eskaliert auf "für heute"

## 4. Menüleistensymbol

- [ ] Ring um das Symbol füllt sich sichtbar nach heutigem Diktat-Anteil (nach etwas Nutzung prüfen)
- [ ] Bei fehlender Bedienungshilfen-Berechtigung: durchgestrichenes Mikrofon, flacher Ring
- [ ] Bei Pause: Pause-Symbol
- [ ] Linksklick öffnet direkt das Statistik-Popover
- [ ] Rechtsklick (oder Ctrl-Klick) öffnet das vollständige Menü

## 5. Statistik-Popover

- [ ] Zeigt "wird noch gemessen" statt einer erfundenen Zahl, solange zu wenig Daten vorliegen
- [ ] Diktat-Anteil heute als Balken + Prozentzahl
- [ ] Wochenverlauf zeigt 7 Balken mit Wochentagskürzeln in der aktuell gewählten Sprache
- [ ] Serie-Abzeichen erscheint nur bei mindestens einem Tag über dem Ziel
- [ ] Link "Einstellungen" öffnet das Einstellungsfenster

## 6. Einstellungsfenster (alle sieben Kategorien in der Seitenleiste)

- [ ] **Empfindlichkeit**: Regler bewegt sich zwischen vier Stufen, Rückspiel-Simulator-Zahl aktualisiert sich beim Verschieben
- [ ] **Hinweisstil**: Radio-Auswahl, "Vorschau ansehen" löst den gewählten Stil sofort aus
- [ ] **Ausgenommene Apps**: laufende App aus der Liste hinzufügen, wieder entfernen — Auswahlliste aktualisiert sich sofort
- [ ] **Ruhezeiten**: Ein/Aus-Schalter, Uhrzeiten im Format HH:MM eingebbar, ungültige Eingabe wird verworfen statt akzeptiert
- [ ] **Daten**: JSON- und CSV-Export erzeugen tatsächlich lesbare Dateien; "Alle Daten löschen" fragt nach, löscht danach nachweisbar (Statistik-Popover zeigt wieder "wird noch gemessen")
- [ ] **Allgemein**: "Bei Anmeldung starten" lässt sich umschalten; **Sprache** umschalten — die gesamte Oberfläche (Fenstertitel, Seitenleiste, alle Kategorien) wechselt sofort ohne Neustart
- [ ] **Lizenz**: siehe Abschnitt 8

## 7. Diagnoseansicht

- [ ] Obere Tabelle zeigt die letzten Auslöseprüfungen in Klartext (z. B. "kein Hinweis: belowThreshold")
- [ ] Untere Ansicht zeigt weiterhin das rohe Protokoll, live mitlaufend
- [ ] Tabelle aktualisiert sich, während getippt wird

## 8. Lizenzierung

- [ ] Frischer Start zeigt Testphase mit korrekter Resttageszahl (14 Tage minus vergangene Zeit)
- [ ] "Lizenz kaufen" öffnet den (aktuell Testmodus-)Checkout-Link im Browser
- [ ] Ein gültiger Testmodus-Lizenzschlüssel lässt sich eingeben und aktivieren; Status wechselt auf "Lizenz aktiv"
- [ ] "Diesen Mac deaktivieren" fragt nach, setzt danach auf Testphase zurück, derselbe Schlüssel lässt sich erneut eingeben
- [ ] Ungültiger Schlüssel zeigt eine verständliche Fehlermeldung, ohne die App zu blockieren
- [ ] **Nicht ohne Weiteres testbar, aber wichtig zu wissen:** Der Testphasen-Ablauf selbst lässt sich nicht in 14 Tagen wirklich abwarten — falls gewünscht, sag Bescheid, dann bauen wir testweise eine kürzere Frist ein, um das Sperrverhalten (Gate-Fenster, keine Hinweise mehr) zu prüfen

## 9. Auto-Update (Sparkle)

- [ ] Menü → "Nach Updates suchen…" öffnet den Sparkle-Update-Dialog
- [ ] Da 0.1.0 die aktuelle Version ist, meldet er erwartungsgemäß "Sie haben die aktuellste Version"
- [ ] Ein echter Update-Test braucht eine zweite, höhere veröffentlichte Version — auf Zuruf

## 10. Sprachen

Für jede Sprache in den Einstellungen unter Allgemein → Sprache umschalten und stichprobenartig prüfen (Menü, Einstellungsfenster, ein Hinweis):

- [ ] Deutsch
- [ ] English
- [ ] Français
- [ ] Español
- [ ] Italiano
- [ ] Português
- [ ] "System" übernimmt tatsächlich die macOS-Systemsprache

## 11. Beenden / Neustart

- [ ] Menü → "Beenden" schließt die App vollständig (kein Prozess mehr in der Aktivitätsanzeige)
- [ ] Erneuter Start: kein Onboarding mehr, alle Einstellungen (inkl. Sprache) sind erhalten geblieben

---

Alles, was hier auffällt — auch Kleinigkeiten wie ein falsch abgeschnittener Text oder eine unpassende Übersetzung — bitte einfach melden, dann beheben wir das gezielt statt für die gesamte Liste einen weiteren Durchlauf zu brauchen.
