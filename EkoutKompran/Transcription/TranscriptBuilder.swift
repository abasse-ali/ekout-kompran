import Foundation

struct TimedWord: Sendable {
    let text: String
    let start: Double
    let end: Double
}

struct SpeakerTurn: Sendable {
    let start: Double
    let end: Double
    let speaker: String
}

/// Turns word timings (+ who spoke when) into readable transcript lines.
enum TranscriptBuilder {
    static func build(words: [TimedWord], turns: [SpeakerTurn], fallbackText: String, duration: Double) -> [TranscriptSegment] {
        let fallback = fallbackText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else {
            return fallback.isEmpty ? [] : [TranscriptSegment(start: 0, end: duration, text: fallback)]
        }

        let sortedTurns = turns.sorted { $0.start < $1.start }
        var cursor = 0
        var labels: [String: String] = [:]

        func label(for raw: String) -> String {
            if let known = labels[raw] { return known }
            let made = "S\(labels.count + 1)"
            labels[raw] = made
            return made
        }

        func speaker(at time: Double) -> String? {
            guard !sortedTurns.isEmpty else { return nil }
            while cursor < sortedTurns.count && sortedTurns[cursor].end < time - 2 { cursor += 1 }
            var best: String?
            var bestDistance = 1.5
            var index = cursor
            while index < sortedTurns.count && sortedTurns[index].start <= time + 1.5 {
                let turn = sortedTurns[index]
                if time >= turn.start && time <= turn.end { return turn.speaker }
                let distance = time < turn.start ? turn.start - time : time - turn.end
                if distance < bestDistance {
                    bestDistance = distance
                    best = turn.speaker
                }
                index += 1
            }
            return best
        }

        var result: [TranscriptSegment] = []
        var lineWords: [String] = []
        var lineStart = 0.0
        var lineEnd = 0.0
        var lineSpeaker: String?

        func flush() {
            let text = lineWords.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                result.append(TranscriptSegment(start: lineStart, end: lineEnd, text: text, speaker: lineSpeaker))
            }
            lineWords = []
            lineSpeaker = nil
        }

        for word in words {
            let middle = (word.start + word.end) / 2
            let who = speaker(at: middle).map { label(for: $0) }
            if !lineWords.isEmpty {
                let gap = word.start - lineEnd
                let length = lineEnd - lineStart
                let endsSentence = lineWords.last.map { last in
                    last.hasSuffix(".") || last.hasSuffix("?") || last.hasSuffix("!") || last.hasSuffix("…")
                } ?? false
                let speakerChanged = who != nil && lineSpeaker != nil && who != lineSpeaker
                if speakerChanged || gap > 1.5 || (length > 18 && endsSentence) || length > 45 {
                    flush()
                }
            }
            if lineWords.isEmpty {
                lineStart = word.start
                lineSpeaker = who
            } else if lineSpeaker == nil {
                lineSpeaker = who
            }
            lineWords.append(word.text)
            lineEnd = word.end
        }
        flush()

        // A single voice: no need to label every line.
        if Set(result.compactMap(\.speaker)).count <= 1 {
            for index in result.indices { result[index].speaker = nil }
        }
        return result
    }
}
