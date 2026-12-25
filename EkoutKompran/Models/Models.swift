import Foundation

/// One line of transcript, with its place in the recording (seconds).
struct TranscriptSegment: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var start: Double
    var end: Double
    var text: String
    /// Speaker key ("S1", "S2"…) from the precise pass, nil when unknown.
    var speaker: String?

    init(id: UUID = UUID(), start: Double, end: Double, text: String, speaker: String? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
        self.speaker = speaker
    }
}

/// A moment the user flagged while recording.
struct SessionMarker: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var time: Double
}

enum AIKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case summary
    case report
    case studySheet
    case answer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .summary: return "Résumé"
        case .report: return "Compte rendu"
        case .studySheet: return "Fiche de révision"
        case .answer: return "Réponse"
        }
    }

    var icon: String {
        switch self {
        case .summary: return "text.alignleft"
        case .report: return "list.bullet.clipboard"
        case .studySheet: return "graduationcap"
        case .answer: return "bubble.left.and.text.bubble.right"
        }
    }

    static var documentKinds: [AIKind] { [.summary, .report, .studySheet] }
}

struct AIDocument: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var kind: AIKind
    var title: String
    var content: String
    var model: String
    var createdAt: Date = Date()
}

struct AIChatMessage: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var role: String
    var content: String

    var isUser: Bool { role == "user" }
}

enum SessionState: String, Codable, Sendable {
    case recording
    case recorded
    case processing
    case ready
    case failed
}

struct RecordingSession: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var title: String
    var createdAt: Date
    var duration: Double = 0
    var liveLocale: String = "fr-FR"
    var state: SessionState = .recording
    var liveSegments: [TranscriptSegment] = []
    var preciseSegments: [TranscriptSegment]? = nil
    var preciseModel: String? = nil
    var speakerNames: [String: String] = [:]
    var markers: [SessionMarker] = []
    var documents: [AIDocument] = []
    var chat: [AIChatMessage] = []
    var aiNotes: String? = nil
    var aiNotesKey: String? = nil
    var lastError: String? = nil
    var audioFile: String = "audio.wav"
    /// The user named it: automatic titles never overwrite it.
    var titleIsCustom: Bool = false
    /// Imported from a file (no live transcript).
    var isImported: Bool = false
    var sourceName: String? = nil

    init(id: UUID = UUID(), title: String, createdAt: Date = Date(), liveLocale: String) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.liveLocale = liveLocale
    }

    enum CodingKeys: String, CodingKey {
        case id, title, createdAt, duration, liveLocale, state, liveSegments, preciseSegments, preciseModel
        case speakerNames, markers, documents, chat, aiNotes, aiNotesKey, lastError, audioFile
        case titleIsCustom, isImported, sourceName
    }

    /// Tolerant decoding: a field added in a later version never makes older files unreadable.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "Enregistrement"
        createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
        duration = (try? c.decodeIfPresent(Double.self, forKey: .duration)) ?? 0
        liveLocale = (try? c.decodeIfPresent(String.self, forKey: .liveLocale)) ?? "fr-FR"
        state = (try? c.decodeIfPresent(SessionState.self, forKey: .state)) ?? .recorded
        liveSegments = (try? c.decodeIfPresent([TranscriptSegment].self, forKey: .liveSegments)) ?? []
        preciseSegments = try? c.decodeIfPresent([TranscriptSegment].self, forKey: .preciseSegments)
        preciseModel = try? c.decodeIfPresent(String.self, forKey: .preciseModel)
        speakerNames = (try? c.decodeIfPresent([String: String].self, forKey: .speakerNames)) ?? [:]
        markers = (try? c.decodeIfPresent([SessionMarker].self, forKey: .markers)) ?? []
        documents = (try? c.decodeIfPresent([AIDocument].self, forKey: .documents)) ?? []
        chat = (try? c.decodeIfPresent([AIChatMessage].self, forKey: .chat)) ?? []
        aiNotes = try? c.decodeIfPresent(String.self, forKey: .aiNotes)
        aiNotesKey = try? c.decodeIfPresent(String.self, forKey: .aiNotesKey)
        lastError = try? c.decodeIfPresent(String.self, forKey: .lastError)
        audioFile = (try? c.decodeIfPresent(String.self, forKey: .audioFile)) ?? "audio.wav"
        titleIsCustom = (try? c.decodeIfPresent(Bool.self, forKey: .titleIsCustom)) ?? false
        isImported = (try? c.decodeIfPresent(Bool.self, forKey: .isImported)) ?? false
        sourceName = try? c.decodeIfPresent(String.self, forKey: .sourceName)
    }

    /// Best transcript available: the precise one once it exists.
    var bestSegments: [TranscriptSegment] { preciseSegments ?? liveSegments }

    /// Speaker keys in order of first appearance.
    var speakerKeys: [String] {
        var seen: [String] = []
        for segment in preciseSegments ?? [] {
            if let key = segment.speaker, !seen.contains(key) { seen.append(key) }
        }
        return seen
    }

    /// "Camille" → "C", "Intervenant 2" → "2"
    static func initial(of name: String) -> String {
        let last = name.split(separator: " ").last ?? ""
        if !last.isEmpty, last.allSatisfy(\.isNumber) { return String(last) }
        return name.first { $0.isLetter || $0.isNumber }.map { $0.uppercased() } ?? "?"
    }

    /// An import cut before its end: the app was closed meanwhile, there is nothing to transcribe.
    var isUnfinishedImport: Bool { isImported && duration <= 0 }

    func speakerLabel(_ key: String?) -> String? {
        guard let key else { return nil }
        if let name = speakerNames[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        if key.hasPrefix("S"), let number = Int(key.dropFirst()) {
            return "Intervenant \(number)"
        }
        return key
    }
}
