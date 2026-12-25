import XCTest

final class Screens: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() {
        continueAfterFailure = true
        app.launchArguments = ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launchEnvironment = ["LAB": "1", "LAB_END_HOURS": "150", "LAB_NVIDIA": "http://127.0.0.1:8099/v1"]
    }

    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(atPath: "/tmp/shots", withIntermediateDirectories: true)
        let suffix = ProcessInfo.processInfo.environment["SUFFIX"] ?? ""
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/shots/\(name)\(suffix).png"))
    }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    private func button(_ text: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    private func text(_ part: String) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch
    }

    private func any(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        pause(1)
    }

    /// Accepts the system's questions (microphone, dictation, notifications).
    private func allow(for seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            for name in ["Autoriser", "Allow", "OK", "Allow While Using App"] {
                let button = springboard.buttons[name]
                if button.exists { print("LAB question: \(springboard.alerts.firstMatch.label)"); button.tap(); pause(0.8) }
            }
            pause(0.3)
        }
    }

    private func openEkout() {
        app.launch()
        XCTAssertTrue(button("Ekout Kompran").waitForExistence(timeout: 30))
        button("Ekout Kompran").tap()
        XCTAssertTrue(button("Budget de l").waitForExistence(timeout: 10))
        pause(1)
    }

    func testA_Menu() {
        for (name, hours, new) in [("calme", "150", "0"), ("bientot", "40", "999"), ("urgent", "5", "0")] {
            app.launchEnvironment["LAB_END_HOURS"] = hours
            app.launchEnvironment["LAB_NEW"] = new
            app.launch()
            XCTAssertTrue(text("Mes applis").waitForExistence(timeout: 30))
            pause(1.5)
            shot("1-menu-\(name)")
            if name == "calme" {
                button("Installée jusqu").tap()
                pause(1.2)
                shot("1-menu-installation")
                XCTAssertTrue(any("Se passer du PC avec AltStore").exists, "lien AltStore")
                back()
                app.swipeUp()
                pause(1)
                shot("1-menu-\(name)-bas")
                any("Aide").tap()
                pause(1.2)
                shot("1-menu-aide")
            } else {
                app.swipeUp()
                pause(1)
                shot("1-menu-\(name)-bas")
            }
            app.terminate()
        }
    }

    /// A recording opened straight from the menu, then the way back.
    func testI_FromMenu() {
        app.launch()
        XCTAssertTrue(button("Cours d'histoire").waitForExistence(timeout: 30))
        button("Cours d'histoire").tap()
        XCTAssertTrue(app.segmentedControls.buttons["IA"].waitForExistence(timeout: 10), "l'enregistrement s'ouvre")
        pause(1.2)
        shot("6-cours")
        back()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5), "retour à la liste")
        any("Mes Applis").tap()
        XCTAssertTrue(button("WebTrad").waitForExistence(timeout: 5), "retour au menu")
    }

    /// The first day: nothing recorded, no key, no model.
    func testK_FirstDay() {
        app.launchEnvironment["LAB_EMPTY"] = "1"
        app.launch()
        XCTAssertTrue(button("Ekout Kompran").waitForExistence(timeout: 30))
        pause(1)
        shot("0-menu-vide")
        button("Ekout Kompran").tap()
        pause(2)
        shot("0-accueil-vide")
        XCTAssertTrue(text("Aucun enregistrement").exists)
        button("Ajouter la clé").tap()
        pause(1.5)
        shot("0-cle")
        XCTAssertTrue(text("Clé API NVIDIA").exists, "la bonne page des réglages")
        app.terminate()
        app.launchEnvironment["LAB_EMPTY"] = nil
    }

    /// AltStore on the iPhone: the app signed by the PC, then by AltStore, then renewed by it.
    func testH_AltStore() {
        let store = XCUIApplication(bundleIdentifier: "com.ekoutkompran.fauxaltstore")
        let wanted = "altstore-classic://source?url=https://github.com/abasse-ali/ekout-kompran/releases/latest/download/altstore.json"
        for (name, hours, new, signed, row, label) in [
            ("pc", "150", "0", false, "Installée jusqu", "Ouvrir AltStore"),
            ("pc-nouvelle", "150", "999", false, "", "Installer avec AltStore"),
            ("pose", "150", "0", true, "Installée jusqu", "Ouvrir AltStore"),
            ("bientot", "30", "0", true, "", "Ouvrir AltStore"),
            ("renouvelee", "-20", "0", true, "Renouvelée", "Ouvrir AltStore"),
            ("renouvelee-nouvelle", "-20", "999", true, "", "Installer avec AltStore"),
        ] {
            app.launchEnvironment["LAB_END_HOURS"] = hours
            app.launchEnvironment["LAB_NEW"] = new
            app.launchEnvironment["LAB_ALTSTORE"] = signed ? "1" : nil
            app.launch()
            XCTAssertTrue(text("Mes applis").waitForExistence(timeout: 30))
            pause(1.5)
            if !row.isEmpty { button(row).tap(); pause(1.2) }
            XCTAssertTrue(any(label).exists, "bouton absent : \(name)")
            XCTAssertFalse(any("Se passer du PC avec AltStore").exists, "lien en trop : \(name)")
            shot("8-altstore-\(name)")
            if name.hasSuffix("nouvelle") {
                any(label).tap()
                pause(1.5)
                // iOS asks once before an app opens another one.
                for name in ["Ouvrir", "Open"] where springboard.buttons[name].exists { springboard.buttons[name].firstMatch.tap(); break }
                XCTAssertTrue(store.wait(for: .runningForeground, timeout: 20), "AltStore pas ouvert : \(name)")
                let said = store.staticTexts.firstMatch
                XCTAssertTrue(said.waitForExistence(timeout: 10))
                pause(1)
                XCTAssertEqual(said.label, wanted)
                store.terminate()
            }
            app.terminate()
        }
    }

    func testB_Ekout() {
        openEkout()
        shot("2-accueil")
        XCTAssertTrue(text("Import interrompu").exists || !text("Conférence").exists, "l'import coupé est signalé")
        app.swipeUp()
        pause(1)
        shot("2-accueil-bas")
        XCTAssertTrue(text("Import interrompu").exists, "l'import coupé est signalé")
        app.swipeDown()
        app.swipeDown()
        pause(1)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "champ de recherche")
        field.tap()
        field.typeText("budget ete")
        pause(1.5)
        shot("3-recherche")
        XCTAssertTrue(text("Budget de l").exists)
        XCTAssertFalse(text("Entretien").exists, "un seul des deux mots")
        XCTAssertFalse(app.buttons["Importer"].firstMatch.exists, "la place est laissée aux résultats")
        button("Budget de l").tap()
        pause(2)
        shot("4-passages")
        XCTAssertTrue(button("Tout afficher").exists, "les passages trouvés sont annoncés")
        button("Tout afficher").tap()
        pause(1)
        shot("4-tout")
        // Back, words nobody said.
        back()
        field.tap()
        field.typeText(" zebre")
        pause(1.5)
        shot("5-rien")
    }

    func testC_AI() {
        openEkout()
        button("Budget de l").tap()
        pause(1.5)
        shot("6-detail")
        // Played from a passage: it is highlighted, and the button says pause.
        text("Et pour les affiches").tap()
        pause(2.5)
        shot("6-lecture")
        XCTAssertTrue(app.buttons["Pause"].firstMatch.exists, "toucher un passage le fait entendre")
        if app.buttons["Pause"].firstMatch.exists { app.buttons["Pause"].firstMatch.tap() }
        app.segmentedControls.buttons["IA"].firstMatch.tap()
        pause(1)
        shot("7-ia")
        XCTAssertTrue(button("Arrivée à distance").exists, "demande toute prête reçue à distance")
        button("Résumé").tap()
        for i in 1...3 { pause(1.6); shot("8-ia-\(i)") }
        XCTAssertTrue(text("nemotron-3.5-super").waitForExistence(timeout: 40), "résumé écrit par le deuxième modèle")
        pause(1)
        shot("9-resume")
        // A ready-made request, answered in the questions.
        button("Arrivée à distance").tap()
        pause(6)
        shot("9-idee")
        XCTAssertTrue(text("consigne reçue").exists, "la demande est dans les questions")
        // A question refused once: asked again without typing it.
        let field = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        field.tap()
        field.typeText("Une question en panne ?")
        pause(0.5)
        shot("9-question")
        app.buttons["Envoyer"].firstMatch.tap()
        XCTAssertTrue(button("Réessayer").waitForExistence(timeout: 15), "l'erreur propose de réessayer")
        pause(1)
        shot("9-erreur")
        XCTAssertTrue(button("Réessayer").isHittable, "l'erreur est à l'écran, sous la question")
        XCTAssertEqual(app.keyboards.count, 0, "le clavier se referme après l'envoi")
        button("Réessayer").tap()
        pause(6)
        shot("9-erreur-reprise")
        XCTAssertFalse(button("Réessayer").exists, "la réponse est arrivée")
    }

    /// The menu of a recording: who speaks, a new title.
    func testL_Actions() {
        openEkout()
        button("Budget de l").tap()
        pause(1)
        app.buttons["Actions"].firstMatch.tap()
        pause(1)
        shot("6-actions")
        button("Nommer les voix").tap()
        pause(1.2)
        shot("6-voix")
        XCTAssertTrue(text("Le budget est passé").exists, "les mots de chacun aident à le reconnaître")
        button("Annuler").tap()
        pause(1)
        button("Entretien").firstMatch.exists ? button("Entretien").tap() : back()
        XCTAssertTrue(button("Enregistrement du 20").waitForExistence(timeout: 5))
        button("Enregistrement du 20").tap()
        pause(1.2)
        shot("6-echec")
        XCTAssertTrue(button("Transcrire").exists)
        back()
        button("Entretien").tap()
        pause(1.2)
        shot("6-direct")
    }

    /// Out of sight while the AI writes: nothing must crash, and the text goes on.
    func testG_Background() {
        openEkout()
        button("Budget de l").tap()
        pause(1)
        app.segmentedControls.buttons["IA"].firstMatch.tap()
        pause(1)
        button("Compte rendu").tap()
        pause(5)
        XCUIDevice.shared.press(.home)
        allow(for: 2)
        pause(18)
        shot("d-ecran-accueil")
        XCTAssertNotEqual(app.state, .notRunning, "l'app a été fermée")
        app.activate()
        pause(2)
        shot("d-retour")
        XCTAssertTrue(text("nemotron-3.5-super").waitForExistence(timeout: 40), "compte rendu terminé")
        shot("d-termine")
    }

    func testD_Settings() {
        openEkout()
        app.buttons["Réglages"].firstMatch.tap()
        pause(1.5)
        shot("a-reglages")
        for (label, name) in [
            ("Intelligence artificielle", "ia"), ("Titres et résumés", "titres"), ("Texte en direct", "direct"),
            ("Transcription précise", "precise"), ("Stockage", "stockage"),
        ] {
            // (The rows of the home screen, behind the sheet, hold such words too.)
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), label)
            row.tap()
            pause(1.2)
            shot("a-reglages-\(name)")
            if name == "ia" { button("Tester").tap(); pause(8); shot("a-reglages-ia-test") }
            if name == "precise" { app.swipeUp(); pause(0.8); shot("a-reglages-precise-bas") }
            back()
        }
        app.buttons["Fermer"].firstMatch.tap()
        pause(1)
        XCTAssertTrue(app.buttons["Enregistrer"].firstMatch.exists, "les réglages se ferment")
    }

    func testE_Record() {
        openEkout()
        app.buttons["Enregistrer"].firstMatch.tap()
        allow(for: 8)
        shot("b-direct-1")
        pause(8)
        app.buttons["Repère"].firstMatch.tap()
        pause(0.4)
        shot("b-direct-2")
        let stop = app.buttons["Arrêter l'enregistrement"].firstMatch
        XCTAssertTrue(stop.exists, "bouton Arrêter")
        if stop.exists, stop.isEnabled {
            stop.tap()
            pause(1)
            shot("b-direct-3")
            let confirm = app.buttons["Arrêter et enregistrer"].firstMatch
            XCTAssertTrue(confirm.exists, "question avant d'arrêter")
            if confirm.exists { confirm.tap(); pause(8); shot("b-direct-4") }
        }
    }

    /// Back to the menu in the middle of a recording: it goes on, and the menu says so.
    func testM_MenuWhileRecording() {
        app.launchEnvironment["LAB_MENU_AFTER"] = "32"
        openEkout()
        app.buttons["Enregistrer"].firstMatch.tap()
        allow(for: 8)
        XCTAssertTrue(app.buttons["Arrêter l'enregistrement"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(button("WebTrad").waitForExistence(timeout: 40), "le menu revient")
        pause(1.5)
        shot("e-menu-pendant")
        XCTAssertTrue(button("Revenir à l'enregistrement").exists, "le menu propose d'y revenir")
        button("WebTrad").tap()
        pause(1)
        shot("e-webtrad-refus")
        XCTAssertTrue(app.alerts.firstMatch.exists, "WebTrad ne s'ouvre pas pendant un enregistrement")
        app.alerts.buttons["OK"].firstMatch.tap()
        pause(0.5)
        button("Revenir à l'enregistrement").tap()
        XCTAssertTrue(app.buttons["Arrêter l'enregistrement"].firstMatch.waitForExistence(timeout: 10), "l'enregistrement est toujours là")
        pause(1)
        shot("e-direct-retour")
        app.buttons["Arrêter l'enregistrement"].firstMatch.tap()
        pause(1)
        app.buttons["Arrêter et enregistrer"].firstMatch.tap()
        XCTAssertTrue(app.segmentedControls.buttons["IA"].waitForExistence(timeout: 20), "l'enregistrement s'ouvre une fois arrêté")
        shot("e-fini")
    }

    /// The sound is made lighter while it is heard: it goes on from the same place.
    func testN_Lighter() {
        app.launchEnvironment["LAB_LIGHTER"] = "24"
        let launched = Date()
        openEkout()
        button("Budget de l").tap()
        pause(1.5)
        text("Et pour les affiches").tap()
        pause(1)
        XCTAssertTrue(app.buttons["Pause"].firstMatch.exists, "la lecture démarre")
        while Date().timeIntervalSince(launched) < 34 { pause(0.5) }
        shot("6-allege")
        XCTAssertTrue(app.buttons["Pause"].firstMatch.exists, "la lecture continue")
        let place = app.sliders.firstMatch.normalizedSliderPosition
        print("LAB question: place \(place)")
        XCTAssertGreaterThan(place, 0.3, "elle continue du même endroit")
    }

    /// Asked for by Siri or the Action button with a window open: it starts at once, and is shown.
    func testO_ShortcutOverWindow() {
        for name in ["voix", "reglages"] {
            app.launchEnvironment["LAB_SHORTCUT"] = "24"
            let launched = Date()
            openEkout()
            if name == "voix" {
                button("Budget de l").tap()
                pause(1)
                app.buttons["Actions"].firstMatch.tap()
                pause(1)
                button("Nommer les voix").tap()
                pause(1)
                XCTAssertTrue(app.navigationBars["Qui parle ?"].exists, "la fenêtre est ouverte")
            } else {
                app.buttons["Réglages"].firstMatch.tap()
                pause(1)
                XCTAssertTrue(app.navigationBars["Réglages"].exists, "les réglages sont ouverts")
            }
            while Date().timeIntervalSince(launched) < 25 { pause(0.5) }
            allow(for: 6)
            let stop = app.buttons["Arrêter l'enregistrement"].firstMatch
            XCTAssertTrue(stop.waitForExistence(timeout: 10), "l'enregistrement est à l'écran : \(name)")
            pause(2)
            shot("c-raccourci-\(name)")
            XCTAssertTrue(stop.isEnabled, "l'enregistrement a démarré : \(name)")
            app.terminate()
        }
    }

    func testF_WebTradThenShortcut() {
        app.launchEnvironment["LAB_SHORTCUT"] = "30"
        app.launch()
        XCTAssertTrue(button("WebTrad").waitForExistence(timeout: 30))
        button("WebTrad").tap()
        for i in 1...4 { pause(0.6); shot("c-ouverture-\(i)") }
        pause(9)
        shot("c-webtrad")
        pause(16)
        allow(for: 8)
        shot("c-raccourci")
        XCTAssertTrue(app.buttons["Repère"].firstMatch.exists || text("micro").exists, "le raccourci ouvre l'enregistrement")
    }
}
