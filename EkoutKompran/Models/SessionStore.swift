import Foundation
import Observation

/// Keeps every recording in Documents/Sessions/<id>/ (session.json + audio).
/// Plain files: nothing is lost if the app is killed, and the audio is visible in the Files app.
@MainActor
@Observable
final class SessionStore {
    private(set) var sessions: [RecordingSession] = []
    /// Goes up with each change: what was worked out from the recordings is then worked out again.
    private(set) var revision = 0

    let root: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init() {
        root = URL.documentsDirectory.appending(path: "Sessions", directoryHint: .isDirectory)
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        load()
    }

    // MARK: Paths

    func folder(for id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    func audioURL(for session: RecordingSession) -> URL {
        folder(for: session.id).appending(path: session.audioFile)
    }

    func session(_ id: UUID) -> RecordingSession? {
        sessions.first { $0.id == id }
    }

    // MARK: Changes

    func createSession(locale: String, title: String? = nil) -> RecordingSession {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM yyyy 'à' HH:mm"
        let session = RecordingSession(
            title: title ?? "Enregistrement du \(formatter.string(from: Date()))", liveLocale: locale)
        try? FileManager.default.createDirectory(at: folder(for: session.id), withIntermediateDirectories: true)
        sessions.insert(session, at: 0)
        revision += 1
        write(session)
        return session
    }

    /// Changes a session in memory and (by default) on disk.
    func update(_ id: UUID, persist: Bool = true, _ change: (inout RecordingSession) -> Void) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        change(&sessions[index])
        revision += 1
        if persist { write(sessions[index]) }
    }

    func persist(_ id: UUID) {
        if let session = session(id) { write(session) }
    }

    func delete(_ id: UUID) {
        sessions.removeAll { $0.id == id }
        revision += 1
        try? FileManager.default.removeItem(at: folder(for: id))
    }

    /// Total size of all recordings, in bytes.
    func storageUsed() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])
        else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    // MARK: Disk

    private func write(_ session: RecordingSession) {
        guard let data = try? encoder.encode(session) else { return }
        let url = folder(for: session.id).appending(path: "session.json")
        try? data.write(to: url, options: .atomic)
    }

    private func load() {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        var loaded: [RecordingSession] = []
        for folder in folders {
            let file = folder.appending(path: "session.json")
            guard let data = try? Data(contentsOf: file),
                  var session = try? decoder.decode(RecordingSession.self, from: data)
            else { continue }
            // The app was stopped in the middle of something: make the session usable again.
            if session.state == .recording {
                let audio = folder.appending(path: session.audioFile)
                if session.audioFile.hasSuffix(".wav") {
                    let seconds = WavWriter.repair(at: audio)
                    if seconds > 0 { session.duration = seconds }
                }
                session.state = .recorded
                session.lastError = "L'enregistrement a été interrompu (app fermée). L'audio jusqu'à ce moment est conservé."
                write(session)
            } else if session.state == .processing {
                session.state = session.preciseSegments == nil ? .recorded : .ready
                write(session)
            } else if session.isUnfinishedImport, session.state != .failed {
                session.state = .failed
                session.lastError = "Import interrompu (app fermée). Importe de nouveau le fichier."
                write(session)
                try? fm.removeItem(at: folder.appending(path: session.audioFile))
            }
            loaded.append(session)
        }
        sessions = loaded.sorted { $0.createdAt > $1.createdAt }
    }
}
