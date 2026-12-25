import Foundation

extension AIGuide {
    private static let page = URL(string: ProcessInfo.processInfo.environment["LAB_NVIDIA"].map { $0 + "/guide.json" } ?? "https://raw.githubusercontent.com/abasse-ali/ekout-kompran/main/EkoutKompran/AI/guide.json")!

    /// Reads the guide on the project's page, twice a day at most.
    static func refresh() async {
        let defaults = UserDefaults.standard
        let last = defaults.object(forKey: "guideReadAt") as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 43_200 else { return }
        var request = URLRequest(url: page)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return }
        keep(data)
        defaults.set(Date(), forKey: "guideReadAt")
    }
}
