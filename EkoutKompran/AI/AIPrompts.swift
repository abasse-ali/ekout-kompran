import Foundation

struct AISource: Sendable {
    var text: String
    var isNotes: Bool
}

/// The requests sent to the models: the instructions of AIGuide around the transcript.
enum AIPrompts {
    /// Up to this many characters, the whole transcript goes in one request (~35 000 tokens).
    static let directLimit = 120_000
    /// Size of each part when a transcript is too long.
    static let chunkSize = 50_000

    static func task(_ kind: AIKind) -> String {
        switch kind {
        case .summary: return AIGuide.current.summary
        case .report: return AIGuide.current.report
        case .studySheet: return AIGuide.current.studySheet
        case .answer: return ""
        }
    }

    static func material(_ source: AISource) -> String {
        source.isNotes
            ? "NOTES DÉTAILLÉES (prises sur l'intégralité de l'enregistrement, partie par partie) :\n\n\(source.text)"
            : "TRANSCRIPTION :\n\n\(source.text)"
    }

    static func documentMessages(kind: AIKind, source: AISource, title: String) -> [AIChatMessage] {
        [
            AIChatMessage(role: "system", content: AIGuide.current.base),
            AIChatMessage(role: "user", content: "\(task(kind))\n\nEnregistrement : « \(title) »\n\n\(material(source))"),
        ]
    }

    static func chatMessages(source: AISource, title: String, chat: [AIChatMessage]) -> [AIChatMessage] {
        var history = Array(chat.suffix(12))
        while let first = history.first, !first.isUser { history.removeFirst() }
        let guide = AIGuide.current
        let system = "\(guide.base)\n\n\(guide.chat)\n\nEnregistrement : « \(title) »\n\n\(material(source))"
        return [AIChatMessage(role: "system", content: system)] + history.map {
            AIChatMessage(role: $0.role, content: $0.content)
        }
    }

    static func notesMessages(part: String, index: Int, count: Int) -> [AIChatMessage] {
        let place = "\(index)/\(count)"
        let ask = AIGuide.current.notes.replacingOccurrences(of: "{partie}", with: place)
        return [
            AIChatMessage(role: "system", content: AIGuide.current.base),
            AIChatMessage(role: "user", content: "\(ask)\n\nTRANSCRIPTION (partie \(place)) :\n\n\(part)"),
        ]
    }

    /// Cuts a long transcript into parts, at line breaks.
    static func split(_ text: String, size: Int) -> [String] {
        var parts: [String] = []
        var current = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if current.count + line.count + 1 > size, !current.isEmpty {
                parts.append(current)
                current = ""
            }
            current += line + "\n"
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(current) }
        return parts
    }

    /// Stable fingerprint of a transcript (to reuse notes already taken on it).
    static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16) + "-\(text.count)"
    }
}

enum AIText {
    /// Removes the reasoning some models write between <think> tags.
    static func clean(_ raw: String) -> String {
        var text = raw
        while let open = text.range(of: "<think>") {
            if let close = text.range(of: "</think>", range: open.upperBound..<text.endIndex) {
                text.removeSubrange(open.lowerBound..<close.upperBound)
            } else {
                text.removeSubrange(open.lowerBound..<text.endIndex)
            }
        }
        if let close = text.range(of: "</think>") {
            text = String(text[close.upperBound...])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
