# TalkRemind – Baufortschritt

Wird bei jedem nennenswerten Schritt aktualisiert. Neuester Eintrag oben.

---

## 2026-09-15 (Fortsetzung) — Persistenz, Statistik-Popover, Einstellungsfenster mit Simulator

Seit dem letzten Eintrag hinzugekommen:

- **GRDB-Persistenz** (`TalkRemindCore/Database.swift`): Schema exakt nach Bauplan §4 (`typing_runs`, `nudges`, `dictation_events`, `speed_samples`, `minute_stats`). Jeder abgeschlossene Tipplauf, jede Auslöseentscheidung (auch unterdrückte, mit Grund) und jedes Diktat-Ereignis wird geschrieben. Live geprüft: Datei wird angelegt, Schema per `sqlite3`-CLI direkt kontrolliert und stimmt exakt.
- **Statistik-Popover** (F-STAT-1, Minimalversion): heutige getippte/diktierte Wörter und Anteil, erreichbar über das Menüleisten-Menü.
- **Rückspiel-Simulator** (`ReplaySimulator.swift`, F-SET-3): läuft `TriggerEvaluator` unverändert über gespeicherte `typing_runs` — bewusst keine zweite Logik, damit Vorhersage und Live-Verhalten nie auseinanderlaufen (Abnahmekriterium 8). 11 eigene Tests.
- **Einstellungsfenster** (F-SET-1): Der Vier-Stufen-Regler (Entspannt/Normal/Wachsam/Streng) und die Stilauswahl aus der ursprünglichen Anfrage sind jetzt eine echte Oberfläche, live verbunden mit dem Simulator-Ergebnis ("Mit dieser Einstellung hättest du in den letzten 7 Tagen N Hinweise bekommen…").

**Bei den eigenen Tests zwei Denkfehler gefunden und korrigiert** (nicht im Produktivcode, sondern in meinen Testerwartungen): Die Regel "höchstens 2 Hinweise pro App und Stunde" (F-BLK-7) hat in zwei Testfällen korrekt einen dritten Hinweis unterdrückt, den ich beim Schreiben des Tests nicht mitgerechnet hatte. Das ist ein gutes Zeichen für die Regel selbst — sie hat genau das getan, was sie soll, auch in einem Fall, den ich nicht vorbedacht hatte.

Stand jetzt: **62 Tests, alle grün.** App startet weiterhin sauber, keine neuen Abstürze oder Fehler im Log beobachtet.

### Was von hier aus als Nächstes ansteht (nicht mehr begonnen)

- Onboarding (F-ONB) — insbesondere die Bestätigung einer "gewählten" Diktier-App, damit der Hinweistext einen echten Hotkey statt "deine Diktier-App" zeigt.
- Stile Textfield und ScreenBlock als echte Implementierungen statt Rückfall auf Merklich.
- Per-App-Ausnahmeliste als Oberfläche (aktuell nur der feste Standardsatz aus `Settings.defaultExemptBundleIDs`, keine UI zum Bearbeiten).
- Konferenz-/Präsentationserkennung für F-BLK-5 (aktuell im `RunCoordinator` hart auf `false` gesetzt).
- Eine echte Diktat-Probe mit FluidVoice, um Stufe 1/2 an einer tatsächlichen Diktier-App zu bestätigen — das kann nur der Nutzer auslösen.

## 2026-09-15 — Etappe 1 abgeschlossen, Etappe 2/3 begonnen

### Was steht

**Projektgerüst** (Swift Package Manager statt Xcode-Projekt — siehe Begründung unten):

```
Sources/
  TalkRemindCore/       reine Logik, keine Systemzugriffe, vollständig unit-testbar
    Logging.swift        TLog: os.Logger + JSONL-Datei unter ~/Library/Logs/TalkRemind/
    Models.swift          alle Datentypen aus dem PRD (TypingRun, Context, Settings, …)
    TypingRunMachine.swift    Zustandsautomat Ruhe→Aktiv→Pause→Ende (erkennungsdynamik §2.4)
    TriggerEvaluator.swift    F-TRG + F-BLK, reine Funktion
    AdaptivePolicy.swift      F-ADP: Gewöhnungsschutz, Zielerreichung, App-Lernen
  TalkRemindSensing/    OS-Schicht
    KeystrokeTap.swift        CGEventTap, Mensch/Injektion-Klassifikation
    FocusProbe.swift          AX-Zeichenzähler, Feldart, Caret-Position
    AudioProbe.swift          CoreAudio-Prozessliste (Mikrofonbelegung)
    DictationDetector.swift   fasst Stufe 1/2/3 zusammen
    DictationAppsCatalog.swift  lädt dictation-apps.json
    Permissions.swift         Bedienungshilfen-Berechtigung
  TalkRemind/            die App selbst
    main.swift, AppDelegate.swift, StatusItemController.swift
    RunCoordinator.swift       verdrahtet Sensorik → Logik → Präsentation
    NudgePresenter.swift       Stil "Merklich" als echtes Panel; andere Stile fallen darauf zurück
    DiagnosticsWindowController.swift  Live-Tail des Logs in einem Fenster
Tests/TalkRemindCoreTests/  44 Tests, alle grün
```

**Warum SPM statt `.xcodeproj`:** Für eine Menüleisten-App ohne Storyboards/Interface-Builder-Bindings ist ein Swift-Package vollständig ausreichend und lässt sich mit `swift build` / `swift test` / `swift run` direkt aus der Kommandozeile bauen, testen und starten — das war für den iterativen Prozess hier entscheidend, weil jede Änderung sofort geprüft werden kann, ohne Xcode-GUI. `open Package.swift` öffnet das Projekt trotzdem vollwertig in Xcode, falls das gewünscht ist.

### Was schon live geprüft wurde

Die App lief mehrfach im Hintergrund mit, während am Rechner normal gearbeitet wurde. Ergebnisse aus dem Log (nicht simuliert):

- **Bedienungshilfen-Berechtigung**: war beim ersten Start bereits erteilt (`trusted: true`) — vermutlich, weil der Terminal-Prozess, der den Build startet, TCC-seitig der bereits berechtigten Elternanwendung zugerechnet wird. Für die spätere signierte Auslieferung ist das kein verlässlicher Mechanismus; F-ONB-2/-3 (Berechtigungsseite im Onboarding) bleibt Pflicht.
- **CGEventTap**: startet fehlerfrei, klassifiziert echte Tastenanschläge korrekt als `human`, zählt Zeichen, ignoriert Navigations- und Modifiertasten. Beobachtet an echtem Tippen im Chat-Fenster von Claude Desktop.
- **TypingRunMachine**: Lauf wird korrekt gestartet, Zeichen werden hochgezählt, App-Wechsel beendet den Lauf sauber (`run ended`, Dauer korrekt berechnet).
- **TriggerEvaluator**: liefert bei kurzen Läufen korrekt `belowThreshold` — kein Fehlalarm bei normalem, kurzem Tippen.
- **AX-Zeichenzähler (Stufe 1 der Diktat-Erkennung)**: `kAXNumberOfCharactersAttribute` liefert im Claude-Desktop-Eingabefeld echte Werte (`charCountAvailable: true`). Die Feldart (`AXTextArea`/`AXTextField`) wird dort allerdings nicht aufgelöst (`fieldKind: unknown`) — konsistent mit der in erkennungsdynamik.md vorhergesagten Lücke bei Electron-artigen Oberflächen. Die Auslöselogik fällt dort korrekt auf die normale Schwelle zurück (F-TRG-3).
- **CoreAudio-Prozessliste (Stufe 3)**: `kAudioHardwarePropertyProcessObjectList` funktioniert auf macOS 26.5.1 einwandfrei und löst echte Prozesse mit Bundle-ID auf (getestet mit `com.elgato.WaveLink3`, einer Audio-Interface-App, die durchgehend die Eingabe hält). Das bestätigt: der technische Weg für Stufe 3 trägt.
- **Ressourcenverbrauch**: 0,0–0,2 % CPU, ~0,4 % Speicher im Leerlauf über mehrere Minuten. Kein Anstieg beobachtet (NF-1 vorläufig erfüllt, Langzeittest steht noch aus).
- **Kein Absturz** über mehrere Neustarts und mehrere Minuten Laufzeit.

### Was noch nicht geprüft ist

- **Echtes Diktat mit einer installierten Diktier-App.** FluidVoice (`com.FluidApp.app`) ist auf dem Testrechner installiert und im Katalog hinterlegt, aber noch nicht mit einer tatsächlichen Spracheingabe getestet — das kann nur der Mensch am Gerät auslösen, nicht der Agent. Sobald einmal diktiert wurde, während TalkRemind läuft, zeigt das Log, welche Stufe (1/2/3) angesprungen ist und ob Bundle-ID und Wortzahl plausibel sind.
- **Stufe 2 (synthetisches Cmd+V mit auflösbarer PID)** ist codiert, aber durch keinen Testfall am echten System bestätigt.
- **Stile Textfield und ScreenBlock** sind nicht gebaut. Beide fallen aktuell bewusst sichtbar (Log-Warnung) auf "Merklich" zurück, statt still nichts zu tun.
- **Menüleisten-Popover mit Statistik (F-STAT)**, **Einstellungen inkl. Rückspiel-Simulator (F-SET)**, **Onboarding (F-ONB)**, **Datenbank-Persistenz (GRDB, Abschnitt 4 im Bauplan)** — alles laut Bauplan spätere Etappen, noch nicht begonnen.
- **Signierung/Notarisierung/Sparkle/Lemon Squeezy** — nicht begonnen, folgerichtig erst nach funktionierendem Kern.

### Nächste Schritte

1. Den Nutzer bitten, einmal mit FluidVoice zu diktieren, während TalkRemind mitläuft, um Stufe 1/2 an einer echten Diktier-App zu bestätigen und `detection-matrix.md` zu vervollständigen.
2. GRDB einbinden, `typing_runs`/`nudges`/`dictation_events` persistieren statt nur zu loggen.
3. Menüleisten-Popover mit den Tageswerten aus F-STAT-1.
4. Rückspiel-Simulator (F-SET-3), sobald echte `typing_runs`-Daten über mehrere Tage vorliegen.

### Bekannte Kompromisse (bewusst, dokumentiert statt versteckt)

- Der Hinweistext nennt aktuell "deine Diktier-App" statt eines konkreten Hotkeys, weil das Onboarding (F-ONB-3, Bestätigung der gewählten App) noch fehlt.
- Tier-3-Wortzahlschätzung liefert aktuell `0` (siehe Kommentar in `DictationDetector.swift`) — die in F-DICT-3 vorgesehene Dauer-basierte Schätzung über die persönliche Sprechgeschwindigkeit ist noch nicht verdrahtet, weil `speed_samples` erst mit der Datenbank in Etappe 2 entsteht.
- `microphoneHeldByConferenceApp` und `presentationOrScreenShareActive` im `Context` sind im `RunCoordinator` noch hart auf `false` gesetzt — die eigentliche AudioProbe-Auswertung dafür fehlt noch (F-BLK-5).
