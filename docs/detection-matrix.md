# Erkennungsmatrix

Ergebnisse aus Etappe 1 (bauplan.md §5), fortlaufend ergänzt. "Geprüft" heißt: am laufenden System beobachtet, nicht nur aus dem Code hergeleitet.

## Diktier-Apps

| App | Bundle-ID | Installiert auf Testrechner | Einfügeweg | Wirksame Stufe | Status |
|---|---|---|---|---|---|
| FluidVoice | `com.FluidApp.app` | ja | noch nicht ermittelt | noch nicht ermittelt | **offen** — braucht eine echte Diktat-Probe des Nutzers |
| MacWhisper | `com.goodsnooze.MacWhisper` | ja | noch nicht ermittelt | noch nicht ermittelt | offen |
| Wispr Flow | `ai.wisprflow.app` (ungeprüft) | nein | — | — | Bundle-ID aus öffentlichen Quellen geschätzt, nicht bestätigt |
| superwhisper | `com.superwhisper.app` (ungeprüft) | nein | — | — | Bundle-ID geschätzt, nicht bestätigt |
| VoiceInk | `com.whispertranscribe.VoiceInk` (ungeprüft) | nein | — | — | Bundle-ID geschätzt, nicht bestätigt |
| Apple Diktat | `com.apple.SpeechRecognitionCore` (ungeprüft) | systemeigen | vermutlich `accessibility` | vermutlich Stufe 1 oder 2 | noch nicht getestet |

**Wichtiger Hinweis zur Methodik:** Der Agent kann keine Sprache erzeugen und daher keine Diktat-Auslösung selbst provozieren. Jede Zeile in dieser Tabelle, die als "offen" markiert ist, kann nur durch eine echte Diktat-Probe des Nutzers gefüllt werden — TalkRemind läuft dabei mit, das Ergebnis erscheint in `~/Library/Logs/TalkRemind/talkremind.log` unter der Kategorie `dictation`.

## Ziel-Apps: Verfügbarkeit von `kAXNumberOfCharactersAttribute` und `kAXBoundsForRange`

| App | Bundle-ID | Zeichenzähler verfügbar | Feldart auflösbar | Caret-Position verfügbar |
|---|---|---|---|---|
| Claude Desktop (Chat-Eingabe) | `com.anthropic.claudefordesktop` | **ja**, geprüft live | nein (`unknown`) — Electron-typisch | ja, geprüft live |
| Mail | `com.apple.mail` | im Test nicht verfügbar (kein Element fokussiert im Testmoment) | — | — |
| Weitere (Slack, Chrome, Notion, Obsidian, VS Code) | — | noch nicht geprüft | — | — |

Die Mail-Zeile ist kein negatives Ergebnis für Mail selbst — im Testmoment war kein Textfeld fokussiert (Fenster im Hintergrund bzw. keine aktive Eingabe). Ein erneuter Test mit aktiv fokussiertem Nachrichtentext steht aus.

## Bestätigt funktionierende Systemmechanismen

| Mechanismus | Ergebnis | Wie geprüft |
|---|---|---|
| CGEventTap, Klassifikation Mensch/Injektion | funktioniert | echtes Tippen im laufenden System, Log zeigt korrekte Zeichenzählung |
| `kAXNumberOfCharactersAttribute` (Stufe 1, Grundlage) | funktioniert zumindest in einer Electron-App | s.o. |
| `kAudioHardwarePropertyProcessObjectList` (Stufe 3, Grundlage) | funktioniert auf macOS 26.5.1 | löst reale Prozesse mit Bundle-ID auf (`com.elgato.WaveLink3`) |
| Zustandsautomat (Start/Update/Ende bei App-Wechsel) | funktioniert | Log zeigt korrekte Übergänge inkl. Dauerberechnung |
| TriggerEvaluator (`belowThreshold` bei kurzem Tippen) | funktioniert | kein Fehlalarm bei normalem kurzen Tippen beobachtet |

## Offene Fragen aus erkennungsdynamik.md §8 — Zwischenstand

1. **AX-Zeichenzähler in Mail, Slack, Chrome, Notion, VS Code, Obsidian** — teilweise beantwortet (Claude Desktop: ja), Rest offen.
2. **Tatsächlicher Einfügeweg je Diktier-App** — komplett offen, braucht echte Diktat-Proben.
3. **`kAXBoundsForRange` in genug Apps brauchbar** — in Claude Desktop verfügbar; zu wenig Datenpunkte für ein Urteil.
4. **Kosten der AX-Abfrage im Halbsekundentakt** — bislang kein spürbarer CPU-Anstieg beobachtet (0,0–0,2 % im Leerlauf mit aktivem Polling), aber kein Dauerlasttest über Stunden.
