# TalkRemind – Technischer Bauplan

Version 2.0 · 15. September 2026

Für den umsetzenden Agenten. Lies zuerst `anforderungsdokument.md` (besonders 2, 4.5, 4.7) und `erkennungsdynamik.md`. Dieses Dokument sagt, wie es gebaut wird, nicht was.

---

## 1. Technische Entscheidungen

| Thema | Entscheidung | Begründung |
|---|---|---|
| Sprache | Swift 6, strict concurrency | Zugriff auf CoreGraphics, CoreAudio, Accessibility |
| UI | SwiftUI für Popover, Einstellungen, Onboarding; AppKit für alle Hinweisfenster | Ein nicht aktivierendes Panel lässt sich in reinem SwiftUI nicht zuverlässig bauen |
| Ziel | macOS 14.0+ | `kAudioHardwarePropertyProcessObjectList` ab 14.2 stabil, darunter Stufe-2-Fallback |
| App-Typ | `LSUIElement = true` | Kein Dock-Symbol |
| Persistenz | SQLite über GRDB | Leichtgewichtig, migrierbar, prüfbar |
| Vertrieb | Direkt, Developer ID, notarisiert, Sparkle 2 | Event-Tap und Bedienungshilfen sind im App-Store-Sandkasten nicht erlaubt |
| Lizenzen | Lemon Squeezy License API | |
| Tests | XCTest; Erkennungslogik gegen aufgezeichnete Ereignisströme | |

Sandbox aus, Hardened Runtime an. Berechtigungen: Bedienungshilfen (Event-Tap und AX-Abfragen), Eingabeüberwachung. **Kein Mikrofonzugriff** — die App hört nie zu, sie fragt nur ab, welcher Prozess das Mikrofon belegt.

---

## 2. Modulschnitt

```
TalkRemind/
├─ App/
│  ├─ AppDelegate            Lebenszyklus, Berechtigungs-Gate
│  └─ StatusItemController   Menüleistensymbol, Zustände, Dezent-Animation
├─ Sensing/
│  ├─ KeystrokeTap           CGEventTap, Mensch/Injektion, Ringpuffer
│  ├─ FocusProbe             Vordergrund-App, AX-Fokuselement, Rolle, Secure Input
│  ├─ CharCountProbe         kAXNumberOfCharactersAttribute, Sprungerkennung
│  ├─ AudioProbe             Welcher Prozess belegt die Audioeingabe
│  └─ DictationDetector      Fasst Stufe 1/2/3 zu einem Diktat-Ereignis zusammen
├─ Engine/
│  ├─ TypingRunMachine       Zustandsautomat aus erkennungsdynamik.md 2.4
│  ├─ TriggerEvaluator       Auslösebedingung F-TRG
│  ├─ BlockChain             Sperren F-BLK in fester Reihenfolge
│  ├─ AdaptivePolicy         Gewöhnungsschutz, Rückzug, App-Lernen
│  └─ Stats                  Aggregation, Serien, Zeitersparnis
├─ Presentation/
│  ├─ NudgePresenter         Wählt Stil, erzwingt Rückfallebenen
│  ├─ SubtleHint             Dezent
│  ├─ HUDHint                Merklich
│  ├─ CaretHint              Textfield (+ Rückfall auf HUDHint)
│  └─ BlockHint              ScreenBlock (+ alle Sicherheitsregeln F-SBK)
├─ UI/
│  ├─ Popover                Dashboard
│  ├─ Settings               inkl. Rückspiel-Simulator
│  ├─ Onboarding             4 Schritte
│  └─ Diagnostics            versteckte Support-Ansicht
├─ Data/                     GRDB-Schema, Migrationen, Export, Löschung
├─ Licensing/                Lemon Squeezy, Testphase, Offline-Toleranz
└─ Resources/
   └─ dictation-apps.json    Bundle-IDs, Einfügeweg, Stufe, Hotkey-Hinweis
```

**Datenfluss, streng einseitig:** `Sensing` schreibt in einen `AsyncStream` → `Engine` konsumiert und entscheidet → `Presentation` führt aus. Sensing kennt Presentation nicht. Engine kennt AppKit nicht.

---

## 3. Kernmechaniken

### 3.1 KeystrokeTap

`CGEvent.tapCreate` mit `place: .cgSessionEventTap`, `options: .listenOnly`, Maske `keyDown | flagsChanged`. Eigener Thread mit eigenem RunLoop, nie der Main-Thread.

Im Callback passiert genau dies, in dieser Reihenfolge:

1. `IsSecureEventInputEnabled()` → bei `true` sofort zurück, nichts zählen.
2. `.eventSourceStateID` und `.eventSourceUnixProcessID` lesen → Klassifikation menschlich/injiziert.
3. Keycode auf Klasse abbilden (Zeichen / Löschen / Navigation / Modifier) → Keycode danach verworfen.
4. Einen 16-Byte-Datensatz in einen lock-freien Ringpuffer schreiben.

Kein Datenbankzugriff, keine Allokation, kein Logging. Der Ringpuffer wird alle 100 ms vom Engine-Aktor geleert.

`tapEnable` erneut aufrufen bei `.tapDisabledByTimeout` und `.tapDisabledByUserInput`. Das passiert im Alltag und ist der häufigste Grund, warum solche Apps „irgendwann nicht mehr gehen".

Wird die Bedienungshilfen-Berechtigung zur Laufzeit entzogen, lässt sich der Tap nicht ohne Neustart reaktivieren. Das ist zu erkennen und im Menüleistensymbol sowie im Popover zu zeigen — nicht still ins Leere laufen.

### 3.2 FocusProbe und CharCountProbe

Beide asynchron, beide mit einem Cache, der höchstens 2 Sekunden alt sein darf. AX-Aufrufe blockieren; sie dürfen niemals im Event-Tap-Thread stehen.

`FocusProbe` liefert: Bundle-ID, Rolle des fokussierten Elements (`AXTextArea` / `AXTextField` / unbekannt), Secure-Input-Zustand.

`CharCountProbe` liest ausschließlich `kAXNumberOfCharactersAttribute`. **`kAXValueAttribute` wird im gesamten Projekt nicht aufgerufen.** Das ist mit einem Lint-Test abzusichern, der bei einem Vorkommen im Quelltext fehlschlägt.

Taktung: 500 ms bei aktivem Lauf, 2 s sonst. Zeigt die Messung in Etappe 1 spürbare Last, wird die Abtastung an die Tastaturaktivität gekoppelt statt an eine feste Uhr.

### 3.3 DictationDetector

Eigener Aktor, der drei Eingänge zusammenführt und eine `DictationEvent`-Struktur ausgibt: Zeitpunkt, Bundle-ID der Ziel-App, Diktier-App, Wortzahl, verwendete Stufe, Verlässlichkeit.

- **Stufe 1:** CharCountProbe meldet Sprung > 25 ohne entsprechende menschliche Anschläge im selben Intervall.
- **Stufe 2:** KeystrokeTap meldet injiziertes Cmd+V; PID über `NSRunningApplication(processIdentifier:)` auf Bundle-ID auflösen; gegen `dictation-apps.json` prüfen.
- **Stufe 3:** AudioProbe meldet Beginn und Ende der Eingabebelegung durch einen bekannten Diktier-Prozess.

AudioProbe nutzt `kAudioHardwarePropertyProcessObjectList`, je Objekt `kAudioProcessPropertyIsRunningInput` und die PID. Sauber auf echte App-Prozesse filtern — auf manchen Systemen erscheinen `coreaudiod` und Systemdienste in der Liste. Abfrage im Sekundentakt während eines Laufs, sonst alle 5 Sekunden.

### 3.4 TypingRunMachine

Reiner Zustandsautomat ohne Systemzugriffe, direkte Umsetzung des Diagramms aus `erkennungsdynamik.md` 2.4. Eingang: klassifizierte Anschläge, Fokuswechsel, Einfügungen, Uhr. Ausgang: `RunStarted`, `RunUpdated`, `RunEnded`, jeweils mit Zeichenzahl und Dauer.

Die Uhr wird injiziert, nicht `Date()` aufgerufen. Sonst sind die Tests nicht deterministisch.

### 3.5 TriggerEvaluator und BlockChain

Zwei reine Funktionen, vollständig ohne Nebenwirkungen — das Herzstück und der am besten getestete Teil des Projekts.

```swift
func evaluate(
  run: TypingRun,
  context: Context,
  history: NudgeHistory,
  settings: Settings,
  now: Date
) -> TriggerDecision   // .silent(reason: BlockReason) | .nudge(style: Style, text: String)
```

`BlockChain` prüft F-BLK-1 bis F-BLK-9 in genau dieser Reihenfolge und gibt beim ersten Treffer den Grund zurück. Jeder Sperrgrund wird in `nudges.suppressed_by` protokolliert — das speist die Diagnoseansicht und macht Support-Fälle in Minuten statt Stunden lösbar.

**Testvorgabe:** je ein Unit-Test pro Sperre mit Grenzfall, plus Tests für beide Auslöser aus F-TRG-1 und F-TRG-2, plus Tests für die Stil-Rückfallebenen. Diese Datei rechtfertigt eine Abdeckung nahe 100 %.

### 3.6 Die vier Hinweisstile

Gemeinsame Basis: `NSPanel` mit `styleMask: [.borderless, .nonactivatingPanel]`, `level: .statusBar`, `collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]`, `animationBehavior: .utilityWindow`. `becomesKeyOnlyIfNeeded = true`, `canBecomeKey` überschrieben auf `false`.

**Dezent** — kein Fenster. `StatusItemController` tauscht das Symbol und animiert. Bei aktivem „Bewegung reduzieren" wird nur die Farbe gewechselt, ohne Puls.

**Merklich** — Panel unter der Menüleiste auf dem Bildschirm mit dem aktiven Fenster. `ignoresMouseEvents = true` außerhalb der Schlummer-Schaltfläche.

**Textfield** — Position über `kAXInsertionPointLineNumber` und `kAXBoundsForRange` am Einfügepunkt. Die Abfrage läuft mit einer harten Zeitschranke von 120 ms; läuft sie ab oder liefert unplausible Koordinaten (außerhalb der Bildschirmfläche, Nullgröße), wird ohne Umweg `HUDHint` gezeigt. Die Rückfallrate je App wird gezählt und in der Diagnoseansicht angezeigt.

**ScreenBlock** — Panel in Bildschirmgröße, halbtransparent. Sicherheitsregeln F-SBK-1 bis F-SBK-7:
- Eine `DispatchWorkItem`-Uhr auf 10 Sekunden wird **vor** dem Einblenden gesetzt, nicht danach.
- Esc über `NSEvent.addGlobalMonitorForEvents(matching: .keyDown)`, ergänzt um einen lokalen Monitor.
- Gegen den Absturzfall: Das Panel trägt eine zweite, unabhängige Auflösungsuhr in einem separaten Watchdog, der auch dann feuert, wenn der Hauptaktor hängt. Vor dem Einblenden wird geprüft, ob der Watchdog läuft; tut er das nicht, wird auf *Merklich* zurückgefallen.
- Notausgang als `NSEvent`-Monitor auf ein festes globales Kürzel.

**Zwingender Test:** 1.000 simulierte Anschläge während eines sichtbaren Hinweises jedes Stils, Zielwert 1.000 angekommene Zeichen. Kein verschlucktes Zeichen, in keinem Stil.

---

## 4. Datenbankschema

```sql
CREATE TABLE minute_stats (
  minute_start   INTEGER NOT NULL,
  bundle_id      TEXT    NOT NULL,
  human_chars    INTEGER NOT NULL DEFAULT 0,
  injected_chars INTEGER NOT NULL DEFAULT 0,
  dictation_ms   INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (minute_start, bundle_id)
);

-- Grundlage des Rückspiel-Simulators: jeder Lauf, auch ohne Hinweis
CREATE TABLE typing_runs (
  id           INTEGER PRIMARY KEY,
  started_at   INTEGER NOT NULL,
  ended_at     INTEGER NOT NULL,
  bundle_id    TEXT    NOT NULL,
  chars        INTEGER NOT NULL,
  field_kind   TEXT    NOT NULL,   -- 'area' | 'field' | 'unknown'
  after_paste  INTEGER NOT NULL,   -- 1 = Korrekturfenster
  nudged       INTEGER NOT NULL
);
CREATE INDEX idx_runs_time ON typing_runs(started_at);

CREATE TABLE nudges (
  id            INTEGER PRIMARY KEY,
  at            INTEGER NOT NULL,
  bundle_id     TEXT    NOT NULL,
  style         TEXT    NOT NULL,
  fell_back     INTEGER NOT NULL DEFAULT 0,
  suppressed_by TEXT,
  followed      INTEGER
);

CREATE TABLE dictation_events (
  at         INTEGER NOT NULL,
  bundle_id  TEXT    NOT NULL,
  source_app TEXT    NOT NULL,
  words      INTEGER NOT NULL,
  tier       INTEGER NOT NULL,
  confidence REAL    NOT NULL
);

CREATE TABLE speed_samples (
  at      INTEGER NOT NULL,
  mode    TEXT    NOT NULL,        -- 'typed' | 'dictated'
  words   INTEGER NOT NULL,
  seconds REAL    NOT NULL
);
```

Aufbewahrung: `typing_runs` 30 Tage (mehr braucht der Simulator nicht), `minute_stats` 400 Tage mit Verdichtung auf Tageswerte, `nudges` und `dictation_events` 90 Tage.

Der Rückspiel-Simulator läuft `TriggerEvaluator` und `BlockChain` **unverändert** über die gespeicherten Läufe. Keine zweite Implementierung der Logik — sonst weichen Vorhersage und Wirklichkeit auseinander, und Abnahmekriterium 8 ist nicht zu halten.

---

## 5. Reihenfolge der Umsetzung

**Etappe 1 — Erkennungsmatrix (2–3 Tage)**
Menüleisten-Gerüst, Berechtigungs-Gate, KeystrokeTap mit Klassifikation, CharCountProbe, AudioProbe, rohe Diagnoseansicht mit Live-Ereignisstrom. Keine Hinweise, keine Datenbank.

Ergebnis ist `docs/detection-matrix.md`: für jede Diktier-App der Einfügeweg und die wirksame Stufe; für die wichtigsten Ziel-Apps (Mail, Slack, Chrome, Safari, Notion, Obsidian, Bear, Word) ob `kAXNumberOfCharactersAttribute` und `kAXBoundsForRange` brauchbare Werte liefern.

*Abbruchkriterium: Lässt sich Diktat bei Wispr Flow, superwhisper und Apple Diktat nicht zuverlässig erkennen, wird der Ansatz überdacht, bevor irgendetwas anderes entsteht.*

**Etappe 2 — Engine ohne Oberfläche (2–3 Tage)**
TypingRunMachine, TriggerEvaluator, BlockChain, AdaptivePolicy, vollständige Unit-Tests, GRDB-Schema. Die Entscheidungen laufen sichtbar in der Diagnoseansicht auf, aber es erscheint noch kein Hinweis. Ab hier sind Auslöseschwellen anhand echter eigener Nutzung überprüfbar, ohne dass irgendjemand gestört wird.

**Etappe 3 — Statistik und Simulator (2 Tage)**
Popover mit Tages- und Wochenwerten, Geschwindigkeitsmessung, Rückspiel-Simulator. Der Simulator vor den Hinweisen, weil er die Schwellen kalibriert.

**Etappe 4 — Die vier Stile (3–4 Tage)**
NudgePresenter, alle vier Stile, Rückfallebenen, Schlummern, Wirksamkeitsmessung, der Fokus-Test über 1.000 Anschläge, alle ScreenBlock-Sicherheitsregeln.

**Etappe 5 — Rundung (3 Tage)**
Onboarding mit Kalibrierungsphase, Einstellungen, Ausnahmeliste, Regeln je App, Lokalisierung, Export und Löschung, wöchentliche Zusammenfassung.

**Etappe 6 — Auslieferung (2 Tage)**
Signierung, Notarisierung, Sparkle-Feed, Lemon Squeezy, Landingpage, Datenschutzseite mit dem Quelltextausschnitt aus F-ONB-2.

Zwischen Etappe 4 und 5 mindestens eine Woche Eigennutzung im Alltag. Die Werte der vier Rastpunkte sind Ausgangswerte, keine Wahrheiten — sie werden danach korrigiert.

Summe: rund 15 Arbeitstage bis zur auslieferbaren Version.

---

## 6. Stolpersteine

- macOS entzieht die Bedienungshilfen-Berechtigung bei jedem neuen Signaturzustand. Im Debug-Build eine stabile Signatur verwenden, sonst kostet das jeden Durchlauf fünf Minuten.
- `AXIsProcessTrustedWithOptions` mit Prompt darf nur einmal aufgerufen werden, sonst öffnen sich die Systemeinstellungen mehrfach.
- `kAXNumberOfCharactersAttribute` fehlt in vielen Electron- und Web-Oberflächen. Das ist kein Fehler, sondern der Normalfall für Stufe 2 und 3.
- Mehrere Bildschirme, gemischte Auflösungen und Vollbildmodus brechen die Fensterpositionierung gern. Früh und auf echter Hardware testen.
- Ein `nonactivatingPanel` kann trotz aller Einstellungen Fokus ziehen, wenn es ein fokussierbares Steuerelement enthält. Die Schlummer-Schaltfläche braucht `refusesFirstResponder = true`.
- Der globale Esc-Monitor für ScreenBlock funktioniert nur mit erteilter Bedienungshilfen-Berechtigung. Fehlt sie, darf ScreenBlock gar nicht erst angeboten werden.

---

## 7. Was in Version 1.0 bewusst fehlt

iOS, Windows, Team-Dashboard, Cloud-Sync, ortsbasierte Regeln, Kalenderanbindung für Ruhezeiten, Integration mit einzelnen Diktier-Apps über deren Schnittstellen. Alles begründbar, nichts davon entscheidet, ob das Produkt funktioniert.
