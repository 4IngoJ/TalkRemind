# TalkRemind – Baufortschritt

Wird bei jedem nennenswerten Schritt aktualisiert. Neuester Eintrag oben.

---

## 2026-09-15 (dritte Runde) — Vier Hinweisstile, Onboarding, Datenschutz-Funktionen, ein echter Absturz behoben

Diese Runde hat den größten Teil der verbliebenen PRD-Anforderungen umgesetzt. Reihenfolge unten spiegelt die Bauabfolge.

### Neu seit dem letzten Eintrag

**Onboarding (F-ONB)** — vier Seiten: Einführung, Berechtigung mit Begründung und Quelltextverweis, Diktier-App-Auswahl mit 20-Sekunden-Live-Test über die CoreAudio-Mikrofonbelegung, Stilauswahl. Speichert in einer neuen `Preferences`-Schicht (UserDefaults, App-seitig, nicht Teil von TalkRemindCore). Vollständig per AppleScript/Accessibility-Automation durchgeklickt und geprüft — nicht nur gelesen.

**Kalibrierung (F-ONB-4)** — 24 Stunden stille Beobachtung nach dem ersten Start, danach ein einmaliger Vorschlag ("Mit dieser Einstellung hättest du X Hinweise/Tag bekommen"), berechnet über denselben Rückspiel-Simulator, der auch im Einstellungsfenster läuft (`CalibrationPolicy`, 4 Tests).

**Datenexport und -löschung (F-STAT-5)** — JSON- und CSV-Export über `NSSavePanel`, "Alle Daten löschen" mit Sicherheitsabfrage. Live geprüft: Export enthält echte aufgezeichnete Tippläufe mit plausiblen Werten, Löschung leert die Datenbank nachweisbar (per SQL-Abfrage bestätigt).

**App-Ausnahmeliste (F-SET-4/F-BLK-3)** — Tabelle im Einstellungsfenster, hinzufügen/entfernen, wirkt sofort auf den laufenden RunCoordinator. Live per AppleScript hinzugefügt und im Log bestätigt.

**Konferenz-Erkennung (F-BLK-5)** — `ConferenceContextProbe` erkennt Zoom/Teams/Webex/FaceTime/Slack/Discord über dieselbe Mikrofonbelegungs-Mechanik wie die Diktat-Erkennung. Die Bildschirmfreigabe-Erkennung wurde bewusst nicht wie geplant über `CGDisplayIsCaptured` gebaut — diese API ist auf aktuellem macOS komplett entfernt (Compile-Fehler, nicht nur veraltet), und es gibt keine öffentliche Ersatz-API ohne eine eigene Bildschirmaufnahme-Berechtigung einzufordern. `isScreenBeingCapturedOrMirrored()` liefert deshalb dokumentiert immer `false`; der praktisch wichtige Fall (Videocall mit Mikrofon) bleibt abgedeckt.

**Die beiden fehlenden Hinweisstile (F-STY-3/4) und alle Sicherheitsregeln (F-SBK)**:
- *Textfield* positioniert sich an der Einfügemarke, mit Koordinatenkonvertierung von AX- auf AppKit-Bildschirmkoordinaten. Fällt bei fehlender oder unplausibler Position zwingend auf *Merklich* zurück.
- *ScreenBlock* mit allen sieben Sicherheitsregeln aus dem Bauplan. Live geprüft, jede Regel einzeln: automatische Auflösung nach ~10,5 Sekunden, sofortige Auflösung per Klick, sofortige Auflösung per Esc (< 1s), maximal 1 pro 30 Minuten unabhängig vom konfigurierten Mindestabstand.
- Globaler Notausgang (Cmd+Shift+Option+P, F-SBK-5): pausiert TalkRemind für 1 Stunde, löst eine aktive ScreenBlock sofort auf. Live ausgelöst und im Menü als "Pausiert (Notausgang) — 1 Stunde" bestätigt.
- Neuer Menüpunkt "Hinweisstil testen": löst jeden Stil ohne echten Tipplauf aus. Gedacht als Vorschau-Funktion für den Nutzer, war hier auch das Werkzeug, mit dem alles oben geprüft wurde.

**App-Lernen (F-ADP-3) und wöchentliche Zusammenfassung (F-STAT-3)** — jeder Hinweis wird jetzt nach 60 Sekunden entweder als "befolgt" oder "ignoriert" aufgelöst (vorher nur die befolgte Seite). Nach 5 ignorierten Hinweisen in derselben App schlägt ein Alert die Ausnahmeliste vor.

### Ein echter Fehler, live gefunden

`UNUserNotificationCenter` stürzt bei einem unsignierten `swift run`-Prozess ohne echtes App-Bundle hart ab (`NSInternalInconsistencyException: bundleProxyForCurrentProcess is nil`) — nicht nur unzuverlässig, wie zunächst in einem Kommentar vermutet, sondern ein vollständiger Prozessabsturz. Das wurde durch den routinemäßigen Live-Start nach dem Bauen sofort sichtbar: der Prozess verschwand, der Stacktrace lag im stdout-Log.

Behoben durch eine Prüfung auf `Bundle.main.bundleIdentifier` vor jedem Kontakt mit `UserNotifications` — bei fehlendem Bundle schaltet sich die Funktion mit einer klaren Log-Zeile selbst ab, statt zu crashen. In einer signierten, gebündelten `.app` (Bauplan Etappe 6) funktioniert sie ohne Codeänderung. Dies ist genau der Grund, warum das PRD verlangt, nach jeder Änderung tatsächlich zu starten statt nur zu kompilieren.

### Stand jetzt

**69 Tests, alle grün.** Die App läuft stabil über mehrere Neustarts, keine unerwarteten Abstürze mehr nach dem Fix oben. Fast der gesamte funktionale Umfang aus dem PRD ist gebaut:

| PRD-Abschnitt | Status |
|---|---|
| F-KEY (Tastenerfassung) | fertig, live geprüft |
| F-CNT (Zeichenzähler) | fertig, live geprüft |
| F-RUN (Tipplauf) | fertig, live geprüft |
| F-DICT (Diktat-Erkennung) | Stufen 1–3 codiert; Stufe 1/3 live bestätigt, Stufe 2 nicht (siehe unten) |
| F-TRG (Auslösung) | fertig, 23 Tests |
| F-BLK (Sperren) | fertig einschließlich Konferenzerkennung; Bildschirmfreigabe dokumentiert eingeschränkt |
| F-STY (Hinweisstile) | alle vier fertig, live geprüft |
| F-SBK (ScreenBlock-Sicherheit) | fertig, jede Regel einzeln live geprüft |
| F-SET (Einstellungen) | Regler, Stilwahl, Simulator, Ausnahmeliste fertig; Einzelwert-Feinjustierung (F-SET-2) fehlt noch |
| F-ADP (Lernender Anteil) | fertig |
| F-STAT (Statistik) | Popover, Export, Löschung fertig; wöchentliche Benachrichtigung fertig, aber ungetestet ohne signiertes Bundle |
| F-ONB (Onboarding) | fertig, live durchgeklickt |

### Was weiterhin fehlt

- **Echte Diktat-Probe mit FluidVoice** — der Nutzer hat dies bewusst auf später verschoben. Stufe 2 (synthetisches Einfügen) bleibt dadurch ungetestet an echten Apps.
- **F-SET-2** (Einzelwert-Feinjustierung unterhalb der vier Voreinstellungen) — die vier Rastpunkte decken den Normalfall ab, das Aufklappen einzelner Werte fehlt.
- **Lokalisierung Englisch (NF-7)** — die App ist komplett auf Deutsch gebaut, keine Zweisprachigkeit.
- **Signierung, Notarisierung, Sparkle-Updates, Lemon-Squeezy-Lizenzierung (Bauplan Etappe 6)** — nicht begonnen. Braucht ein Apple-Entwicklerkonto und Zertifikate, die hier nicht vorliegen. Die wöchentliche Benachrichtigung und potenziell andere macOS-Funktionen, die ein echtes Bundle voraussetzen, hängen daran.
- **Xcode-Projektdatei** — die App ist als Swift-Package gebaut (Begründung siehe Eintrag unten), lässt sich aber jederzeit mit `open Package.swift` in Xcode öffnen und von dort aus auch in ein `.xcodeproj` überführen, falls für die Signierung ein klassisches Projekt gebraucht wird.

### Wie man es selbst ausprobiert

```bash
cd TalkRemind
swift test    # 69 Tests
swift run     # startet die App; Menüleistensymbol erscheint oben rechts
```

Menüleisten-Menü → "Hinweisstil testen" zeigt jeden der vier Stile ohne zu warten. Log live verfolgen: `tail -f ~/Library/Logs/TalkRemind/talkremind.log`.

---

## 2026-09-15 (Fortsetzung) — Persistenz, Statistik-Popover, Einstellungsfenster mit Simulator

Seit dem letzten Eintrag hinzugekommen:

- **GRDB-Persistenz** (`TalkRemindCore/Database.swift`): Schema exakt nach Bauplan §4 (`typing_runs`, `nudges`, `dictation_events`, `speed_samples`, `minute_stats`). Jeder abgeschlossene Tipplauf, jede Auslöseentscheidung (auch unterdrückte, mit Grund) und jedes Diktat-Ereignis wird geschrieben. Live geprüft: Datei wird angelegt, Schema per `sqlite3`-CLI direkt kontrolliert und stimmt exakt.
- **Statistik-Popover** (F-STAT-1, Minimalversion): heutige getippte/diktierte Wörter und Anteil, erreichbar über das Menüleisten-Menü.
- **Rückspiel-Simulator** (`ReplaySimulator.swift`, F-SET-3): läuft `TriggerEvaluator` unverändert über gespeicherte `typing_runs` — bewusst keine zweite Logik, damit Vorhersage und Live-Verhalten nie auseinanderlaufen (Abnahmekriterium 8). 11 eigene Tests.
- **Einstellungsfenster** (F-SET-1): Der Vier-Stufen-Regler (Entspannt/Normal/Wachsam/Streng) und die Stilauswahl aus der ursprünglichen Anfrage sind jetzt eine echte Oberfläche, live verbunden mit dem Simulator-Ergebnis ("Mit dieser Einstellung hättest du in den letzten 7 Tagen N Hinweise bekommen…").

**Bei den eigenen Tests zwei Denkfehler gefunden und korrigiert** (nicht im Produktivcode, sondern in meinen Testerwartungen): Die Regel "höchstens 2 Hinweise pro App und Stunde" (F-BLK-7) hat in zwei Testfällen korrekt einen dritten Hinweis unterdrückt, den ich beim Schreiben des Tests nicht mitgerechnet hatte. Das ist ein gutes Zeichen für die Regel selbst — sie hat genau das getan, was sie soll, auch in einem Fall, den ich nicht vorbedacht hatte.

Stand jetzt: **62 Tests, alle grün.** App startet weiterhin sauber, keine neuen Abstürze oder Fehler im Log beobachtet.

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
    Database.swift            GRDB-Persistenz
    ReplaySimulator.swift     F-SET-3
    CalibrationPolicy.swift   F-ONB-4
  TalkRemindSensing/    OS-Schicht
    KeystrokeTap.swift        CGEventTap, Mensch/Injektion-Klassifikation
    FocusProbe.swift          AX-Zeichenzähler, Feldart, Caret-Position
    AudioProbe.swift          CoreAudio-Prozessliste (Mikrofonbelegung)
    ConferenceContextProbe.swift  F-BLK-5
    DictationDetector.swift   fasst Stufe 1/2/3 zusammen
    DictationAppsCatalog.swift  lädt dictation-apps.json
    Permissions.swift         Bedienungshilfen-Berechtigung
  TalkRemind/            die App selbst
    main.swift, AppDelegate.swift, StatusItemController.swift
    RunCoordinator.swift       verdrahtet Sensorik → Logik → Präsentation
    NudgePresenter.swift       alle vier Stile inkl. ScreenBlock-Sicherheitsregeln
    OnboardingWindowController.swift
    SettingsWindowController.swift
    StatsPopoverController.swift
    WeeklySummaryScheduler.swift
    Preferences.swift          UserDefaults-Wrapper
    DiagnosticsWindowController.swift  Live-Tail des Logs in einem Fenster
Tests/TalkRemindCoreTests/  69 Tests, alle grün
```

**Warum SPM statt `.xcodeproj`:** Für eine Menüleisten-App ohne Storyboards/Interface-Builder-Bindings ist ein Swift-Package vollständig ausreichend und lässt sich mit `swift build` / `swift test` / `swift run` direkt aus der Kommandozeile bauen, testen und starten — das war für den iterativen Prozess hier entscheidend, weil jede Änderung sofort geprüft werden kann, ohne Xcode-GUI. `open Package.swift` öffnet das Projekt trotzdem vollwertig in Xcode, falls das gewünscht ist.

### Was schon live geprüft ist (Grundlagen, siehe auch Einträge oben für Details)

- Bedienungshilfen-Berechtigung, CGEventTap-Klassifikation, Zustandsautomat, AX-Zeichenzähler, CoreAudio-Prozessliste — alles an echtem System-Verhalten bestätigt, nicht nur am Code gelesen.
- Ressourcenverbrauch durchgehend niedrig (0,0–0,9 % CPU, ~0,4 % Speicher), keine unkontrollierten Anstiege über mehrere Testläufe.

### Was noch nicht geprüft ist

- **Echtes Diktat mit einer installierten Diktier-App** (FluidVoice) — auf Wunsch des Nutzers auf später verschoben.
- Details zu Stufe 2 und der Erkennungsmatrix je Ziel-App: siehe `detection-matrix.md`.
