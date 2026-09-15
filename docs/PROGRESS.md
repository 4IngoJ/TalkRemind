# TalkRemind – Baufortschritt

Wird bei jedem nennenswerten Schritt aktualisiert. Neuester Eintrag oben.

---

## 2026-09-15 (siebte Runde) — Lizenzierung, Auto-Updates, Lokalisierung, erste Veröffentlichung

Drei der vier zuletzt offenen Punkte hat der Nutzer explizit gestrichen: Tages-Anschlagsbudget (V18), Kalender-Erkennung (V16) und Team-Auswertung (V20) werden nicht gebaut. Stattdessen kam ein neuer, größerer Auftrag: Lizenzierung und Auto-Update-Logik nach dem Muster von [sideschedule](https://github.com/4IngoJ/sideschedule)/[sideschedule-releases](https://github.com/4IngoJ/sideschedule-releases), plus Mehrsprachigkeit — und am Ende eine erste installierbare, signierte Veröffentlichung.

### Lizenzierung (Lemon Squeezy)

`LicenseManager.swift` ist die Logik von Sideschedules gleichnamiger Klasse, portiert auf reines AppKit statt SwiftUI/Combine (TalkRemind verwendet nirgends SwiftUI): 14-tägige Testphase, Lizenzschlüssel-Aktivierung über Lemon Squeezys gehostete License-API, Schlüssel im Schlüsselbund statt UserDefaults (übersteht eine Deinstallation), Hintergrundprüfung eines ungültigen Schlüssels, die ihn nie löscht — ein Netzwerkfehler darf niemals einen zahlenden Kunden aussperren, genau die Lehre, die im Sideschedule-Code dokumentiert ist.

`LicenseSectionView` (eine wiederverwendbare AppKit-Ansicht) taucht an zwei Stellen auf: als neue Kategorie "Lizenz" im Einstellungsfenster, und in einem eigenen `LicenseGateWindowController` — blockierend nach Ablauf der Testphase, informativ auf Abruf über den neuen Menüpunkt "Lizenz…". Nudges stoppen nach Testphasenende; die Tipplauf-Aufzeichnung läuft bewusst weiter, damit Statistik und Rückspiel-Simulator aussagekräftig bleiben.

Das Lemon-Squeezy-Produkt (Variante 2129273, Preis 4,99 €) hat der Nutzer selbst im bestehenden 4IngoJ-Store angelegt — die Lemon-Squeezy-API selbst kann kein Produkt erstellen. Der Checkout-Link ist aktuell noch der Testmodus-Link.

### Auto-Updates (Sparkle)

Ein eigenes EdDSA-Schlüsselpaar (Schlüsselbund-Account "talkremind", getrennt von Sideschedules Schlüssel) wurde erzeugt. `SPUStandardUpdaterController` sitzt in `AppDelegate`, ein neuer Menüpunkt "Nach Updates suchen…" ruft ihn auf. `SUFeedURL` zeigt auf ein neues öffentliches Repository, **4IngoJ/TalkRemind-releases** — TalkRemind selbst bleibt privat, genau wie bei sideschedule/sideschedule-releases: Quelltext und Vertriebskanal sind getrennt.

**Ein echter Fehler dabei gefunden:** `build-app.sh` legt die von Swift Package Manager erzeugte Ressourcen-Bundle für Debug-Builds bewusst im Wurzelverzeichnis der `.app` ab (das braucht der `swift run`-Pfad). `codesign` verweigert aber mit "unsealed contents present in the bundle root" jede Signatur, solange dort etwas außerhalb von `Contents/` liegt. Der von `xcodebuild` erzeugte Ressourcen-Zugriffscode für Release-Builds sucht ohnehin zuerst in `Contents/Resources` — dorthin verschoben für alles außer Debug, beide Fälle durch Lesen der tatsächlich generierten `resource_bundle_accessor.swift` bestätigt, nicht angenommen.

### Lokalisierung (6 Sprachen)

`Localization.swift` folgt demselben handgeschriebenen Tabellenmuster wie Sideschedule (kein `NSLocalizedString`/`.strings` — ein Swift-Package-Executable ohne Xcode-App-Target, und die Sprachumschaltung soll unabhängig von der Systemsprache funktionieren, was der Standardmechanismus ohne Zusatzaufwand nicht leistet). Deutsch, Englisch, Französisch, Spanisch, Italienisch, Portugiesisch — Systemsprache ist die Vorgabe, änderbar über eine neue Sprachauswahl im Einstellungsfenster (Allgemein). Jede Oberfläche ist umgestellt: Hinweistexte (alle zwölf rotierenden Varianten), Menü, Einstellungen, Onboarding, Statistik-Popover, Diagnose, die neue Lizenz-Oberfläche, die wöchentliche Zusammenfassungs-Benachrichtigung.

### Erste Veröffentlichung

Gebaut, signiert (Developer-ID-Zertifikat, bereits vorhanden von Sideschedule — dasselbe Zertifikat gilt für jede App desselben Entwicklerkontos), notarisiert und veröffentlicht: **[TalkRemind 0.1.0](https://github.com/4IngoJ/TalkRemind-releases/releases/tag/v0.1.0)** — DMG, Sparkle-Update-Zip und `appcast.xml`. Beide Download-URLs, die die App selbst anspricht (`SUFeedURL` und der Cask-Downloadpfad), wurden live gegen die veröffentlichte Version geprüft und lösen korrekt auf.

**Nicht selbst live geprüft:** Das fertige, signierte `.app`-Bundle ließ sich in dieser Sitzung nicht direkt starten — eine Sandbox-Einschränkung dieser Umgebung gegenüber dem Ausführen beliebiger GUI-Programme, kein Befund am Code selbst. Zur Absicherung lief dieselbe Lizenz-/Sparkle-/Lokalisierungs-Logik unverändert über `swift run` (dort uneingeschränkt erlaubt) sauber durch: korrekter Testphasen-Status, kein Absturz, reale Diktat-Erkennung während des Laufs beobachtet. Der entscheidende Test — Doppelklick auf die heruntergeladene DMG, Installation, erster Start — liegt beim Nutzer; siehe die mitgelieferte Testfallliste.

**97 Tests grün**, unverändert gegenüber der letzten Runde (diese Arbeit betraf ausschließlich den App-Layer, nicht TalkRemindCore).

---

## 2026-09-15 (sechste Runde) — Design-Import umgesetzt: alle sechs Oberflächen

Der zuvor blockierte Design-Import (`/design-login`, siehe letzter Eintrag) war inzwischen erledigt; dieser Durchlauf hat das importierte Claude-Design-Projekt (`claude.ai/design/p/f8ac4890-006c-41f5-984c-fa882739efed`, lokal unter [docs/design-import/](design-import/) gesichert) vollständig in AppKit-Code übersetzt, in der im Briefing vorgegebenen Reihenfolge:

- **Design-Tokens** ([DesignTokens.swift](../Sources/TalkRemind/DesignTokens.swift)) — die eine feste Akzentfarbe des Redesigns plus Status-Farben, aus oklch in sRGB übersetzt (händisch abgeschätzt, macOS 14 kennt kein oklch). Additiv: die bestehenden semantischen Systemfarben bleiben überall sonst unverändert.
- **Hinweis** — echtes Mikrofon-Icon plus Hotkey-Badge statt Emoji-Präfix, dazu die zuvor fehlende "esc"-Andeutung.
- **Statistik-Popover** — komplett neu: Zeitersparnis-Kopfzahl zuerst, Diktat-Anteil als Balken, 7-Tage-Wochenverlauf (neue `Database.dailyBreakdown(days:)`-Abfrage, zwei neue Tests), Serie-Badge, Link zu den Einstellungen. Kein Link zum "Wochenrückblick" — dieses Fenster (V14) existiert noch nicht, und nichts wird vorgetäuscht, was es nicht gibt.
- **Einstellungsfenster** — von einer 400×720 gestapelten Spalte auf eine Seitenleiste mit sechs Kategorien umgestellt (760×580), nach demselben Container-Tausch-Muster, das das Onboarding schon für seine Seiten nutzt. Hinweisstil ist jetzt eine echte Radio-Gruppe mit "Vorschau ansehen"; die Ausnahmeliste hat einen App-Auswähler (laufende Apps) statt eines Freitextfelds für Bundle-IDs.
- **Onboarding** — vier Fortschrittspunkte zwischen Zurück/Weiter ergänzt.
- **Menüleistensymbol** — V12 (Tagesring), in der vierten Runde bewusst auf den Design-Pass verschoben, ist jetzt gebaut: ein selbst gezeichnetes `NSImage` zeigt einen dünnen Ring um das Mikrofon-Symbol, gefüllt nach dem heutigen Diktat-Anteil, flach bei fehlender Berechtigung oder Pause. Ein 60-Sekunden-Timer hält ihn aktuell.
- **Diagnoseansicht** — zweigeteilt: ein neuer In-Memory-Ringpuffer (`RunCoordinator.recentTriggerChecks`, letzte 50 Prüfungen) füllt eine lesbare Tabelle oberhalb des unveränderten rohen Log-Tails.

**97 Tests grün** (2 neue: `dailyBreakdown`). Jede Etappe einzeln committet, mit `swift build`/`swift test`/`swift run` nach jeder Änderung geprüft — die App startet und läuft in allen sechs Fällen fehlerfrei, ohne neue Log-Fehler.

**Nicht live sichtgeprüft:** Die automatisierte GUI-Kontrolle wurde für diese Sitzung nicht freigegeben (Vollbild-Zugriff abgelehnt), und `TalkRemind` läuft ohne echtes App-Bundle nur als Menüleisten-Prozess ohne Dock-Fenster — dafür haben die verfügbaren Automatisierungswerkzeuge keinen verlässlichen Zugriff. Pixelgenaue Prüfung (Layout, Farben in hell/dunkel, der Ring-Bogenwinkel, die Seitenleisten-Interaktion) steht als Live-Check am Gerät noch aus, genau wie es das PRD für UI-Änderungen verlangt.

**Ein unabhängiger Fund, nicht Teil dieses Auftrags:** `CalibrationPolicyTests.testHeavyTyperGetsAStricterSuggestionThanLightTyper` ist zeitabhängig (Mitternachts-Überlauf bei `Date()`-Offsets) und schlägt zu bestimmten Tageszeiten fehl — bestätigt auch auf dem Stand vor dieser Runde, also nicht durch diese Änderungen verursacht. Als separate Aufgabe ausgelagert statt hier nebenbei mitbehoben.

### Bewusst nicht angefasst

- **App-Icon (`.icns`)** — Briefing und Mockup markieren es beide als Platzhalter; es gibt keinen Icon-Entwurf zum Importieren.
- **Lizenzstatus im Allgemein-Bereich** — das Mockup zeigt eine Badge dafür, aber es gibt noch kein Lizenzierungssystem im Code (Bauplan-Etappe 6 nicht begonnen).

---

## 2026-09-15 (fünfte Runde) — F-TRG-2 (Slow-Writer-Auslöser) verdrahtet

Der in der letzten Runde festgehaltene Fund ist jetzt behoben: `TriggerEvaluator.evaluateSlowWriter` war fertig codiert und getestet, wurde aber von `RunCoordinator` nirgends aufgerufen. Ein Nutzer, der stetig, aber nie in einem langen Zug tippt, wurde dadurch nie erkannt.

`RunCoordinator` führt jetzt pro App einen rollierenden 5-Minuten-Akkumulator (`SlowWriterAccumulator`: Zeichen, aktive Tippsekunden, Fensterstart). Jeder menschliche Zeichen-Keystroke aktualisiert ihn und ruft `evaluateSlowWriter` auf — unabhängig vom laufenden `TypingRunMachine`-Zustand, denn genau das ist der Punkt: kurze Bursts, die einzeln nie den Hauptauslöser erreichen, sollen sich über das Fenster aufsummieren. Aktive Sekunden zählen nur, wenn die Lücke zwischen zwei Zeichen unter der konfigurierten Pausentoleranz liegt, damit Leerlauf nicht als Tippzeit durchgeht. Das Fenster setzt sich nach 5 Minuten oder nach einem ausgelösten Hinweis zurück; die Einmal-pro-Stunde-Sperre sitzt bereits in `TriggerEvaluator` und wurde nicht verändert.

Die Kontext-Konstruktion (`Context(bundleID:...)`) war zuvor inline in `evaluateTrigger` dupliziert und ist jetzt in `makeContext(bundleID:snapshot:)` zusammengefasst, von beiden Auslösepfaden genutzt.

**95 Tests weiterhin grün** (TriggerEvaluator-seitig unverändert, keine neuen Core-Tests nötig — die Logik dort war schon getestet, es fehlte nur der Aufruf). Live geprüft: `swift build` und `swift run` starten fehlerfrei, Log zeigt normalen Start ohne neue Fehler oder Abstürze. Ein echter Slow-Writer-Durchlauf ließe sich nur mit echten, nicht synthetisch injizierten Tastatureingaben auslösen (`KeystrokeSource.human` vs. `.injected` ist Absicht, kein Testartefakt) — das bleibt für eine Live-Sitzung mit dem Nutzer am Gerät offen.

### Weiterhin offen

- **Design-Import** — weiterhin blockiert auf `/design-login` in einer interaktiven Sitzung (siehe letzter Eintrag).
- **V8, V12, V14, V16–V20** — unverändert auf den Design-Pass verschoben, siehe letzter Eintrag.

---

## 2026-09-15 (vierte Runde) — Verbesserungskatalog umgesetzt (V1–V7, V9–V11, V13, V4, V15-Kern)

Umsetzung von [docs/review-und-verbesserungen.md](review-und-verbesserungen.md). Alle Änderungen ohne UI-Prüfung am laufenden Gerät committet — der Nutzer arbeitet parallel am Mac, UI-Prüfung folgt separat.

### Umgesetzt

- **V1 Einstellungen persistieren** — der schwerwiegendste Fund aus dem Review. `SettingsStore` (Core) schreibt/liest JSON in Application Support, atomar, mit Rückfall auf Defaults bei defekter Datei. Dabei einen zweiten, subtileren Fehler *vor* dem Scharfwerden gefunden: die alte Onboarding-Stil-Übernahme hätte bei jedem Start die gespeicherten Einstellungen überschrieben. Jetzt nur beim allerersten Start ohne vorhandene `settings.json`.
- **V2 Start bei Anmeldung** — `LaunchAtLogin` um `SMAppService.mainApp`, im Onboarding standardmäßig aktiviert vorgeschlagen, im Einstellungsfenster als Checkbox (deaktiviert mit Erklärung im unsignierten Entwicklungsbuild).
- **V3 Ruhezeiten** — die tote `quietHoursActive`-Fahne aus dem Review ist jetzt `QuietHours` mit echter Zustandsfunktion (Mitternachts-Wraparound getestet) und einer Oberfläche im Einstellungsfenster.
- **V4 Echtes App-Bundle** — `Scripts/build-app.sh` baut `TalkRemind.app` mit Bundle-ID, Info.plist, Platzhalter-Icon. Der Ressourcen-Bundle-Pfad wurde am tatsächlich generierten `resource_bundle_accessor.swift` verifiziert statt geraten (`Bundle.main.bundleURL`, nicht `Contents/Resources`). Das Icon selbst hatte einen Rendering-Fehler (Tint-Maskierung gegen bereits opaken Hintergrund füllte die Fläche komplett weiß), live per Vorschau gefunden und behoben.
- **V5 Esc-Schlummern** — Esc während Merklich/Textfield sichtbar ist schläfert die App 30 Minuten, ein zweites Esc binnen 1,5s eskaliert auf "für heute". Bug dabei gefunden und behoben: ohne Bereinigung wäre der globale Esc-Monitor nach jedem Hinweis unbegrenzt aktiv geblieben und hätte einen späteren, unabhängigen Esc-Druck fälschlich als Schlummer-Befehl gewertet.
- **V6 Linksklick zeigt Statistik direkt** — Rechtsklick (oder Ctrl-Klick) öffnet weiterhin das Menü.
- **V7 Pausieren mit Zeitoptionen** — `Settings.pausedUntil` (eine Uhrzeit) ersetzt das alte `globallyPaused: Bool`, gemeinsam genutzt vom Notausgang und einem neuen Pausen-Untermenü (30 Min / 2 Std / bis heute Abend / bis morgen / bis auf Weiteres / Fortsetzen).
- **V9 Onboarding verschlankt** — bei genau einer installierten Diktier-App eine Bestätigungszeile statt Auswahlliste.
- **V10 Sofortiges Erfolgserlebnis** — der Diktat-Test im Onboarding rechnet jetzt Mikrofon-Dauer × Sprechgeschwindigkeit gegen geschätzte Tippzeit, als Schätzung gekennzeichnet.
- **V11 KI-Chat-Schwelle** — `Context.isAIChatContext` senkt die Zeichenschwelle für Claude Desktop/ChatGPT/Perplexity (Standard: halbiert).
- **V13 Echte Zeitersparnis** — `speed_samples` wurde seit Baubeginn nirgends befüllt (reine Blindstelle). Jetzt zeichnet `DictationDetector` bei jedem Stufe-3-Ereignis eine echte Mikrofon-Dauer auf, `RunCoordinator` schreibt echte (Wörter, Sekunden)-Paare für getippt und diktiert, `Database.timeSaved(...)` liefert `nil` unter der 2.000-Wörter-Schwelle statt einer unbelegten Zahl. Das Statistik-Popover zeigt "Diese Woche X Minuten gespart" als Überschrift.
- **V15 (Kern)** — `Settings.perAppOverrides` (Stil/Empfindlichkeit/Deaktivierung je App) vollständig in `TriggerEvaluator` verdrahtet und getestet. Keine Oberfläche dafür gebaut — das Einstellungsfenster wird ohnehin bald neu gestaltet (siehe design-brief.md), eine weitere handgesetzte AppKit-Ansicht dafür wäre absehbar Wegwerfarbeit.

**95 Tests, alle grün** (20 neue in dieser Runde: QuietHours, Snooze, KI-Schwelle, Overrides, SettingsStore, Zeitersparnis).

### Bewusst nicht umgesetzt

- **V8 Hotkey automatisch lernen** — verworfen, nicht nur verschoben. Um zu lernen, welche Tastenkombination ein Diktat auslöst, müsste `KeystrokeTap` den Keycode eines `modifierCombo`-Ereignisses aus der Klassifikationsfunktion herausreichen. Das steht im direkten Widerspruch zur härtesten Datenschutz-Invariante des Projekts (Models.swift: "keycode never leaves classify()"). Eine saubere Lösung bräuchte eine eigene Entwurfsrunde, die genau begründet, warum ein Shortcut-Keycode etwas anderes ist als ein Zeicheninhalt — nicht in dieser Runde nebenbei entschieden.
- **V12 Menüleistensymbol mit Tagesring** — aufwendige eigene Core-Graphics-Zeichnung für eine Ansicht, die der Design-Pass ohnehin anfassen wird.
- **V14 Wochenrückblick als Fenster** — die Benachrichtigung (F-STAT-3) existiert bereits; das Fenster ist eine Erweiterung, keine Korrektur, und wartet auf den Design-Pass.
- **V16 Kalender-Erkennung** — im Verbesserungsdokument selbst als "optional, später" markiert.
- **V17 Lesbare Diagnoseansicht** — bestehende Rohlog-Ansicht deckt die Funktion ab, nur nicht komfortabel; ebenfalls Design-Pass-Kandidat.
- **V18–V20** — im Verbesserungsdokument selbst als "später" eingestuft.

Ein zusätzlicher Fund, nicht aus dem Review-Dokument: **F-TRG-2 (Slow-Writer-Auslöser) ist im PRD spezifiziert und in `TriggerEvaluator.evaluateSlowWriter` implementiert und getestet — aber `RunCoordinator` ruft ihn nirgends auf.** Wer stetig, aber nie in einem langen Zug tippt, wird also nie erkannt. Nicht behoben in dieser Runde (bräuchte einen neuen rollierenden 5-Minuten-Zähler pro App in `RunCoordinator`), aber hier festgehalten, damit es nicht verloren geht.

### Blockiert: Design-Import

Der Auftrag, das Claude-Design-Projekt (`claude.ai/design/p/f8ac4890-...`) zu importieren, ließ sich nicht ausführen: Das dafür nötige `DesignSync`-Werkzeug verlangt eine Design-Autorisierung, die `/design-login` erteilt — und dieser Befehl läuft nicht in einer nicht-interaktiven Sitzung wie dieser. Um fortzufahren, entweder `/design-login` einmal in einer interaktiven Claude-Code-Sitzung auf diesem Rechner ausführen (die Autorisierung gilt danach auch hier), oder die Projektdateien direkt bereitstellen.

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
