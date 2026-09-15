# TalkRemind – Erkennungsdynamik

Version 1.0 · 15. September 2026 · Detailkonzept zu PRD Abschnitt 4.1–4.4

Dieses Dokument beantwortet drei Fragen: Woran erkennt die App, dass getippt wird? Woran erkennt sie, dass diktiert wurde? Und wann genau kommt der Hinweis?

---

## 1. Das Grundproblem

Tippen und Diktieren erzeugen völlig unterschiedliche Spuren im System.

**Tippen** erzeugt einen Strom einzelner `keyDown`-Ereignisse vom HID-Subsystem, im Abstand von 80 bis 300 Millisekunden, jedes einzelne für genau ein Zeichen.

**Diktieren** erzeugt gar keine Tastenereignisse oder genau zwei (ein synthetisches Cmd+V) — und dazwischen springt der Textinhalt um 50 bis 600 Zeichen. Das Einfügen passiert in unter 20 Millisekunden.

Die beiden Signaturen sind so verschieden, dass die Unterscheidung robust ist, sobald man an den richtigen Stellen misst. Schwierig wird es nur dort, wo eine App die Ereignisse verschleiert — dafür gibt es die Stufenlogik in Abschnitt 3.

---

## 2. Tippen erkennen

### 2.1 Die Quelle eines Tastenereignisses

Jedes `CGEvent` trägt Metadaten über seinen Ursprung. Zwei Felder entscheiden:

| Feld | Echtes Tippen | Software-Injektion |
|---|---|---|
| `.eventSourceStateID` | `kCGEventSourceStateHIDSystemState` (1) | Session- oder Private-State-ID |
| `.eventSourceUnixProcessID` | `0` | PID der einfügenden App |

Ein Anschlag zählt nur dann als **menschlich**, wenn beide Bedingungen zutreffen. Alles andere wird als **injiziert** klassifiziert und in einen getrennten Zähler geschrieben, wo es als Diktat-Indiz dient.

Zusätzlich als Plausibilitätsschranke: mehr als 20 Zeichenereignisse innerhalb von 50 Millisekunden sind keine menschliche Hand. Falls so etwas trotz `.hidSystemState` auftritt (manche Werkzeuge fälschen die Quelle), wird der Block als injiziert gewertet.

### 2.2 Was ein Anschlag wert ist

Nicht jeder Tastendruck zählt in Richtung Hinweis.

| Ereignis | Zählt als |
|---|---|
| Druckbares Zeichen, Leertaste, Enter | **Zeichen** — zählt voll |
| Rückschritt, Entfernen | zählt **nicht**, setzt aber die Pausenuhr zurück |
| Pfeiltasten, Tab, Esc, Pos1/Ende | zählt **nicht** |
| Jede Modifier-Kombination (Cmd, Ctrl, Alt+Taste) | zählt **nicht** |
| Tastenwiederholung (`autorepeat`) | zählt **nicht** |

Die Trennung ist wichtig: Wer ein Dokument durchblättert und Formatierungen setzt, tippt keinen Text und darf nicht genudged werden.

### 2.3 Der Zeichenzähler als zweite Quelle

Wo verfügbar, liest die App das Attribut `kAXNumberOfCharactersAttribute` des fokussierten Textelements. Das liefert eine **Zahl**, nie den Text. Die App erfährt also, dass das Feld jetzt 847 Zeichen enthält, ohne ein einziges davon zu sehen.

Aus dem Verlauf dieser Zahl ergibt sich alles Weitere:

- Wächst sie um etwa 1 je menschlichem Anschlag → getippt, bestätigt.
- Springt sie um mehr als 25 Zeichen zwischen zwei Messungen ohne entsprechende menschliche Anschläge → **Einfügung**.
- Fällt sie stark → Löschung oder Feldwechsel; der laufende Tipplauf wird verworfen.

Abtastung: alle 500 ms während eines aktiven Laufs, sonst alle 2 s. Die Abfrage läuft asynchron und blockiert den Event-Tap nie.

### 2.4 Der Tipplauf als Zustandsautomat

```mermaid
stateDiagram-v2
    [*] --> Ruhe
    Ruhe --> Aktiv: erster menschlicher Zeichenanschlag
    Aktiv --> Aktiv: weiterer Anschlag (Zähler + 1)
    Aktiv --> Pause: keine Eingabe > Pausentoleranz
    Pause --> Aktiv: Anschlag vor Ablauf des Abbruchfensters
    Pause --> Ruhe: Abbruchfenster abgelaufen, Lauf wird abgeschlossen
    Aktiv --> Ruhe: Feldwechsel, App-Wechsel oder Einfügung erkannt
    Aktiv --> Ausgelöst: Auslösebedingung erfüllt
    Ausgelöst --> Ruhe: Lauf ist verbraucht
```

Ein Lauf hat vier Werte: Startzeit, Zeichenzahl, Bundle-ID und Zeitpunkt des letzten Anschlags. Er endet, wenn länger als das **Abbruchfenster** (fest: 8 Sekunden) nichts kommt, wenn der Nutzer das Eingabefeld oder die App wechselt, oder wenn eine Einfügung dazwischenkommt.

Die **Pausentoleranz** (einstellbar, Standard 3 s) unterscheidet Denkpause von Ende. Wer beim Schreiben kurz überlegt, soll seinen Lauf behalten.

Jeder abgeschlossene Lauf wird in die Datenbank geschrieben — auch wenn kein Hinweis kam. Das ist die Grundlage für den Rückspiel-Simulator (Abschnitt 5.3).

---

## 3. Diktat erkennen

Drei Stufen, weil nicht jede Diktier-App dieselben Spuren hinterlässt. Welche Stufe für welche App gilt, wird einmalig ermittelt und in einer Erkennungsmatrix festgehalten.

### Stufe 1 — Zeichenzahl-Sprung (genauest)

Das fokussierte Element liefert `kAXNumberOfCharactersAttribute`, und die Zahl springt um mehr als 25 Zeichen, ohne dass in diesem Intervall entsprechende menschliche Anschläge auftraten.

Ergebnis: **Diktat erkannt, Wortzahl exakt** (Zeichensprung geteilt durch die gemessene durchschnittliche Wortlänge des Nutzers, anfänglich 5,7 für Deutsch).

Funktioniert in: TextEdit, Notes, Pages, Mail, nativen Cocoa-Textfeldern, den meisten Chat-Apps.

### Stufe 2 — Synthetisches Einfügen

Kein AX-Zeichenzähler verfügbar, aber es kommt ein injiziertes Cmd+V, dessen `.eventSourceUnixProcessID` sich auf eine bekannte Diktier-App auflösen lässt.

Ergebnis: **Diktat erkannt, Wortzahl geschätzt** aus der Dauer der Mikrofonbelegung multipliziert mit der gemessenen persönlichen Sprechgeschwindigkeit.

Funktioniert in: Electron-Apps, Browsern, Java-Oberflächen — überall dort, wo die Barrierefreiheits-Schnittstelle nur lückenhaft bedient wird.

### Stufe 3 — Nur Mikrofonbelegung

Weder Zeichenzähler noch erkennbares Einfügen. Die App sieht lediglich über CoreAudio, dass ein bekannter Diktier-Prozess die Audioeingabe belegt hat und wieder freigibt.

Ergebnis: **Diktat erkannt, Wortzahl geschätzt**, Genauigkeit deutlich geringer. Reicht vollständig aus, um den Hinweis zu unterdrücken — und darum geht es an dieser Stelle in erster Linie.

### 3.1 Die Erkennungsmatrix

Vor dem Bau der Hinweislogik wird für jede unterstützte Diktier-App einmal geprüft, wie sie Text einfügt. Ergebnis ist eine Tabelle, die im Produkt als Datei mitläuft und per Update erweiterbar ist:

| Diktier-App | Einfügeweg | Stufe | Mikrofonbelegung sichtbar |
|---|---|---|---|
| Wispr Flow | zu prüfen | | |
| superwhisper | zu prüfen | | |
| VoiceInk | zu prüfen | | |
| MacWhisper | zu prüfen | | |
| Apple Diktat | zu prüfen | | |
| Aqua Voice | zu prüfen | | |

Diese Matrix zu füllen ist der allererste Arbeitsschritt der Umsetzung. Sie entscheidet, ob das Produkt technisch trägt.

### 3.2 Was nach einem erkannten Diktat passiert

- **Ruhezeit** von 10 Minuten (einstellbar) in der betreffenden App: kein Hinweis. Wer gerade diktiert hat, braucht keine Erinnerung.
- **Korrekturfenster**: Ein Tipplauf, der innerhalb von 60 Sekunden nach einer Einfügung in derselben App beginnt, gilt als Nachkorrektur. Er wird gezählt, löst aber keinen Hinweis aus. Niemand soll dafür ermahnt werden, dass er einen Transkriptionsfehler repariert.

---

## 4. Wann kommt der Hinweis?

### 4.1 Die Auslösebedingung

Ein Hinweis wird ausgelöst, wenn **alle** folgenden Bedingungen gleichzeitig zutreffen:

1. Der Lauf hat die **Zeichenschwelle** erreicht (einstellbar).
2. Der Lauf dauert mindestens die **Mindestdauer** (einstellbar). Schutz gegen Einfügungen, die der Klassifikation entgangen sind.
3. Der letzte Anschlag liegt **weniger als 1,5 Sekunden** zurück. Ein Hinweis nach dem letzten Wort eines Absatzes kommt zu spät und wirkt nur belehrend.
4. In diesem Lauf wurde noch kein Hinweis gezeigt. Ein Lauf, ein Hinweis.
5. Keine der Sperren aus PRD 4.4 greift (Passwortfeld, Ausnahmeliste, Meeting, Ruhezeit, Frequenzdeckel).

### 4.2 Der zweite Auslöser für Langsamschreiber

Wer bedächtig formuliert, erreicht die Zeichenschwelle nie in einem zusammenhängenden Lauf — schreibt aber trotzdem eine lange Mail. Dafür gibt es einen zweiten, unabhängigen Weg:

> Innerhalb eines gleitenden 5-Minuten-Fensters wurden in derselben App mehr als **Langschreiber-Dauer** Sekunden lang getippt und dabei mindestens 60 Zeichen erzeugt.

Dieser Auslöser feuert höchstens einmal pro App und Stunde und immer in der Stufe *Dezent*, unabhängig vom gewählten Stil. Wer langsam schreibt, ist meistens am Formulieren — ihn hart zu unterbrechen wäre falsch.

### 4.3 Feldgröße als Filter

Nicht jedes Textfeld verdient einen Hinweis. Suchfelder, Spotlight, Adresszeilen und einzeilige Eingaben sind fast immer kürzer, als Diktieren lohnt.

Regel: Ist das fokussierte Element als einzeilig erkennbar (`AXTextField` statt `AXTextArea`), verdoppelt sich die Zeichenschwelle. Ist es nicht bestimmbar, gilt die normale Schwelle.

Zusätzlich: In den ersten 3 Sekunden nach einem App-Wechsel wird nicht ausgelöst. Der erste Tippvorgang nach dem Wechsel ist meistens eine Suche.

---

## 5. Einstellungen

### 5.1 Ein Regler vorn, die Zahlen dahinter

Die Oberfläche zeigt einen einzigen Schieberegler mit vier Rastpunkten. Wer will, klappt darunter die Einzelwerte auf.

| Rastpunkt | Zeichen­schwelle | Mindest­dauer | Pausen­toleranz | Langschreiber | Mindest­abstand | Deckel/Tag |
|---|---|---|---|---|---|---|
| **Entspannt** | 400 | 8 s | 3,0 s | 180 s | 20 min | 4 |
| **Normal** (Standard) | 200 | 5 s | 3,0 s | 120 s | 10 min | 8 |
| **Wachsam** | 120 | 4 s | 2,5 s | 90 s | 5 min | 14 |
| **Streng** | 60 | 3 s | 2,0 s | 60 s | 3 min | 25 |

Zur Einordnung: 200 Zeichen sind etwa 35 Wörter oder drei Sätze. Bei 60 Wörtern pro Minute entspricht das rund 40 Sekunden Tippen.

Im aufgeklappten Bereich ist jeder Wert einzeln einstellbar: Zeichenschwelle 40–600, Mindestdauer 2–30 s, Pausentoleranz 1–8 s, Langschreiber-Dauer 30–300 s, Mindestabstand 1–60 min, Deckel 1–50. Sobald ein Wert von Hand geändert wird, springt der Regler auf "Eigene Einstellung".

### 5.2 Eigene Regeln je App

Pro App überschreibbar: Stil, Empfindlichkeit, oder ganz aus. Dezent in Slack, ScreenBlock im Schreibprogramm, gar nichts im Terminal.

### 5.3 Der Rückspiel-Simulator

Das ist die Funktion, die das Einstellen erträglich macht. Weil jeder abgeschlossene Tipplauf gespeichert wird, kann die App jede Einstellung gegen die echten letzten sieben Tage des Nutzers durchrechnen:

> Mit dieser Einstellung hättest du in den letzten 7 Tagen **31 Hinweise** bekommen, im Schnitt 4,4 pro Tag. Die meisten in Mail (12) und Slack (9).

Die Zahl aktualisiert sich live beim Schieben des Reglers. Damit ist die Einstellung keine Rateübung, sondern eine Entscheidung mit sichtbarer Folge.

### 5.4 Kalibrierung beim Start

Die ersten 24 Stunden laufen ohne Hinweise, nur mit Aufzeichnung. Danach schlägt die App einen Rastpunkt vor, der bei ihrem tatsächlichen Verhalten etwa 5 bis 8 Hinweise am Tag ergibt, und zeigt die Rechnung dazu.

---

## 6. Die vier Hinweisstile

Alle vier zeigen denselben Inhalt: den Hotkey der erkannten Diktier-App und einen kurzen Satz. Sie unterscheiden sich ausschließlich in der Aufdringlichkeit.

### Dezent

Das Menüleistensymbol wechselt für 4 Sekunden Form und Farbe und pulsiert zweimal. Kein Fenster, kein Ton, keine Mausinteraktion.

Gedacht für: Leute, die schon überzeugt sind und nur einen Anstoß im Augenwinkel brauchen. Auch der Stil, in den die App bei nachgewiesenem Erfolg automatisch zurückfällt.

### Merklich (Standard)

Ein kleines Feld erscheint unterhalb der Menüleiste auf dem aktiven Bildschirm, blendet sich in 150 ms ein, bleibt 3 Sekunden, blendet sich aus. Enthält den Hotkey und eine Schlummer-Schaltfläche. Optional ein dezenter Ton.

Das Fenster nimmt niemals den Tastaturfokus. Wer weitertippt, merkt außer dem Bild nichts.

### Textfield

Der Hinweis erscheint direkt unter der Schreibmarke, als schmaler Streifen in der Breite des Textes, optisch wie ein Autovervollständigungs-Vorschlag. Position über `kAXBoundsForRange` am Einfügepunkt.

Das ist der wirksamste Stil, weil der Hinweis dort steht, wo der Blick ohnehin ist. Er ist auch der technisch heikelste: Nicht jede App liefert brauchbare Koordinaten für den Einfügepunkt. **Liegt innerhalb von 120 ms keine Position vor, fällt der Hinweis automatisch auf *Merklich* zurück.** Diese Rückfallebene ist nicht optional.

### ScreenBlock

Der Bildschirm legt sich für die Dauer des Hinweises unter einen abgedunkelten Schleier, in dessen Mitte der Hotkey steht. Die Arbeit wird sichtbar unterbrochen.

Gedacht für Nutzer mit Handgelenksbeschwerden und für alle, die sich bewusst zwingen wollen. Nie Standard, nur nach ausdrücklicher Auswahl mit vorgeschaltetem Warnhinweis.

**Sicherheitsregeln, ohne Ausnahme:**

1. Automatische Auflösung nach spätestens 10 Sekunden. Die App darf niemanden aussperren, auch nicht bei einem Fehler in der Logik.
2. Auflösung sofort bei Esc, bei Klick, und sobald ein Diktat beginnt.
3. Das Fenster ist ein nicht aktivierendes Panel. Es nimmt keinen Tastaturfokus und verschluckt keine Eingaben. Esc wird über einen globalen Ereignis-Monitor abgefangen.
4. Zwangsabschaltung während Bildschirmfreigabe, Präsentationsmodus, aktiver Videokonferenz und Vollbildvideo — dort wird auf *Merklich* zurückgefallen.
5. Ein Notausgang als globales Tastenkürzel, das TalkRemind sofort für eine Stunde stilllegt. Das Kürzel wird im Onboarding gezeigt.
6. Nie mehr als ein ScreenBlock pro 30 Minuten, unabhängig vom eingestellten Mindestabstand.

---

## 7. Lernender Anteil

### Gewöhnungsschutz

Drei ignorierte Hinweise in Folge (kein Diktat innerhalb von 60 Sekunden danach) halbieren die Frequenz. Drei befolgte stellen sie wieder her. Damit verliert die App von selbst an Lautstärke, wenn sie nervt, und gewinnt sie zurück, wenn sie hilft.

### Rückzug bei Erfolg

Liegt der Diktat-Anteil über dem gesetzten Ziel, schaltet die App auf *Dezent* herunter und sagt es. Ein Produkt, das bei Erfolg leiser wird, wird nicht deinstalliert.

### App-Lernen

Wird in einer bestimmten App fünfmal in Folge ein Hinweis ignoriert, schlägt die App vor, diese App auf die Ausnahmeliste zu setzen. Vorschlag, keine automatische Änderung.

---

## 8. Offene Fragen für Etappe 1

Diese Punkte lassen sich nicht am Schreibtisch klären, sondern nur am laufenden System:

1. Liefert `kAXNumberOfCharactersAttribute` in den wichtigsten Apps (Mail, Slack, Chrome, Notion, VS Code, Obsidian) verlässliche Werte?
2. Wie fügt jede Diktier-App tatsächlich ein — und ist die PID des Einfügenden auflösbar?
3. Ist `kAXBoundsForRange` am Einfügepunkt in genug Apps brauchbar, damit der Stil *Textfield* eine Daseinsberechtigung hat, oder wird er zur Dauer-Rückfallebene?
4. Wie teuer ist die AX-Abfrage im Halbsekundentakt wirklich? Falls sie spürbar Last erzeugt, wird die Abtastung an die Tastaturaktivität gekoppelt statt an eine feste Uhr.
