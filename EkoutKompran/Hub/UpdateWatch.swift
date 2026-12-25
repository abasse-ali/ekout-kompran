import Foundation
import Observation

/// Tells when a newer version of the app is out. WebTrad brings its own updates by itself; the rest of
/// the app is native code, which iOS only accepts signed: it is installed from the PC.
@MainActor
@Observable
final class UpdateWatch {
    /// The number of a version newer than this one.
    private(set) var available: Int?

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
        let found = defaults.integer(forKey: "latestVersion")
        available = found > Self.current ? found : nil
        let last = defaults.object(forKey: "latestVersionReadAt") as? Date ?? .distantPast
        guard Self.current > 0, Date().timeIntervalSince(last) > 43_200 else { return }

        var request = URLRequest(url: Self.latest)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let number = Self.number(in: data)
        else { return }
        defaults.set(number, forKey: "latestVersion")
        defaults.set(Date(), forKey: "latestVersionReadAt")
        available = number > Self.current ? number : nil
    }

    /// The number in the release's tag ("v57" → 57).
    nonisolated static func number(in data: Data) -> Int? {
        struct Release: Decodable { let tag_name: String }
        guard let release = try? JSONDecoder().decode(Release.self, from: data) else { return nil }
        return Int(release.tag_name.drop { !$0.isNumber })
    }
}
