import Foundation

enum Fmt {
    /// 75 → "01:15", 3725 → "1:02:05"
    static func clock(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    /// Always hh:mm:ss, for the AI.
    static func stamp(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        return String(format: "%02d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }

    /// 3725 → "1 h 02", 754 → "12 min", 42 → "42 s"
    static func duration(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        if total >= 3600 { return String(format: "%d h %02d", total / 3600, (total % 3600) / 60) }
        if total >= 60 { return "\(total / 60) min" }
        return "\(total) s"
    }

    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    static let dateTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    /// "02:01"
    static let time = french("HH:mm")
    /// "ven."
    static let weekday = french("EEE")
    /// "déc."
    static let month = french("MMM")
    /// "25"
    static let dayNumber = french("d")
    /// "25 déc. à 02:01"
    static let moment = french("d MMM 'à' HH:mm")
    /// "vendredi 25 décembre 2026 à 02:01"
    static let fullDate = french("EEEE d MMMM yyyy 'à' HH:mm")

    private static func french(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = pattern
        return formatter
    }
}

enum Storage {
    /// Bytes left on the iPhone (nil when it does not say).
    static var free: Int64? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let values = try? URL.documentsDirectory.resourceValues(forKeys: keys) else { return nil }
        // The first one counts what iOS can clear by itself; it is 0 when not known.
        if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        if let plain = values.volumeAvailableCapacity, plain > 0 { return Int64(plain) }
        return nil
    }
}

enum TranscriptFormatter {
    /// Compact text for the AI: one paragraph per speaker turn (≤ 90 s), with a time stamp.
    static func forAI(_ session: RecordingSession) -> String {
        let segments = session.bestSegments
        var lines: [String] = []
        var paragraph = ""
        var paragraphStart = 0.0
        var paragraphSpeaker: String?
        var hasParagraph = false

        func flush() {
            guard hasParagraph else { return }
            let name = session.speakerLabel(paragraphSpeaker).map { "\($0) : " } ?? ""
            lines.append("[\(Fmt.stamp(paragraphStart))] \(name)\(paragraph)")
            paragraph = ""
            hasParagraph = false
        }

        for segment in segments {
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if hasParagraph && (segment.speaker != paragraphSpeaker || segment.start - paragraphStart > 90) {
                flush()
            }
            if !hasParagraph {
                paragraphStart = segment.start
                paragraphSpeaker = segment.speaker
                hasParagraph = true
                paragraph = text
            } else {
                paragraph += " " + text
            }
        }
        flush()
        return lines.joined(separator: "\n")
    }

    /// Plain text to share or save.
    static func export(_ session: RecordingSession, precise: Bool) -> String {
        let segments = (precise ? session.preciseSegments : nil) ?? session.liveSegments
        var out = "\(session.title)\n"
        out += "\(Fmt.dateTime.string(from: session.createdAt)) — \(Fmt.duration(session.duration))\n"
        out += precise && session.preciseSegments != nil
            ? "Transcription précise (\(session.preciseModel ?? "Parakeet"))\n\n"
            : "Transcription en direct\n\n"
        var lastSpeaker: String?
        for segment in segments {
            let speaker = session.speakerLabel(segment.speaker)
            if let speaker, segment.speaker != lastSpeaker {
                out += "\n\(speaker) :\n"
            }
            lastSpeaker = segment.speaker
            out += "[\(Fmt.clock(segment.start))] \(segment.text)\n"
        }
        return out
    }

    static func export(_ document: AIDocument, session: RecordingSession) -> String {
        "# \(document.title) — \(session.title)\n\n\(document.content)\n"
    }
}
