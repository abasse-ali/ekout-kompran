import AVFoundation
import Foundation
import Observation
import Speech
import UIKit

/// Runs a recording: microphone → WAV file (always) + live transcription (on top).
/// The audio is the safety net: whatever the live engine misses, the precise pass recovers later.
@MainActor
@Observable
final class RecordingController {
    private(set) var sessionID: UUID?
    private(set) var isRecording = false
    private(set) var isPaused = false
    private(set) var isStarting = false
    private(set) var isStopping = false
    private(set) var segments: [TranscriptSegment] = []
    private(set) var volatileText = ""
    private(set) var level: Float = 0
    private(set) var elapsed: Double = 0
    private(set) var status: String?
    /// Something keeps the sound from being recorded, or soon will: to be seen at a glance.
    private(set) var warning: String?
    private(set) var errorMessage: String?
    /// No text will come while recording: only the precise pass, afterwards.
    private(set) var liveUnavailable = false
    private(set) var localeID = "fr-FR"
    private(set) var markers: [SessionMarker] = []

    private let store: SessionStore
    private let settings: AppSettings
    private let precise: PreciseEngine
    private let titler: AutoTitler

    private let recorder = AudioRecorder()
    @ObservationIgnored private var writer: WavWriter?
    @ObservationIgnored private var relay: TranscriberRelay?
    @ObservationIgnored private var transcriber: LiveTranscriber?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var restartTask: Task<Void, Never>?
    @ObservationIgnored private var failures: [Date] = []
    @ObservationIgnored private var interrupted = false
    @ObservationIgnored private var lowStorage = false
    /// Extra time asked to iOS during an interruption: a short one (Siri, a call declined) ends in it.
    @ObservationIgnored private var extraTime: UIBackgroundTaskIdentifier = .invalid
    private static let interruptedNotice = "recording-interrupted"

    init(store: SessionStore, settings: AppSettings, precise: PreciseEngine, titler: AutoTitler) {
        self.store = store
        self.settings = settings
        self.precise = precise
        self.titler = titler
    }

    // MARK: Start / stop

    func start() async {
        guard !isRecording, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        errorMessage = nil

        guard await AVAudioApplication.requestRecordPermission() else {
            errorMessage = "L'accès au micro est refusé. Active-le dans Réglages > Confidentialité et sécurité > Micro > Mes Applis."
            return
        }
        if let left = Storage.free, left < 60_000_000 {
            errorMessage = "Le stockage de l'iPhone est plein (\(Fmt.bytes(left)) libres). Libère de la place dans Réglages > Général > Stockage iPhone, puis réessaie."
            return
        }
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                SFSpeechRecognizer.requestAuthorization { _ in continuation.resume() }
            }
        }

        localeID = settings.liveLocaleID
        let session = store.createSession(locale: localeID)
        let writer: WavWriter
        do {
            writer = try WavWriter(url: store.audioURL(for: session))
        } catch {
            store.delete(session.id)
            errorMessage = "Impossible de créer le fichier audio : \(error.localizedDescription)"
            return
        }
        let relay = TranscriberRelay()
        self.writer = writer
        self.relay = relay

        recorder.onBuffer = { buffer in
            let position = writer.append(buffer)
            relay.append(buffer, at: position)
        }
        recorder.onInterruption = { [weak self] began in
            Task { @MainActor in self?.handleInterruption(began) }
        }
        SilentSound.shared.microphoneInUse = true
        do {
            try recorder.start()
        } catch {
            SilentSound.shared.microphoneInUse = false
            writer.close()
            store.delete(session.id)
            self.writer = nil
            self.relay = nil
            errorMessage = "Impossible de démarrer le micro : \(error.localizedDescription)"
            return
        }

        sessionID = session.id
        segments = []
        volatileText = ""
        markers = []
        elapsed = 0
        status = nil
        warning = nil
        failures = []
        interrupted = false
        isPaused = false
        isRecording = true
        checkStorage()
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenOn
        startTicker()
        // To say it if iOS cuts the microphone while another app is on screen.
        Task { await Notifier.ask() }
        await startTranscriber()
    }

    /// Stops and saves. Returns the session to open.
    func stop() async -> UUID? {
        guard isRecording, !isStopping, let id = sessionID else { return nil }
        isStopping = true
        status = "Finalisation…"
        ticker?.cancel()
        ticker = nil
        restartTask?.cancel()
        restartTask = nil
        recorder.stop()
        interruptionOver()

        let last = relay?.detach()
        relay?.close()
        if let last {
            // The last words become final results (same generation, so they replace the grey text).
            await finishWithTimeout(last, seconds: 6)
            for _ in 0..<5 { await Task.yield() }
        }
        generation += 1
        promoteVolatile()
        writer?.close()
        let duration = writer?.seconds ?? elapsed
        let finalSegments = segments
        let finalMarkers = markers
        store.update(id) { session in
            session.liveSegments = finalSegments
            session.markers = finalMarkers
            session.duration = duration
            session.state = .recorded
        }

        writer = nil
        relay = nil
        transcriber = nil
        isRecording = false
        isPaused = false
        isStopping = false
        status = nil
        warning = nil
        volatileText = ""
        level = 0
        sessionID = nil
        UIApplication.shared.isIdleTimerDisabled = false
        SilentSound.shared.microphoneInUse = false

        // A first title from the live text; refined after the precise transcription.
        titler.refresh(id)
        if settings.autoPrecise && duration >= 1 {
            precise.enqueue(id)
        }
        return id
    }

    func togglePause() {
        guard isRecording else { return }
        if isPaused {
            do {
                try recorder.resume()
                isPaused = false
                status = nil
            } catch {
                status = "Reprise impossible : \(error.localizedDescription)"
            }
        } else {
            recorder.pause()
            isPaused = true
            status = "En pause"
            warning = nil
            interruptionOver()
            persist()
        }
    }

    func addMarker() {
        guard isRecording else { return }
        markers.append(SessionMarker(time: elapsed))
    }

    func switchLanguage(to id: String) async {
        guard isRecording, id != localeID else { return }
        localeID = id
        settings.liveLocaleID = id
        if let sessionID {
            store.update(sessionID) { $0.liveLocale = id }
        }
        restartTask?.cancel()
        if let old = relay?.detach() {
            // The previous engine finalizes its last words itself; they are added when they arrive.
            Task { await old.finish() }
        }
        volatileText = ""
        await startTranscriber()
    }

    // MARK: Live transcription

    private func startTranscriber() async {
        guard isRecording, let relay else { return }
        generation += 1
        let current = generation
        status = Self.preparingStatus
        liveUnavailable = false

        let made = await LiveTranscriber.make(
            localeID: localeID,
            onResult: { [weak self] result in
                Task { @MainActor in self?.receive(result, generation: current) }
            },
            onEnd: { [weak self] error in
                Task { @MainActor in self?.transcriberEnded(error, generation: current) }
            })

        guard isRecording, current == generation else {
            if let made { Task { await made.cancel() } }
            return
        }
        guard let made else {
            relay.attach(nil)
            liveUnavailable = true
            status = "Transcription en direct indisponible pour cette langue sur cet iPhone. L'audio est bien enregistré : la transcription précise sera faite à la fin."
            return
        }
        transcriber = made
        relay.attach(made)
        // Not awaited: depending on the iOS version, starting may only return when listening ends.
        Task { [weak self] in
            do {
                try await made.start(status: { [weak self] message in
                    Task { @MainActor in
                        guard let self, self.generation == current else { return }
                        self.status = message ?? (self.interrupted ? self.status : nil)
                    }
                })
                self?.clearPreparingStatus(generation: current, fallback: made.usesFallback)
            } catch {
                self?.transcriberEnded(error, generation: current)
            }
        }
    }

    private static let preparingStatus = "Préparation de la transcription en direct…"

    private func clearPreparingStatus(generation current: Int, fallback: Bool) {
        guard current == generation, status == Self.preparingStatus else { return }
        status = fallback ? "Mode dictée (compatibilité)" : nil
    }

    private func receive(_ result: LiveResult, generation resultGeneration: Int) {
        if resultGeneration == generation, status == Self.preparingStatus { status = nil }
        let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.isFinal {
            if !text.isEmpty {
                insert(TranscriptSegment(start: result.start, end: result.end, text: text))
            }
            if resultGeneration == generation { volatileText = "" }
        } else if resultGeneration == generation {
            volatileText = text
        }
    }

    /// The live engine stopped on its own: restart it (the audio kept recording meanwhile).
    private func transcriberEnded(_ error: Error?, generation ended: Int) {
        guard isRecording, !isStopping, ended == generation else { return }
        let now = Date()
        failures = failures.filter { now.timeIntervalSince($0) < 120 } + [now]
        guard failures.count <= 6 else {
            relay?.attach(nil)
            liveUnavailable = true
            status = "La transcription en direct a échoué plusieurs fois. L'audio continue d'être enregistré : la transcription précise couvrira tout."
            return
        }
        status = "Transcription en direct relancée…"
        _ = relay?.detach()
        promoteVolatile()
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.startTranscriber()
        }
    }

    private func promoteVolatile() {
        let leftover = volatileText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !leftover.isEmpty else { return }
        let start = segments.last?.end ?? 0
        insert(TranscriptSegment(start: start, end: max(start, elapsed), text: leftover))
        volatileText = ""
    }

    private func insert(_ segment: TranscriptSegment) {
        if let last = segments.last, last.start > segment.start {
            let index = segments.firstIndex { $0.start > segment.start } ?? segments.endIndex
            segments.insert(segment, at: index)
        } else {
            segments.append(segment)
        }
    }

    private func finishWithTimeout(_ transcriber: LiveTranscriber, seconds: Double) async {
        let done = DoneFlag()
        Task {
            await transcriber.finish()
            done.set()
        }
        let deadline = Date().addingTimeInterval(seconds)
        while !done.isSet, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if !done.isSet {
            Task { await transcriber.cancel() }
        }
    }

    // MARK: Interruptions & ticking

    private func handleInterruption(_ began: Bool) {
        guard isRecording, !isStopping else { return }
        if began {
            guard !interrupted, !isPaused else { return }
            interrupted = true
            warning = "Micro coupé par l'iPhone (appel, Siri, autre app…). L'enregistrement reprendra tout seul dès que possible."
            persist()
            // Shown by iOS even if it suspends the app meanwhile; taken back if the sound returns before.
            Notifier.post(
                id: Self.interruptedNotice, title: "Enregistrement interrompu",
                body: "L'iPhone a coupé le micro. Ouvre Mes Applis pour reprendre l'enregistrement.", after: 20)
            if extraTime == .invalid {
                extraTime = UIApplication.shared.beginBackgroundTask(withName: "recording-interrupted") { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.endExtraTime()
                    }
                }
            }
        } else if interrupted {
            warning = nil
            interruptionOver()
        }
    }

    private func interruptionOver() {
        interrupted = false
        Notifier.cancel([Self.interruptedNotice])
        endExtraTime()
    }

    private func endExtraTime() {
        guard extraTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(extraTime)
        extraTime = .invalid
    }

    /// Every 3 seconds: does the microphone really give sound, and is it really written?
    private func watchOver() {
        guard isRecording, !isPaused, !isStopping else { return }
        if recorder.secondsWithoutBuffer > 3 {
            handleInterruption(true)
            recorder.revive()
            return
        }
        // The sound is back, even if iOS never said the interruption was over.
        handleInterruption(false)
        if writer?.isRefused == true {
            warning = "Stockage plein : le son n'est plus enregistré ! Libère de la place dans Réglages > Général > Stockage iPhone, l'enregistrement reprendra tout seul."
        } else if recorder.secondsOfDeadSilence > 8 {
            warning = "Aucun son ne vient du micro. Vérifie qu'il n'est pas coupé : casque Bluetooth, coque, autre app qui l'utilise."
        } else if lowStorage {
            warning = Self.storageWarning
        } else {
            warning = nil
        }
    }

    /// Warns when less than about two hours can still be recorded.
    private func checkStorage() {
        lowStorage = (Storage.free ?? .max) < 230_000_000
        if lowStorage { warning = Self.storageWarning }
    }

    private static var storageWarning: String {
        let left = max(0, (Storage.free ?? 0) - 20_000_000)
        return "Stockage presque plein : il reste environ \(Fmt.duration(Double(left) / WavWriter.bytesPerSecond)) d'enregistrement."
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }
                self.level = self.isPaused ? 0 : self.recorder.level
                self.elapsed = self.writer?.seconds ?? self.elapsed
                ticks += 1
                if ticks % 50 == 0 { self.persist() }
                if ticks % 30 == 0 { self.watchOver() }
                if ticks % 600 == 0 { self.checkStorage() }
            }
        }
    }

    /// Saves what is known so far: if the app is killed, almost nothing is lost.
    private func persist() {
        guard let id = sessionID else { return }
        let current = segments
        let currentMarkers = markers
        let duration = elapsed
        store.update(id) { session in
            session.liveSegments = current
            session.markers = currentMarkers
            session.duration = duration
        }
    }
}

private final class DoneFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
