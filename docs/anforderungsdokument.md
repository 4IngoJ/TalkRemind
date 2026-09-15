# TalkRemind – Anforderungsdokument (PRD)

Version 2.0 · 15. September 2026 · Plattform: macOS 14.0+ (Apple Silicon und Intel)

Änderungen gegenüber 1.0: Erkennungslogik und Auslösebedingungen ausgearbeitet (4.1–4.4), vier Hinweisstile ersetzen die früheren Eskalationsstufen (4.5), Einstellungen mit Rückspiel-Simulator (4.8), Datenmodell um Tippläufe erweitert. Die technische Herleitung steht in `erkennungsdynamik.md` und ist Teil dieser Anforderung.

---

## 1. Produktziel

TalkRemind ist eine Menüleisten-App, die erkennt, wenn der Nutzer längere Texte tippt, obwohl eine Diktier-App installiert ist, und ihn im Moment des Tippens daran erinnert, stattdessen zu sprechen.

**Erfolgskriterium des Produkts:** Der Anteil diktierter Wörter an allen erzeugten Wörtern steigt beim Nutzer innerhalb von vier Wochen messbar an, ohne dass er die Hinweise abschaltet.

**Nicht-Ziele:**
- TalkRemind transkribiert nicht und ersetzt keine Diktier-App.
- TalkRemind blockiert die Tastatur nicht und verzögert keine Eingaben.
- TalkRemind speichert keine Tastenkürzel, keine Zeichen, keine Texte.

---

## 2. Grundprinzipien

Vorrang vor jeder Einzelanforderung. Bei Zielkonflikten entscheidet diese Reihenfolge.

1. **Falscher Hinweis ist schlimmer als kein Hinweis.** Lieber zehn Gelegenheiten verpassen als einmal stören, wenn Diktieren gerade nicht möglich ist.
2. **Nie in unpassenden Kontexten.** Passworteingaben, Terminal, Code-Editoren, aktive Videokonferenzen, Präsentationen: dort bleibt die App still.
3. **Nichts verlässt das Gerät.** Keine Analytik, kein Telemetrie-Rückkanal, keine Cloud in Version 1.0.
4. **Die Zahlen müssen stimmen.** Zeitersparnis wird aus der gemessenen eigenen Tipp- und Diktiergeschwindigkeit gerechnet, nie aus Marketingzahlen.
5. **Die App kennt keinen Text.** Wo eine Zahl reicht, wird nie eine Zeichenkette gelesen. Das ist eine Architekturvorgabe, keine Absichtserklärung.

---

## 3. Nutzerrollen

| Rolle | Beschreibung | Vorgeschlagener Stil |
|---|---|---|
| Umsteiger | Hat eine Diktier-App, nutzt sie unregelmäßig. Hauptzielgruppe. | Merklich |
| Gesundheitsnutzer | Will aus RSI-/Schmerzgründen weniger tippen. | ScreenBlock |
| Konzentrierter Schreiber | Will nicht aus dem Text gerissen werden. | Dezent oder Textfield |
| Neugieriger | Noch keine Diktier-App. Bekommt Empfehlungsliste, danach Apple Diktat als Ziel. | Merklich |

---

## 4. Funktionale Anforderungen

### 4.1 Erfassung von Tastenanschlägen (F-KEY)

- **F-KEY-1** Systemweite Erfassung über einen rein beobachtenden Event-Tap. Keine Veränderung, Verzögerung oder Unterdrückung von Ereignissen.
- **F-KEY-2** Erfasst werden ausschließlich Metadaten: Zeitstempel, Ereignisklasse, Modifier-Zustand, Quelle, Bundle-ID der Vordergrund-App. Der Keycode wird zur Klassifikation ausgewertet, verlässt aber die Callback-Funktion nicht und wird nirgends gespeichert.
- **F-KEY-3** Ein Anschlag gilt als **menschlich**, wenn `.eventSourceStateID` dem HID-System entspricht **und** `.eventSourceUnixProcessID` null ist. Alles andere gilt als **injiziert**.
- **F-KEY-4** Plausibilitätsschranke: mehr als 20 Zeichenereignisse in unter 50 ms werden als injiziert gewertet, auch wenn die Quelle auf Hardware lautet.
- **F-KEY-5** In Richtung Hinweis zählen ausschließlich druckbare Zeichen, Leertaste und Enter. Rückschritt und Entfernen setzen die Pausenuhr zurück, zählen aber nicht. Navigationstasten, Modifier-Kombinationen und Tastenwiederholungen zählen nicht.
- **F-KEY-6** Wird der Event-Tap vom System deaktiviert, muss er selbsttätig wieder aktiviert werden.

### 4.2 Zeichenzähler des Textfelds (F-CNT)

- **F-CNT-1** Wo verfügbar, liest die App `kAXNumberOfCharactersAttribute` des fokussierten Elements. Es wird ausschließlich diese Zahl gelesen, niemals der Textinhalt.
- **F-CNT-2** Abtastung alle 500 ms während eines aktiven Tipplaufs, sonst alle 2 s. Die Abfrage läuft asynchron und blockiert den Event-Tap nicht.
- **F-CNT-3** Ein Sprung von mehr als 25 Zeichen zwischen zwei Messungen ohne entsprechende menschliche Anschläge gilt als **Einfügung**.
- **F-CNT-4** Ein deutlicher Rückgang der Zahl oder ein Wechsel des fokussierten Elements beendet den laufenden Tipplauf.
- **F-CNT-5** Ist das Attribut nicht verfügbar, arbeitet die App ohne es weiter (siehe Stufenlogik F-DICT-1).

### 4.3 Tipplauf (F-RUN)

- **F-RUN-1** Ein Tipplauf beginnt mit dem ersten menschlichen Zeichenanschlag im Zustand Ruhe und führt Startzeit, Zeichenzahl, Bundle-ID und Zeitpunkt des letzten Anschlags.
- **F-RUN-2** Bleibt die Eingabe länger als die **Pausentoleranz** aus, geht der Lauf in den Zustand Pause. Kommt innerhalb des **Abbruchfensters** (fest 8 s) nichts mehr, ist er beendet.
- **F-RUN-3** Ein Lauf endet außerdem bei App-Wechsel, Wechsel des Eingabefelds oder erkannter Einfügung.
- **F-RUN-4** Jeder abgeschlossene Lauf wird gespeichert, unabhängig davon, ob ein Hinweis kam. Grundlage für den Rückspiel-Simulator.
- **F-RUN-5** In den ersten 3 Sekunden nach einem App-Wechsel wird kein Hinweis ausgelöst.

### 4.4 Diktat-Erkennung (F-DICT)

- **F-DICT-1** Die Erkennung arbeitet dreistufig, absteigend nach Genauigkeit:
  - *Stufe 1:* Sprung im AX-Zeichenzähler ohne menschliche Anschläge → Diktat erkannt, Wortzahl exakt.
  - *Stufe 2:* Injiziertes Cmd+V, dessen verursachende PID sich auf eine bekannte Diktier-App auflösen lässt → Diktat erkannt, Wortzahl geschätzt.
  - *Stufe 3:* Bekannter Diktier-Prozess belegt und löst die Audioeingabe → Diktat erkannt, Wortzahl geschätzt.
- **F-DICT-2** Bekannte Diktier-Apps werden über eine mitgelieferte, per Update erweiterbare Datei geführt. Je Eintrag: Bundle-ID, Anzeigename, Hotkey-Hinweis, Einfügeweg, anwendbare Stufe.
- **F-DICT-3** Wortzahlen werden über die gemessene durchschnittliche Wortlänge des Nutzers gerechnet, anfänglich 5,7 Zeichen.
- **F-DICT-4** Nach erkanntem Diktat gilt in der betreffenden App eine **Ruhezeit** von 10 Minuten (einstellbar 0–60), in der kein Hinweis erscheint.
- **F-DICT-5** **Korrekturfenster:** Ein Tipplauf, der innerhalb von 60 Sekunden nach einer Einfügung in derselben App beginnt, gilt als Nachkorrektur und löst keinen Hinweis aus.
- **F-DICT-6** Ist keine Diktier-App installiert, zeigt das Onboarding eine Empfehlungsliste; danach gilt Apple Diktat als Ziel.

### 4.5 Auslösebedingung (F-TRG)

- **F-TRG-1** Ein Hinweis wird ausgelöst, wenn alle folgenden Bedingungen gleichzeitig zutreffen:
  1. Zeichenzahl des Laufs ≥ **Zeichenschwelle**
  2. Dauer des Laufs ≥ **Mindestdauer**
  3. Letzter Anschlag liegt weniger als 1,5 s zurück
  4. In diesem Lauf wurde noch kein Hinweis gezeigt
  5. Keine Sperre nach F-BLK greift
- **F-TRG-2 Zweiter Auslöser für Langsamschreiber:** Wurde innerhalb eines gleitenden 5-Minuten-Fensters in derselben App länger als die **Langschreiber-Dauer** getippt und dabei mindestens 60 Zeichen erzeugt, wird ausgelöst — höchstens einmal je App und Stunde und immer im Stil *Dezent*, unabhängig von der Einstellung.
- **F-TRG-3 Feldgröße:** Ist das fokussierte Element als einzeilig erkennbar, verdoppelt sich die Zeichenschwelle. Ist es nicht bestimmbar, gilt der normale Wert.
- **F-TRG-4** Ein Lauf kann höchstens einen Hinweis erzeugen.

### 4.6 Sperren (F-BLK)

Prüfung in dieser Reihenfolge; die erste zutreffende Sperre bricht ab und wird mit Grund protokolliert.

- **F-BLK-1** Global pausiert oder Ruhezeitfenster aktiv.
- **F-BLK-2** Secure Input aktiv (Passwortfeld). Hart, ohne Einstellmöglichkeit; setzt zusätzlich die Zählung aus.
- **F-BLK-3** App steht auf der Ausnahmeliste. Voreingestellt ausgenommen: Terminal, iTerm, Warp, alle JetBrains-IDEs, VS Code, Cursor, Xcode, Zed, Sublime, 1Password, Bitwarden, Schlüsselbundverwaltung. Bearbeitbar in beide Richtungen.
- **F-BLK-4** Ruhezeit nach Diktat (F-DICT-4) oder Korrekturfenster (F-DICT-5) aktiv.
- **F-BLK-5** Mikrofon durch eine Konferenz-App belegt (Zoom, Teams, Meet, Slack-Huddle, FaceTime), Bildschirmfreigabe oder Präsentationsmodus aktiv.
- **F-BLK-6** Systemton stummgeschaltet und die Option "still, wenn ich vermutlich nicht sprechen kann" aktiv (Standard: an).
- **F-BLK-7** Frequenzdeckel erreicht: **Mindestabstand** zwischen zwei Hinweisen, **Deckel pro Tag**, höchstens 2 je App und Stunde.
- **F-BLK-8** Gewöhnungsschutz aktiv (F-ADP-1).
- **F-BLK-9** Zielwert übertroffen → höchstens *Dezent* (F-ADP-2).

### 4.7 Hinweisstile (F-STY)

Alle Stile zeigen denselben Inhalt: den Hotkey der erkannten Diktier-App und einen kurzen Satz aus mindestens 12 rotierenden Varianten. Sie unterscheiden sich nur in der Aufdringlichkeit.

- **F-STY-1 Dezent** — Menüleistensymbol wechselt 4 Sekunden lang Form und Farbe und pulsiert zweimal. Kein Fenster, kein Ton.
- **F-STY-2 Merklich** (Standard) — kleines Feld unter der Menüleiste auf dem aktiven Bildschirm. Einblenden 150 ms, Standzeit 3 s (einstellbar 1–10 s), Ausblenden. Enthält Hotkey und Schlummer-Schaltfläche. Ton optional.
- **F-STY-3 Textfield** — schmaler Streifen direkt unter der Schreibmarke, optisch wie ein Autovervollständigungs-Vorschlag, Position über die Barrierefreiheits-Koordinaten des Einfügepunkts. **Liegt binnen 120 ms keine Position vor, fällt der Hinweis zwingend auf *Merklich* zurück.**
- **F-STY-4 ScreenBlock** — abgedunkelter Schleier über den aktiven Bildschirm mit dem Hotkey in der Mitte. Nur nach ausdrücklicher Auswahl mit vorgeschaltetem Warnhinweis, nie Standard.
- **F-STY-5** Kein Stil nimmt jemals den Tastaturfokus. Kein Hinweis darf eine Eingabe verschlucken. Das ist mit einem automatisierten Test abzusichern.
- **F-STY-6** Pro App überschreibbar: Stil, Empfindlichkeit oder vollständige Abschaltung.
- **F-STY-7 Schlummern** direkt im Hinweis, ein Klick ohne Rückfrage: 30 Minuten / bis heute Abend / in dieser App heute nicht mehr / in dieser App nie mehr.

### 4.7.1 Sicherheitsregeln für ScreenBlock (F-SBK)

Ohne Ausnahme umzusetzen. Ein Fehler hier sperrt den Nutzer aus seiner eigenen Arbeit aus.

- **F-SBK-1** Automatische Auflösung nach spätestens 10 Sekunden, unabhängig von jedem Zustand.
- **F-SBK-2** Sofortige Auflösung bei Esc, bei Klick, und sobald ein Diktat beginnt.
- **F-SBK-3** Nicht aktivierendes Fenster ohne Tastaturfokus. Esc wird über einen globalen Ereignis-Monitor abgefangen.
- **F-SBK-4** Zwangsweise Rückfall auf *Merklich* bei Bildschirmfreigabe, Präsentationsmodus, aktiver Videokonferenz und Vollbildvideo.
- **F-SBK-5** Globaler Notausgang als Tastenkürzel, der TalkRemind sofort für eine Stunde stilllegt. Wird im Onboarding gezeigt und in den Einstellungen wiederholt.
- **F-SBK-6** Höchstens ein ScreenBlock je 30 Minuten, unabhängig vom eingestellten Mindestabstand.
- **F-SBK-7** Beim Absturz des Hauptprozesses darf kein Schleier zurückbleiben. Das Fenster wird mit einer Selbstauflösungs-Uhr auf Systemebene versehen.

### 4.8 Einstellungen (F-SET)

- **F-SET-1** Ein Schieberegler mit vier Rastpunkten als Hauptbedienelement:

| Rastpunkt | Zeichen­schwelle | Mindest­dauer | Pausen­toleranz | Langschreiber | Mindest­abstand | Deckel/Tag |
|---|---|---|---|---|---|---|
| Entspannt | 400 | 8 s | 3,0 s | 180 s | 20 min | 4 |
| **Normal** | **200** | **5 s** | **3,0 s** | **120 s** | **10 min** | **8** |
| Wachsam | 120 | 4 s | 2,5 s | 90 s | 5 min | 14 |
| Streng | 60 | 3 s | 2,0 s | 60 s | 3 min | 25 |

- **F-SET-2** Aufklappbarer Bereich mit Einzelwerten: Zeichenschwelle 40–600, Mindestdauer 2–30 s, Pausentoleranz 1–8 s, Langschreiber-Dauer 30–300 s, Mindestabstand 1–60 min, Deckel 1–50, Ruhezeit nach Diktat 0–60 min. Bei Handänderung springt der Regler auf "Eigene Einstellung".
- **F-SET-3 Rückspiel-Simulator:** Jede Einstellungsänderung wird live gegen die gespeicherten Tippläufe der letzten sieben Tage gerechnet und als Ergebnis angezeigt, aufgeschlüsselt nach App. Beispiel: "31 Hinweise in 7 Tagen, Ø 4,4 pro Tag, davon Mail 12, Slack 9."
- **F-SET-4** Weitere Einstellungen: Stil und Standzeit, Ton, Ruhezeitfenster nach Uhrzeit, Ausnahmeliste mit App-Auswahl, Regeln je App, Diktier-App und Hotkey, Zielwert für den Diktat-Anteil, Startverhalten, Erscheinungsbild.
- **F-SET-5** Alle Einstellungen exportierbar und importierbar als Datei.

### 4.9 Lernender Anteil (F-ADP)

- **F-ADP-1 Gewöhnungsschutz:** Drei ignorierte Hinweise in Folge (kein Diktat binnen 60 s) halbieren die Frequenz. Drei befolgte stellen sie wieder her.
- **F-ADP-2 Rückzug bei Erfolg:** Liegt der Diktat-Anteil über dem gesetzten Ziel (Standard 60 %), schaltet die App auf *Dezent* herunter und teilt das mit.
- **F-ADP-3 App-Lernen:** Nach fünf ignorierten Hinweisen in Folge in derselben App schlägt die App vor, diese auf die Ausnahmeliste zu setzen. Vorschlag, keine automatische Änderung.
- **F-ADP-4 Wirksamkeitsmessung:** Nach jedem Hinweis wird 60 Sekunden lang beobachtet, ob ein Diktat folgt. Das Ergebnis speist Gewöhnungsschutz und Statistik.

### 4.10 Statistik (F-STAT)

- **F-STAT-1** Menüleisten-Popover: heute getippte und diktierte Wörter, Diktat-Anteil, Wochenverlauf, Serie, Wirksamkeitsquote der Hinweise.
- **F-STAT-2** Zeitersparnis aus der individuell gemessenen Tipp- gegen Diktiergeschwindigkeit. Vor 2.000 gemessenen Wörtern je Modus wird keine Zahl angezeigt, sondern der Hinweis, dass noch gemessen wird.
- **F-STAT-3** Wöchentliche Zusammenfassung als lokale Benachrichtigung, Tag und Uhrzeit wählbar.
- **F-STAT-4** Aufschlüsselung nach App, ausschließlich lokal.
- **F-STAT-5** Export als CSV und JSON, vollständige Löschung mit einem Klick.
- **F-STAT-6 Diagnoseansicht** (versteckt, für Support): letzte 50 Auslöseprüfungen mit Ergebnis und Sperrgrund, aktive Erkennungsstufe je App.

### 4.11 Onboarding (F-ONB)

- **F-ONB-1** Vier Schritte: Was die App tut → Berechtigung mit Begründung → Diktier-App und Hotkey bestätigen → Hinweisstil wählen.
- **F-ONB-2** Die Berechtigungsseite erklärt in einfachen Worten, was technisch passiert, und verlinkt den betreffenden Quelltextausschnitt.
- **F-ONB-3** Der Nutzer führt einmal probeweise ein Diktat aus; die App bestätigt die Erkennung und nennt die dabei ermittelte Stufe. Ohne diese Bestätigung gilt die Erkennung als unbewiesen, und die App sagt das.
- **F-ONB-4 Kalibrierungsphase:** Die ersten 24 Stunden laufen ohne Hinweise, nur mit Aufzeichnung. Danach schlägt die App den Rastpunkt vor, der bei ihrem tatsächlichen Verhalten 5 bis 8 Hinweise am Tag ergibt, mit sichtbarer Rechnung.
- **F-ONB-5** Der Notausgang nach F-SBK-5 wird im Onboarding gezeigt, auch wenn ScreenBlock nicht gewählt wurde.

---

## 5. Nichtfunktionale Anforderungen

| ID | Anforderung |
|---|---|
| NF-1 | CPU-Last im Leerlauf unter 1 %, unter 3 % während eines aktiven Tipplaufs. Arbeitsspeicher unter 60 MB. |
| NF-2 | Zusätzliche Eingabeverzögerung: null. Der Event-Tap ist ausschließlich beobachtend. |
| NF-3 | Der Event-Tap-Callback bleibt unter 1 ms: klassifizieren, in einen Ringpuffer schreiben, fertig. Keine Datenbankzugriffe, keine Allokationen, kein Logging. |
| NF-4 | Keine Netzwerkverbindung außer Update-Prüfung und Lizenzvalidierung. Beides abschaltbar und im Onboarding offengelegt. |
| NF-5 | Lokale Datenbank im Container der App. Keine Klartextzeichen, keine Fenstertitel, keine URLs. |
| NF-6 | Vollständige Bedienbarkeit per Tastatur, VoiceOver-Tauglichkeit, Beachtung von "Bewegung reduzieren" bei allen Animationen. |
| NF-7 | Lokalisierung Deutsch und Englisch zum Start. |
| NF-8 | Signiert mit Developer ID, notarisiert, Sparkle-Updates über HTTPS mit EdDSA-Signatur. |
| NF-9 | Korrekte Darstellung bei mehreren Bildschirmen, im Vollbildmodus und bei gemischten Auflösungen. |

---

## 6. Datenschutz

Das Datenmodell ist so zu bauen, dass eine Rekonstruktion von Texten technisch unmöglich ist, nicht nur untersagt.

- Gespeichert werden Aggregate je Minute und App sowie abgeschlossene Tippläufe. Beides ohne Zeicheninhalt.
- Wo eine Zahl genügt, wird nie eine Zeichenkette gelesen. Für die Länge eines Textfelds wird ausschließlich `kAXNumberOfCharactersAttribute` verwendet, nie `kAXValueAttribute`.
- Der Inhalt der Zwischenablage wird zu keinem Zeitpunkt gelesen, auch nicht zum Zählen.
- Keycodes existieren nur im Arbeitsspeicher innerhalb der Callback-Funktion.
- Kein Logging von Tasteninhalten, auch nicht im Debug-Build. Es gibt keinen Codepfad dorthin.
- Für eine spätere Team-Version: Ausgabe nur ab 5 aktiven Personen (k-Anonymität ≥ 5), keine App-Namen, keine Zeitfenster feiner als ein Tag, keine Einzelwerte, auch nicht für Administratoren.

---

## 7. Geschäftsmodell

- 14 Tage vollständige Testphase ohne Konto und ohne Zahlungsdaten.
- Einmalkauf 29 €, ein Jahr Funktionsupdates inklusive, Sicherheitsupdates dauerhaft.
- Alternativ Abo 3,49 €/Monat oder 24 €/Jahr.
- Lizenzabwicklung über Lemon Squeezy, Offline-Toleranz 30 Tage.
- Team-Lizenzen und Dashboard erst nach Beleg der Privatkunden-Nachfrage.

---

## 8. Abnahmekriterien für Version 1.0

1. Zehn Stunden Alltagsnutzung erzeugen keinen einzigen Hinweis in einem ausgenommenen Kontext (Passwort, Terminal, Meeting).
2. Die Diktat-Erkennung greift bei Wispr Flow, superwhisper und Apple Diktat in mindestens 95 % der Fälle; die jeweils wirksame Stufe ist dokumentiert.
3. Von zwanzig ausgelösten Hinweisen wurden in einer internen Testrunde mindestens acht innerhalb von 60 Sekunden befolgt.
4. Kein Hinweis irgendeines Stils verschluckt ein Zeichen. Automatisierter Test über 1.000 simulierte Anschläge während eines aktiven Hinweises.
5. ScreenBlock löst sich in jedem geprüften Fehlerfall auf, einschließlich hartem Abbruch des Hauptprozesses.
6. *Textfield* positioniert sich in mindestens fünf verbreiteten Apps korrekt; in den übrigen greift nachweislich die Rückfallebene.
7. 72-Stunden-Dauerlauf ohne Deaktivierung des Event-Taps und ohne Speicherwachstum über 80 MB.
8. Der Rückspiel-Simulator liefert für eine gegebene Einstellung dieselbe Hinweiszahl, die im Live-Betrieb tatsächlich ausgelöst wurde (Abweichung unter 10 %).
9. Ein externer Prüfer bestätigt anhand des Quelltexts, dass weder Tasteninhalte noch Textwerte noch Zwischenablage-Inhalte gelesen oder persistiert werden.
10. Die Zeitersparnis-Zahl erscheint erst, wenn die Datengrundlage nach F-STAT-2 vorliegt.
