import AVFoundation
import CoreMedia
import Foundation
import Observation
import UniformTypeIdentifiers

/// Imports audio (or video) files: the sound is converted to the app's 16 kHz WAV,
/// then the precise transcription takes over.
@MainActor
@Observable
final class AudioImporter {
    struct Job: Identifiable, Equatable {
        let id: UUID
        /// The recording being filled: its line in the list shows how far the import is.
        let sessionID: UUID
        var name: String
        var progress: Double
    }

    enum ImportError: LocalizedError {
        case noAudio
        case unreadable
        case empty

        var errorDescription: String? {
            switch self {
            case .noAudio: return "ce fichier ne contient pas de son."
            case .unreadable: return "format illisible (ou fichier protégé)."
            case .empty: return "le son est vide ou trop court."
            }
        }
    }

    static let contentTypes: [UTType] = [.audio, .movie]

    private(set) var jobs: [Job] = []
    var errorMessage: String?

    private let store: SessionStore
    private let settings: AppSettings
    private let precise: PreciseEngine

    init(store: SessionStore, settings: AppSettings, precise: PreciseEngine) {
        self.store = store
        self.settings = settings
        self.precise = precise
    }

    func importFiles(_ urls: [URL]) {
        for url in urls { importFile(url) }
    }

    func importFile(_ url: URL) {
        let id = UUID()
        let fileName = url.lastPathComponent
        let name = url.deletingPathExtension().lastPathComponent

        let session = store.createSession(locale: settings.liveLocaleID, title: name)
        jobs.append(Job(id: id, sessionID: session.id, name: name, progress: 0))
        store.update(session.id) { imported in
            imported.isImported = true
            imported.sourceName = fileName
            imported.state = .recorded
        }
        let destination = store.audioURL(for: session)

        Task { [weak self] in
            let access = url.startAccessingSecurityScopedResource()
            let result: Result<Double, Error>
            do {
                let seconds = try await AudioImporter.convert(url, to: destination, progress: { value in
                    Task { @MainActor in self?.setProgress(id, value) }
                })
                result = .success(seconds)
            } catch {
                result = .failure(error)
            }
            if access { url.stopAccessingSecurityScopedResource() }
            // Files handed over by another app ("Open in…") land in Documents/Inbox: not kept twice.
            if url.path.contains("/Documents/Inbox/") {
                try? FileManager.default.removeItem(at: url)
            }
            self?.finish(id: id, sessionID: session.id, fileName: fileName, result: result)
        }
    }

    /// How far the import of a recording is; nil when there is none.
    func progress(of sessionID: UUID) -> Double? {
        jobs.first { $0.sessionID == sessionID }?.progress
    }

    private func setProgress(_ id: UUID, _ value: Double) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].progress = min(max(value, 0), 1)
    }

    private func finish(id: UUID, sessionID: UUID, fileName: String, result: Result<Double, Error>) {
        jobs.removeAll { $0.id == id }
        switch result {
        case .success(let seconds) where seconds >= 0.5:
            store.update(sessionID) { $0.duration = seconds }
            precise.enqueue(sessionID)
        case .success:
            store.delete(sessionID)
            errorMessage = "Import impossible de « \(fileName) » : \(ImportError.empty.localizedDescription)"
        case .failure(let error):
            store.delete(sessionID)
            errorMessage = "Import impossible de « \(fileName) » : \(error.localizedDescription)"
        }
    }

    /// Any format AVFoundation reads (mp3, m4a, aac, wav, aiff, caf, mp4, mov…) → 16 kHz mono 16-bit WAV.
    nonisolated static func convert(
        _ source: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> Double {
        let asset = AVURLAsset(url: source)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = tracks.first else { throw ImportError.noAudio }
        let total = (try? await asset.load(.duration).seconds) ?? 0

        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ImportError.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? ImportError.unreadable }

        let writer = try WavWriter(url: destination)
        var lastReport = -10.0
        var count = 0
        while let sample = output.copyNextSampleBuffer() {
            if Task.isCancelled {
                reader.cancelReading()
                writer.close()
                throw CancellationError()
            }
            if let block = CMSampleBufferGetDataBuffer(sample) {
                let length = CMBlockBufferGetDataLength(block)
                if length > 0 {
                    var data = Data(count: length)
                    let status = data.withUnsafeMutableBytes { raw -> OSStatus in
                        guard let base = raw.baseAddress else { return -1 }
                        return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
                    }
                    if status == kCMBlockBufferNoErr { writer.appendPCM16(data) }
                }
            }
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            if total > 0, time.isFinite, time - lastReport >= 2 {
                lastReport = time
                progress(time / total)
            }
            count += 1
            if count % 200 == 0 { await Task.yield() }
        }
        writer.close()
        if reader.status == .failed { throw reader.error ?? ImportError.unreadable }
        progress(1)
        return writer.seconds
    }
}
