import Foundation

enum AIStreamEvent: Sendable {
    case content(String)
    case reasoning
    /// The model stopped at its longest answer: the text is cut.
    case truncated
}

/// Models that refuse the option turning their reasoning off: not sent to them again.
private final class RefusedOption: @unchecked Sendable {
    static let shared = RefusedOption()
    private let lock = NSLock()
    private var models: Set<String> = []

    func contains(_ model: String) -> Bool { lock.withLock { models.contains(model) } }
    func insert(_ model: String) { lock.withLock { _ = models.insert(model) } }
}

/// NVIDIA API catalog (build.nvidia.com), OpenAI-compatible chat completions, streamed.
struct NvidiaClient: Sendable {
    static let baseURL = URL(string: ProcessInfo.processInfo.environment["LAB_NVIDIA"] ?? "https://integrate.api.nvidia.com/v1")!

    let apiKey: String
    let model: String

    private struct Body: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        /// Turns the reasoning off: pages of it came before every answer, slow and unused.
        struct Template: Encodable {
            var enable_thinking = false
            var thinking = false
        }
        let model: String
        let messages: [Message]
        let temperature: Double
        let max_tokens: Int
        let stream: Bool
        let chat_template_kwargs: Template?
    }

    private struct Chunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable {
                let content: String?
                let reasoning_content: String?
                let reasoning: String?
            }
            let delta: Delta?
            let finish_reason: String?
        }
        let choices: [Choice]?
    }

    func stream(messages: [AIChatMessage], maxTokens: Int, temperature: Double = 0.3) -> AsyncThrowingStream<AIStreamEvent, Error> {
        let apiKey = self.apiKey
        let model = self.model
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    func send(reasoningOff: Bool) async throws -> URLSession.AsyncBytes {
                        var request = URLRequest(url: NvidiaClient.baseURL.appending(path: "chat/completions"))
                        request.httpMethod = "POST"
                        // Without a word for two minutes: another model is asked.
                        request.timeoutInterval = 120
                        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                        let body = Body(
                            model: model,
                            messages: messages.map { Body.Message(role: $0.role, content: $0.content) },
                            temperature: temperature,
                            max_tokens: maxTokens,
                            stream: true,
                            chat_template_kwargs: reasoningOff ? Body.Template() : nil)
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
                        return bytes
                    }

                    let bytes: URLSession.AsyncBytes
                    let known = RefusedOption.shared.contains(model)
                    do {
                        bytes = try await send(reasoningOff: !known)
                    } catch let error as AIError where !known && error.mayBeTheOption {
                        // Asked again without the option, and remembered once that works.
                        bytes = try await send(reasoningOff: false)
                        RefusedOption.shared.insert(model)
                    }

                    let decoder = JSONDecoder()
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard let data = payload.data(using: .utf8),
                              let chunk = try? decoder.decode(Chunk.self, from: data),
                              let choice = chunk.choices?.first
                        else { continue }
                        if choice.finish_reason == "length" { continuation.yield(.truncated) }
                        guard let delta = choice.delta else { continue }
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
        request.timeoutInterval = 15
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
