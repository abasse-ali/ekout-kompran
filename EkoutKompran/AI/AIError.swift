import Foundation

enum AIError: LocalizedError {
    case http(Int, String)
    case empty
    case badResponse
    case noModel

    var errorDescription: String? {
        switch self {
        case .http(401, _), .http(403, _):
            return "Clé API NVIDIA refusée. Vérifie-la dans Réglages."
        case .http(404, _), .http(410, _):
            return "Ce modèle n'est plus disponible sur NVIDIA. Choisis « Automatique » dans Réglages."
        case .http(429, _):
            return "Limite de requêtes NVIDIA atteinte. Réessaie dans une minute."
        case .http(500...599, _):
            return "NVIDIA est surchargé pour le moment. Réessaie dans quelques minutes."
        case .http(let code, let body):
            let detail = body.trimmingCharacters(in: .whitespacesAndNewlines)
            return "Erreur NVIDIA (\(code))\(detail.isEmpty ? "" : " : \(detail.prefix(300))")"
        case .empty:
            return "Le modèle n'a renvoyé aucun texte."
        case .badResponse:
            return "Réponse invalide du serveur."
        case .noModel:
            return "Aucun modèle gratuit de NVIDIA ne répond pour le moment. Réessaie plus tard."
        }
    }

    /// The request was too long for the model: switch to the part-by-part path.
    var isContextOverflow: Bool {
        guard case .http(let code, let body) = self, [400, 413, 422].contains(code) else { return false }
        let text = body.lowercased()
        return text.contains("context") || text.contains("too long") || text.contains("too many tokens")
            || (text.contains("maximum") && text.contains("token")) || text.contains("length")
    }

    var isMaxTokensProblem: Bool {
        guard case .http(let code, let body) = self, code == 400 || code == 422 else { return false }
        return body.lowercased().contains("max_tokens")
    }

    /// The request was refused for its form, not for its length: maybe for an option this model does not know.
    var mayBeTheOption: Bool {
        guard case .http(let code, _) = self, code == 400 || code == 422 else { return false }
        return !isContextOverflow && !isMaxTokensProblem
    }
}

// MARK: What to do after an error

extension AIError {
    /// What an error says about the model that gave it.
    enum Fate {
        /// It no longer exists for this account.
        case gone
        /// It cannot answer; another one may.
        case another
        /// NVIDIA is overloaded, or the connection was lost for a moment (the phone was locked, a tunnel…):
        /// the same model may answer soon.
        case busy
        /// No model would do better: the key, a text too long, no network.
        case hopeless
    }

    static func fate(of error: Error) -> Fate {
        if let error = error as? URLError {
            // Silent for minutes: some models of the catalog never answer.
            if error.code == .timedOut { return .another }
            let passing: [URLError.Code] = [
                .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .badServerResponse,
            ]
            return passing.contains(error.code) ? .busy : .hopeless
        }
        guard let error = error as? AIError else { return .hopeless }
        switch error {
        case .http(404, _), .http(410, _): return .gone
        case .http(408, _), .http(429, _), .http(500...599, _): return .busy
        case .http(403, _), .empty: return .another
        // "DEGRADED function cannot be invoked": out of service, for minutes or for weeks.
        case .http(400, _), .http(422, _): return error.isContextOverflow ? .hopeless : .another
        default: return .hopeless
        }
    }

    /// What is said when no model answered: the key if all refused it, a busy NVIDIA if that is the
    /// reason, otherwise that nobody answers.
    static func verdict(on failures: [Error]) -> Error {
        let refused = failures.filter {
            if case AIError.http(403, _) = $0 { return true }
            return false
        }
        if let first = refused.first, refused.count == failures.count { return first }
        return failures.last { fate(of: $0) == .busy } ?? AIError.noModel
    }
}
