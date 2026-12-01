import AVFoundation
import CoreMedia
import Foundation
import Speech

struct LiveResult: Sendable {
    let text: String
    let start: Double
    let end: Double
    let isFinal: Bool
}

/// Live, on-device transcription with Apple's SpeechAnalyzer (iOS 26).
/// SpeechTranscriber when the iPhone has it, DictationTranscriber otherwise.
/// Times are seconds in the recording (the position of the first buffer it received is added).
final class LiveTranscriber: @unchecked Sendable {
    private enum Module {
        case speech(SpeechTranscriber)
        case dictation(DictationTranscriber)

        var module: any SpeechModule {
            switch self {
            case .speech(let transcriber): return transcriber
            case .dictation(let transcriber): return transcriber
            }
        }
    }

    let locale: Locale
    let usesFallback: Bool

    private let kind: Module
    private let analyzer: SpeechAnalyzer
    private let format: AVAudioFormat
    private let stream: AsyncStream<AnalyzerInput>
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let onResult: @Sendable (LiveResult) -> Void
    private let onEnd: @Sendable (Error?) -> Void
    private let lock = NSLock()
    private var converter: AVAudioConverter?
    private var firstSample: Int64?
    private var resultsTask: Task<Void, Never>?

    // MARK: Creation

    static func make(
        localeID: String,
        onResult: @escaping @Sendable (LiveResult) -> Void,
        onEnd: @escaping @Sendable (Error?) -> Void
    ) async -> LiveTranscriber? {
        let wanted = Locale(identifier: localeID)
        if SpeechTranscriber.isAvailable,
           let supported = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) {
            let transcriber = SpeechTranscriber(
                locale: supported,
                transcriptionOptions: [],
                reportingOptions: [.volatileResults],
                attributeOptions: [.audioTimeRange])
            if let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) {
                return LiveTranscriber(
                    kind: .speech(transcriber), format: format, locale: supported, usesFallback: false,
                    onResult: onResult, onEnd: onEnd)
            }
        }
        if let supported = await DictationTranscriber.supportedLocale(equivalentTo: wanted) {
            let transcriber = DictationTranscriber(locale: supported, preset: .progressiveLongDictation)
            if let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) {
                return LiveTranscriber(
                    kind: .dictation(transcriber), format: format, locale: supported, usesFallback: true,
                    onResult: onResult, onEnd: onEnd)
            }
        }
        return nil
    }

    private init(
        kind: Module, format: AVAudioFormat, locale: Locale, usesFallback: Bool,
        onResult: @escaping @Sendable (LiveResult) -> Void,
        onEnd: @escaping @Sendable (Error?) -> Void
    ) {
        self.kind = kind
        self.format = format
        self.locale = locale
        self.usesFallback = usesFallback
        self.onResult = onResult
        self.onEnd = onEnd
        analyzer = SpeechAnalyzer(
            modules: [kind.module],
            options: .init(priority: .userInitiated, modelRetention: .whileInUse))
        (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self, bufferingPolicy: .unbounded)
    }

    // MARK: Running

    /// Installs the language model the first time (download by iOS), then starts listening.
    func start(status: @escaping @Sendable (String?) -> Void) async throws {
        let modules: [any SpeechModule] = [kind.module]
        if await AssetInventory.status(forModules: modules) != .installed {
            status("Téléchargement du modèle de langue (une seule fois)…")
            _ = try? await AssetInventory.reserve(locale: locale)
            if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
                try await request.downloadAndInstall()
            }
            status(nil)
        }
        try Task.checkCancellation()

        let kind = self.kind
        let onEnd = self.onEnd
        let task = Task { [weak self] in
            do {
                switch kind {
                case .speech(let transcriber):
                    for try await result in transcriber.results {
                        self?.emit(text: String(result.text.characters), range: result.range, isFinal: result.isFinal)
                    }
                case .dictation(let transcriber):
                    for try await result in transcriber.results {
                        self?.emit(text: String(result.text.characters), range: result.range, isFinal: result.isFinal)
                    }
                }
                onEnd(nil)
            } catch {
                onEnd(error)
            }
        }
        lock.withLock { resultsTask = task }
        try await analyzer.start(inputSequence: stream)
    }

    /// Audio thread. `position` is the sample index of this buffer in the recording.
    func append(_ buffer: AVAudioPCMBuffer, at position: Int64) {
        let converted: AVAudioPCMBuffer? = lock.withLock {
            if firstSample == nil { firstSample = position }
            if buffer.format == format { return buffer }
            if converter == nil || converter?.inputFormat != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: format)
            }
            guard let converter else { return nil }
            return converter.convertOnce(buffer, to: format)
        }
        guard let converted else { return }
        input.yield(AnalyzerInput(buffer: converted))
    }

    /// Lets the last words settle, then stops.
    func finish() async {
        input.finish()
        do {
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        } catch {}
        let task = lock.withLock { resultsTask }
        await task?.value
    }

    func cancel() async {
        input.finish()
        await analyzer.cancelAndFinishNow()
        let task = lock.withLock { resultsTask }
        task?.cancel()
    }

    private func emit(text: String, range: CMTimeRange, isFinal: Bool) {
        let base = lock.withLock { Double(firstSample ?? 0) / WavWriter.sampleRate }
        let rawStart = range.start.seconds
        let rawEnd = range.end.seconds
        let start = rawStart.isFinite ? rawStart : 0
        let end = rawEnd.isFinite ? rawEnd : start
        onResult(LiveResult(text: text, start: base + start, end: base + max(start, end), isFinal: isFinal))
    }

    // MARK: Languages

    /// Downloads the on-device models for these languages ahead of time.
    static func prepare(localeIDs: [String]) async -> [String: Bool] {
        var outcome: [String: Bool] = [:]
        for id in localeIDs {
            guard let transcriber = await make(localeID: id, onResult: { _ in }, onEnd: { _ in }) else {
                outcome[id] = false
                continue
            }
            let modules: [any SpeechModule] = [transcriber.kind.module]
            if await AssetInventory.status(forModules: modules) == .installed {
                outcome[id] = true
                continue
            }
            do {
                _ = try? await AssetInventory.reserve(locale: transcriber.locale)
                if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
                    try await request.downloadAndInstall()
                }
                outcome[id] = true
            } catch {
                outcome[id] = false
            }
        }
        return outcome
    }
}

/// Sits between the microphone and the live transcriber. While no transcriber is attached
/// (start-up, language switch, restart after an error), it keeps the audio and hands it over
/// once one is ready, so no words are skipped.
final class TranscriberRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var target: LiveTranscriber?
    private var queue: [(buffer: AVAudioPCMBuffer, position: Int64)] = []
    private var queuedSamples = 0
    private var queuing = true
    /// Up to 20 minutes of audio waits for a transcriber.
    private let maxQueuedSamples = 16_000 * 60 * 20

    func append(_ buffer: AVAudioPCMBuffer, at position: Int64) {
        let current: LiveTranscriber? = lock.withLock {
            if let target { return target }
            if queuing {
                queue.append((buffer, position))
                queuedSamples += Int(buffer.frameLength)
                while queuedSamples > maxQueuedSamples, !queue.isEmpty {
                    queuedSamples -= Int(queue.removeFirst().buffer.frameLength)
                }
            }
            return nil
        }
        current?.append(buffer, at: position)
    }

    /// Hands the waiting audio, then the live audio, to `transcriber` (nil: stop keeping audio).
    func attach(_ transcriber: LiveTranscriber?) {
        lock.lock()
        defer { lock.unlock() }
        let pending = queue
        queue.removeAll()
        queuedSamples = 0
        queuing = transcriber != nil
        if let transcriber {
            for item in pending { transcriber.append(item.buffer, at: item.position) }
        }
        target = transcriber
    }

    /// Detaches the current transcriber; audio waits for the next one.
    func detach() -> LiveTranscriber? {
        lock.withLock {
            let previous = target
            target = nil
            queuing = true
            return previous
        }
    }

    func close() {
        lock.withLock {
            target = nil
            queuing = false
            queue.removeAll()
            queuedSamples = 0
        }
    }
}
