import Foundation

/// Which NVIDIA models write the texts, best first. The free catalog changes often (Mistral Large
/// was withdrawn within days, and every summary failed), so the app is tied to no name: it takes the
/// best of those offered today, in the order AIGuide gives.
enum ModelPicker {
    /// The setting's value when the app chooses by itself.
    static let automatic = ""

    /// When the catalog cannot be read.
    static var known: [String] { AIGuide.current.models.known }

    /// The models of a catalog able to write, best first; in a family, the newest then the largest.
    static func candidates(in catalog: [String]) -> [String] {
        let guide = AIGuide.current.models
        let fit = catalog.filter { id in
            let name = id.lowercased()
            return !guide.unfit.contains { name.contains($0) }
        }
        var ranked: [String] = []
        for family in guide.families {
            let members = fit
                .filter { $0.range(of: family, options: [.regularExpression, .caseInsensitive]) != nil }
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            for id in members where !ranked.contains(id) { ranked.append(id) }
        }
        return ranked
    }

    /// The order in which models are tried: the one chosen in the settings, the one that answered
    /// last, then the best of the catalog; never one known to be gone.
    static func order(chosen: String, last: String?, catalog: [String], gone: Set<String>) -> [String] {
        var list = candidates(in: catalog.isEmpty ? known : catalog)
        if list.isEmpty { list = known }
        list.removeAll { gone.contains($0) }
        if let last, let index = list.firstIndex(of: last) {
            list.remove(at: index)
            list.insert(last, at: 0)
        }
        if !chosen.isEmpty, !gone.contains(chosen) {
            list.removeAll { $0 == chosen }
            list.insert(chosen, at: 0)
        }
        // Every known model gone: asked again rather than nothing.
        return list.isEmpty ? known : list
    }

    /// "nvidia/nemotron-3-ultra-550b-a55b" → "nemotron-3-ultra-550b-a55b"
    static func shortName(_ id: String) -> String {
        id.split(separator: "/").last.map(String.init) ?? id
    }
}
