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

## Bauen

```bash
open TalkRemind.xcodeproj
```

Erfordert macOS 14+, Xcode 16+. Die App benötigt die Berechtigung "Bedienungshilfen", um Tastaturereignisse beobachten zu können (rein lesend, siehe Datenschutz-Abschnitt im PRD).
