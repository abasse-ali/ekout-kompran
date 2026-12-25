import Foundation
import Observation

/// Gives each recording a title that says what it is about (NVIDIA model when a key is set,
/// keywords otherwise). A title the user typed is never replaced.
@MainActor
@Observable
final class AutoTitler {
    private(set) var working: Set<UUID> = []

    private let store: SessionStore
    private let settings: AppSettings
    private let router: ModelRouter
    @ObservationIgnored private var again: Set<UUID> = []

    init(store: SessionStore, settings: AppSettings, router: ModelRouter) {
        self.store = store
        self.settings = settings
        self.router = router
    }

    /// Asks for a (new) title from the current transcript.
    func refresh(_ id: UUID, force: Bool = false) {
        guard settings.autoTitle || force else { return }
        if working.contains(id) {
            again.insert(id)
            return
        }
        working.insert(id)
        Task { [weak self] in
            await self?.run(id)
        }
    }

    private func run(_ id: UUID) async {
        repeat {
            again.remove(id)
            guard let session = store.session(id), !session.titleIsCustom else { break }
            let text = AutoTitler.sample(session)
            guard text.split(separator: " ").count >= 8 else { break }
            var title: String?
            if settings.hasAPIKey {
                // Not waited for long: the keywords do otherwise.
                let answer = try? await router.run(patience: [3], limit: 3) { client in
                    try await AutoTitler.askModel(text: text, client: client)
                }
                title = answer?.output
            }
            if title == nil {
                title = AutoTitler.keywordTitle(text)
            }
            if let title, store.session(id)?.titleIsCustom == false {
                store.update(id) { $0.title = title }
            }
        } while again.contains(id)
        working.remove(id)
    }

    // MARK: Text

    /// Beginning, middle and end of the transcript (enough to tell the subject, cheap to send).
    nonisolated static func sample(_ session: RecordingSession) -> String {
        let full = session.bestSegments.map(\.text).joined(separator: " ")
        let characters = Array(full)
        guard characters.count > 6_000 else { return full }
        let start = String(characters[0..<3_500])
        let middleStart = characters.count / 2 - 750
        let middle = String(characters[middleStart..<(middleStart + 1_500)])
        let end = String(characters[(characters.count - 1_500)...])
        return "\(start) […] \(middle) […] \(end)"
    }

    nonisolated static func askModel(text: String, client: NvidiaClient) async throws -> String? {
        let messages = [
            AIChatMessage(role: "system", content: "Tu donnes des titres courts et précis à des enregistrements (cours, réunions, entretiens)."),
            AIChatMessage(role: "user", content: """
            Donne un titre de 3 à 8 mots qui dit précisément de quoi parle cet enregistrement (le sujet, pas « Cours » ou « Réunion » seuls). \
            En français, sans guillemets ni point final. Réponds uniquement par le titre.

            TRANSCRIPTION :
            \(text)
            """),
        ]
        var raw = ""
        for try await event in client.stream(messages: messages, maxTokens: 1024, temperature: 0.2) {
            if case .content(let piece) = event { raw += piece }
        }
        return tidy(AIText.clean(raw))
    }

    nonisolated static func tidy(_ answer: String) -> String? {
        var line = answer
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        for prefix in ["**titre :**", "**titre:**", "titre :", "titre:", "title:"] where line.lowercased().hasPrefix(prefix) {
            line = String(line.dropFirst(prefix.count))
        }
        line = line.trimmingCharacters(in: CharacterSet(charactersIn: " \"'«»“”*#.`_"))
        guard !line.isEmpty else { return nil }
        if line.count > 80 {
            line = String(line.prefix(78)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return line
    }

    /// Without AI: the three words that come back most often (common words left out).
    nonisolated static func keywordTitle(_ text: String) -> String? {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for piece in text.lowercased().split(whereSeparator: { !$0.isLetter }) {
            let word = String(piece)
            guard word.count >= 4, !stopWords.contains(word) else { continue }
            if counts[word] == nil { order.append(word) }
            counts[word, default: 0] += 1
        }
        let best = order
            .enumerated()
            .sorted { lhs, rhs in
                let a = counts[lhs.element] ?? 0
                let b = counts[rhs.element] ?? 0
                return a != b ? a > b : lhs.offset < rhs.offset
            }
            .prefix(3)
            .map { $0.element }
        guard let first = best.first, (counts[first] ?? 0) >= 2 else { return nil }
        return best.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " · ")
    }

    private nonisolated static let stopWords: Set<String> = [
        "alors", "aussi", "autre", "autres", "avant", "avec", "avoir", "avait", "bien", "beaucoup", "cela", "celle",
        "celui", "cette", "ceux", "chez", "chose", "choses", "comme", "comment", "dans", "depuis", "deux", "donc",
        "dont", "elle", "elles", "encore", "enfin", "ensuite", "entre", "était", "étaient", "être", "fait", "faire",
        "faut", "fois", "juste", "leur", "leurs", "mais", "même", "mêmes", "moins", "notre", "nous", "parce", "par",
        "peut", "peux", "plus", "pour", "pourquoi", "quand", "quel", "quelle", "quelque", "quoi", "rien", "sans",
        "sont", "sous", "suis", "tout", "toute", "tous", "toutes", "très", "trop", "voilà", "voila", "votre", "vous",
        "ouais", "euh", "bah", "voir", "dire", "dit", "faites", "allez", "va", "vont", "ici", "merci", "oui", "non",
        "puis", "ainsi", "après", "chaque", "jamais", "toujours", "souvent", "vraiment", "effectivement", "aujourd",
        "about", "after", "also", "because", "been", "could", "does", "from", "going", "have", "here", "into", "just",
        "know", "like", "more", "okay", "really", "should", "some", "than", "that", "their", "them", "then", "there",
        "these", "they", "thing", "things", "think", "this", "those", "very", "want", "were", "what", "when", "where",
        "which", "will", "with", "would", "yeah", "your",
    ]
}
