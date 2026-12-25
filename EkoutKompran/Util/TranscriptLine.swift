import Foundation

/// A passage as the page shows it: like in a conversation, the speaker is named when it changes.
struct TranscriptLine: Identifiable, Equatable {
    let segment: TranscriptSegment
    /// Nil when the voices are not told apart, or when there is only one.
    let speaker: String?
    let startsTurn: Bool
    var id: UUID { segment.id }

    /// `query`: only the passages with these words; they are no longer in a row, each names its speaker.
    static func build(_ segments: [TranscriptSegment], of session: RecordingSession, query: String = "") -> [TranscriptLine] {
        let searching = !SessionSearch.words(query).isEmpty
        let shown = searching ? SessionSearch.filter(segments, for: query) : segments
        let severalVoices = Set(segments.compactMap(\.speaker)).count > 1
        var last: String?
        return shown.enumerated().map { index, segment in
            defer { last = segment.speaker }
            return TranscriptLine(
                segment: segment,
                speaker: severalVoices ? session.speakerLabel(segment.speaker) : nil,
                startsTurn: index == 0 || searching || segment.speaker != last)
        }
    }

    /// The passage heard at a moment of the recording.
    static func heard(at time: Double, in lines: [TranscriptLine]) -> UUID? {
        lines.last { $0.segment.start <= time }?.id
    }
}
