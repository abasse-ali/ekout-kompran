import Foundation
import Observation

/// Tells when a newer version of the app is out. WebTrad brings its own updates by itself; the rest of
/// the app is native code, which iOS only accepts signed: it is installed from the PC.
@MainActor
@Observable
final class UpdateWatch {
    struct Release: Codable, Equatable {
        var number: Int
        /// What it brings, in one line.
        var news: String
    }

    /// A version newer than this one.
    private(set) var available: Release?

    static let page = URL(string: "https://github.com/abasse-ali/ekout-kompran/releases/latest")!
    private static let latest = URL(string: "https://api.github.com/repos/abasse-ali/ekout-kompran/releases/latest")!

    static var current: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    static var name: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return "Version \(version) (\(current))"
    }

    /// Looks twice a day at most; what was found is remembered.
    func look() async {
        let defaults = UserDefaults.standard
        let found = defaults.data(forKey: "latestRelease").flatMap { try? JSONDecoder().decode(Release.self, from: $0) }
        show(found)
        let last = defaults.object(forKey: "latestReleaseReadAt") as? Date ?? .distantPast
        guard Self.current > 0, Date().timeIntervalSince(last) > 43_200 else { return }

        var request = URLRequest(url: Self.latest)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let release = Self.release(in: data)
        else { return }
        defaults.set(try? JSONEncoder().encode(release), forKey: "latestRelease")
        defaults.set(Date(), forKey: "latestReleaseReadAt")
        show(release)
    }

    private func show(_ release: Release?) {
        available = release.flatMap { $0.number > Self.current ? $0 : nil }
    }

    /// The number is in the tag ("v57" → 57), the news on the first line of the notes.
    nonisolated static func release(in data: Data) -> Release? {
        struct Answer: Decodable {
            let tag_name: String
            let body: String?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              let number = Int(answer.tag_name.drop { !$0.isNumber })
        else { return nil }
        let line = (answer.body ?? "").split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        // Without the number of the change on GitHub: "… (#12)".
        let news = line.replacingOccurrences(of: #"\s*\(#\d+\)$"#, with: "", options: .regularExpression)
        return Release(number: number, news: news)
    }
}
