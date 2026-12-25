import Foundation
import Observation

/// Sends a request to a model that answers: waits and asks again when NVIDIA is busy, and goes on to
/// the next model when one was withdrawn or stays silent.
@MainActor
@Observable
final class ModelRouter {
    private let settings: AppSettings
    private static let day: TimeInterval = 86_400

    init(settings: AppSettings) {
        self.settings = settings
    }

    /// Runs `work` until a model answers. `patience`: the waits before asking a busy model again
    /// (seconds); `limit`: how many models may keep us waiting (a refusal takes no time: many models of
    /// the catalog are not open to every account). Returns the answer and the model that gave it.
    func run<Output>(
        patience: [Double] = [3, 8, 20],
        limit: Int = 5,
        report: @MainActor (String) -> Void = { _ in },
        _ work: @MainActor (NvidiaClient) async throws -> Output
    ) async throws -> (output: Output, model: String) {
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        var failures: [Error] = []
        var slow = 0
        for model in await models() {
            guard slow < limit else { break }
            let client = NvidiaClient(apiKey: key, model: model)
            let asked = Date()
            attempts: for attempt in 0...patience.count {
                do {
                    let output = try await work(client)
                    settings.modelAnswered(model)
                    return (output, model)
                } catch {
                    try Task.checkCancellation()
                    switch AIError.fate(of: error) {
                    case .hopeless:
                        throw error
                    case .gone:
                        settings.modelGone(model)
                        report("Modèle retiré par NVIDIA, essai avec un autre…")
                    case .another:
                        report("Essai avec un autre modèle…")
                    case .busy:
                        if attempt < patience.count {
                            let wait = patience[attempt]
                            report("NVIDIA est occupé, nouvel essai dans \(Int(wait)) s…")
                            try await Task.sleep(for: .seconds(wait))
                            continue attempts
                        }
                        report("NVIDIA est occupé, essai avec un autre modèle…")
                    }
                    failures.append(error)
                    break attempts
                }
            }
            if Date().timeIntervalSince(asked) > 5 { slow += 1 }
        }
        throw AIError.verdict(on: failures)
    }

    /// The model asked first if a request were sent now (shown in the settings).
    var next: String {
        ordered().first ?? ModelPicker.known[0]
    }

    // MARK: Choice

    private func models() async -> [String] {
        // The catalog changes without notice: read again once a day.
        if settings.cachedModels.isEmpty || Date().timeIntervalSince(settings.modelsReadAt) > ModelRouter.day {
            await refreshCatalog()
        }
        return ordered()
    }

    private func ordered() -> [String] {
        ModelPicker.order(
            chosen: settings.aiModel.trimmingCharacters(in: .whitespacesAndNewlines),
            last: settings.workingModel,
            catalog: settings.cachedModels,
            gone: settings.goneModels)
    }

    /// Reads the list of models again; what is known stays when NVIDIA cannot be reached.
    @discardableResult
    func refreshCatalog() async -> Error? {
        do {
            let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let list = try await NvidiaClient.listModels(apiKey: key)
            if !list.isEmpty {
                settings.cachedModels = list
                settings.modelsReadAt = Date()
            }
            return nil
        } catch {
            return error
        }
    }
}
