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
    /// (seconds); `limit`: how many models are tried. Returns the answer and the model that gave it.
    func run<Output>(
        patience: [Double] = [3, 8, 20],
        limit: Int = 5,
        report: @MainActor (String) -> Void = { _ in },
        _ work: @MainActor (NvidiaClient) async throws -> Output
    ) async throws -> (output: Output, model: String) {
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        var lastError: Error = AIError.noModel
        for model in await models().prefix(limit) {
            let client = NvidiaClient(apiKey: key, model: model)
            for attempt in 0...patience.count {
                do {
                    let output = try await work(client)
                    settings.modelAnswered(model)
                    return (output, model)
                } catch {
                    try Task.checkCancellation()
                    lastError = error
                    if ModelRouter.isGone(error) {
                        settings.modelGone(model)
                        report("Modèle retiré par NVIDIA, essai avec un autre…")
                        break
                    }
                    if ModelRouter.isRefusedHere(error) {
                        report("Essai avec un autre modèle…")
                        break
                    }
                    guard ModelRouter.isTemporary(error) else { throw error }
                    guard attempt < patience.count else {
                        report("NVIDIA est occupé, essai avec un autre modèle…")
                        break
                    }
                    let wait = patience[attempt]
                    report("NVIDIA est occupé, nouvel essai dans \(Int(wait)) s…")
                    try await Task.sleep(for: .seconds(wait))
                }
            }
        }
        throw lastError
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

    // MARK: Errors

    /// The model no longer exists for this account.
    static func isGone(_ error: Error) -> Bool {
        guard case AIError.http(let code, _) = error else { return false }
        return code == 404 || code == 410
    }

    /// Another model may answer: not open to this account, or it wrote nothing.
    static func isRefusedHere(_ error: Error) -> Bool {
        switch error {
        case AIError.http(403, _), AIError.empty: return true
        default: return false
        }
    }

    /// NVIDIA is overloaded, or the connection was lost for a moment (the phone was locked, a tunnel…).
    static func isTemporary(_ error: Error) -> Bool {
        if case AIError.http(let code, _) = error {
            return code == 408 || code == 429 || (500...599).contains(code)
        }
        guard let error = error as? URLError else { return false }
        return [.timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .badServerResponse]
            .contains(error.code)
    }
}
