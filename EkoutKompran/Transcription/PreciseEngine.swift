import AVFoundation
import FluidAudio
import Foundation
import Observation

extension PreciseModelChoice {
    var version: AsrModelVersion {
        switch self {
        case .ultra: return .ultra
        case .redux: return .redux
        }
    }
}

/// The "precise" pass, after the recording: Parakeet (NVIDIA, on the Neural Engine via FluidAudio)
/// re-transcribes the whole audio file — French and English, even mixed — then the speakers are told apart.
@MainActor
@Observable
final class PreciseEngine {
    struct Job: Equatable {
        var sessionID: UUID
        var progress: Double
        var stage: String
    }

    struct DownloadState: Equatable {
        var fraction: Double
        var label: String
    }

    private(set) var current: Job?
    private(set) var queue: [UUID] = []
    private(set) var download: DownloadState?
    private(set) var downloadError: String?
    /// Called when a transcription is done (its text may then be summarized).
    @ObservationIgnored var onReady: ((UUID) -> Void)?

    private let store: SessionStore
    private let settings: AppSettings
    private let titler: AutoTitler

    @ObservationIgnored private var asr: AsrManager?
    @ObservationIgnored private var asrChoice: PreciseModelChoice?
    @ObservationIgnored private var diarizer: OfflineDiarizerManager?
    @ObservationIgnored private var worker: Task<Void, Never>?
    private let background: ContinuedWork

    init(store: SessionStore, settings: AppSettings, titler: AutoTitler) {
        self.store = store
        self.settings = settings
        self.titler = titler
        self.background = ContinuedWork(name: "precise")
    }

    func isPending(_ id: UUID) -> Bool {
        current?.sessionID == id || queue.contains(id)
    }

    func enqueue(_ id: UUID) {
        guard !isPending(id) else { return }
        queue.append(id)
        store.update(id) { session in
            session.state = .processing
            session.lastError = nil
        }
        runNext()
    }

    func cancel(_ id: UUID) {
        if let index = queue.firstIndex(of: id) {
            queue.remove(at: index)
            restoreState(id)
        } else if current?.sessionID == id {
            worker?.cancel()
        }
    }

    // MARK: Models

    /// Downloads and prepares the models (from Settings).
    func prepareModels() async {
        guard download == nil else { return }
        downloadError = nil
        download = DownloadState(fraction: 0, label: "Préparation…")
        do {
            _ = try await loadASR()
            if settings.diarization {
                download = DownloadState(fraction: 1, label: "Modèle des intervenants…")
                _ = try await loadDiarizer()
            }
            settings.preciseModelsReady = true
        } catch {
            downloadError = "Échec : \(error.localizedDescription)"
        }
        download = nil
        if current == nil && queue.isEmpty { releaseModels() }
    }

    private func loadASR() async throws -> AsrManager {
        let choice = settings.preciseModel
        if let asr, asrChoice == choice { return asr }
        asr = nil
        let models = try await AsrModels.downloadAndLoad(
            version: choice.version,
            progressHandler: { [weak self] progress in
                let label: String
                switch progress.phase {
                case .listing:
                    label = "Préparation du téléchargement…"
                case .downloading(let completed, let total):
                    label = "Téléchargement du modèle (\(completed)/\(total))…"
                case .compiling:
                    label = "Optimisation pour la puce de l'iPhone…"
                }
                let fraction = progress.fractionCompleted
                Task { @MainActor in
                    guard let self else { return }
                    if self.download != nil {
                        self.download = DownloadState(fraction: fraction, label: label)
                    }
                    if var job = self.current {
                        job.stage = label
                        job.progress = 0
                        self.current = job
                    }
                }
            })
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        asr = manager
        asrChoice = choice
        settings.preciseModelsReady = true
        return manager
    }

    private func loadDiarizer() async throws -> OfflineDiarizerManager {
        if let diarizer { return diarizer }
        let manager = OfflineDiarizerManager(config: .default)
        try await manager.prepareModels()
        diarizer = manager
        return manager
    }

    private func releaseModels() {
        asr = nil
        asrChoice = nil
        diarizer = nil
    }

    // MARK: Queue

    private func runNext() {
        guard current == nil, worker == nil, !queue.isEmpty else { return }
        let id = queue.removeFirst()
        current = Job(sessionID: id, progress: 0, stage: "Démarrage…")
        background.begin(title: "Transcription précise") { [weak self] in
            self?.worker?.cancel()
        }
        worker = Task { [weak self] in
            await self?.process(id)
            guard let self else { return }
            self.worker = nil
            self.current = nil
            if self.queue.isEmpty {
                self.background.end(success: true)
                self.releaseModels()
            } else {
                self.runNext()
            }
        }
    }

    private func process(_ id: UUID) async {
        guard let session = store.session(id) else { return }
        let url = store.audioURL(for: session)
        let duration = session.duration
        let wantSpeakers = settings.diarization
        let compress = settings.compressAudio
        let modelName = settings.preciseModel.shortName

        do {
            setStage("Chargement du modèle…", progress: 0)
            let asr = try await loadASR()
            var diarizer: OfflineDiarizerManager?
            if wantSpeakers {
                setStage("Chargement du modèle des intervenants…", progress: 0)
                diarizer = try? await loadDiarizer()
            }
            try Task.checkCancellation()

            let segments = try await PreciseEngine.runPipeline(
                url: url, duration: duration, asr: asr, diarizer: diarizer,
                report: { [weak self] fraction, stage in
                    Task { @MainActor in self?.setStage(stage, progress: fraction) }
                })
            try Task.checkCancellation()

            store.update(id) { session in
                session.preciseSegments = segments
                session.preciseModel = modelName
                session.state = .ready
                session.lastError = nil
            }
            titler.refresh(id)
            onReady?(id)
            Notifier.tellIfAway(id: "precise-\(id.uuidString)", title: "Transcription précise terminée", body: session.title)

            if compress, url.pathExtension.lowercased() == "wav" {
                setStage("Compression de l'audio…", progress: 1)
                let target = url.deletingPathExtension().appendingPathExtension("m4a")
                if await PreciseEngine.compress(wav: url, to: target) {
                    store.update(id) { $0.audioFile = target.lastPathComponent }
                    try? FileManager.default.removeItem(at: url)
                }
            }
        } catch is CancellationError {
            store.update(id) { session in
                session.state = session.preciseSegments == nil ? .recorded : .ready
                // Made again then stopped: the text of the first time is still there, nothing to say.
                session.lastError = session.preciseSegments == nil ? "Transcription précise arrêtée avant la fin." : nil
            }
        } catch {
            store.update(id) { session in
                session.state = session.preciseSegments == nil ? .failed : .ready
                session.lastError = "Transcription précise impossible : \(error.localizedDescription)"
            }
        }
    }

    private func setStage(_ stage: String, progress: Double) {
        guard var job = current else { return }
        job.stage = stage
        job.progress = min(max(progress, 0), 1)
        current = job
        background.update(subtitle: stage, fraction: job.progress)
    }

    private func restoreState(_ id: UUID) {
        store.update(id) { session in
            session.state = session.preciseSegments == nil ? .recorded : .ready
        }
    }

    // MARK: Work off the main thread

    nonisolated static func runPipeline(
        url: URL,
        duration: Double,
        asr: AsrManager,
        diarizer: OfflineDiarizerManager?,
        report: @escaping @Sendable (Double, String) -> Void
    ) async throws -> [TranscriptSegment] {
        let asrShare = diarizer == nil ? 1.0 : 0.75
        report(0.01, "Transcription précise…")

        var progressTask: Task<Void, Never>?
        if duration > 20 {
            let progressStream = await asr.transcriptionProgressStream
            progressTask = Task {
                do {
                    for try await value in progressStream {
                        report(value * asrShare, "Transcription précise…")
                    }
                } catch {}
            }
        }
        var decoderState = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
        let result: ASRResult
        do {
            result = try await asr.transcribe(url, decoderState: &decoderState)
        } catch {
            progressTask?.cancel()
            throw error
        }
        progressTask?.cancel()
        try Task.checkCancellation()

        let words = buildWordTimings(from: result.tokenTimings ?? [])
        var turns: [SpeakerTurn] = []
        if let diarizer {
            report(asrShare, "Identification des intervenants…")
            do {
                let diarization = try await diarizer.process(url, progressCallback: { done, total in
                    let fraction = Double(done) / Double(max(total, 1))
                    report(asrShare + (1 - asrShare) * fraction, "Identification des intervenants…")
                })
                turns = diarization.segments.map {
                    SpeakerTurn(start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds), speaker: $0.speakerId)
                }
            } catch {
                // Without speakers the transcript is still complete.
            }
        }
        report(1, "Mise en forme…")
        let timed = words.map { TimedWord(text: $0.word, start: $0.startTime, end: $0.endTime) }
        return TranscriptBuilder.build(
            words: timed, turns: turns, fallbackText: result.text,
            duration: max(duration, result.duration))
    }

    /// WAV → AAC (about 8x smaller). Returns false (WAV kept) if anything goes wrong.
    nonisolated static func compress(wav: URL, to m4a: URL) async -> Bool {
        do {
            try? FileManager.default.removeItem(at: m4a)
            let input = try AVAudioFile(forReading: wav)
            let format = input.processingFormat
            do {
                let settings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: format.sampleRate,
                    AVNumberOfChannelsKey: Int(format.channelCount),
                    AVEncoderBitRateKey: 32_000,
                ]
                let output = try AVAudioFile(
                    forWriting: m4a, settings: settings,
                    commonFormat: format.commonFormat, interleaved: format.isInterleaved)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_768) else { return false }
                while input.framePosition < input.length {
                    try input.read(into: buffer)
                    if buffer.frameLength == 0 { break }
                    try output.write(from: buffer)
                }
            }
            let check = try AVAudioFile(forReading: m4a)
            let original = Double(input.length) / format.sampleRate
            let compressed = Double(check.length) / check.processingFormat.sampleRate
            guard abs(original - compressed) < 2 else {
                try? FileManager.default.removeItem(at: m4a)
                return false
            }
            return true
        } catch {
            try? FileManager.default.removeItem(at: m4a)
            return false
        }
    }
}
