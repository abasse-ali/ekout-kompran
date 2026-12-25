import Foundation
import WebKit

/// Only in the lab branch: sample recordings, a fake signature, a fake key.
enum Lab {
    static let env = ProcessInfo.processInfo.environment

    static func log(_ text: String) {
        guard env["LAB"] != nil else { return }
        let url = URL.documentsDirectory.appending(path: "lab.log")
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data("\(Date().formatted(date: .omitted, time: .standard))  \(text)\n".utf8))
        try? handle.close()
    }

    static func say(_ text: String) {
        print("LAB \(text)")
        log(text)
    }

    private static let born = Date()

    /// Seen from another thread: how late the main thread answers.
    static func beat() {
        guard env["LAB_BEAT"] != nil else { return }
        Thread.detachNewThread {
            while true {
                let asked = Date()
                let wait = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { wait.signal() }
                if wait.wait(timeout: .now() + 5) == .timedOut {
                    log("fil principal bloqué depuis 5 s")
                    wait.wait()
                    log(String(format: "fil principal revenu après %.1f s", Date().timeIntervalSince(asked)))
                } else {
                    log(String(format: "battement %.1f s, réponse en %.2f s", Date().timeIntervalSince(born), Date().timeIntervalSince(asked)))
                }
                Thread.sleep(forTimeInterval: 2)
            }
        }
    }

    @MainActor
    static func prepare() {
        guard env["LAB"] != nil else { return }
        _ = born
        log("lancement")
        beat()
        if let hours = env["LAB_END_HOURS"].flatMap(Double.init) {
            let end = Date().addingTimeInterval(hours * 3600)
            var data = Data([0x30, 0x82, 0x10, 0x00])
            data.append(try! PropertyListSerialization.data(fromPropertyList: ["Name": "Lab", "ExpirationDate": end] as [String: Any], format: .xml, options: 0))
            data.append(Data([0xA0, 0x82, 0x00, 0x01]))
            do {
                try data.write(to: Bundle.main.bundleURL.appending(path: "embedded.mobileprovision"))
            } catch { print("LAB profile: \(error)") }
        }
        let defaults = UserDefaults.standard
        let new = UpdateWatch.Release(number: env["LAB_NEW"].flatMap(Int.init) ?? 0, news: "Ekout Kompran 1.2 : idées de demandes à l'IA, résumés plus courts")
        defaults.set(try? JSONEncoder().encode(new), forKey: "latestRelease")
        defaults.set(Date(), forKey: "latestReleaseReadAt")
        // The guide is read again at each launch, from the lab's own server.
        defaults.removeObject(forKey: "guideReadAt")
        seed()
        if let delay = env["LAB_SHORTCUT"].flatMap(Double.init) {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                ShortcutRequest.shared.action = .record
            }
        }
    }

    @MainActor
    static func apply(_ settings: AppSettings) {
        guard env["LAB"] != nil else { return }
        // The first day: nothing recorded, nothing set up.
        let empty = env["LAB_EMPTY"] != nil
        settings.apiKey = empty ? "" : "nvapi-essai"
        settings.preciseModelsReady = !empty
    }

    /// The sound of the first recording moved to another file, as when it is made lighter after a transcription.
    @MainActor
    static func lighten(_ store: SessionStore) {
        guard let delay = env["LAB_LIGHTER"].flatMap(Double.init) else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard let session = store.session(UUID(uuidString: "00000000-0000-0000-0000-000000000001")!) else { return }
            let old = store.audioURL(for: session)
            try? FileManager.default.copyItem(at: old, to: old.deletingLastPathComponent().appending(path: "leger.wav"))
            store.update(session.id) { $0.audioFile = "leger.wav" }
            try? FileManager.default.removeItem(at: old)
            log("audio changé de fichier")
        }
    }

    /// WebTrad opened at launch: what its page says every second, a text read by the system, then closed and opened again.
    @MainActor
    static func watchWebTrad(_ hub: Hub) {
        // The three-finger press, which a test cannot do.
        if let delay = env["LAB_MENU_AFTER"].flatMap(Double.init) {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                hub.requestLauncher()
            }
        }
        guard env["LAB_SCREEN"] == "webtrad" else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        let start = Date()
        func at() -> String { String(format: "%.1f", Date().timeIntervalSince(start)) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            say("\(at()) ouverture")
            hub.open(.webtrad)
            for second in 0..<70 {
                try? await Task.sleep(for: .seconds(1))
                if second == 40 {
                    say("\(at()) fermeture")
                    await hub.leaveWebTrad()
                    say("\(at()) fermée, écran \(hub.screen)")
                    try? await Task.sleep(for: .seconds(1))
                    hub.open(.webtrad)
                    say("\(at()) rouverte")
                    continue
                }
                guard let web = WebTradContainer.shared.controller?.webView else { say("\(at()) pas de page"); continue }
                let asked = at()
                do {
                    let said = try await web.callAsyncJavaScript(second == 25 ? readScript : probe, arguments: [:], in: nil, contentWorld: .page)
                    say("\(asked) → \(at()) \(said.map { "\($0)" } ?? "rien")")
                } catch {
                    say("\(asked) → \(at()) erreur \(error)")
                }
            }
        }
    }

    private static let probe = """
    return JSON.stringify({
      page: Math.round(performance.now()),
      etat: document.readyState,
      racine: document.getElementById('root') ? document.getElementById('root').childElementCount : -1,
      texte: (document.body ? document.body.innerText : '').replace(/\\s+/g, ' ').slice(0, 70),
      charge: performance.getEntriesByType('resource').map((r) => r.name.split('/').pop() + ' ' + Math.round(r.startTime) + '-' + Math.round(r.responseEnd)).join(', '),
      peint: performance.getEntriesByType('paint').map((p) => p.name + ' ' + Math.round(p.startTime)).join(', '),
    });
    """

    private static let readScript = """
    const c = document.createElement('canvas'); c.width = 900; c.height = 420;
    const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, 900, 420); g.fillStyle = '#000';
    g.font = 'bold 56px sans-serif'; g.fillText('안녕하세요 반갑습니다', 40, 110); g.fillText('오늘은 날씨가 좋네요', 40, 250);
    const from = performance.now();
    const r = await window.Capacitor.Plugins.WebTradBrowser.readText({ image: c.toDataURL('image/png').split(',')[1], languages: ['ko'] });
    return 'LECTURE ' + JSON.stringify({ ms: Math.round(performance.now() - from), lignes: r.lines.map((l) => l.text) });
    """

    private static func segments(_ lines: [(String?, String)]) -> [TranscriptSegment] {
        lines.enumerated().map { TranscriptSegment(start: Double($0.offset * 9), end: Double($0.offset * 9 + 8), text: $0.element.1, speaker: $0.element.0) }
    }

    private static func seed() {
        let root = URL.documentsDirectory.appending(path: "Sessions", directoryHint: .isDirectory)
        if env["LAB_EMPTY"] != nil {
            try? FileManager.default.removeItem(at: root)
            return
        }
        var meeting = RecordingSession(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, title: "Budget de l'été : la réunion d'équipe", createdAt: Date().addingTimeInterval(-3_000), liveLocale: "fr-FR")
        meeting.duration = 63
        meeting.state = .ready
        meeting.preciseModel = "Parakeet Ultra"
        meeting.preciseSegments = segments([
            ("S1", "Bonjour à tous, on commence par le budget de l'été, puis on parlera du planning des vacances."),
            ("S2", "Le budget est passé de dix mille à douze mille euros, il faut le valider aujourd'hui."),
            ("S1", "D'accord. Et pour les affiches, qui s'en occupe ?"),
            ("S2", "Moi, je les commande vendredi, livraison prévue le quinze."),
            ("S1", "Parfait. On valide donc le budget de l'été à douze mille euros."),
            ("S2", "Je prépare le compte rendu et je l'envoie ce soir."),
            ("S1", "Merci, bonne journée à tous."),
        ])
        meeting.liveSegments = meeting.preciseSegments!.map { TranscriptSegment(start: $0.start, end: $0.end, text: $0.text) }
        meeting.speakerNames = ["S1": "Camille"]
        meeting.markers = [SessionMarker(time: 20), SessionMarker(time: 41)]
        var course = RecordingSession(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, title: "Cours d'histoire : la Révolution française", createdAt: Date().addingTimeInterval(-90_000), liveLocale: "fr-FR")
        course.duration = 5_460
        course.state = .ready
        course.preciseModel = "Parakeet Ultra"
        course.preciseSegments = segments([
            (nil, "En mai 1789, le roi convoque les états généraux à Versailles."),
            (nil, "Le trésor est vide, et le budget du royaume passe surtout dans la dette."),
            (nil, "Le 14 juillet, la prise de la Bastille devient un symbole."),
        ])
        var talk = RecordingSession(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, title: "Entretien d'embauche en anglais", createdAt: Date().addingTimeInterval(-200_000), liveLocale: "en-US")
        talk.duration = 1_260
        talk.state = .recorded
        talk.liveSegments = segments([(nil, "Could you tell me about your last project?"), (nil, "Sure, I was in charge of the budget and the planning.")])
        var failed = RecordingSession(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, title: "Enregistrement du 20 déc. 2026 à 18:02", createdAt: Date().addingTimeInterval(-400_000), liveLocale: "fr-FR")
        failed.duration = 42
        failed.state = .failed
        failed.lastError = "Transcription impossible : mémoire insuffisante."
        // An import cut by the closing of the app, then older ones.
        var cut = RecordingSession(id: UUID(uuidString: "00000000-0000-0000-0000-000000000005")!, title: "Conférence sur l'énergie", createdAt: Date().addingTimeInterval(-700_000), liveLocale: "fr-FR")
        cut.isImported = true
        cut.state = .recorded
        var older = RecordingSession(id: UUID(uuidString: "00000000-0000-0000-0000-000000000006")!, title: "Visite de l'appartement rue des Lilas", createdAt: Date().addingTimeInterval(-3_100_000), liveLocale: "fr-FR")
        older.duration = 1_944
        older.state = .ready
        older.isImported = true
        older.preciseModel = "Parakeet Ultra"
        older.preciseSegments = segments([("S1", "On commence par le salon."), ("S2", "Il fait vingt-deux mètres carrés."), ("S3", "Et le chauffage ?")])
        var oldest = RecordingSession(id: UUID(uuidString: "00000000-0000-0000-0000-000000000007")!, title: "Cours de physique : les ondes", createdAt: Date().addingTimeInterval(-3_700_000), liveLocale: "fr-FR")
        oldest.duration = 6_720
        oldest.state = .ready
        oldest.preciseModel = "Parakeet Ultra"
        oldest.preciseSegments = segments([(nil, "Une onde transporte de l'énergie sans transporter de matière.")])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        for session in [meeting, course, talk, failed, cut, older, oldest] {
            let folder = root.appending(path: session.id.uuidString, directoryHint: .isDirectory)
            let file = folder.appending(path: "session.json")
            if FileManager.default.fileExists(atPath: file.path) { continue }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? encoder.encode(session).write(to: file)
        }
        // A sound for the player: a soft note, 63 seconds.
        let audio = root.appending(path: "\(meeting.id.uuidString)/audio.wav")
        if !FileManager.default.fileExists(atPath: audio.path) {
            let count = 16_000 * 63
            var data = WavWriter.header(dataBytes: UInt32(count * 2))
            var samples = [Int16](repeating: 0, count: count)
            for i in 0..<count { samples[i] = Int16(1_500 * sin(Double(i) * 0.12)) }
            samples.withUnsafeBytes { data.append(contentsOf: $0) }
            try? data.write(to: audio)
        }
    }
}
