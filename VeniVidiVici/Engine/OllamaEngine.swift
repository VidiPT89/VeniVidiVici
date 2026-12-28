import Foundation

/// Runs an agent on a model served by Ollama on this Mac.
enum OllamaEngine {
    static func baseURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: trimmed)
    }

    /// Names of the installed models that can chat. Throws when Ollama is not running.
    static func installedModels(at address: String) async throws -> [String] {
        guard let url = baseURL(address)?.appendingPathComponent("api/tags") else {
            throw EngineError.ollamaUnreachable(address)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            return parseModels(data)
        } catch {
            throw EngineError.ollamaUnreachable(address)
        }
    }

    static func parseModels(_ data: Data) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = object["models"] as? [[String: Any]] else { return [] }
        return models
            .compactMap { $0["name"] as? String }
            .filter { !$0.contains("embed") }
            .sorted()
    }

    static func messages(for request: EngineRequest, excerpts: [BrainVault.Excerpt]) -> [[String: String]] {
        var system = PromptBuilder.systemPrompt(for: request.agent, config: request.config, canUseTools: false)
        if !excerpts.isEmpty {
            let notes = excerpts
                .map { "<note path=\"\($0.path)\">\n\($0.text)\n</note>" }
                .joined(separator: "\n")
            system += "\n\nPassages from the Second Brain that match the latest question:\n\(notes)"
        }
        var messages = [["role": "system", "content": system]]
        for message in request.history.suffix(16) where message.role != .error && !message.text.isEmpty {
            messages.append(["role": message.role == .user ? "user" : "assistant", "content": message.text])
        }
        messages.append(["role": "user", "content": request.userText])
        return messages
    }

    static func run(_ request: EngineRequest) -> AsyncThrowingStream<EngineEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    guard !request.agent.model.isEmpty else { throw EngineError.ollamaNoModel }
                    guard let url = baseURL(request.config.ollamaURL)?.appendingPathComponent("api/chat") else {
                        throw EngineError.ollamaUnreachable(request.config.ollamaURL)
                    }

                    var excerpts: [BrainVault.Excerpt] = []
                    if request.agent.brainAccess != .none, let vault = request.config.vaultPath {
                        continuation.yield(.tool(name: "Search", detail: ""))
                        excerpts = BrainVault.search(
                            query: request.userText,
                            vaultPath: vault,
                            folders: request.agent.folders
                        )
                        if !excerpts.isEmpty {
                            continuation.yield(.sources(excerpts.map(\.path)))
                        }
                    }

                    var urlRequest = URLRequest(url: url)
                    urlRequest.httpMethod = "POST"
                    urlRequest.timeoutInterval = 600
                    urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    urlRequest.httpBody = try JSONSerialization.data(withJSONObject: [
                        "model": request.agent.model,
                        "stream": true,
                        "messages": messages(for: request, excerpts: excerpts),
                        "options": ["num_ctx": 8192],
                    ] as [String: Any])

                    let bytes: URLSession.AsyncBytes
                    do {
                        (bytes, _) = try await URLSession.shared.bytes(for: urlRequest)
                    } catch {
                        throw EngineError.ollamaUnreachable(request.config.ollamaURL)
                    }
                    for try await line in bytes.lines {
                        switch parse(line: line) {
                        case .text(let text): continuation.yield(.text(text))
                        case .failure(let message): throw EngineError.failed(message)
                        case .nothing: break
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

    enum Chunk: Equatable {
        case text(String)
        case failure(String)
        case nothing
    }

    static func parse(line: String) -> Chunk {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .nothing }
        if let message = object["error"] as? String {
            return .failure(message)
        }
        if let message = object["message"] as? [String: Any],
           let text = message["content"] as? String, !text.isEmpty {
            return .text(text)
        }
        return .nothing
    }
}
