import Foundation
import Observation
import Security

enum PreciseModelChoice: String, CaseIterable, Identifiable, Sendable {
    case ultra
    case redux

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ultra: return "Parakeet Ultra — le plus précis (~630 Mo)"
        case .redux: return "Parakeet Redux — léger (~220 Mo)"
        }
    }

    var shortName: String {
        switch self {
        case .ultra: return "Parakeet Ultra"
        case .redux: return "Parakeet Redux"
        }
    }
}

struct LiveLanguage: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let short: String

    static let all: [LiveLanguage] = [
        LiveLanguage(id: "fr-FR", label: "Français", short: "FR"),
        LiveLanguage(id: "en-US", label: "English (US)", short: "EN"),
        LiveLanguage(id: "en-GB", label: "English (UK)", short: "EN-GB"),
    ]

    static func named(_ id: String) -> LiveLanguage {
        all.first { $0.id == id } ?? LiveLanguage(id: id, label: id, short: id)
    }
}

@MainActor
@Observable
final class AppSettings {
    private let defaults = UserDefaults.standard

    var apiKey: String {
        didSet { Keychain.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), account: "nvidia-api-key") }
    }
    /// The model chosen by the user; empty: the app takes the best one offered (see ModelPicker).
    var aiModel: String { didSet { defaults.set(aiModel, forKey: "aiModel") } }
    var cachedModels: [String] { didSet { defaults.set(cachedModels, forKey: "cachedModels") } }
    /// When the list of models was read.
    var modelsReadAt: Date { didSet { defaults.set(modelsReadAt, forKey: "modelsReadAt") } }
    /// Writes a summary by itself once the precise transcription is done.
    var autoSummary: Bool { didSet { defaults.set(autoSummary, forKey: "autoSummary") } }
    var liveLocaleID: String { didSet { defaults.set(liveLocaleID, forKey: "liveLocaleID") } }
    var keepScreenOn: Bool { didSet { defaults.set(keepScreenOn, forKey: "keepScreenOn") } }
    var textScale: Double { didSet { defaults.set(textScale, forKey: "textScale") } }
    var preciseModel: PreciseModelChoice { didSet { defaults.set(preciseModel.rawValue, forKey: "preciseModel") } }
    var autoPrecise: Bool { didSet { defaults.set(autoPrecise, forKey: "autoPrecise") } }
    var diarization: Bool { didSet { defaults.set(diarization, forKey: "diarization") } }
    var compressAudio: Bool { didSet { defaults.set(compressAudio, forKey: "compressAudio") } }
    var preciseModelsReady: Bool { didSet { defaults.set(preciseModelsReady, forKey: "preciseModelsReady") } }
    var autoTitle: Bool { didSet { defaults.set(autoTitle, forKey: "autoTitle") } }

    init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "aiModel": ModelPicker.automatic,
            "liveLocaleID": "fr-FR",
            "keepScreenOn": true,
            "textScale": 1.0,
            "preciseModel": PreciseModelChoice.ultra.rawValue,
            "autoPrecise": true,
            "diarization": true,
            "compressAudio": true,
            "preciseModelsReady": false,
            "autoTitle": true,
            "autoSummary": false,
        ])
        apiKey = Keychain.get(account: "nvidia-api-key") ?? ""
        let model = d.string(forKey: "aiModel") ?? ModelPicker.automatic
        aiModel = AIGuide.current.models.retired.contains(model) ? ModelPicker.automatic : model
        cachedModels = d.stringArray(forKey: "cachedModels") ?? []
        modelsReadAt = d.object(forKey: "modelsReadAt") as? Date ?? .distantPast
        autoSummary = d.bool(forKey: "autoSummary")
        liveLocaleID = d.string(forKey: "liveLocaleID") ?? "fr-FR"
        keepScreenOn = d.bool(forKey: "keepScreenOn")
        textScale = d.double(forKey: "textScale")
        preciseModel = PreciseModelChoice(rawValue: d.string(forKey: "preciseModel") ?? "") ?? .ultra
        autoPrecise = d.bool(forKey: "autoPrecise")
        diarization = d.bool(forKey: "diarization")
        compressAudio = d.bool(forKey: "compressAudio")
        preciseModelsReady = d.bool(forKey: "preciseModelsReady")
        autoTitle = d.bool(forKey: "autoTitle")
    }

    var hasAPIKey: Bool { !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // MARK: Models that answer, models that are gone

    /// The model that answered last, asked first for a day (then the best one gets its chance again).
    var workingModel: String? {
        guard let model = defaults.string(forKey: "workingModel"),
              let since = defaults.object(forKey: "workingModelSince") as? Date,
              Date().timeIntervalSince(since) < 86_400
        else { return nil }
        return model
    }

    /// Models NVIDIA answered "not found" for, left aside for three days.
    var goneModels: Set<String> {
        let seen = defaults.dictionary(forKey: "goneModels") as? [String: Date] ?? [:]
        return Set(seen.filter { Date().timeIntervalSince($0.value) < 3 * 86_400 }.keys)
    }

    func modelAnswered(_ model: String) {
        guard workingModel != model else { return }
        defaults.set(model, forKey: "workingModel")
        defaults.set(Date(), forKey: "workingModelSince")
    }

    func modelGone(_ model: String) {
        var seen = defaults.dictionary(forKey: "goneModels") as? [String: Date] ?? [:]
        seen[model] = Date()
        defaults.set(seen, forKey: "goneModels")
    }
}

/// The API key lives in the iOS Keychain, never in plain files.
enum Keychain {
    private static let service = "ekoutkompran"

    static func set(_ value: String, account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
