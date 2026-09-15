# TalkRemind – Review, Zielgruppe und Verbesserungen

Version 1.0 · 15. September 2026 · Stand des Codes: Commit `35e7182`

Dieses Dokument bewertet den gebauten Stand, schärft die Zielgruppe und leitet daraus ab, was gebaut werden sollte, damit die App tatsächlich benutzt statt nach drei Tagen deinstalliert wird. Kein Code wird hier geändert.

---

## 1. Was beim Prüfen aufgefallen ist

Drei Befunde sind Fehler, nicht fehlende Funktionen. Sie stehen zuerst, weil sie alles andere aushebeln.

### 1.1 Einstellungen überleben den Neustart nicht

`RunCoordinator` hält `private var settings = Settings.default`. Was im Einstellungsfenster geändert wird, landet über `currentSettings` im laufenden Objekt — und ist beim nächsten Start weg. Betroffen sind Empfindlichkeit, Frequenzdeckel, Zielwert und, besonders ärgerlich, die **Ausnahmeliste**: Wer sich die Mühe macht, sieben Apps auszunehmen, findet sie nach dem nächsten Neustart alle wieder aktiv.

Einzig der Hinweisstil überlebt, weil er getrennt in `Preferences` liegt.

Das ist der Fehler mit dem höchsten Schadenspotenzial im ganzen Projekt: Die App fragt Vertrauen ab (Bedienungshilfen-Zugriff), verspricht Zurückhaltung — und ignoriert dann die Grenzen, die der Nutzer selbst gezogen hat. Ein einziger Hinweis im Terminal, nachdem man ihn dort ausdrücklich abgeschaltet hatte, kostet die Installation.

### 1.2 `quietHoursActive` ist eine tote Fahne

Das Feld wird in `TriggerEvaluator` zweimal abgefragt und an keiner Stelle im gesamten Projekt jemals gesetzt. Die im PRD versprochenen Ruhezeiten nach Uhrzeit (F-SET-4) existieren nicht — weder als Oberfläche noch als Logik.

### 1.3 Kein Start bei Anmeldung

Es gibt keinen `SMAppService`-Aufruf, keinen Login-Item-Eintrag, keine Einstellung dafür. Eine Hintergrund-App, die man nach jedem Neustart von Hand starten muss, wird nicht benutzt. Für diese Produktklasse ist das keine Bequemlichkeitsfunktion, sondern Betriebsvoraussetzung.

### 1.4 Weitere Lücken gegenüber dem PRD

| Anforderung | Stand |
|---|---|
| F-NUDGE-7 Schlummern direkt im Hinweis | fehlt vollständig — die Panels haben `ignoresMouseEvents = true`, es gibt nichts zu klicken |
| F-NUDGE-8 Pausenschalter im Menü mit Zeitoptionen | fehlt — pausieren geht nur über den Notausgang, und der ist fest auf eine Stunde |
| F-STY-6 Stil und Empfindlichkeit je App | fehlt |
| F-SET-2 Einzelwerte unterhalb der vier Voreinstellungen | fehlt |
| F-STAT-6 Diagnoseansicht mit den letzten 50 Auslöseprüfungen | vorhanden, aber als roher JSONL-Strom — für Entwickler lesbar, für Nutzer nicht |
| App-Icon | fehlt (Menüleistensymbol ist ein SF-Symbol, es gibt kein `.icns`) |

### 1.5 Reibungspunkte in der Bedienung

- **Statistik kostet zwei Klicks.** Klick auf das Menüleistensymbol öffnet das Menü, dann muss "Statistik heute…" gewählt werden. Der macOS-übliche Weg wäre: Linksklick zeigt sofort die Zahlen, Rechtsklick öffnet das Menü.
- **Das Onboarding lässt zwölf Apps zur Auswahl anzeigen**, obwohl die App längst weiß, welche davon installiert sind — sie markiert sie sogar. Bei genau einer installierten Diktier-App sollte gar nicht gefragt werden.
- **Der Hotkey wird nicht erkannt, sondern geraten.** Im Katalog steht bei fast allen Apps "konfigurierbar", und genau das zeigt der Hinweis dann auch an. Ein Hinweis, der den falschen oder gar keinen Hotkey nennt, verliert seinen wichtigsten Vorteil: sofort handlungsfähig zu machen.
- **Das Einstellungsfenster ist 620 Pixel hoch** mit sechs untereinander gestapelten Abschnitten und von Hand gesetzten Koordinaten. Es funktioniert, aber es lädt nicht zum Justieren ein — und Justieren ist bei diesem Produkt die zentrale Tätigkeit.
- **Während ein Hinweis sichtbar ist, kann man nichts damit tun.** Kein Wegklicken, kein Schlummern, keine Rückmeldung. Er verschwindet nach drei Sekunden von selbst. Das ist bewusst zurückhaltend, nimmt dem Nutzer aber jede Einflussmöglichkeit im einzigen Moment, in dem er tatsächlich über den Hinweis nachdenkt.

---

## 2. Zielgruppe

### 2.1 Der Kern: Leute, die für Diktieren schon bezahlt haben

Die präziseste Beschreibung ist nicht "Menschen, die zu viel tippen", sondern:

> Jemand, der in den letzten Monaten eine Diktier-App gekauft hat, vom Prinzip überzeugt ist, sie eingerichtet hat — und sie trotzdem nur bei einem Bruchteil der Gelegenheiten benutzt.

Was diese Person auszeichnet:

- **Sie hat bereits Geld für Sprachwerkzeuge ausgegeben.** Wispr Flow kostet rund 180 $ im Jahr, superwhisper 249 $ einmalig, Aqua Voice 96 $ im Jahr. Die Zahlungsbereitschaft ist nicht hypothetisch, sondern belegt.
- **Sie ist Mac-Power-User.** Menüleisten-Apps sind vertraut, der Begriff "Bedienungshilfen-Berechtigung" schreckt nicht ab.
- **Sie kennt das Gefühl, hinter den eigenen Vorsätzen zurückzubleiben.** Das ist der emotionale Kern: kein Werkzeugproblem, sondern ein Selbstbild-Problem. "Ich habe mein Setup optimiert und nutze es nicht."
- **Sie schreibt viel und formlos.** Slack, Mail, Notizen, Commit-Nachrichten, Dokumentation.

### 2.2 Der schärfste Anwendungsfall: Prompts an KI-Systeme

Das ist die Beobachtung, die das Produkt am stärksten machen kann, und sie steckt in der Entstehungsgeschichte selbst — die Anfrage für diese App wurde getippt, in ein Chat-Eingabefeld.

Prompts sind die mit Abstand diktierfreundlichste Textsorte im Arbeitsalltag:

- lang und ausschweifend, oft mehrere hundert Zeichen am Stück
- umgangssprachlich formuliert, kein Fachjargon, der falsch transkribiert wird
- **Formatierung spielt keine Rolle** — genau der Punkt, an dem Diktieren sonst scheitert
- Tippfehler sind folgenlos, das Modell versteht es trotzdem
- die Häufigkeit steigt gerade steil an, bei genau der Zielgruppe

Wer täglich zwanzig Prompts tippt, verschenkt dort mehr Zeit als in jeder anderen Anwendung. Und niemand adressiert das bisher.

**Produktkonsequenz:** TalkRemind sollte KI-Eingabefelder besonders behandeln — Claude Desktop, ChatGPT, Cursor, Perplexity, die Chat-Seitenleisten in IDEs. Dort darf die Schwelle niedriger liegen und der Hinweis früher kommen, weil die Trefferwahrscheinlichkeit dort am höchsten ist. Das ist gleichzeitig der beste Aufhänger für die Vermarktung: "Du tippst deine Prompts? Das ist die eine Stelle, an der Sprechen immer schneller ist."

### 2.3 Zweitgruppe: Menschen mit Handgelenks- oder Sehnenbeschwerden

Für sie ist weniger Tippen kein Effizienzthema. Es ist Schmerzvermeidung. Diese Gruppe:

- akzeptiert deutlich aufdringlichere Hinweise (ScreenBlock ist für sie gebaut)
- hat eine erheblich höhere Zahlungsbereitschaft
- ist über Kanäle erreichbar, die die Diktier-Anbieter nicht bespielen (RSI-Foren, Ergonomie-Communities, Physiotherapie-Empfehlungen)
- braucht ein zusätzliches Merkmal: ein **Tages-Anschlagsbudget** ("heute 12.000 von 15.000 Anschlägen") statt nur eines Diktat-Anteils

### 2.4 Wer ausdrücklich nicht die Zielgruppe ist

- Menschen ohne Diktier-App. Für sie ist TalkRemind sinnlos, und ein Onboarding, das erst eine Kaufempfehlung aussprechen muss, verliert sie.
- Menschen in Großraumbüros ohne Rückzugsmöglichkeit. Sie können dem Hinweis nicht folgen, egal wie gut er ist.
- Vielschreiber mit hohem Formatierungsanteil (Tabellen, Code, Formeln). Dort ist Tippen tatsächlich überlegen.

Diese drei Gruppen sollten nicht adressiert werden. Ein Produkt, das versucht, auch sie zu bedienen, wird unschärfer, ohne einen einzigen zusätzlichen zufriedenen Nutzer zu gewinnen.

---

## 3. Verbesserungen

Sortiert nach Wirkung pro Aufwand. Die Nummerierung ist die vorgeschlagene Umsetzungsreihenfolge.

### Stufe 1 — Ohne das hier geht die App nicht in die Welt

**V1 Einstellungen persistieren.** `Settings` ist bereits `Codable`. Als JSON in den Application-Support-Ordner neben die Datenbank, beim Start laden, bei jeder Änderung schreiben. Ein halber Tag, behebt Befund 1.1.

**V2 Start bei Anmeldung.** `SMAppService.mainApp.register()`, als Schalter im Einstellungsfenster, im Onboarding standardmäßig aktiv vorgeschlagen.

**V3 Ruhezeiten nach Uhrzeit.** Die tote Fahne aus 1.2 mit Leben füllen: zwei Uhrzeiten, Wochentage, fertig. Standardvorschlag "vor 9 Uhr und nach 18 Uhr still".

**V4 App-Icon und Bundle.** Ohne `.icns` und ohne echte Bundle-Identität gibt es keine Signierung, keine Benachrichtigungen, kein Sparkle, keinen Homebrew-Cask. Das blockiert die gesamte Auslieferung.

### Stufe 2 — Reibung wegnehmen

**V5 Schlummern per Tastendruck statt per Klick.** Statt einer Schaltfläche im Hinweis (die einen Mausweg erzwingt und dem "kein Fokus stehlen"-Prinzip zuwiderläuft): Solange ein Hinweis sichtbar ist, gilt

- **Esc** → dieser Hinweis weg, 30 Minuten Ruhe
- **Esc zweimal** → für heute in dieser App Ruhe

Die Hände bleiben auf der Tastatur, es gibt keinen Klick, und der Nutzer muss nicht zielen. Für einen Hinweis, der drei Sekunden steht, ist das der einzige Weg, der schnell genug ist. Umsetzbar über denselben globalen Ereignis-Monitor, der für ScreenBlock schon existiert.

**V6 Linksklick zeigt sofort die Zahlen.** Linksklick auf das Menüleistensymbol öffnet das Statistik-Popover, Rechtsklick (oder Ctrl-Klick) das Menü. Spart einen Klick bei der Aktion, die am häufigsten vorkommt, und entspricht dem, was Nutzer von anderen Menüleisten-Apps kennen.

**V7 Pausieren mit Zeitoptionen im Menü.** Untermenü: 30 Minuten / 2 Stunden / bis heute Abend / bis morgen / bis auf Weiteres. Dazu ein globales Tastenkürzel, das um die Stufen rotiert. Der bestehende Notausgang bleibt als harte, immer gleiche Stufe erhalten.

**V8 Hotkey automatisch lernen.** Statt den Hotkey aus einer Tabelle zu raten: Wenn ein Diktat-Ereignis erkannt wird, war die unmittelbar davor gedrückte Tastenkombination mit hoher Wahrscheinlichkeit der Auslöser. Nach zwei bis drei übereinstimmenden Beobachtungen ist der echte Hotkey bekannt — inklusive individueller Umbelegungen, die kein Katalog je enthalten könnte. Bis dahin zeigt der Hinweis nur den App-Namen statt einer falschen Tastenangabe.

**V9 Onboarding auf das Nötige kürzen.** Ist genau eine Diktier-App installiert, wird sie gesetzt statt abgefragt — mit einer Zeile "FluidVoice erkannt" und einem unscheinbaren "ändern". Von vier Seiten bleiben damit für die meisten Nutzer zwei übrig.

**V10 Sofortiges Erfolgserlebnis im Onboarding.** Im Diktat-Test nicht nur "erkannt" melden, sondern rechnen: *"47 Wörter in 12 Sekunden. Getippt hättest du dafür etwa 40 Sekunden gebraucht."* Das ist der Moment, in dem aus einer Behauptung ein eigenes Erlebnis wird — und er kostet nichts außer der Rechnung, deren Bestandteile ohnehin schon gemessen werden.

### Stufe 3 — Was die App zu einem Produkt macht

**V11 KI-Eingabefelder besonders behandeln.** Eine zweite Katalogdatei analog zu `dictation-apps.json`, die KI-Chat-Kontexte kennt (Claude Desktop, ChatGPT, Cursor, Perplexity, die Chat-Ansichten in VS Code und JetBrains). Dort gilt eine eigene, niedrigere Zeichenschwelle. Begründung in Abschnitt 2.2.

Das ist zugleich das stärkste Marketingargument und der Grund, warum die App auch dann relevant bleibt, wenn Wispr Flow eine eigene Erinnerung einbaut: Ein Anbieter erinnert an sein eigenes Produkt. TalkRemind erinnert an die Tätigkeit.

**V12 Menüleistensymbol zeigt den Tagesstand.** Ein dünner Ring oder Balken um das Symbol, gefüllt nach Diktat-Anteil des Tages. Kein Klick, keine Zahl, nur ein peripherer Eindruck — und damit die einzige Stelle, an der die App ständig präsent ist, ohne zu stören.

**V13 Zeitersparnis sichtbar machen.** Die Rechnung aus F-STAT-2 gehört nicht ins Kleingedruckte, sondern in die erste Zeile des Popovers, sobald genug Daten da sind. "Diese Woche 34 Minuten gespart" ist die einzige Zahl, die den Kaufpreis rechtfertigt.

**V14 Wochenrückblick als Fenster statt als Benachrichtigung.** Die Benachrichtigung ist der Aufhänger, das Fenster liefert den Inhalt: Verlauf über acht Wochen, beste Apps, schwächste Apps, Wirksamkeitsquote der Hinweise. Einmal pro Woche, freiwillig zu öffnen.

**V15 Profile je App.** Stil und Empfindlichkeit pro App überschreibbar (F-STY-6): Dezent in Slack, ScreenBlock im Schreibprogramm, gar nichts im Terminal.

**V16 Kalender statt Mikrofon für Meeting-Erkennung.** Die jetzige Erkennung über Mikrofonbelegung greift erst, wenn das Meeting läuft. Ein Blick in den Kalender (nur Anfangs- und Endzeiten, keine Titel, keine Teilnehmer) erkennt es vorher und deckt auch Telefonate und Präsenztermine ab. Optional, standardmäßig aus, weil es eine weitere Berechtigung kostet.

**V17 Diagnoseansicht für Menschen.** Die letzten 50 Auslöseprüfungen als Tabelle mit Zeit, App, Zeichenzahl und Ergebnis in Klartext ("kein Hinweis: Terminal ist ausgenommen"). Der rohe Log bleibt daneben erreichbar. Halbiert den Aufwand bei Support-Anfragen und ist bei einer App, die Tastaturereignisse liest, auch ein Vertrauensinstrument: man kann nachsehen, was sie tut.

### Stufe 4 — Später, wenn die Nachfrage steht

**V18 Tages-Anschlagsbudget** für die Gesundheitszielgruppe (2.3).

**V19 Englische Fassung.** Die Zielgruppe ist international, der deutschsprachige Markt allein ist zu klein. Kein Wert, solange das Produkt nicht steht — aber vor dem ersten größeren Marketingversuch unverzichtbar.

**V20 Team-Auswertung.** Erst nach Beleg der Privatkunden-Nachfrage, mit den Datenschutzauflagen aus dem PRD (k-Anonymität ≥ 5, keine App-Namen, keine Einzelwerte).

---

## 4. Tastenkürzel

Vorschlag für den vollständigen Satz. Alles global, damit es aus jeder App heraus greift.

| Kürzel | Wirkung |
|---|---|
| **Esc** (nur während ein Hinweis sichtbar ist) | Hinweis weg, 30 Minuten Ruhe in dieser App |
| **Esc, Esc** | Für heute Ruhe in dieser App |
| **Cmd+Shift+Option+P** | Notausgang: eine Stunde komplett still (bleibt wie gebaut) |
| **Cmd+Shift+Option+T** | Pause weiterschalten: 30 min → 2 h → heute → aus |
| **Cmd+Shift+Option+S** | Statistik-Popover öffnen |

Alle Kürzel müssen umbelegbar sein. Die Vierfach-Modifier sind bewusst sperrig gewählt, weil sie mit nichts kollidieren; wer sie oft braucht, legt sie um.

---

## 5. Lizenz- und Update-Mechanik

Übernommen von SideSchedule, weil sich die Kette dort bereits im Betrieb bewährt hat und kein eigener Server nötig ist.

### 5.1 Lizenzierung

- **Lemon Squeezy License API** (`activate` / `validate` / `deactivate`), kein eigenes Backend. Lemon Squeezy ist Händler im eigenen Namen und übernimmt damit die Umsatzsteuer-Abwicklung — bei internationalem Verkauf der ausschlaggebende Punkt.
- **Testphase 14 Tage**, ohne Konto, ohne Zahlungsdaten.
- **Schlüssel und Startdatum der Testphase im Schlüsselbund**, nicht in `UserDefaults`. Überlebt Löschen und Neuinstallation — sonst ist die Testphase durch Neuinstallation beliebig oft verlängerbar.
- **Zustand `licenseInvalid` getrennt von "kein Schlüssel"**: Wenn eine Hintergrundprüfung einmal fehlschlägt, bleibt der Schlüssel gespeichert und die App nutzbar. SideSchedule hat diese Unterscheidung nachträglich eingebaut, nachdem ein vorübergehender Fehlschlag legitimen Kunden den Schlüssel gelöscht hatte. Diesen Umweg kann TalkRemind auslassen.
- **"Diesen Mac abmelden"** gibt den Aktivierungsplatz bei Lemon Squeezy wieder frei — nötig bei Gerätewechsel, und ohne diese Funktion landet jeder Gerätewechsel im Support.
- **Offline-Toleranz 30 Tage.** Wer im Flugzeug arbeitet, verliert seine Lizenz nicht.

### 5.2 Verhalten nach Ablauf der Testphase

Hier lohnt eine Abweichung von SideSchedule. Eine Hinweis-App, die nach 14 Tagen komplett abschaltet, verliert genau in dem Moment den Kontakt, in dem die Gewohnheit gerade zu greifen beginnt. Besser:

- Die **Aufzeichnung läuft weiter** (kostenlos, dauerhaft): Statistik, Zeitersparnis, Wochenrückblick.
- Die **Hinweise hören auf**. Das ist die bezahlte Funktion.

Damit sieht der Nutzer jede Woche, wie sein Diktat-Anteil ohne Hinweise wieder absackt. Das ist das ehrlichste und zugleich wirksamste Verkaufsargument, das dieses Produkt haben kann — es beweist seinen eigenen Nutzen an den Daten des Nutzers.

### 5.3 Updates und Auslieferung

- **Developer ID**, Hardened Runtime, notarisiert und gestapelt, universal (arm64 + x86_64).
- **.dmg** als Download, **Sparkle** für Updates, EdDSA-signierte Zip-Dateien.
- **Zweites, öffentliches Repository** nur für Build und Appcast (`talkremind-releases`), Quellcode bleibt privat — genau die Aufteilung, die SideSchedule fährt.
- **Homebrew-Cask** mit `auto_updates true`, damit Homebrew Sparkle nicht ins Gehege kommt.
- Die Signierungs- und Notarisierungsskripte aus SideSchedule sind fast unverändert übernehmbar. Wichtig ist die dort gelernte Lehre: Das Skript muss **abbrechen, wenn das signierte Bundle ohne die erwarteten Entitlements herauskommt**. In SideSchedule hat genau dieser Fall eine Version lang die Kalenderberechtigung unbenutzbar gemacht.

### 5.4 Was bei TalkRemind zusätzlich zu beachten ist

Die Bedienungshilfen-Berechtigung wird von macOS an die Code-Signatur gebunden. Jede Neusignierung mit anderer Identität entzieht sie. Für die Auslieferung heißt das: von Anfang an mit der endgültigen Developer-ID signieren, nicht erst ad hoc und später umstellen — sonst verlieren frühe Tester ihre Berechtigung bei einem Update und die App funktioniert wortlos nicht mehr.

---

## 6. Vorgeschlagene Reihenfolge

1. **V1–V4** (Stufe 1). Ohne Persistenz, Autostart, Ruhezeiten und ein echtes Bundle ist alles andere Zierrat.
2. **Signierung, Notarisierung, Sparkle, Lizenz** nach Abschnitt 5. Ab hier ist die App auslieferbar.
3. **V5–V10** (Stufe 2). Hier entscheidet sich, ob die App nach einer Woche noch aktiv ist.
4. **Eigennutzung über mindestens zwei Wochen.** Danach die vier Empfindlichkeitsstufen anhand echter Daten nachjustieren.
5. **V11–V13**, beginnend mit der KI-Eingabefeld-Erkennung — das ist die Funktion mit dem größten Unterschied zum Wettbewerb.
6. Alles Weitere nach Rückmeldung der ersten Nutzer, nicht nach Plan.
