import Foundation

/// Looks for words in every recording: its title, what was said, what the AI wrote.
enum SessionSearch {
    struct Hit: Identifiable, Sendable {
        let session: RecordingSession
        /// The passage where the words are; nil when only the title has them.
        let excerpt: String?
        let time: Double?
        var id: UUID { session.id }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    /// "Réunion  budget" → ["reunion", "budget"]
    static func words(_ query: String) -> [String] {
        fold(query).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Recordings that have all the words, wherever they are, in the order they were given.
    static func find(_ query: String, in sessions: [RecordingSession]) -> [Hit] {
        let words = words(query)
        guard !words.isEmpty else { return [] }
        return sessions.compactMap { session in
            var missing = Set(words)
            for word in words where fold(session.title).contains(word) { missing.remove(word) }
            var best: (count: Int, segment: TranscriptSegment)?
            for segment in session.bestSegments {
                let text = fold(segment.text)
                let found = words.filter { text.contains($0) }
                guard !found.isEmpty else { continue }
                missing.subtract(found)
                if found.count > best?.count ?? 0 { best = (found.count, segment) }
            }
            if !missing.isEmpty {
                for document in session.documents {
                    let text = fold(document.content)
                    for word in words where text.contains(word) { missing.remove(word) }
                }
            }
            guard missing.isEmpty else { return nil }
            return Hit(session: session, excerpt: best.map { excerpt($0.segment.text, around: words) }, time: best?.segment.start)
        }
    }

    /// The passages of a transcript to show for these words: those that have them all, else any of them.
    static func filter(_ segments: [TranscriptSegment], for query: String) -> [TranscriptSegment] {
        let words = words(query)
        guard !words.isEmpty else { return segments }
        let folded = segments.map { fold($0.text) }
        let all = zip(segments, folded).filter { pair in words.allSatisfy { pair.1.contains($0) } }.map(\.0)
        if !all.isEmpty || words.count == 1 { return all }
        return zip(segments, folded).filter { pair in words.contains { pair.1.contains($0) } }.map(\.0)
    }

    /// About 140 characters of a text, around the first of the words.
    static func excerpt(_ text: String, around words: [String]) -> String {
        guard text.count > 140 else { return text }
        let first = words.compactMap { word in
            text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive])?.lowerBound
        }.min() ?? text.startIndex
        var start = text.index(first, offsetBy: -40, limitedBy: text.startIndex) ?? text.startIndex
        if start > text.startIndex {
            // From the start of a word.
            start = text[start..<first].firstIndex(where: \.isWhitespace).map { text.index(after: $0) } ?? first
        }
        let stop = text.index(start, offsetBy: 140, limitedBy: text.endIndex) ?? text.endIndex
        let part = text[start..<stop].trimmingCharacters(in: .whitespacesAndNewlines)
        return (start > text.startIndex ? "…" : "") + part + (stop < text.endIndex ? "…" : "")
    }

    /// The excerpt with the words in bold.
    static func highlighted(_ excerpt: String, _ query: String) -> AttributedString {
        var text = AttributedString(excerpt)
        for word in words(query) {
            var from = text.startIndex
            while from < text.endIndex,
                  let range = text[from...].range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
                text[range].inlinePresentationIntent = .stronglyEmphasized
                from = range.upperBound
            }
        }
        return text
    }
}
