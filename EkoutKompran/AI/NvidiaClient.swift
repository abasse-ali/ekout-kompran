import Foundation

enum AIStreamEvent: Sendable {
    case content(String)
    case reasoning
}

enum AIError: LocalizedError {
    case http(Int, String)
    case empty
    case badResponse

    var errorDescription: String? {
        switch self {
        case .http(401, _), .http(403, _):
            return "Clé API NVIDIA refusée. Vérifie-la dans Réglages."
        case .http(404, _):
            return "Ce modèle n'est pas disponible sur NVIDIA. Choisis-en un autre dans Réglages."
        case .http(429, _):
            return "Limite de requêtes NVIDIA atteinte. Réessaie dans une minute."
        case .http(let code, let body):
            let detail = body.trimmingCharacters(in: .whitespacesAndNewlines)
            return "Erreur NVIDIA (\(code))\(detail.isEmpty ? "" : " : \(detail.prefix(300))")"
        case .empty:
            return "Le modèle n'a renvoyé aucun texte."
        case .badResponse:
            return "Réponse invalide du serveur."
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
}

/// NVIDIA API catalog (build.nvidia.com), OpenAI-compatible chat completions, streamed.
struct NvidiaClient: Sendable {
    static let baseURL = URL(string: "https://integrate.api.nvidia.com/v1")!

    let apiKey: String
    let model: String

    private struct Body: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        let model: String
        let messages: [Message]
        let temperature: Double
        let max_tokens: Int
        let stream: Bool
    }

    private struct Chunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable {
                let content: String?
                let reasoning_content: String?
                let reasoning: String?
            }
            let delta: Delta?
        }
        let choices: [Choice]?
    }

    func stream(messages: [AIChatMessage], maxTokens: Int, temperature: Double = 0.3) -> AsyncThrowingStream<AIStreamEvent, Error> {
        let apiKey = self.apiKey
        let model = self.model
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: NvidiaClient.baseURL.appending(path: "chat/completions"))
                    request.httpMethod = "POST"
                    request.timeoutInterval = 300
                    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    let body = Body(
                        model: model,
                        messages: messages.map { Body.Message(role: $0.role, content: $0.content) },
                        temperature: temperature,
                        max_tokens: maxTokens,
                        stream: true)
                    request.httpBody = try JSONEncoder().encode(body)

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
                    guard http.statusCode == 200 else {
                        var text = ""
                        for try await line in bytes.lines {
                            text += line + "\n"
                            if text.count > 4000 { break }
                        }
                        throw AIError.http(http.statusCode, NvidiaClient.errorMessage(from: text))
                    }

                    let decoder = JSONDecoder()
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard let data = payload.data(using: .utf8),
                              let chunk = try? decoder.decode(Chunk.self, from: data),
                              let delta = chunk.choices?.first?.delta
                        else { continue }
                        if let piece = delta.content, !piece.isEmpty {
                            continuation.yield(.content(piece))
                        } else if (delta.reasoning_content ?? delta.reasoning)?.isEmpty == false {
                            continuation.yield(.reasoning)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func errorMessage(from body: String) -> String {
        struct Envelope: Decodable {
            struct Inner: Decodable { let message: String? }
            let detail: String?
            let message: String?
            let error: Inner?
            let title: String?
        }
        if let data = body.data(using: .utf8), let envelope = try? JSONDecoder().decode(Envelope.self, from: data) {
            if let message = envelope.error?.message ?? envelope.detail ?? envelope.message ?? envelope.title {
                return message
            }
        }
        return body
    }

    /// Model identifiers offered by the API, without embeddings, guards and other non-chat models.
    static func listModels(apiKey: String) async throws -> [String] {
        var request = URLRequest(url: baseURL.appending(path: "models"))
        request.timeoutInterval = 30
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw AIError.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }
        struct List: Decodable {
            struct Model: Decodable { let id: String }
            let data: [Model]
        }
        let excluded = ["embed", "guard", "safety", "clip", "retriever", "detector", "pii", "calibration",
                        "rerank", "reward", "parse", "starcoder", "cosmos", "translate", "content-safety"]
        return try JSONDecoder().decode(List.self, from: data).data
            .map(\.id)
            .filter { id in !excluded.contains { id.lowercased().contains($0) } }
            .sorted()
    }
}
