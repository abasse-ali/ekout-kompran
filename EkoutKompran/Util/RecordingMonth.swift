import Foundation

/// The recordings of a month, to find them again by date.
struct RecordingMonth: Identifiable {
    /// "Décembre", or "Décembre 2025" for another year.
    let title: String
    private(set) var sessions: [RecordingSession]
    var id: String { title }

    private static let names = [
        "Janvier", "Février", "Mars", "Avril", "Mai", "Juin",
        "Juillet", "Août", "Septembre", "Octobre", "Novembre", "Décembre",
    ]

    /// Newest first, as the sessions are given.
    static func group(_ sessions: [RecordingSession], now: Date = Date(), calendar: Calendar = .current) -> [RecordingMonth] {
        let thisYear = calendar.component(.year, from: now)
        var months: [RecordingMonth] = []
        for session in sessions {
            let year = calendar.component(.year, from: session.createdAt)
            let name = names[min(max(calendar.component(.month, from: session.createdAt), 1), 12) - 1]
            let title = year == thisYear ? name : "\(name) \(year)"
            if let index = months.firstIndex(where: { $0.title == title }) {
                months[index].sessions.append(session)
            } else {
                months.append(RecordingMonth(title: title, sessions: [session]))
            }
        }
        return months
    }
}
