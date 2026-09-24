import Foundation

/// Hand-rolled string table rather than .strings/String Catalog resources —
/// this is a Swift Package executable, not an Xcode app target, and the
/// app needs to switch language independent of the system locale (someone
/// picking "English" while macOS itself is set to German), which the
/// standard NSLocalizedString/Bundle mechanism doesn't support without
/// extra bundle-swapping plumbing anyway. Mirrors the same pattern already
/// proven in Sideschedule.
enum AppLanguage: String, CaseIterable {
    case system, de, en, fr, es, it, pt

    var displayName: String {
        switch self {
        case .system: return "System"
        case .de: return "Deutsch"
        case .en: return "English"
        case .fr: return "Français"
        case .es: return "Español"
        case .it: return "Italiano"
        case .pt: return "Português"
        }
    }

    var locale: Locale {
        switch self {
        case .system: return Locale.autoupdatingCurrent
        case .de: return Locale(identifier: "de_DE")
        case .en: return Locale(identifier: "en_US")
        case .fr: return Locale(identifier: "fr_FR")
        case .es: return Locale(identifier: "es_ES")
        case .it: return Locale(identifier: "it_IT")
        case .pt: return Locale(identifier: "pt_BR")
        }
    }
}

enum L10n {

    /// Resolves "System" to the first supported entry of the device's
    /// preferred-language list (System Settings › Language & Region), not
    /// `Locale.current` — that follows the region *format*, so an English
    /// UI with an Austrian region used to come out German. A device with no
    /// supported language at all gets English, the most widely understood
    /// fallback; missing strings still fall back to German in `t(_:)`.
    static var current: AppLanguage {
        let setting = Preferences.language
        guard setting == .system else { return setting }
        return resolveSystemLanguage(preferred: Locale.preferredLanguages)
    }

    static func resolveSystemLanguage(preferred: [String]) -> AppLanguage {
        preferred.lazy
            .compactMap { Locale(identifier: $0).language.languageCode?.identifier }
            .compactMap { AppLanguage(rawValue: $0) }
            .first { $0 != .system } ?? .en
    }

    static func t(_ key: Key) -> String {
        table[key]?[current] ?? table[key]?[.de] ?? key.rawValue
    }

    enum Key: String {
        // Nudge hints (rotating, F-STY-2/3)
        case hint1, hint2, hint3, hint4, hint5, hint6, hint7, hint8, hint9, hint10, hint11, hint12
        case screenBlockSubtitle

        // Nudge style names + descriptions (shared by Settings + Onboarding)
        case styleSubtleName, styleSubtleDesc
        case styleNotableName, styleNotableDesc
        case styleTextfieldName, styleTextfieldDesc
        case styleScreenBlockName, styleScreenBlockDesc

        // Status-item menu
        case menuStatsToday, menuSettings, menuDiagnostics, menuTestStyle
        case menuPause, menuPause30Min, menuPause2Hours, menuPauseUntilEvening
        case menuPauseUntilTomorrow, menuPauseIndefinitely, menuResume
        case menuActive, menuCheckForUpdates, menuLicense, menuQuit
        case permissionChecking, permissionGranted, permissionMissing

        // Settings window
        case settingsWindowTitle
        case catSensitivity, catStyle, catApps, catQuiet, catData, catGeneral, catLicense
        case sensitivityRelaxed, sensitivityNormal, sensitivityVigilant, sensitivityStrict
        case sensitivityDescFormat
        case wordThresholdLabelFormat, maxNudgesPerHourLabelFormat
        case replaySimulatorTitle, replaySimulatorNoData, replaySimulatorResultFormat, replaySimulatorAppsPrefix
        case previewStyleButton
        case exemptAppsCaption, exemptAppsRemove, exemptAppsAdd, exemptAppsNoneAvailable
        case exemptAppsNotInstalled
        case quietCaption, quietActive, quietFrom, quietTo, quietFormatHint
        case dataExportJSON, dataExportCSV, dataEraseAll
        case dataExportCaption, dataEraseCaption
        case eraseConfirmTitle, eraseConfirmMessage, eraseConfirmButton, cancelButton
        case exportErrorFormat, genericErrorTitle
        case generalLaunchAtLogin, generalLaunchAtLoginHint, generalEmergencyHotkey
        case sectionLanguage, languageHint
        case sectionMenuBarIcon, menuBarIconStyleDonut, menuBarIconStyleAppIcon, menuBarIconStyleSymbol, menuBarIconStyleSymbolPercent, menuBarIconStyleLogo, menuBarIconStyleLogoPercent
        case sectionAccessibilityPermission

        // Onboarding
        case onboardingWindowTitle, onboardingBack, onboardingNext, onboardingFinish
        case onbBrandTagline, onbBrandBody, onbBrandMadeBy, onbBrandStart
        case catDeveloper, devCaption, devRestartOnboarding, devOpenLiveDatabase
        case catSync, syncToggle, syncCaption, syncNow, syncStatusUnavailable, syncStatusOff, syncStatusChecking
        case syncStatusNoAccount, syncStatusActive, syncStatusLastFormat, syncStatusErrorFormat, dataEraseEverywhereNote
        case liveDbWindowTitle, liveDbRowCountFormat, liveDbUnavailable
        case onb0Title, onb0Body1, onb0Body2, onb0Body3
        case onb1Title, onb1Body1, onb1GrantButton
        case onb1StatusGranted, onb1StatusNotGranted
        case onb2Title, onb2Body, onb2TestButton
        case onb2TestNotConfirmed, onb2LoadingFormat, onb2SuccessMessageFormat, onb2TimeoutMessage
        case onb2SingleAppConfirmedFormat, onb2ChooseOtherApp, onb2InstalledSuffix, onb2DefaultAppName, dictationAppGenericFallback
        case onb3Title
        case generalLaunchAtLoginUnavailableTitle

        // Stats popover
        case statsSavedThisWeek, statsBeingMeasured, statsNoNotableSavingYet, statsMinutesFormat
        case statsDatabaseUnavailable, statsSeeDiagnostics
        case statsShareToday, statsShareDetailFormat, statsWeekTrend
        case statsStreak, statsStreakBadgeFormat, statsSettingsLink
        case statsTabOverview, statsTabReminded, statsAppsCaption, statsAppsRangeToday, statsAppsRangeWeek, statsAppsEmpty
        case settingsVersionFormat, settingsVersionDevBuild

        // Diagnostics
        case diagnosticsWindowTitle, diagnosticsColTime, diagnosticsColApp, diagnosticsColChars, diagnosticsColResult
        case diagnosticsNoNudgePrefix, diagnosticsNudgeShownPrefix, diagnosticsNudgeShownSlowWriterPrefix

        // Licensing
        case licenseSectionTitle
        case licenseTrialDaysRemainingFormat, licenseTrialLastDay, licenseTrialExpired, licenseActive, licenseInvalidStatus
        case licenseKeyPlaceholder, licenseActivateButton, licenseActivating
        case licenseBuyButtonFormat, licenseDeactivateButton, licenseRetryButton
        case licenseEnterKeyPrompt, licenseInvalidKey, licenseNoServerResponse, licenseConnectionFailed
        case licenseDeactivateConfirmTitle, licenseDeactivateConfirmMessage
        case licenseDeactivateOfflineWarning
        case licenseGateTitle, licenseGateMessageFormat

        // Calibration / exemption alerts, pause labels
        case pauseEmergencyLabel, pauseIndefiniteLabel
        case calibrationDoneTitle, calibrationDoneMessageFormat, calibrationApply, calibrationKeepCurrent
        case exemptionSuggestionTitle, exemptionSuggestionMessageFormat, exemptionSuggestionApply, exemptionSuggestionKeepTrying
        case presetCustom
        case weeklySummaryTitle, weeklySummaryBodyFormat, weeklySummaryNotEnoughData
    }

    private static let table: [Key: [AppLanguage: String]] = [
        // MARK: Nudge hints
        .hint1: [.de: "Diktieren statt weitertippen", .en: "Dictate instead of typing on", .fr: "Dicter plutôt que continuer à taper", .es: "Dicta en vez de seguir escribiendo", .it: "Detta invece di continuare a digitare", .pt: "Ditar em vez de continuar digitando"],
        .hint2: [.de: "Deine Diktier-App wartet", .en: "Your dictation app is waiting", .fr: "Votre appli de dictée attend", .es: "Tu app de dictado está esperando", .it: "La tua app di dettatura è pronta", .pt: "Seu app de ditado está esperando"],
        .hint3: [.de: "Das ginge auch per Stimme", .en: "This could be said instead", .fr: "Cela pourrait se dire à voix haute", .es: "Esto también podría decirse en voz alta", .it: "Questo potresti anche dettarlo", .pt: "Isso também daria para ditar"],
        .hint4: [.de: "Sprechen wäre hier schneller", .en: "Speaking would be faster here", .fr: "Parler irait plus vite ici", .es: "Hablar sería más rápido aquí", .it: "Parlare sarebbe più veloce qui", .pt: "Falar seria mais rápido aqui"],
        .hint5: [.de: "Kurz innehalten und sprechen?", .en: "Pause a moment and speak?", .fr: "Faire une pause et parler ?", .es: "¿Una pausa breve y hablar?", .it: "Una breve pausa per parlare?", .pt: "Uma pausa rápida para falar?"],
        .hint6: [.de: "Stimme statt Tastatur?", .en: "Voice instead of keyboard?", .fr: "La voix plutôt que le clavier ?", .es: "¿Voz en lugar de teclado?", .it: "Voce invece della tastiera?", .pt: "Voz em vez de teclado?"],
        .hint7: [.de: "Das könntest du auch diktieren", .en: "You could dictate this instead", .fr: "Vous pourriez aussi dicter ceci", .es: "Podrías dictar esto en su lugar", .it: "Potresti anche dettare questo", .pt: "Você também poderia ditar isso"],
        .hint8: [.de: "Zeit für die Diktier-App", .en: "Time for the dictation app", .fr: "C'est le moment de dicter", .es: "Momento de usar el dictado", .it: "È il momento di dettare", .pt: "Hora de usar o ditado"],
        .hint9: [.de: "Sprich es einfach", .en: "Just say it", .fr: "Dites-le simplement", .es: "Dilo sin más", .it: "Dillo e basta", .pt: "É só falar"],
        .hint10: [.de: "Tastatur pausieren, Stimme nutzen", .en: "Pause the keyboard, use your voice", .fr: "Mettez le clavier en pause, utilisez la voix", .es: "Pausa el teclado, usa tu voz", .it: "Metti in pausa la tastiera, usa la voce", .pt: "Pause o teclado, use a voz"],
        .hint11: [.de: "Schneller per Diktat", .en: "Faster by dictation", .fr: "Plus rapide en dictant", .es: "Más rápido dictando", .it: "Più veloce dettando", .pt: "Mais rápido ditando"],
        .hint12: [.de: "Deine Hände könnten Pause machen", .en: "Your hands could use a break", .fr: "Vos mains pourraient faire une pause", .es: "Tus manos podrían descansar", .it: "Le tue mani potrebbero riposare", .pt: "Suas mãos poderiam descansar"],
        .screenBlockSubtitle: [.de: "Klicken oder Esc zum Schließen — löst sich in 10s von selbst auf", .en: "Click or press Esc to close — resolves on its own in 10s", .fr: "Cliquez ou appuyez sur Échap pour fermer — se referme seul en 10 s", .es: "Haz clic o pulsa Esc para cerrar — se cierra solo en 10 s", .it: "Clicca o premi Esc per chiudere — si chiude da sé in 10s", .pt: "Clique ou pressione Esc para fechar — fecha sozinho em 10s"],

        // MARK: Nudge styles
        .styleSubtleName: [.de: "Dezent", .en: "Subtle", .fr: "Discret", .es: "Discreto", .it: "Discreto", .pt: "Discreto"],
        .styleSubtleDesc: [.de: "Nur das Menüleistensymbol ändert sich kurz.", .en: "Only the menu-bar icon briefly changes.", .fr: "Seule l'icône de la barre de menus change brièvement.", .es: "Solo el icono de la barra de menús cambia brevemente.", .it: "Solo l'icona nella barra dei menu cambia brevemente.", .pt: "Apenas o ícone da barra de menus muda brevemente."],
        .styleNotableName: [.de: "Merklich", .en: "Notable", .fr: "Notable", .es: "Notable", .it: "Notevole", .pt: "Notável"],
        .styleNotableDesc: [.de: "Eine macOS-Systembenachrichtigung erscheint (empfohlen).", .en: "A macOS system notification appears (recommended).", .fr: "Une notification système macOS apparaît (recommandé).", .es: "Aparece una notificación del sistema macOS (recomendado).", .it: "Appare una notifica di sistema macOS (consigliato).", .pt: "Aparece uma notificação do sistema macOS (recomendado)."],
        .styleTextfieldName: [.de: "Textfield", .en: "Textfield", .fr: "Champ de texte", .es: "Campo de texto", .it: "Campo di testo", .pt: "Campo de texto"],
        .styleTextfieldDesc: [.de: "Ein Hinweis direkt unter der Schreibmarke.", .en: "A hint directly beneath the text cursor.", .fr: "Une info-bulle juste sous le curseur de texte.", .es: "Un aviso justo debajo del cursor de texto.", .it: "Un avviso proprio sotto il cursore di testo.", .pt: "Um aviso logo abaixo do cursor de texto."],
        .styleScreenBlockName: [.de: "ScreenBlock", .en: "ScreenBlock", .fr: "ScreenBlock", .es: "ScreenBlock", .it: "ScreenBlock", .pt: "ScreenBlock"],
        .styleScreenBlockDesc: [.de: "Der Bildschirm verdunkelt sich kurz — für spürbare Erinnerung.", .en: "The screen briefly dims — for a reminder you'll actually notice.", .fr: "L'écran s'assombrit brièvement — pour un rappel que l'on remarque vraiment.", .es: "La pantalla se oscurece brevemente — para un recordatorio que sí se note.", .it: "Lo schermo si oscura brevemente — per un promemoria che si nota davvero.", .pt: "A tela escurece brevemente — para um lembrete que você realmente perceba."],

        // MARK: Status-item menu
        .menuStatsToday: [.de: "Statistik heute…", .en: "Statistics Today…", .fr: "Statistiques du jour…", .es: "Estadísticas de hoy…", .it: "Statistiche di oggi…", .pt: "Estatísticas de hoje…"],
        .menuSettings: [.de: "Einstellungen…", .en: "Preferences…", .fr: "Réglages…", .es: "Preferencias…", .it: "Preferenze…", .pt: "Preferências…"],
        .menuDiagnostics: [.de: "Diagnose anzeigen…", .en: "Show Diagnostics…", .fr: "Afficher le diagnostic…", .es: "Mostrar diagnóstico…", .it: "Mostra diagnostica…", .pt: "Mostrar diagnóstico…"],
        .menuTestStyle: [.de: "Hinweisstil testen", .en: "Test Nudge Style", .fr: "Tester le style de rappel", .es: "Probar estilo de aviso", .it: "Prova stile promemoria", .pt: "Testar estilo de aviso"],
        .menuPause: [.de: "Pausieren", .en: "Pause", .fr: "Mettre en pause", .es: "Pausar", .it: "Metti in pausa", .pt: "Pausar"],
        .menuPause30Min: [.de: "30 Minuten", .en: "30 Minutes", .fr: "30 minutes", .es: "30 minutos", .it: "30 minuti", .pt: "30 minutos"],
        .menuPause2Hours: [.de: "2 Stunden", .en: "2 Hours", .fr: "2 heures", .es: "2 horas", .it: "2 ore", .pt: "2 horas"],
        .menuPauseUntilEvening: [.de: "Bis heute Abend", .en: "Until This Evening", .fr: "Jusqu'à ce soir", .es: "Hasta esta noche", .it: "Fino a stasera", .pt: "Até esta noite"],
        .menuPauseUntilTomorrow: [.de: "Bis morgen früh", .en: "Until Tomorrow Morning", .fr: "Jusqu'à demain matin", .es: "Hasta mañana por la mañana", .it: "Fino a domani mattina", .pt: "Até amanhã de manhã"],
        .menuPauseIndefinitely: [.de: "Bis auf Weiteres", .en: "Until Further Notice", .fr: "Jusqu'à nouvel ordre", .es: "Hasta nuevo aviso", .it: "Fino a nuovo avviso", .pt: "Até novo aviso"],
        .menuResume: [.de: "Fortsetzen", .en: "Resume", .fr: "Reprendre", .es: "Reanudar", .it: "Riprendi", .pt: "Retomar"],
        .menuActive: [.de: "Aktiv", .en: "Active", .fr: "Actif", .es: "Activo", .it: "Attivo", .pt: "Ativo"],
        .menuCheckForUpdates: [.de: "Nach Updates suchen…", .en: "Check for Updates…", .fr: "Rechercher des mises à jour…", .es: "Buscar actualizaciones…", .it: "Controlla aggiornamenti…", .pt: "Buscar atualizações…"],
        .menuLicense: [.de: "Lizenz…", .en: "License…", .fr: "Licence…", .es: "Licencia…", .it: "Licenza…", .pt: "Licença…"],
        .menuQuit: [.de: "Beenden", .en: "Quit", .fr: "Quitter", .es: "Salir", .it: "Esci", .pt: "Sair"],
        .permissionChecking: [.de: "Bedienungshilfen: wird geprüft…", .en: "Accessibility: checking…", .fr: "Accessibilité : vérification…", .es: "Accesibilidad: comprobando…", .it: "Accessibilità: verifica…", .pt: "Acessibilidade: verificando…"],
        .permissionGranted: [.de: "Bedienungshilfen: erteilt", .en: "Accessibility: granted", .fr: "Accessibilité : accordée", .es: "Accesibilidad: concedida", .it: "Accessibilità: concessa", .pt: "Acessibilidade: concedida"],
        .permissionMissing: [.de: "Bedienungshilfen: fehlt — Klick öffnet Systemeinstellungen", .en: "Accessibility: missing — click opens System Settings", .fr: "Accessibilité : manquante — cliquez pour ouvrir Réglages Système", .es: "Accesibilidad: falta — haz clic para abrir Ajustes del Sistema", .it: "Accessibilità: mancante — clicca per aprire Impostazioni di Sistema", .pt: "Acessibilidade: ausente — clique para abrir Ajustes do Sistema"],

        // MARK: Settings window
        .settingsWindowTitle: [.de: "TalkRemind – Einstellungen", .en: "TalkRemind – Preferences", .fr: "TalkRemind – Réglages", .es: "TalkRemind – Preferencias", .it: "TalkRemind – Preferenze", .pt: "TalkRemind – Preferências"],
        .catSensitivity: [.de: "Empfindlichkeit", .en: "Sensitivity", .fr: "Sensibilité", .es: "Sensibilidad", .it: "Sensibilità", .pt: "Sensibilidade"],
        .catStyle: [.de: "Hinweisstil", .en: "Nudge Style", .fr: "Style de rappel", .es: "Estilo de aviso", .it: "Stile promemoria", .pt: "Estilo de aviso"],
        .catApps: [.de: "Ausgenommene Apps", .en: "Excluded Apps", .fr: "Applications exclues", .es: "Apps excluidas", .it: "App escluse", .pt: "Apps excluídos"],
        .catQuiet: [.de: "Ruhezeiten", .en: "Quiet Hours", .fr: "Heures calmes", .es: "Horas de silencio", .it: "Ore silenziose", .pt: "Horário silencioso"],
        .catData: [.de: "Daten", .en: "Data", .fr: "Données", .es: "Datos", .it: "Dati", .pt: "Dados"],
        .catGeneral: [.de: "Allgemein", .en: "General", .fr: "Général", .es: "General", .it: "Generale", .pt: "Geral"],
        .catLicense: [.de: "Lizenz", .en: "License", .fr: "Licence", .es: "Licencia", .it: "Licenza", .pt: "Licença"],
        .sensitivityRelaxed: [.de: "Entspannt", .en: "Relaxed", .fr: "Détendu", .es: "Relajado", .it: "Rilassato", .pt: "Relaxado"],
        .sensitivityNormal: [.de: "Normal", .en: "Normal", .fr: "Normal", .es: "Normal", .it: "Normale", .pt: "Normal"],
        .sensitivityVigilant: [.de: "Wachsam", .en: "Vigilant", .fr: "Vigilant", .es: "Vigilante", .it: "Vigile", .pt: "Vigilante"],
        .sensitivityStrict: [.de: "Streng", .en: "Strict", .fr: "Strict", .es: "Estricto", .it: "Rigoroso", .pt: "Rigoroso"],
        .sensitivityDescFormat: [.de: "%@ — ab %d Zeichen, min. %ds, höchstens %d/Tag", .en: "%@ — from %d characters, min. %ds, at most %d/day", .fr: "%@ — à partir de %d caractères, min. %ds, au plus %d/jour", .es: "%@ — desde %d caracteres, mín. %ds, máx. %d/día", .it: "%@ — da %d caratteri, min. %ds, al massimo %d/giorno", .pt: "%@ — a partir de %d caracteres, mín. %ds, no máximo %d/dia"],
        .wordThresholdLabelFormat: [.de: "Hinweis ab %d Wörtern", .en: "Nudge after %d words", .fr: "Rappel après %d mots", .es: "Aviso tras %d palabras", .it: "Promemoria dopo %d parole", .pt: "Aviso após %d palavras"],
        .maxNudgesPerHourLabelFormat: [.de: "Max. %d Hinweise/Stunde je App", .en: "Max %d nudges/hour per app", .fr: "Max. %d rappels/heure par appli", .es: "Máx. %d avisos/hora por app", .it: "Max %d promemoria/ora per app", .pt: "Máx. %d avisos/hora por app"],
        .replaySimulatorTitle: [.de: "Rückspiel-Simulator (letzte 7 Tage)", .en: "Replay Simulator (last 7 days)", .fr: "Simulateur de relecture (7 derniers jours)", .es: "Simulador de repetición (últimos 7 días)", .it: "Simulatore di replay (ultimi 7 giorni)", .pt: "Simulador de repetição (últimos 7 dias)"],
        .replaySimulatorNoData: [.de: "Noch keine Daten aus den letzten 7 Tagen — der Simulator füllt sich, sobald TalkRemind eine Weile mitgelaufen ist.", .en: "No data yet from the last 7 days — the simulator fills in once TalkRemind has been running a while.", .fr: "Pas encore de données sur les 7 derniers jours — le simulateur se remplira une fois TalkRemind lancé depuis un moment.", .es: "Aún no hay datos de los últimos 7 días — el simulador se completará cuando TalkRemind lleve un tiempo funcionando.", .it: "Ancora nessun dato dagli ultimi 7 giorni — il simulatore si popolerà quando TalkRemind sarà in esecuzione da un po'.", .pt: "Ainda sem dados dos últimos 7 dias — o simulador se preenche assim que o TalkRemind rodar por um tempo."],
        .replaySimulatorResultFormat: [.de: "Mit dieser Einstellung hättest du in %d Tagen %d Hinweise bekommen, Ø %@/Tag.", .en: "With this setting you'd have gotten %2$d nudges in %1$d days, avg. %3$@/day.", .fr: "Avec ce réglage, vous auriez reçu %2$d rappels en %1$d jours, soit %3$@/jour en moyenne.", .es: "Con este ajuste habrías recibido %2$d avisos en %1$d días, media de %3$@/día.", .it: "Con questa impostazione avresti ricevuto %2$d promemoria in %1$d giorni, media %3$@/giorno.", .pt: "Com essa configuração, você teria recebido %2$d avisos em %1$d dias, média de %3$@/dia."],
        .replaySimulatorAppsPrefix: [.de: "Davon", .en: "Of which", .fr: "Dont", .es: "De los cuales", .it: "Di cui", .pt: "Sendo"],
        .previewStyleButton: [.de: "Vorschau ansehen", .en: "Watch Preview", .fr: "Voir l'aperçu", .es: "Ver vista previa", .it: "Guarda anteprima", .pt: "Ver prévia"],
        .exemptAppsCaption: [.de: "Nie Hinweise, unabhängig von der Empfindlichkeit.", .en: "Never any nudges, regardless of sensitivity.", .fr: "Jamais de rappel, quelle que soit la sensibilité.", .es: "Nunca hay avisos, sin importar la sensibilidad.", .it: "Mai promemoria, indipendentemente dalla sensibilità.", .pt: "Nunca há avisos, independentemente da sensibilidade."],
        .exemptAppsRemove: [.de: "Entfernen", .en: "Remove", .fr: "Supprimer", .es: "Quitar", .it: "Rimuovi", .pt: "Remover"],
        .exemptAppsAdd: [.de: "Hinzufügen", .en: "Add", .fr: "Ajouter", .es: "Añadir", .it: "Aggiungi", .pt: "Adicionar"],
        .exemptAppsNoneAvailable: [.de: "Keine weiteren laufenden Apps", .en: "No other running apps", .fr: "Aucune autre application en cours", .es: "No hay otras apps en ejecución", .it: "Nessun'altra app in esecuzione", .pt: "Nenhum outro app em execução"],
        .exemptAppsNotInstalled: [.de: "Nicht auf diesem Mac installiert", .en: "Not installed on this Mac", .fr: "Non installée sur ce Mac", .es: "No instalada en este Mac", .it: "Non installata su questo Mac", .pt: "Não instalado neste Mac"],
        .quietCaption: [.de: "In diesem Zeitfenster kommt nie ein Hinweis.", .en: "No nudge ever arrives in this window.", .fr: "Aucun rappel n'arrive jamais durant cette plage.", .es: "En esta franja nunca llega un aviso.", .it: "In questa fascia non arriva mai un promemoria.", .pt: "Nesta janela nunca chega um aviso."],
        .quietActive: [.de: "Ruhezeit aktiv", .en: "Quiet Hours Active", .fr: "Heures calmes actives", .es: "Horas de silencio activas", .it: "Ore silenziose attive", .pt: "Horário silencioso ativo"],
        .quietFrom: [.de: "von", .en: "from", .fr: "de", .es: "desde", .it: "da", .pt: "de"],
        .quietTo: [.de: "bis", .en: "to", .fr: "à", .es: "hasta", .it: "a", .pt: "até"],
        .quietFormatHint: [.de: "Format HH:MM, z. B. 22:00", .en: "Format HH:MM, e.g. 22:00", .fr: "Format HH:MM, p. ex. 22:00", .es: "Formato HH:MM, p. ej. 22:00", .it: "Formato HH:MM, es. 22:00", .pt: "Formato HH:MM, ex. 22:00"],
        .dataExportJSON: [.de: "Als JSON exportieren…", .en: "Export as JSON…", .fr: "Exporter en JSON…", .es: "Exportar como JSON…", .it: "Esporta come JSON…", .pt: "Exportar como JSON…"],
        .dataExportCSV: [.de: "Als CSV exportieren…", .en: "Export as CSV…", .fr: "Exporter en CSV…", .es: "Exportar como CSV…", .it: "Esporta come CSV…", .pt: "Exportar como CSV…"],
        .dataEraseAll: [.de: "Alle Daten löschen…", .en: "Delete All Data…", .fr: "Supprimer toutes les données…", .es: "Eliminar todos los datos…", .it: "Elimina tutti i dati…", .pt: "Excluir todos os dados…"],
        .dataExportCaption: [.de: "Deine Diktat- und Tippstatistik als Datei sichern — für ein Backup oder um sie selbst auszuwerten.", .en: "Save your dictation and typing stats to a file — for a backup, or to analyze them yourself.", .fr: "Enregistrez vos statistiques de dictée et de frappe dans un fichier — pour une sauvegarde ou pour les analyser vous-même.", .es: "Guarda tus estadísticas de dictado y escritura en un archivo, para una copia de seguridad o para analizarlas tú mismo.", .it: "Salva le tue statistiche di dettatura e digitazione in un file, per un backup o per analizzarle tu stesso.", .pt: "Salve suas estatísticas de ditado e digitação em um arquivo — para backup ou para analisá-las você mesmo."],
        .dataEraseCaption: [.de: "Löscht alle gespeicherten Statistiken unwiderruflich von diesem Mac. Die Einstellungen bleiben erhalten.", .en: "Permanently deletes all stored statistics from this Mac. Your settings are kept.", .fr: "Supprime définitivement toutes les statistiques enregistrées sur ce Mac. Vos réglages sont conservés.", .es: "Elimina permanentemente todas las estadísticas guardadas en este Mac. Tus ajustes se conservan.", .it: "Elimina definitivamente tutte le statistiche salvate su questo Mac. Le impostazioni vengono mantenute.", .pt: "Exclui permanentemente todas as estatísticas salvas neste Mac. Suas configurações são mantidas."],
        .eraseConfirmTitle: [.de: "Alle Daten unwiderruflich löschen?", .en: "Permanently delete all data?", .fr: "Supprimer définitivement toutes les données ?", .es: "¿Eliminar permanentemente todos los datos?", .it: "Eliminare definitivamente tutti i dati?", .pt: "Excluir permanentemente todos os dados?"],
        .eraseConfirmMessage: [.de: "Löscht alle aufgezeichneten Tippläufe, Hinweise und Diktat-Ereignisse. Einstellungen und die gewählte Diktier-App bleiben erhalten. Das kann nicht rückgängig gemacht werden.", .en: "Deletes every recorded typing run, nudge, and dictation event. Settings and the chosen dictation app are kept. This can't be undone.", .fr: "Supprime toutes les sessions de frappe, rappels et événements de dictée enregistrés. Les réglages et l'appli de dictée choisie sont conservés. Action irréversible.", .es: "Elimina todos los tramos de escritura, avisos y eventos de dictado registrados. Se conservan los ajustes y la app de dictado elegida. Esto no se puede deshacer.", .it: "Elimina tutte le sessioni di digitazione, i promemoria e gli eventi di dettatura registrati. Impostazioni e app di dettatura scelta restano. Non può essere annullato.", .pt: "Exclui todas as sessões de digitação, avisos e eventos de ditado registrados. As configurações e o app de ditado escolhido são mantidos. Isso não pode ser desfeito."],
        .eraseConfirmButton: [.de: "Löschen", .en: "Delete", .fr: "Supprimer", .es: "Eliminar", .it: "Elimina", .pt: "Excluir"],
        .cancelButton: [.de: "Abbrechen", .en: "Cancel", .fr: "Annuler", .es: "Cancelar", .it: "Annulla", .pt: "Cancelar"],
        .exportErrorFormat: [.de: "Export konnte nicht gespeichert werden: %@", .en: "The export couldn't be saved: %@", .fr: "L'export n'a pas pu être enregistré : %@", .es: "No se pudo guardar la exportación: %@", .it: "Impossibile salvare l'esportazione: %@", .pt: "Não foi possível salvar a exportação: %@"],
        .genericErrorTitle: [.de: "Fehler", .en: "Error", .fr: "Erreur", .es: "Error", .it: "Errore", .pt: "Erro"],
        .generalLaunchAtLogin: [.de: "Bei Anmeldung starten", .en: "Launch at Login", .fr: "Lancer à la connexion", .es: "Iniciar al abrir sesión", .it: "Avvia all'accesso", .pt: "Abrir no login"],
        .generalLaunchAtLoginHint: [.de: "Nur in einer signierten App verfügbar, nicht in diesem Entwicklungsbuild.", .en: "Only available in a signed app, not in this development build.", .fr: "Disponible uniquement dans une appli signée, pas dans cette version de développement.", .es: "Solo disponible en una app firmada, no en esta versión de desarrollo.", .it: "Disponibile solo in un'app firmata, non in questa build di sviluppo.", .pt: "Disponível apenas em um app assinado, não nesta build de desenvolvimento."],
        .generalEmergencyHotkey: [.de: "Notausgang-Tastenkürzel", .en: "Emergency Exit Shortcut", .fr: "Raccourci de sortie d'urgence", .es: "Atajo de salida de emergencia", .it: "Scorciatoia di uscita d'emergenza", .pt: "Atalho de saída de emergência"],
        .sectionLanguage: [.de: "Sprache", .en: "Language", .fr: "Langue", .es: "Idioma", .it: "Lingua", .pt: "Idioma"],
        .sectionMenuBarIcon: [.de: "Menüleistensymbol", .en: "Menu Bar Icon", .fr: "Icône de la barre de menus", .es: "Icono de la barra de menús", .it: "Icona della barra dei menu", .pt: "Ícone da barra de menus"],
        .menuBarIconStyleDonut: [.de: "Donut-Diagramm", .en: "Donut chart", .fr: "Graphique en anneau", .es: "Gráfico de anillo", .it: "Grafico a ciambella", .pt: "Gráfico de rosca"],
        .menuBarIconStyleLogo: [.de: "Logo", .en: "Logo", .fr: "Logo", .es: "Logo", .it: "Logo", .pt: "Logo"],
        .menuBarIconStyleLogoPercent: [.de: "Logo + Diktat-Anteil", .en: "Logo + dictation share", .fr: "Logo + part de dictée", .es: "Logo + cuota de dictado", .it: "Logo + quota di dettatura", .pt: "Logo + parcela de ditado"],
        .menuBarIconStyleSymbol: [.de: "Symbol", .en: "Symbol", .fr: "Symbole", .es: "Símbolo", .it: "Simbolo", .pt: "Símbolo"],
        .menuBarIconStyleSymbolPercent: [.de: "Symbol + Diktat-Anteil", .en: "Symbol + dictation share", .fr: "Symbole + part de dictée", .es: "Símbolo + cuota de dictado", .it: "Simbolo + quota di dettatura", .pt: "Símbolo + parcela de ditado"],
        .menuBarIconStyleAppIcon: [.de: "App-Logo (Füllstand)", .en: "App logo (fill)", .fr: "Logo de l'app (remplissage)", .es: "Logo de la app (relleno)", .it: "Logo dell'app (riempimento)", .pt: "Logotipo do app (preenchimento)"],
        .sectionAccessibilityPermission: [.de: "Bedienungshilfen", .en: "Accessibility", .fr: "Accessibilité", .es: "Accesibilidad", .it: "Accessibilità", .pt: "Acessibilidade"],
        .languageHint: [.de: "Wirkt sich auf die gesamte Oberfläche aus.", .en: "Affects the whole interface.", .fr: "Affecte toute l'interface.", .es: "Afecta a toda la interfaz.", .it: "Influisce sull'intera interfaccia.", .pt: "Afeta toda a interface."],

        // MARK: Onboarding
        .onboardingWindowTitle: [.de: "TalkRemind – Willkommen", .en: "TalkRemind – Welcome", .fr: "TalkRemind – Bienvenue", .es: "TalkRemind – Bienvenido", .it: "TalkRemind – Benvenuto", .pt: "TalkRemind – Bem-vindo"],
        .onboardingBack: [.de: "Zurück", .en: "Back", .fr: "Retour", .es: "Atrás", .it: "Indietro", .pt: "Voltar"],
        .onboardingNext: [.de: "Weiter", .en: "Next", .fr: "Suivant", .es: "Siguiente", .it: "Avanti", .pt: "Próximo"],
        .onboardingFinish: [.de: "Fertig", .en: "Done", .fr: "Terminé", .es: "Listo", .it: "Fine", .pt: "Concluir"],
        .catSync: [.de: "iCloud", .en: "iCloud", .fr: "iCloud", .es: "iCloud", .it: "iCloud", .pt: "iCloud"],
        .syncToggle: [.de: "Mit iCloud synchronisieren", .en: "Sync with iCloud", .fr: "Synchroniser avec iCloud", .es: "Sincronizar con iCloud", .it: "Sincronizza con iCloud", .pt: "Sincronizar com o iCloud"],
        .syncCaption: [.de: "Gleicht Statistik und Einstellungen über deine private iCloud zwischen deinen Macs ab. Übertragen werden nur Zahlen, Zeiten und App-Namen – nie Texte.", .en: "Keeps statistics and settings in step across your Macs through your private iCloud. Only numbers, times and app names are transferred – never text.", .fr: "Synchronise statistiques et réglages entre vos Mac via votre iCloud privé. Seuls des nombres, des heures et des noms d'apps sont transférés – jamais de texte.", .es: "Sincroniza estadísticas y ajustes entre tus Mac a través de tu iCloud privado. Solo se transfieren números, horas y nombres de apps, nunca texto.", .it: "Sincronizza statistiche e impostazioni tra i tuoi Mac tramite il tuo iCloud privato. Vengono trasferiti solo numeri, orari e nomi di app, mai testi.", .pt: "Sincroniza estatísticas e ajustes entre seus Macs pelo seu iCloud privado. Só números, horários e nomes de apps são transferidos – nunca textos."],
        .syncNow: [.de: "Jetzt synchronisieren", .en: "Sync Now", .fr: "Synchroniser maintenant", .es: "Sincronizar ahora", .it: "Sincronizza ora", .pt: "Sincronizar agora"],
        .syncStatusUnavailable: [.de: "In diesem Build nicht verfügbar.", .en: "Not available in this build.", .fr: "Non disponible dans cette version.", .es: "No disponible en esta versión.", .it: "Non disponibile in questa build.", .pt: "Indisponível nesta versão."],
        .syncStatusOff: [.de: "Aus", .en: "Off", .fr: "Désactivée", .es: "Desactivada", .it: "Disattivata", .pt: "Desativada"],
        .syncStatusChecking: [.de: "Prüfe iCloud-Account …", .en: "Checking iCloud account…", .fr: "Vérification du compte iCloud…", .es: "Comprobando la cuenta de iCloud…", .it: "Verifica dell'account iCloud…", .pt: "Verificando a conta do iCloud…"],
        .syncStatusNoAccount: [.de: "Kein iCloud-Account angemeldet.", .en: "Not signed in to iCloud.", .fr: "Aucun compte iCloud connecté.", .es: "No has iniciado sesión en iCloud.", .it: "Nessun account iCloud connesso.", .pt: "Nenhuma conta do iCloud conectada."],
        .syncStatusActive: [.de: "Aktiv", .en: "On", .fr: "Activée", .es: "Activada", .it: "Attiva", .pt: "Ativada"],
        .syncStatusLastFormat: [.de: "Aktiv · zuletzt synchronisiert %@", .en: "On · last synced %@", .fr: "Activée · dernière synchro %@", .es: "Activada · última sincronización %@", .it: "Attiva · ultima sincronizzazione %@", .pt: "Ativada · última sincronização %@"],
        .syncStatusErrorFormat: [.de: "Fehler: %@", .en: "Error: %@", .fr: "Erreur : %@", .es: "Error: %@", .it: "Errore: %@", .pt: "Erro: %@"],
        .dataEraseEverywhereNote: [.de: "iCloud-Sync ist an: Die Daten werden auch auf deinen anderen Macs gelöscht.", .en: "iCloud sync is on: the data is also erased on your other Macs.", .fr: "La synchro iCloud est activée : les données sont aussi effacées sur vos autres Mac.", .es: "La sincronización con iCloud está activada: los datos también se borran en tus otros Mac.", .it: "La sincronizzazione iCloud è attiva: i dati vengono cancellati anche sugli altri Mac.", .pt: "A sincronização com o iCloud está ativada: os dados também são apagados nos outros Macs."],
        .catDeveloper: [.de: "Entwickler", .en: "Developer", .fr: "Développeur", .es: "Desarrollador", .it: "Sviluppatore", .pt: "Desenvolvedor"],
        .devCaption: [.de: "Nur auf diesem Mac sichtbar (developerMode).", .en: "Only visible on this Mac (developerMode).", .fr: "Visible uniquement sur ce Mac (developerMode).", .es: "Solo visible en este Mac (developerMode).", .it: "Visibile solo su questo Mac (developerMode).", .pt: "Visível apenas neste Mac (developerMode)."],
        .devRestartOnboarding: [.de: "Onboarding erneut starten", .en: "Restart Onboarding", .fr: "Relancer l'accueil", .es: "Reiniciar la bienvenida", .it: "Riavvia l'introduzione", .pt: "Reiniciar a introdução"],
        .devOpenLiveDatabase: [.de: "Live-Datenbank öffnen", .en: "Open Live Database", .fr: "Ouvrir la base de données en direct", .es: "Abrir base de datos en vivo", .it: "Apri database dal vivo", .pt: "Abrir banco de dados ao vivo"],
        .liveDbWindowTitle: [.de: "Live-Datenbank", .en: "Live Database", .fr: "Base de données en direct", .es: "Base de datos en vivo", .it: "Database dal vivo", .pt: "Banco de dados ao vivo"],
        .liveDbRowCountFormat: [.de: "live · %d neueste Zeilen", .en: "live · %d newest rows", .fr: "en direct · %d lignes récentes", .es: "en vivo · %d filas recientes", .it: "dal vivo · %d righe recenti", .pt: "ao vivo · %d linhas recentes"],
        .liveDbUnavailable: [.de: "Datenbank noch nicht geöffnet – startet nach erteilter Berechtigung.", .en: "Database not open yet – it starts once permission is granted.", .fr: "Base non encore ouverte – elle démarre une fois l'autorisation accordée.", .es: "Base de datos aún no abierta – se inicia al conceder el permiso.", .it: "Database non ancora aperto – si avvia dopo il permesso.", .pt: "Banco de dados ainda não aberto – inicia após a permissão."],
        .onbBrandTagline: [.de: "Apps, die dir helfen, dein Verhalten zu formen.", .en: "Apps that help you shape your behavior.", .fr: "Des apps qui vous aident à façonner vos habitudes.", .es: "Apps que te ayudan a moldear tus hábitos.", .it: "App che ti aiutano a plasmare le tue abitudini.", .pt: "Apps que ajudam você a moldar seus hábitos."],
        .onbBrandBody: [.de: "Wir bauen keine Apps mit netten Features, nur weil sie Spaß machen. Wir helfen dir, am Mac mehr aus deiner Zeit zu holen – mit guten Arbeitsgewohnheiten, schärferen Routinen und weniger Ablenkung. Damit du dich auf das konzentrierst, was du richtig gut kannst.", .en: "We don't build apps with nice features just because they're fun to use. We help you get the most out of your time on the Mac – with good working habits, sharper routines and fewer distractions. So you can focus on the things you really rock.", .fr: "Nous ne créons pas des apps aux fonctions sympas juste parce qu'elles sont amusantes. Nous vous aidons à tirer le meilleur de votre temps sur Mac – avec de bonnes habitudes de travail, des routines affinées et moins de distractions. Pour vous concentrer sur ce qui fait votre force.", .es: "No creamos apps con funciones bonitas solo porque sean divertidas. Te ayudamos a sacar el máximo partido a tu tiempo en el Mac – con buenos hábitos de trabajo, rutinas más afinadas y menos distracciones. Para que te centres en lo que de verdad se te da bien.", .it: "Non creiamo app con funzioni carine solo perché sono divertenti. Ti aiutiamo a ottenere il massimo dal tuo tempo sul Mac – con buone abitudini di lavoro, routine più efficaci e meno distrazioni. Così puoi concentrarti su ciò in cui sei davvero bravo.", .pt: "Não criamos apps com recursos bonitos só porque são divertidos. Ajudamos você a aproveitar ao máximo seu tempo no Mac – com bons hábitos de trabalho, rotinas mais afiadas e menos distrações. Para você focar no que faz de melhor."],
        .onbBrandMadeBy: [.de: "Eine App von didact", .en: "An app by didact", .fr: "Une app de didact", .es: "Una app de didact", .it: "Un'app di didact", .pt: "Um app da didact"],
        .onbBrandStart: [.de: "Einrichtung starten", .en: "Start Setup", .fr: "Commencer la configuration", .es: "Empezar la configuración", .it: "Inizia la configurazione", .pt: "Começar a configuração"],
        .onb0Title: [.de: "Willkommen bei TalkRemind", .en: "Welcome to TalkRemind", .fr: "Bienvenue dans TalkRemind", .es: "Bienvenido a TalkRemind", .it: "Benvenuto in TalkRemind", .pt: "Bem-vindo ao TalkRemind"],
        .onb0Body1: [.de: "TalkRemind bemerkt, wenn du längere Texte tippst, obwohl eine Diktier-App bereit steht — und erinnert dich im richtigen Moment, stattdessen zu sprechen.", .en: "TalkRemind notices when you type longer stretches of text even though a dictation app is ready — and reminds you, at the right moment, to speak instead.", .fr: "TalkRemind remarque quand vous tapez de longs passages alors qu'une appli de dictée est prête — et vous rappelle, au bon moment, de parler à la place.", .es: "TalkRemind detecta cuando escribes textos largos aunque haya una app de dictado lista — y te lo recuerda, en el momento oportuno, para que hables en su lugar.", .it: "TalkRemind nota quando digiti testi lunghi anche se un'app di dettatura è pronta — e te lo ricorda, al momento giusto, per parlare invece.", .pt: "O TalkRemind percebe quando você digita textos longos mesmo com um app de ditado pronto — e lembra você, no momento certo, de falar em vez disso."],
        .onb0Body2: [.de: "Kein Text verlässt dein Gerät. TalkRemind zählt Tastenanschläge und liest Zeichenzahlen, nie den Inhalt dessen, was du schreibst oder sprichst.", .en: "No text ever leaves your device. TalkRemind counts keystrokes and reads character counts, never the content of what you write or say.", .fr: "Aucun texte ne quitte votre appareil. TalkRemind compte les frappes et lit le nombre de caractères, jamais le contenu de ce que vous écrivez ou dites.", .es: "Ningún texto sale de tu dispositivo. TalkRemind cuenta pulsaciones de teclas y lee cantidades de caracteres, nunca el contenido de lo que escribes o dices.", .it: "Nessun testo lascia il tuo dispositivo. TalkRemind conta le battute e legge il numero di caratteri, mai il contenuto di ciò che scrivi o dici.", .pt: "Nenhum texto sai do seu dispositivo. O TalkRemind conta teclas digitadas e lê a quantidade de caracteres, nunca o conteúdo do que você escreve ou fala."],
        .onb0Body3: [.de: "Die App braucht zwei kurze Einrichtungsschritte, dann läuft sie im Hintergrund.", .en: "The app needs two quick setup steps, then it runs in the background.", .fr: "L'appli a besoin de deux courtes étapes de configuration, puis elle tourne en arrière-plan.", .es: "La app necesita dos pasos rápidos de configuración, y luego funciona en segundo plano.", .it: "L'app richiede due brevi passaggi di configurazione, poi funziona in background.", .pt: "O app precisa de duas etapas rápidas de configuração e depois roda em segundo plano."],
        .onb1Title: [.de: "Bedienungshilfen erlauben", .en: "Allow Accessibility", .fr: "Autoriser l'accès Accessibilité", .es: "Permitir accesibilidad", .it: "Consenti Accessibilità", .pt: "Permitir acessibilidade"],
        .onb1Body1: [.de: "TalkRemind liest Tastenanschläge rein beobachtend mit — sie werden nicht verändert und nirgends als Zeichen gespeichert. Dafür braucht macOS die Berechtigung „Bedienungshilfen“.", .en: "TalkRemind observes keystrokes only — nothing is changed and nothing is ever stored as a character. macOS needs the \"Accessibility\" permission for this.", .fr: "TalkRemind observe uniquement les frappes — rien n'est modifié ni jamais enregistré comme caractère. macOS a besoin pour cela de l'autorisation « Accessibilité ».", .es: "TalkRemind solo observa las pulsaciones de teclas — nada se modifica ni se guarda jamás como carácter. macOS necesita para ello el permiso de «Accesibilidad».", .it: "TalkRemind osserva solo le battute — nulla viene modificato né mai salvato come carattere. macOS richiede per questo il permesso \"Accessibilità\".", .pt: "O TalkRemind apenas observa as teclas digitadas — nada é alterado nem jamais armazenado como caractere. Para isso, o macOS exige a permissão de \"Acessibilidade\"."],
        .onb1GrantButton: [.de: "Berechtigung erteilen…", .en: "Grant Permission…", .fr: "Accorder l'autorisation…", .es: "Conceder permiso…", .it: "Concedi permesso…", .pt: "Conceder permissão…"],
        .onb1StatusGranted: [.de: "✓ Erteilt", .en: "✓ Granted", .fr: "✓ Accordée", .es: "✓ Concedido", .it: "✓ Concesso", .pt: "✓ Concedido"],
        .onb1StatusNotGranted: [.de: "Noch nicht erteilt — Klick öffnet die Systemeinstellungen.", .en: "Not granted yet — clicking opens System Settings.", .fr: "Pas encore accordée — cliquer ouvre Réglages Système.", .es: "Aún no concedido — al hacer clic se abren los Ajustes del Sistema.", .it: "Non ancora concesso — fai clic per aprire Impostazioni di Sistema.", .pt: "Ainda não concedido — clicar abre os Ajustes do Sistema."],
        .onb2Title: [.de: "Deine Diktier-App", .en: "Your Dictation App", .fr: "Votre appli de dictée", .es: "Tu app de dictado", .it: "La tua app di dettatura", .pt: "Seu app de ditado"],
        .onb2Body: [.de: "Welche App nutzt du zum Diktieren? TalkRemind zeigt ihren Hotkey im Hinweis.", .en: "Which app do you use for dictation? TalkRemind shows its hotkey in the nudge.", .fr: "Quelle application utilisez-vous pour dicter ? TalkRemind affiche son raccourci dans le rappel.", .es: "¿Qué app usas para dictar? TalkRemind muestra su atajo en el aviso.", .it: "Quale app usi per dettare? TalkRemind mostra la sua scorciatoia nel promemoria.", .pt: "Qual app você usa para ditar? O TalkRemind mostra o atalho dele no aviso."],
        .onb2TestButton: [.de: "Jetzt testen (20s)", .en: "Test Now (20s)", .fr: "Tester maintenant (20 s)", .es: "Probar ahora (20 s)", .it: "Prova ora (20s)", .pt: "Testar agora (20s)"],
        .onb2TestNotConfirmed: [.de: "Diktiere kurz etwas, während der Test läuft, um die Erkennung zu bestätigen. Du kannst auch ohne Test fortfahren.", .en: "Say something briefly while the test runs to confirm detection. You can also continue without testing.", .fr: "Dictez brièvement quelque chose pendant le test pour confirmer la détection. Vous pouvez aussi continuer sans tester.", .es: "Dicta algo brevemente mientras se ejecuta la prueba para confirmar la detección. También puedes continuar sin probar.", .it: "Detta qualcosa brevemente mentre il test è in corso per confermare il rilevamento. Puoi anche continuare senza testare.", .pt: "Dite algo rapidamente enquanto o teste roda para confirmar a detecção. Você também pode continuar sem testar."],
        .onb2LoadingFormat: [.de: "Läuft… diktiere jetzt kurz etwas mit %@.", .en: "Running… say something briefly with %@.", .fr: "En cours… dictez brièvement quelque chose avec %@.", .es: "En curso… dicta algo brevemente con %@.", .it: "In corso… detta qualcosa brevemente con %@.", .pt: "Em andamento… dite algo rapidamente com %@."],
        .onb2SuccessMessageFormat: [.de: "✓ Erkannt — %@ hat das Mikrofon %.0fs belegt, geschätzt %d Wörter. Getippt hättest du dafür schätzungsweise %.0fs gebraucht.", .en: "✓ Detected — %@ held the microphone for %.0fs, an estimated %d words. Typing this would have taken roughly %.0fs.", .fr: "✓ Détecté — %@ a occupé le micro pendant %.0fs, environ %d mots. En tapant, cela aurait pris environ %.0fs.", .es: "✓ Detectado — %@ ocupó el micrófono durante %.0fs, unas %d palabras estimadas. Escribiéndolo habría tardado unos %.0fs.", .it: "✓ Rilevato — %@ ha occupato il microfono per %.0fs, circa %d parole stimate. Digitandolo avresti impiegato circa %.0fs.", .pt: "✓ Detectado — %@ ocupou o microfone por %.0fs, cerca de %d palavras estimadas. Digitando, teria levado aproximadamente %.0fs."],
        .onb2TimeoutMessage: [.de: "Nicht bestätigt in 20 Sekunden. Das muss nichts heißen — manche Apps fügen Text ein, ohne dabei das Mikrofon länger sichtbar zu belegen. Du kannst trotzdem fortfahren.", .en: "Not confirmed within 20 seconds. That doesn't necessarily mean anything — some apps insert text without holding the microphone visibly for long. You can still continue.", .fr: "Non confirmé en 20 secondes. Cela ne signifie pas forcément quelque chose — certaines applis insèrent du texte sans occuper le micro visiblement longtemps. Vous pouvez tout de même continuer.", .es: "No confirmado en 20 segundos. Eso no tiene por qué significar nada — algunas apps insertan texto sin ocupar el micrófono de forma visible por mucho tiempo. Puedes continuar igualmente.", .it: "Non confermato in 20 secondi. Non significa necessariamente nulla — alcune app inseriscono testo senza occupare il microfono a lungo in modo visibile. Puoi comunque continuare.", .pt: "Não confirmado em 20 segundos. Isso não precisa significar nada — alguns apps inserem texto sem ocupar o microfone de forma visível por muito tempo. Você pode continuar mesmo assim."],
        .onb2InstalledSuffix: [.de: " (installiert)", .en: " (installed)", .fr: " (installée)", .es: " (instalada)", .it: " (installata)", .pt: " (instalado)"],
        .onb2DefaultAppName: [.de: "Apple Diktat", .en: "Apple Dictation", .fr: "Dictée Apple", .es: "Dictado de Apple", .it: "Dettatura Apple", .pt: "Ditado da Apple"],
        .dictationAppGenericFallback: [.de: "deine Diktier-App", .en: "your dictation app", .fr: "votre appli de dictée", .es: "tu app de dictado", .it: "la tua app di dettatura", .pt: "seu app de ditado"],
        .generalLaunchAtLoginUnavailableTitle: [.de: "Bei Anmeldung starten (nur in signierter App)", .en: "Launch at Login (signed app only)", .fr: "Lancer à la connexion (appli signée uniquement)", .es: "Iniciar al abrir sesión (solo app firmada)", .it: "Avvia all'accesso (solo app firmata)", .pt: "Abrir no login (somente app assinado)"],
        .onb2SingleAppConfirmedFormat: [.de: "✓ %@ erkannt", .en: "✓ %@ detected", .fr: "✓ %@ détectée", .es: "✓ %@ detectada", .it: "✓ %@ rilevata", .pt: "✓ %@ detectado"],
        .onb2ChooseOtherApp: [.de: "Andere App wählen", .en: "Choose a Different App", .fr: "Choisir une autre application", .es: "Elegir otra app", .it: "Scegli un'altra app", .pt: "Escolher outro app"],
        .onb3Title: [.de: "Wie soll der Hinweis aussehen?", .en: "How should the nudge look?", .fr: "Quel style de rappel souhaitez-vous ?", .es: "¿Cómo debería verse el aviso?", .it: "Come dovrebbe apparire il promemoria?", .pt: "Como o aviso deve aparecer?"],

        // MARK: Stats popover
        .statsSavedThisWeek: [.de: "DIESE WOCHE GESPART", .en: "SAVED THIS WEEK", .fr: "ÉCONOMISÉ CETTE SEMAINE", .es: "AHORRADO ESTA SEMANA", .it: "RISPARMIATO QUESTA SETTIMANA", .pt: "ECONOMIZADO ESTA SEMANA"],
        .statsMinutesFormat: [.de: "%d Min.", .en: "%d min", .fr: "%d min", .es: "%d min", .it: "%d min", .pt: "%d min"],
        .statsBeingMeasured: [.de: "wird noch gemessen", .en: "still being measured", .fr: "en cours de mesure", .es: "aún en medición", .it: "ancora in fase di misurazione", .pt: "ainda sendo medido"],
        .statsNoNotableSavingYet: [.de: "noch keine nennenswerte Ersparnis", .en: "no notable savings yet", .fr: "pas encore d'économie notable", .es: "sin ahorro notable todavía", .it: "ancora nessun risparmio notevole", .pt: "ainda sem economia notável"],
        .statsDatabaseUnavailable: [.de: "Datenbank nicht verfügbar", .en: "Database unavailable", .fr: "Base de données indisponible", .es: "Base de datos no disponible", .it: "Database non disponibile", .pt: "Banco de dados indisponível"],
        .statsSeeDiagnostics: [.de: "Siehe Diagnose.", .en: "See Diagnostics.", .fr: "Voir le diagnostic.", .es: "Ver diagnóstico.", .it: "Vedi diagnostica.", .pt: "Veja o diagnóstico."],
        .statsShareToday: [.de: "Diktat-Anteil heute", .en: "Dictation Share Today", .fr: "Part de dictée aujourd'hui", .es: "Proporción de dictado hoy", .it: "Quota di dettatura oggi", .pt: "Parcela de ditado hoje"],
        .statsShareDetailFormat: [.de: "%d diktiert · %d getippt", .en: "%d dictated · %d typed", .fr: "%d dicté · %d tapé", .es: "%d dictado · %d escrito", .it: "%d dettato · %d digitato", .pt: "%d ditado · %d digitado"],
        .statsWeekTrend: [.de: "Wochenverlauf", .en: "Week Trend", .fr: "Évolution hebdomadaire", .es: "Tendencia semanal", .it: "Andamento settimanale", .pt: "Tendência semanal"],
        .statsTabOverview: [.de: "Übersicht", .en: "Overview", .fr: "Aperçu", .es: "Resumen", .it: "Panoramica", .pt: "Visão geral"],
        .statsTabReminded: [.de: "Erinnert", .en: "Reminded", .fr: "Rappels", .es: "Recordatorios", .it: "Promemoria", .pt: "Lembretes"],
        .statsAppsCaption: [.de: "Wie oft TalkRemind dich je App ans Diktieren erinnert hat.", .en: "How often TalkRemind reminded you to dictate, per app.", .fr: "Le nombre de rappels de TalkRemind par appli.", .es: "Cuántas veces TalkRemind te recordó dictar, por app.", .it: "Quante volte TalkRemind ti ha ricordato di dettare, per app.", .pt: "Quantas vezes o TalkRemind te lembrou de ditar, por app."],
        .statsAppsRangeToday: [.de: "Heute", .en: "Today", .fr: "Aujourd'hui", .es: "Hoy", .it: "Oggi", .pt: "Hoje"],
        .statsAppsRangeWeek: [.de: "7 Tage", .en: "7 days", .fr: "7 jours", .es: "7 días", .it: "7 giorni", .pt: "7 dias"],
        .statsAppsEmpty: [.de: "Noch keine Hinweise in diesem Zeitraum.", .en: "No nudges yet in this range.", .fr: "Encore aucun rappel sur cette période.", .es: "Aún no hay avisos en este período.", .it: "Ancora nessun promemoria in questo periodo.", .pt: "Ainda sem lembretes neste período."],
        .settingsVersionFormat: [.de: "Version %@", .en: "Version %@", .fr: "Version %@", .es: "Versión %@", .it: "Versione %@", .pt: "Versão %@"],
        .settingsVersionDevBuild: [.de: "Entwicklungs-Build", .en: "Development build", .fr: "Build de développement", .es: "Compilación de desarrollo", .it: "Build di sviluppo", .pt: "Compilação de desenvolvimento"],
        .statsStreak: [.de: "Serie", .en: "Streak", .fr: "Série", .es: "Racha", .it: "Serie", .pt: "Sequência"],
        .statsStreakBadgeFormat: [.de: "%d Tage über deinem Ziel", .en: "%d days above your goal", .fr: "%d jours au-dessus de votre objectif", .es: "%d días por encima de tu objetivo", .it: "%d giorni sopra il tuo obiettivo", .pt: "%d dias acima da sua meta"],
        .statsSettingsLink: [.de: "Einstellungen", .en: "Preferences", .fr: "Réglages", .es: "Preferencias", .it: "Preferenze", .pt: "Preferências"],

        // MARK: Diagnostics
        .diagnosticsWindowTitle: [.de: "TalkRemind – Diagnose", .en: "TalkRemind – Diagnostics", .fr: "TalkRemind – Diagnostic", .es: "TalkRemind – Diagnóstico", .it: "TalkRemind – Diagnostica", .pt: "TalkRemind – Diagnóstico"],
        .diagnosticsColTime: [.de: "Zeit", .en: "Time", .fr: "Heure", .es: "Hora", .it: "Ora", .pt: "Hora"],
        .diagnosticsColApp: [.de: "App", .en: "App", .fr: "Appli", .es: "App", .it: "App", .pt: "App"],
        .diagnosticsColChars: [.de: "Zeichen", .en: "Characters", .fr: "Caractères", .es: "Caracteres", .it: "Caratteri", .pt: "Caracteres"],
        .diagnosticsColResult: [.de: "Ergebnis", .en: "Result", .fr: "Résultat", .es: "Resultado", .it: "Risultato", .pt: "Resultado"],
        .diagnosticsNoNudgePrefix: [.de: "kein Hinweis", .en: "no nudge", .fr: "aucun rappel", .es: "sin aviso", .it: "nessun promemoria", .pt: "sem aviso"],
        .diagnosticsNudgeShownPrefix: [.de: "Hinweis gezeigt", .en: "Nudge shown", .fr: "Rappel affiché", .es: "Aviso mostrado", .it: "Promemoria mostrato", .pt: "Aviso exibido"],
        .diagnosticsNudgeShownSlowWriterPrefix: [.de: "Hinweis gezeigt (Slow-Writer)", .en: "Nudge shown (slow writer)", .fr: "Rappel affiché (frappe lente)", .es: "Aviso mostrado (escritor lento)", .it: "Promemoria mostrato (scrittore lento)", .pt: "Aviso exibido (digitador lento)"],

        // MARK: Licensing
        .licenseSectionTitle: [.de: "Lizenz", .en: "License", .fr: "Licence", .es: "Licencia", .it: "Licenza", .pt: "Licença"],
        .licenseTrialDaysRemainingFormat: [.de: "Testphase: noch %d Tage", .en: "Trial: %d days left", .fr: "Essai : %d jours restants", .es: "Prueba: quedan %d días", .it: "Prova: %d giorni rimanenti", .pt: "Teste: restam %d dias"],
        .licenseTrialLastDay: [.de: "Testphase: letzter Tag", .en: "Trial: last day", .fr: "Essai : dernier jour", .es: "Prueba: último día", .it: "Prova: ultimo giorno", .pt: "Teste: último dia"],
        .licenseTrialExpired: [.de: "Testphase abgelaufen", .en: "Trial expired", .fr: "Essai expiré", .es: "Prueba caducada", .it: "Prova scaduta", .pt: "Teste expirado"],
        .licenseActive: [.de: "Lizenz aktiv", .en: "License active", .fr: "Licence active", .es: "Licencia activa", .it: "Licenza attiva", .pt: "Licença ativa"],
        .licenseInvalidStatus: [.de: "Lizenz ungültig — erneut prüfen", .en: "License invalid — retry", .fr: "Licence invalide — réessayer", .es: "Licencia no válida — reintentar", .it: "Licenza non valida — riprova", .pt: "Licença inválida — tentar novamente"],
        .licenseKeyPlaceholder: [.de: "Lizenzschlüssel", .en: "License key", .fr: "Clé de licence", .es: "Clave de licencia", .it: "Chiave di licenza", .pt: "Chave de licença"],
        .licenseActivateButton: [.de: "Aktivieren", .en: "Activate", .fr: "Activer", .es: "Activar", .it: "Attiva", .pt: "Ativar"],
        .licenseActivating: [.de: "Aktiviere…", .en: "Activating…", .fr: "Activation…", .es: "Activando…", .it: "Attivazione…", .pt: "Ativando…"],
        .licenseBuyButtonFormat: [.de: "Lizenz kaufen (%@)", .en: "Buy License (%@)", .fr: "Acheter la licence (%@)", .es: "Comprar licencia (%@)", .it: "Acquista licenza (%@)", .pt: "Comprar licença (%@)"],
        .licenseDeactivateButton: [.de: "Diesen Mac deaktivieren", .en: "Deactivate this Mac", .fr: "Désactiver ce Mac", .es: "Desactivar este Mac", .it: "Disattiva questo Mac", .pt: "Desativar este Mac"],
        .licenseRetryButton: [.de: "Erneut prüfen", .en: "Retry", .fr: "Réessayer", .es: "Reintentar", .it: "Riprova", .pt: "Tentar novamente"],
        .licenseEnterKeyPrompt: [.de: "Bitte einen Lizenzschlüssel eingeben.", .en: "Please enter a license key.", .fr: "Veuillez saisir une clé de licence.", .es: "Introduce una clave de licencia.", .it: "Inserisci una chiave di licenza.", .pt: "Insira uma chave de licença."],
        .licenseInvalidKey: [.de: "Lizenzschlüssel ungültig.", .en: "Invalid license key.", .fr: "Clé de licence invalide.", .es: "Clave de licencia no válida.", .it: "Chiave di licenza non valida.", .pt: "Chave de licença inválida."],
        .licenseNoServerResponse: [.de: "Keine Antwort vom Lizenzserver.", .en: "No response from the license server.", .fr: "Aucune réponse du serveur de licences.", .es: "Sin respuesta del servidor de licencias.", .it: "Nessuna risposta dal server delle licenze.", .pt: "Sem resposta do servidor de licenças."],
        .licenseConnectionFailed: [.de: "Verbindung zum Lizenzserver fehlgeschlagen.", .en: "Connection to the license server failed.", .fr: "Échec de la connexion au serveur de licences.", .es: "Fallo al conectar con el servidor de licencias.", .it: "Connessione al server delle licenze non riuscita.", .pt: "Falha na conexão com o servidor de licenças."],
        .licenseDeactivateConfirmTitle: [.de: "Lizenz von diesem Mac entfernen?", .en: "Remove the license from this Mac?", .fr: "Retirer la licence de ce Mac ?", .es: "¿Quitar la licencia de este Mac?", .it: "Rimuovere la licenza da questo Mac?", .pt: "Remover a licença deste Mac?"],
        .licenseDeactivateConfirmMessage: [.de: "Der Aktivierungsplatz wird freigegeben und TalkRemind läuft hier wieder im Testmodus. Du kannst denselben Schlüssel jederzeit neu eingeben.", .en: "The activation slot is released and TalkRemind returns to trial mode here. You can enter the same key again at any time.", .fr: "L'activation est libérée et TalkRemind repasse en mode d'essai ici. Vous pouvez ressaisir la même clé à tout moment.", .es: "Se libera la activación y TalkRemind vuelve al modo de prueba aquí. Puedes introducir la misma clave cuando quieras.", .it: "L'attivazione viene liberata e TalkRemind torna in modalità di prova qui. Puoi reinserire la stessa chiave quando vuoi.", .pt: "A ativação é liberada e o TalkRemind volta ao modo de teste aqui. Você pode inserir a mesma chave novamente a qualquer momento."],
        .licenseDeactivateOfflineWarning: [.de: "Der Schlüssel wurde hier entfernt, der Aktivierungsplatz konnte aber nicht freigegeben werden. Versuche es online erneut oder melde dich beim Support.", .en: "The key was removed here, but the activation slot could not be released. Try again online, or contact support.", .fr: "La clé a été retirée ici, mais l'activation n'a pas pu être libérée. Réessayez en ligne ou contactez le support.", .es: "La clave se quitó aquí, pero no se pudo liberar la activación. Inténtalo de nuevo con conexión o contacta con soporte.", .it: "La chiave è stata rimossa qui, ma l'attivazione non è stata liberata. Riprova online o contatta il supporto.", .pt: "A chave foi removida aqui, mas a ativação não foi liberada. Tente novamente online ou contate o suporte."],
        .licenseGateTitle: [.de: "Testphase abgelaufen", .en: "Trial expired", .fr: "Essai expiré", .es: "Prueba caducada", .it: "Prova scaduta", .pt: "Teste expirado"],
        .licenseGateMessageFormat: [.de: "Deine %d-tägige Testphase für TalkRemind ist beendet. Kauf eine Lizenz, um weiterzumachen, oder gib deinen Schlüssel ein, falls du schon eine hast.", .en: "Your %d-day trial of TalkRemind has ended. Buy a license to keep using it, or enter your key if you already have one.", .fr: "Votre essai de %d jours de TalkRemind est terminé. Achetez une licence pour continuer, ou saisissez votre clé si vous en avez déjà une.", .es: "Tu prueba de %d días de TalkRemind ha terminado. Compra una licencia para seguir usándola, o introduce tu clave si ya tienes una.", .it: "La prova di %d giorni di TalkRemind è terminata. Acquista una licenza per continuare, oppure inserisci la tua chiave se ne hai già una.", .pt: "Seu teste de %d dias do TalkRemind terminou. Compre uma licença para continuar usando, ou insira sua chave se já tiver uma."],

        .pauseEmergencyLabel: [.de: "Pausiert (Notausgang) — 1 Stunde", .en: "Paused (emergency exit) — 1 hour", .fr: "En pause (sortie d'urgence) — 1 heure", .es: "En pausa (salida de emergencia) — 1 hora", .it: "In pausa (uscita d'emergenza) — 1 ora", .pt: "Pausado (saída de emergência) — 1 hora"],
        .pauseIndefiniteLabel: [.de: "Pausiert (bis auf Weiteres)", .en: "Paused (until further notice)", .fr: "En pause (jusqu'à nouvel ordre)", .es: "En pausa (hasta nuevo aviso)", .it: "In pausa (fino a nuovo avviso)", .pt: "Pausado (até novo aviso)"],
        .calibrationDoneTitle: [.de: "Deine erste Kalibrierung ist fertig", .en: "Your first calibration is ready", .fr: "Votre premier calibrage est prêt", .es: "Tu primera calibración está lista", .it: "La tua prima calibrazione è pronta", .pt: "Sua primeira calibração está pronta"],
        .calibrationDoneMessageFormat: [.de: "Basierend auf deinem Tippverhalten der letzten 24 Stunden schlägt TalkRemind die Einstellung \"%@\" vor.\n\nDamit hättest du etwa %@ Hinweise pro Tag bekommen.", .en: "Based on your typing behavior over the last 24 hours, TalkRemind suggests the \"%@\" setting.\n\nWith it, you'd have gotten about %@ nudges per day.", .fr: "D'après votre comportement de frappe des dernières 24 heures, TalkRemind suggère le réglage « %@ ».\n\nAvec ce réglage, vous auriez reçu environ %@ rappels par jour.", .es: "Según tu comportamiento de escritura de las últimas 24 horas, TalkRemind sugiere el ajuste «%@».\n\nCon él, habrías recibido unos %@ avisos al día.", .it: "In base al tuo comportamento di digitazione nelle ultime 24 ore, TalkRemind suggerisce l'impostazione \"%@\".\n\nCon essa avresti ricevuto circa %@ promemoria al giorno.", .pt: "Com base no seu comportamento de digitação nas últimas 24 horas, o TalkRemind sugere a configuração \"%@\".\n\nCom ela, você teria recebido cerca de %@ avisos por dia."],
        .calibrationApply: [.de: "Übernehmen", .en: "Apply", .fr: "Appliquer", .es: "Aplicar", .it: "Applica", .pt: "Aplicar"],
        .calibrationKeepCurrent: [.de: "Bei aktueller Einstellung bleiben", .en: "Keep current setting", .fr: "Garder le réglage actuel", .es: "Mantener el ajuste actual", .it: "Mantieni impostazione attuale", .pt: "Manter configuração atual"],
        .exemptionSuggestionTitle: [.de: "Hinweise in dieser App scheinen nicht zu helfen", .en: "Nudges in this app don't seem to help", .fr: "Les rappels dans cette appli ne semblent pas aider", .es: "Los avisos en esta app no parecen ayudar", .it: "I promemoria in questa app non sembrano aiutare", .pt: "Os avisos neste app não parecem ajudar"],
        .exemptionSuggestionMessageFormat: [.de: "Die letzten 5 Hinweise in \"%@\" wurden nicht befolgt. Soll TalkRemind diese App von Hinweisen ausnehmen?", .en: "The last 5 nudges in \"%@\" went unheeded. Should TalkRemind exclude this app from nudges?", .fr: "Les 5 derniers rappels dans « %@ » sont restés sans suite. TalkRemind doit-il exclure cette appli des rappels ?", .es: "Los últimos 5 avisos en «%@» no se siguieron. ¿Debería TalkRemind excluir esta app de los avisos?", .it: "Gli ultimi 5 promemoria in \"%@\" sono stati ignorati. TalkRemind dovrebbe escludere questa app dai promemoria?", .pt: "Os últimos 5 avisos em \"%@\" foram ignorados. O TalkRemind deve excluir este app dos avisos?"],
        .exemptionSuggestionApply: [.de: "Ausnehmen", .en: "Exclude", .fr: "Exclure", .es: "Excluir", .it: "Escludi", .pt: "Excluir"],
        .exemptionSuggestionKeepTrying: [.de: "Weiter versuchen", .en: "Keep Trying", .fr: "Continuer d'essayer", .es: "Seguir intentando", .it: "Continua a provare", .pt: "Continuar tentando"],
        .presetCustom: [.de: "Eigene Einstellung", .en: "Custom Setting", .fr: "Réglage personnalisé", .es: "Ajuste personalizado", .it: "Impostazione personalizzata", .pt: "Configuração personalizada"],
        .weeklySummaryTitle: [.de: "Deine Woche mit TalkRemind", .en: "Your week with TalkRemind", .fr: "Votre semaine avec TalkRemind", .es: "Tu semana con TalkRemind", .it: "La tua settimana con TalkRemind", .pt: "Sua semana com o TalkRemind"],
        .weeklySummaryBodyFormat: [.de: "Diese Woche: %d getippte, %d diktierte Wörter (%d%% Diktat-Anteil).", .en: "This week: %d typed, %d dictated words (%d%% dictation share).", .fr: "Cette semaine : %d mots tapés, %d mots dictés (%d %% de dictée).", .es: "Esta semana: %d palabras escritas, %d dictadas (%d%% de dictado).", .it: "Questa settimana: %d parole digitate, %d dettate (%d%% di dettatura).", .pt: "Esta semana: %d palavras digitadas, %d ditadas (%d%% de ditado)."],
        .weeklySummaryNotEnoughData: [.de: "Noch nicht genug Daten für einen Diktat-Anteil — TalkRemind sammelt weiter.", .en: "Not enough data yet for a dictation share — TalkRemind keeps collecting.", .fr: "Pas encore assez de données pour un taux de dictée — TalkRemind continue de collecter.", .es: "Aún no hay datos suficientes para un porcentaje de dictado — TalkRemind sigue recopilando.", .it: "Dati non ancora sufficienti per una quota di dettatura — TalkRemind continua a raccogliere.", .pt: "Ainda não há dados suficientes para uma parcela de ditado — o TalkRemind continua coletando."],
    ]
}
