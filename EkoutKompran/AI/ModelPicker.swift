import Foundation

/// Which NVIDIA models write the texts, best first. The free catalog changes often (Mistral Large
/// was withdrawn within days, and every summary failed), so the app is tied to no name: it takes the
/// best of those offered today.
enum ModelPicker {
    /// The setting's value when the app chooses by itself.
    static let automatic = ""

    /// Models that used to be the app's default and are gone: the choice is automatic again.
    static let retiredDefaults: Set<String> = ["mistralai/mistral-large-4-1t-a52b"]

    /// When the catalog cannot be read: free models of December 2026.
    static let known = [
        "nvidia/nemotron-3-ultra-550b-a55b",
        "nvidia/nemotron-3.5-super-vl-120b-a12b",
        "minimaxai/minimax-m3.1-flash",
        "nvidia/nemotron-3.5-lightning-30b-a3b",
    ]

    /// Families, best first: good French, long texts, free access.
    private static let families = [
        "nemotron-[0-9.]+-ultra", "mistral-(large|medium)", "nemotron-[0-9.]+-super", "minimax-m[0-9]",
        "step-[0-9]", "deepseek-v[0-9]", "kimi-k[0-9]", "qwen[0-9.]+-", "glm-[0-9]",
        "nemotron-[0-9.]+-(lightning|nano)", "inkling-[0-9]", "gpt-oss", "llama-[0-9.]+-", "gemma-[0-9]",
    ]

    /// Not made to write texts.
    private static let unfit = [
        "embed", "guard", "safety", "clip", "retriever", "detector", "pii", "calibration", "rerank", "reward",
        "parse", "starcoder", "cosmos", "translate", "code", "decision", "decider", "omni",
    ]

    /// The models of a catalog able to write, best first; in a family, the newest then the largest.
    static func candidates(in catalog: [String]) -> [String] {
        let fit = catalog.filter { id in
            let name = id.lowercased()
            return !unfit.contains { name.contains($0) }
        }
        var ranked: [String] = []
        for family in families {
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
