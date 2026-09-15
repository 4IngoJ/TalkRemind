# TalkRemind – Design-Briefing

Für die gestalterische Überarbeitung. Version 1.0 · 15. September 2026

**Auftrag:** Die Bedienoberfläche von TalkRemind gestalterisch überarbeiten. Die Funktionalität bleibt unangetastet — es geht ausschließlich darum, dieselben Funktionen so zu gestalten, dass sie schneller verstanden, seltener falsch bedient und lieber benutzt werden.

---

## 1. Was die App ist

Eine macOS-Menüleisten-App. Sie beobachtet still, wie viel getippt statt diktiert wird, und meldet sich im richtigen Moment mit einem kurzen Hinweis: *"Das könntest du auch sprechen."*

Sie hat kein Hauptfenster. Sie hat kein Dock-Symbol. Die meiste Zeit ist sie unsichtbar — und das ist Absicht, nicht ein Mangel.

**Der Satz, an dem sich jede Gestaltungsentscheidung messen lassen muss:**

> Ein falscher Hinweis ist schlimmer als kein Hinweis.

Das gilt auch gestalterisch. Alles, was zu laut, zu bunt, zu belehrend oder zu selbstzufrieden wirkt, beschleunigt den Weg zur Deinstallation. Die App darf nie den Eindruck erwecken, sie bewerte den Nutzer.

---

## 2. Wer das benutzt

Ein Mac-Power-User, 25 bis 45, Wissensarbeiter. Hat vor Kurzem eine Diktier-App gekauft (Wispr Flow, superwhisper, FluidVoice), ist vom Prinzip überzeugt — und benutzt sie trotzdem zu selten. Er hat sich das selbst vorgenommen und hält es nicht ein.

Das ist der emotionale Ausgangspunkt: **ein leiser, privater Ärger über sich selbst.** Nicht Neugier, nicht Spieltrieb.

Daraus folgt für den Ton:

- **Verbündeter, nicht Trainer.** Kein "Du schaffst das!", keine Pokale, keine Konfetti-Animation bei erreichtem Tagesziel.
- **Sachlich statt motivierend.** Zahlen wirken hier stärker als Zuspruch. "Diese Woche 34 Minuten gespart" trägt weiter als jede Ermutigung.
- **Keine Schuldzuweisung.** Nie "Du hast heute 6.400 Wörter getippt und nur 200 diktiert" ohne Kontext. Lieber neutral nebeneinanderstellen und den Nutzer selbst schließen lassen.
- **Zweite Zielgruppe mitdenken:** Menschen mit Handgelenks- oder Sehnenbeschwerden. Für sie ist das kein Effizienzthema, sondern Schmerzvermeidung. Spielerische Gestaltung wäre ihnen gegenüber taktlos.

Sprache: Deutsch, Du-Form (ist bereits durchgängig so). Eine englische Fassung kommt später — Textlängen sollten dafür etwa 30 % Luft haben.

---

## 3. Was zu gestalten ist

Sechs Oberflächen. Zwei davon sind wichtig, vier sind Beiwerk.

### 3.1 Der Hinweis — die wichtigste Oberfläche überhaupt

Vier Stufen der Aufdringlichkeit, vom Nutzer wählbar. Jede zeigt denselben Inhalt: einen kurzen Satz und den Hotkey der Diktier-App.

| Stil | Heutiger Zustand | Gestalterische Aufgabe |
|---|---|---|
| **Dezent** | Menüleistensymbol wechselt 4 s Form und Farbe | Wie signalisiert man etwas im Augenwinkel, ohne den Blick zu zwingen? |
| **Merklich** (Standard) | Feld unter der Menüleiste, 340×56 pt, 3 s sichtbar, `NSVisualEffectView` im HUD-Material | Muss in 3 Sekunden ohne bewusstes Hinsehen erfassbar sein. Ein Blick im Vorbeigehen, nicht ein Lesevorgang. |
| **Textfield** | Schmaler Streifen direkt unter der Schreibmarke, 260×28 pt | Muss sich wie ein Autovervollständigungs-Vorschlag anfühlen — Teil des Schreibflusses, nicht Unterbrechung. Darf den Text darunter nicht verdecken. |
| **ScreenBlock** | Bildschirm verdunkelt (schwarz, 55 % Deckkraft), Hotkey mittig, 28 pt | Bewusst unterbrechend. Muss aber sofort als *freundlicher* Stopp lesbar sein, nicht als Fehler oder Systemwarnung. Der Nutzer hat das selbst eingeschaltet — das soll man spüren. |

**Der Hinweistext rotiert** aus zwölf Varianten ("Diktieren statt weitertippen", "Deine Diktier-App wartet", "Das ginge auch per Stimme"). Damit er nicht zur Tapete wird. Gestalterisch heißt das: Die Form muss bei wechselndem Text stabil bleiben, auch bei deutlich unterschiedlichen Längen.

**Harte technische Grenzen bei allen vier:**
- Der Hinweis darf **niemals** den Tastaturfokus übernehmen. Nicht ein einziges getipptes Zeichen darf verloren gehen. Alles, was Fokus braucht (Textfelder, fokussierbare Schaltflächen), scheidet aus.
- Bedienung erfolgt über Tastatur (Esc), nicht über Klicks. Eine Schaltfläche, die man mit der Maus treffen muss, ist in drei Sekunden zu langsam — die Hände sind beim Tippen.
- Die Panels sind randlos und nicht aktivierend. Kein Fenstertitel, keine Ampelknöpfe, kein Rahmen im Systemstil.
- "Bewegung reduzieren" muss respektiert werden: dann kein Puls, kein Ein-/Ausblenden, nur ein Zustandswechsel.

**Was fehlt und hinzukommen soll:** eine sichtbare Andeutung, dass Esc den Hinweis wegschickt. Sehr zurückhaltend — der Hinweis soll nicht zum Dialog werden.

### 3.2 Das Statistik-Popover — die zweitwichtigste

Heute: drei Textzeilen (heute getippt, heute diktiert, Anteil in Prozent), 260×110 pt, unformatiert.

Das ist die Oberfläche, die am häufigsten geöffnet wird, und derzeit die schwächste. Sie soll enthalten:

- **Zeitersparnis zuerst.** "Diese Woche 34 Minuten gespart" ist die Zahl, die den Kaufpreis rechtfertigt. Sie gehört nach oben und soll die größte Type im Fenster bekommen. Wichtig: Sie erscheint erst, wenn genug eigene Messwerte vorliegen — vorher steht dort ehrlich "wird noch gemessen". Beide Zustände brauchen eine Gestaltung.
- **Diktat-Anteil heute**, als Zahl und als Verhältnis sichtbar.
- **Wochenverlauf**, sieben Werte. Kein großes Diagramm — eine kleine Verlaufsdarstellung reicht.
- **Serie** ("4 Tage über deinem Ziel").
- Ein Weg zu Einstellungen und zum Wochenrückblick.

Das Popover soll in unter einer Sekunde erfassbar sein. Wer es öffnet, will eine Zahl sehen, nicht ein Dashboard lesen.

### 3.3 Das Einstellungsfenster

Heute: ein 400×620 pt großes Fenster mit sechs untereinander gestapelten Abschnitten, alle Koordinaten von Hand gesetzt. Funktioniert, lädt aber nicht zum Justieren ein.

Inhalte, die untergebracht werden müssen:

1. **Empfindlichkeit** — ein Schieberegler mit vier Rastpunkten (Entspannt / Normal / Wachsam / Streng), darunter eine Zeile, die die konkreten Werte erklärt ("ab 200 Zeichen, min. 5 s, höchstens 8/Tag").
2. **Rückspiel-Simulator** — direkt am Regler: *"Mit dieser Einstellung hättest du in den letzten 7 Tagen 31 Hinweise bekommen, Ø 4,4 pro Tag. Davon Mail 12, Slack 9."* Das ist die klügste Funktion der App und verdient die beste Stelle im Fenster. Die Zahl aktualisiert sich live beim Schieben — das soll man sehen.
3. **Hinweisstil** — vier Optionen mit je einem Satz Erklärung. Idealerweise mit einer Vorschau-Möglichkeit (existiert bereits als Funktion, ist aber im Menü versteckt).
4. **Ausgenommene Apps** — eine Liste, ergänzbar und löschbar. Heute muss die Bundle-ID von Hand getippt werden; gestalterisch sollte hier ein App-Auswähler stehen, kein Textfeld für Zeichenketten.
5. **Ruhezeiten** — Zeitfenster, in denen nie ein Hinweis kommt.
6. **Daten** — Export als JSON/CSV, vollständiges Löschen.
7. **Start bei Anmeldung**, Tastenkürzel, Lizenzstatus.

Das sind sieben Bereiche. Untereinander gestapelt wird das Fenster zu lang. Eine Aufteilung ist nötig — welche, ist Teil des Auftrags.

### 3.4 Das Onboarding

Heute vier Seiten: Einführung, Berechtigung, Diktier-App-Wahl, Stilwahl. 440×320 pt.

Die zweite Seite ist die kritische: Sie fragt die Bedienungshilfen-Berechtigung ab — den Zugriff auf alle Tastatureingaben. **Das ist der Moment, in dem die Installation kippt.** Wer hier misstrauisch wird, bricht ab und kommt nicht zurück.

Der Text dort erklärt bereits, dass nur mitgezählt und nie gespeichert wird, welche Taste gedrückt wurde. Gestalterisch muss diese Seite Ruhe und Offenheit ausstrahlen, nicht Dringlichkeit. Alles, was nach Drängen aussieht (große farbige Schaltfläche, Fortschrittsdruck, kleingedruckte Zusatzbedingungen), ist hier kontraproduktiv.

Auf der dritten Seite gibt es einen 20-Sekunden-Test ("diktiere jetzt kurz etwas"). Der soll künftig mit einer Rechnung enden: *"47 Wörter in 12 Sekunden. Getippt hättest du dafür etwa 40 Sekunden gebraucht."* Das ist das erste Erfolgserlebnis und braucht eine eigene, gute Darstellung.

### 3.5 Das Menüleistensymbol

Heute ein SF-Symbol (`mic.circle` / `mic.slash.circle`), das bei einem Hinweis kurz auf `mic.fill` wechselt.

Es soll künftig zusätzlich den Tagesstand andeuten — etwa ein dünner Ring, gefüllt nach Diktat-Anteil. Ohne Zahl, ohne Klick, nur als peripherer Eindruck. Muss in hell und dunkel funktionieren, als Template-Bild, in 16×16 pt bei 1× und 2×.

Außerdem braucht die App ein **App-Icon** (`.icns`) — bisher existiert keines.

### 3.6 Die Diagnoseansicht

Heute ein rohes Protokoll: JSON-Zeilen in Monospace, live mitlaufend.

Sie soll zweigeteilt werden: oben eine lesbare Tabelle der letzten 50 Auslöseprüfungen mit Zeit, App, Zeichenzahl und Ergebnis im Klartext ("kein Hinweis: Terminal ist ausgenommen"), unten weiterhin das rohe Protokoll.

Das ist nicht nur Support-Werkzeug, sondern Vertrauensinstrument: Bei einer App, die Tastatureingaben liest, ist "man kann nachsehen, was sie tut" ein Verkaufsargument. Die Gestaltung sollte diesen Charakter unterstützen — nachvollziehbar und ruhig, nicht technisch abschreckend.

---

## 4. Gestalterische Leitplanken

**Zurückhaltung ist das Produktversprechen.** Die App verspricht, sich zurückzuziehen, sobald es gut läuft (bei erreichtem Ziel schaltet sie selbsttätig auf die leiseste Stufe). Diese Haltung muss sich in der Gestaltung wiederfinden.

**Vertraut statt originell.** Der Nutzer hat ein Dutzend Menüleisten-Apps. TalkRemind soll sich einfügen, nicht auffallen. Systemschriften, Systemmaterialien, Systemabstände. Eine eigene Bildsprache lohnt sich hier nicht — sie kostet Vertrauen, statt es aufzubauen.

**Hell und dunkel gleichwertig.** Keine Variante darf sich wie nachträglich angepasst anfühlen.

**Bedienbarkeit ohne Maus.** Alles muss per Tastatur erreichbar sein, alles VoiceOver-tauglich beschriftet.

**Farbe sparsam und bedeutungstragend.** Vorschlag: genau eine Akzentfarbe, und die nur dort, wo etwas den Blick verdient. Rot ausschließlich für Zerstörendes ("Alle Daten löschen"). Grün zurückhaltend — die Versuchung, erreichte Ziele grün zu feiern, führt schnell in den Motivations-Ton, der hier nicht passt.

---

## 5. Was nicht verändert werden darf

- Die vorhandenen Funktionen, ihre Namen und ihr Verhalten. Es wird nichts weggelassen und nichts hinzuerfunden.
- Die harten Sicherheitsregeln der ScreenBlock-Ansicht: Sie löst sich nach spätestens 10 Sekunden von selbst auf, reagiert auf Esc und Klick, und zeigt das auch an ("Klicken oder Esc zum Schließen — löst sich in 10s von selbst auf"). Dieser Hinweis darf gestalterisch nicht wegfallen, so unauffällig er auch werden mag.
- Das Prinzip, dass Hinweise keinen Tastaturfokus nehmen.
- Die Ehrlichkeit der Zahlen: Wo noch keine belastbare Datengrundlage existiert, wird das gesagt und keine geschätzte Zahl gezeigt.

---

## 6. Technischer Rahmen

- macOS 14+, AppKit und SwiftUI gemischt. Die Hinweis-Panels müssen AppKit bleiben (`NSPanel`, nicht aktivierend) — SwiftUI kann das nicht zuverlässig.
- Keine Storyboards, keine XIBs. Was gestaltet wird, muss sich in Code ausdrücken lassen.
- Keine externen Gestaltungsbibliotheken. Systemkomponenten oder selbst gezeichnet.
- Das Einstellungsfenster und das Popover könnten auf SwiftUI umgestellt werden, wenn das der Gestaltung hilft — das wäre eine begrüßenswerte Vereinfachung gegenüber den heutigen handgesetzten Koordinaten.

---

## 7. Was als Ergebnis gebraucht wird

1. **Der Hinweis in allen vier Stufen**, jeweils mit kurzem und langem Text, in hell und dunkel. Das ist die wichtigste Lieferung.
2. **Das Statistik-Popover**, in beiden Zuständen (mit und ohne belastbare Zeitersparnis-Daten).
3. **Das Einstellungsfenster** mit allen sieben Inhaltsbereichen und einem Vorschlag, wie sie aufgeteilt werden.
4. **Das Onboarding**, vier Seiten, mit besonderer Sorgfalt auf der Berechtigungsseite.
5. **Menüleistensymbol** in allen Zuständen (still, Hinweis aktiv, pausiert, Berechtigung fehlt) plus App-Icon.
6. **Die Diagnoseansicht** in ihrer zweigeteilten Form.

Dazu eine knappe Begründung der Entscheidungen — vor allem dort, wo von dem abgewichen wird, was hier steht. Widerspruch ist willkommen, wenn er begründet ist.
