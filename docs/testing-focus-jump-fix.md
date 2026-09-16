# Testfälle: Falsch erkanntes Diktat durch Fokuswechsel

Hintergrund: Am 16.09.2026 zeigte das Statistik-Popover 92 % Diktat-Anteil (19.292 "diktierte" Wörter), obwohl an dem Tag nur getippt wurde. Ursache: `pollCharCount()` verglich die Zeichenzahl des fokussierten Feldes rein appweise — wechselte der Fokus innerhalb derselben App auf ein anderes Feld mit mehr Zeichen (andere E-Mail, anderer Chat, anderer Tab), sah das wie ein riesiger Diktat-Einfügevorgang aus. Ein einzelner Outlook-Fokuswechsel wurde so als 854-Wörter-Diktat gezählt, das nie stattfand.

Der Fix (`FocusProbe.swift`, `RunCoordinator.pollCharCount`) vergleicht jetzt die Identität des fokussierten AX-Elements (`CFEqual`) und überspringt die Sprung-Erkennung, sobald sich das fokussierte Element seit der letzten Messung geändert hat — genau wie in `erkennungsdynamik.md` §3 spezifiziert ("das fokussierte Element … springt").

Alle Tests unten am neu installierten `/Applications/TalkRemind.app` (bereits mit dem Fix neu gestartet). Diagnose-Fenster (Menü → "Diagnose anzeigen…") währenddessen offen lassen — das untere rohe Protokoll zeigt sofort, ob "tier-1 char-count jump detected" auftaucht.

## 1. Der ursprüngliche Fehler — jetzt weg

- [ ] Outlook (oder Mail) öffnen, zwischen zwei unterschiedlich langen E-Mails hin- und herklicken, **ohne zu tippen** — mehrfach wiederholen
- [ ] Diagnose-Protokoll zeigt **keine** "tier-1 char-count jump"-Zeile für diese Wechsel
- [ ] Statistik-Popover: "Heute diktiert" bleibt bei 0 (oder dem tatsächlichen Wert), steigt nicht durch das bloße Klicken

## 2. Wechsel zwischen Chat-Nachrichten

- [ ] In Beeper, Nachrichten oder Claude Desktop zwischen mehreren Unterhaltungen/Nachrichten unterschiedlicher Länge klicken, ohne zu tippen
- [ ] Kein falscher Diktat-Eintrag im Diagnose-Protokoll

## 3. Browser-Tab-Wechsel

- [ ] In Dia/Chrome/Safari zwischen mehreren Tabs mit unterschiedlich viel Text (z. B. eine lange Artikelseite und eine leere Startseite) wechseln
- [ ] Kein falscher Diktat-Eintrag

## 4. Innerhalb eines Feldes bleiben, aber tippen (Gegenprobe — muss weiter normal funktionieren)

- [ ] In ein einzelnes leeres Textfeld mindestens 200 Zeichen am Stück tippen, ohne den Fokus zu wechseln
- [ ] Normaler Tipplauf wird erkannt (Diagnose zeigt ggf. "kein Hinweis: unter Schwelle" oder einen Hinweis, je nach Empfindlichkeit) — **kein** Diktat-Ereignis, da es echtes Tippen war

## 5. Echtes Diktat bleibt erkennbar (wichtigste Gegenprobe)

- [ ] In einem Feld fokussiert bleiben und tatsächlich mit einer Diktier-App (oder Apple-Diktat) etwas einfügen lassen
- [ ] Diagnose-Protokoll zeigt jetzt weiterhin "tier-1 char-count jump detected" / "dictation event recorded" — der Fix darf echte Erkennung nicht unterdrücken, nur den Fokuswechsel-Fall
- [ ] Statistik-Popover zählt das Diktat korrekt mit

## 6. Schnelles Nacheinander: Fokuswechsel, dann sofort tippen

- [ ] In ein anderes, längeres Feld wechseln und **sofort danach** normal weitertippen
- [ ] Der Fokuswechsel selbst erzeugt keinen Diktat-Eintrag; das nachfolgende Tippen wird als normaler Tipplauf gezählt, nicht rückwirkend addiert

## 7. Datenbank-Kontrolle (optional, für dich als Entwickler)

```bash
sqlite3 ~/Library/Application\ Support/TalkRemind/talkremind.sqlite \
  "SELECT datetime(at,'unixepoch'), bundle_id, words, tier FROM dictation_events WHERE date(at,'unixepoch')=date('now') ORDER BY at;"
```

Jede Zeile hier sollte einem tatsächlichen Diktat entsprechen, das du dir erinnerst ausgeführt zu haben — nicht einem bloßen App- oder Feldwechsel.

## 8. Bekannte, nicht behobene Grenze (zur Kenntnis, kein Fehler)

Ein **manuelles** Einfügen (Cmd+V) eines großen kopierten Textblocks in dasselbe, bereits fokussierte Feld sieht für Stufe 1 weiterhin identisch aus wie ein Diktat-Einfügevorgang — das war schon vor diesem Fix so und ist eine grundsätzliche Grenze der zeichenzahlbasierten Erkennung, kein neuer Fehler. Falls das im Alltag stört, sag Bescheid, dann schauen wir uns eine gezielte Lösung dafür an (z. B. Ruhezeit nach einem bekannten eigenen Kopiervorgang).
