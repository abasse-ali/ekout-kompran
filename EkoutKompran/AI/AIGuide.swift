import Foundation

/// What the AI is told and which models it prefers: the part of the app that changes without a new
/// installation. `guide.json` is packed in the app and read again from the project's page (see
/// `refresh`): a change made to that one file reaches the phones by itself. Older versions of the app
/// read the same file: a field may be added to it, never taken away.
struct AIGuide: Codable, Equatable, Sendable {
    struct Models: Codable, Equatable, Sendable {
        /// Families of models, best first (regular expressions): good French, long texts, free access.
        var families: [String]
        /// Found in the names of models that are not made to write texts.
        var unfit: [String]
        /// The ones asked when NVIDIA's catalog cannot be read.
        var known: [String]
        /// They used to be the app's default and are gone: the choice is automatic again.
        var retired: [String]
    }

    /// A request ready to send about a recording.
    struct Idea: Codable, Equatable, Identifiable, Sendable {
        var title: String
        /// Name of an SF Symbol.
        var icon: String
        var question: String
        var id: String { title }
    }

    var models: Models
    /// Said before every request.
    var base: String
    var summary: String
    var report: String
    var studySheet: String
    /// Notes on a part of a long transcript; `{partie}` stands for "2/5".
    var notes: String
    /// Free questions.
    var chat: String
    var title: String
    var ideas: [Idea]

    /// Nil when the file cannot be used: the app keeps the guide it has.
    static func read(_ data: Data) -> AIGuide? {
        guard data.count < 200_000, let guide = try? JSONDecoder().decode(AIGuide.self, from: data) else { return nil }
        let texts = [guide.base, guide.summary, guide.report, guide.studySheet, guide.notes, guide.chat, guide.title]
        let usable = texts.allSatisfy { $0.count > 30 }
            && guide.notes.contains("{partie}")
            && !guide.models.known.isEmpty && !guide.models.families.isEmpty
            && guide.models.families.allSatisfy { (try? NSRegularExpression(pattern: $0)) != nil }
            && guide.ideas.allSatisfy { !$0.title.isEmpty && !$0.question.isEmpty }
            && Set(guide.ideas.map(\.title)).count == guide.ideas.count
        return usable ? guide : nil
    }

    // MARK: The guide in use

    private static let lock = NSLock()
    private static var held: AIGuide?

    static var current: AIGuide {
        get {
            lock.withLock {
                if let held { return held }
                let guide = kept() ?? builtIn()
                held = guide
                return guide
            }
        }
        set { lock.withLock { held = newValue } }
    }

    private static func builtIn() -> AIGuide {
        guard let url = Bundle.main.url(forResource: "guide", withExtension: "json"),
              let data = try? Data(contentsOf: url), let guide = read(data)
        else { fatalError("guide.json is checked and packed by the build") }
        return guide
    }

    /// The last one read from the project's page. A newly installed version starts from its own again.
    private static func kept() -> AIGuide? {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: "guideBuild") == build else { return nil }
        return defaults.data(forKey: "guide").flatMap(read)
    }

    static func keep(_ data: Data) {
        guard let guide = read(data) else { return }
        UserDefaults.standard.set(data, forKey: "guide")
        UserDefaults.standard.set(build, forKey: "guideBuild")
        current = guide
    }

    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "" }
}
