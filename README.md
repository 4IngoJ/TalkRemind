# TalkRemind

Eine macOS-Menüleisten-App, die erkennt, wenn du längere Texte tippst statt zu diktieren, und dich im richtigen Moment daran erinnert, deine Diktier-App zu nutzen.

## Status

In aktiver Entwicklung. Aktuelle Etappe: siehe [docs/PROGRESS.md](docs/PROGRESS.md).

## Konzeptdokumente

- [docs/marktrecherche.md](docs/marktrecherche.md) — Wettbewerb, Marktabschätzung, Positionierung
- [docs/anforderungsdokument.md](docs/anforderungsdokument.md) — Anforderungen (PRD)
- [docs/erkennungsdynamik.md](docs/erkennungsdynamik.md) — Wie Tippen und Diktat erkannt werden
- [docs/bauplan.md](docs/bauplan.md) — Technischer Bauplan
- [docs/detection-matrix.md](docs/detection-matrix.md) — Messergebnisse der Erkennung je App (Etappe 1)
- [docs/review-und-verbesserungen.md](docs/review-und-verbesserungen.md) — Review, Zielgruppe, Verbesserungskatalog
- [docs/design-brief.md](docs/design-brief.md) — Briefing für die gestalterische Überarbeitung
- [docs/preisgestaltung.md](docs/preisgestaltung.md) — Preisempfehlung und Begründung

## Vor jeder Änderung: Serena-Memories und Code-Graph prüfen

Zwei zusätzliche Wissensquellen liegen neben dem Code und werden vor jeder Implementierung konsultiert, nicht nur bei Bedarf nachgeschlagen:

- **Serena-Memories** (`.serena/memories/`) — dichte, nicht-offensichtliche Projektkonventionen (Threading-Grenzen, Settings-Schema-Evolution, F-BLK-Reihenfolge in `TriggerEvaluator` etc.). Einstieg: `mem:core`, von dort verlinkt.
- **CodeGraphContext-Graph** (`cgc`) — indizierter Aufruf-/Symbolgraph des Repos (Funktionen, Klassen, Call-Edges), abfragbar über die `CodeGraphContext`-MCP-Tools oder `cgc query`/`cgc diagram` auf der Kommandozeile.

Nach jedem Push, der Swift-Struktur ändert (neue Dateien, umbenannte Symbole, geänderter Call-Graph): Memories aktualisieren, wenn sich eine dort festgehaltene Konvention geändert hat, und den Graph neu indizieren:

```bash
cgc index .   # oder: cgc update
```

## Bauen

Das Projekt ist ein Swift Package, kein Xcode-Projekt — `swift build`/`swift test`/`swift run` funktionieren direkt aus dem Terminal, `open Package.swift` öffnet es trotzdem vollwertig in Xcode.

```bash
swift test              # 95 Tests
swift run               # startet die App direkt (kein echtes Bundle — siehe unten)
./Scripts/build-app.sh  # baut TalkRemind.app mit echter Bundle-ID, für Autostart/Benachrichtigungen
```

Erfordert macOS 14+, Xcode 16+ (bzw. eine Swift-6-Toolchain). Die App benötigt die Berechtigung "Bedienungshilfen", um Tastaturereignisse beobachten zu können (rein lesend, siehe Datenschutz-Abschnitt im PRD).

**`swift run` vs. `Scripts/build-app.sh`:** `swift run` ist am schnellsten für die Entwicklung, hat aber kein echtes App-Bundle — `Bundle.main.bundleIdentifier` ist `nil`, wodurch Start-bei-Anmeldung und die wöchentliche Benachrichtigung sich selbst mit einer klaren Logzeile abschalten, statt zu funktionieren oder abzustürzen. `Scripts/build-app.sh` baut `TalkRemind.app` mit echter Bundle-ID (`com.talkremind.app`), Icon und korrekt platziertem Ressourcen-Bundle — das ist der Weg, um diese Funktionen tatsächlich zu testen. Das App-Icon (`Scripts/AppIcon.icns`) ist ein programmatisch erzeugter Platzhalter (`Scripts/generate-icon.sh`), bis das Design-Briefing zu echtem Artwork führt.

**Achtung bei App-Neustarts während der Entwicklung:** macOS bindet die Bedienungshilfen-Berechtigung an die Code-Signatur. Ein Wechsel zwischen `swift run` und der gebauten `.app` (oder ein Neubau mit anderem Signatur-Zustand) zählt für TCC als neue Identität — die Berechtigung muss dann erneut erteilt werden.
