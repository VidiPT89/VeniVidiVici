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
        modelNames(data).filter { !isEmbedding($0) }
    }

    /// The first installed model that turns text into vectors, when there is one.
    static func parseEmbeddingModel(_ data: Data) -> String? {
        modelNames(data).first(where: isEmbedding)
    }

    /// Models that turn text into vectors and cannot hold a conversation.
    static func isEmbedding(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return ["embed", "bge-", "minilm", "e5-"].contains { lowered.contains($0) }
    }

    private static func modelNames(_ data: Data) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = object["models"] as? [[String: Any]] else { return [] }
        return models.compactMap { $0["name"] as? String }.sorted()
    }

    static func embeddingModel(at address: String) async -> String? {
        guard let url = baseURL(address)?.appendingPathComponent("api/tags") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return parseEmbeddingModel(data)
    }

    /// One vector per text. Nil when the model could not be reached or answered something else.
    static func embed(_ texts: [String], model: String, at address: String) async -> [[Double]]? {
        guard let url = baseURL(address)?.appendingPathComponent("api/embed"),
              let body = try? JSONSerialization.data(withJSONObject: ["model": model, "input": texts] as [String: Any])
        else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return parseEmbeddings(data, expected: texts.count)
    }

    static func parseEmbeddings(_ data: Data, expected: Int) -> [[Double]]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let vectors = object["embeddings"] as? [[Double]],
              vectors.count == expected else { return nil }
        return vectors
    }

    /// Passages for the question: by meaning across the whole vault when an embedding model is installed,
    /// by shared words otherwise. `progress` says how far the first reading of the vault has gone.
    static func excerpts(
        for request: EngineRequest,
        vaultPath: String,
        indexFolder: URL = AgentStore.supportFolder.appendingPathComponent("index", isDirectory: true),
        progress: @escaping @Sendable (_ done: Int, _ total: Int) -> Void = { _, _ in }
    ) async -> [BrainVault.Excerpt] {
        let address = request.config.ollamaURL
        let question = request.question ?? request.userText
        if let model = await embeddingModel(at: address),
           let found = await excerptsByMeaning(
               question: question,
               vaultPath: vaultPath,
               folders: request.agent.folders,
               key: vaultPath + "\n" + model,
               indexFolder: indexFolder,
               embed: { await embed($0, model: model, at: address) },
               progress: progress
           ) {
            return found
        }
        return await excerptsByWords(for: request, vaultPath: vaultPath)
    }

    /// The notes closest in meaning to the question, out of every note the agent may read.
    /// Nil when the vault is too large, or its notes are not all known yet: reading them goes on
    /// in the background, and until it ends the answer comes from shared words.
    static func excerptsByMeaning(
        question: String,
        vaultPath: String,
        folders: [String],
        key: String,
        indexFolder: URL,
        patience: Duration = .seconds(25),
        embed: @escaping BrainIndex.Embed,
        progress: @escaping @Sendable (_ done: Int, _ total: Int) -> Void = { _, _ in }
    ) async -> [BrainVault.Excerpt]? {
        let terms = BrainVault.keywords(in: question)
        // A greeting or a word of thanks asks nothing of the notes.
        guard !terms.isEmpty else { return [] }
        let notes = BrainVault.notes(vaultPath: vaultPath, folders: folders)
        guard !notes.isEmpty, notes.count <= BrainIndex.maximumNotes,
              let vectors = await BrainIndex.shared.vectors(
                  for: notes, folders: folders, key: key, folder: indexFolder, patience: patience, embed: embed, progress: progress
              ),
              let asked = await embed([String(question.prefix(2000))])?.first else { return nil }
        let ranked = BrainIndex.rank(
            question: asked.map { Float($0) },
            vectors: vectors,
            wordScores: BrainVault.wordScores(query: question, vaultPath: vaultPath, folders: folders),
            limit: 5
        )
        let places = Dictionary(notes.map { ($0.path, $0.url) }, uniquingKeysWith: { first, _ in first })
        return ranked.compactMap { pick in
            guard let url = places[pick.path], let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return BrainVault.Excerpt(path: pick.path, text: BrainIndex.passage(from: text, part: pick.part, terms: terms))
        }
    }

    /// The notes that share words with the question, ordered by meaning when an embedding model answers.
    static func excerptsByWords(for request: EngineRequest, vaultPath: String) async -> [BrainVault.Excerpt] {
        let address = request.config.ollamaURL
        let question = request.question ?? request.userText
        let candidates = BrainVault.candidates(
            query: question,
            vaultPath: vaultPath,
            folders: request.agent.folders,
            limit: 24
        )
        guard candidates.count > 5,
              let model = await embeddingModel(at: address),
              let vectors = await embed(
                  [String(question.prefix(2000))] + candidates.map { String($0.excerpt.text.prefix(1500)) },
                  model: model,
                  at: address
              )
        else {
            return Array(candidates.prefix(5).map(\.excerpt))
        }
        return BrainVault.rerank(candidates, vectors: vectors, limit: 5)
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
            // Files attached to earlier messages are not sent again: a local model has little room.
            var content = message.text
            if let files = message.attachments, !files.isEmpty {
                content += "\n[attached earlier: \(files.joined(separator: ", "))]"
            }
            messages.append(["role": message.role == .user ? "user" : "assistant", "content": content])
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
                        excerpts = await OllamaEngine.excerpts(for: request, vaultPath: vault) { done, total in
                            // Only the first time, or after many notes changed, is there something to wait for.
                            if total > BrainIndex.notesPerBatch { continuation.yield(.tool(name: "Index", detail: "\(done)/\(total)")) }
                        }
                        try Task.checkCancellation()
                        continuation.yield(.tool(name: "Search", detail: ""))
                        if !excerpts.isEmpty {
                            continuation.yield(.sources(excerpts.map(\.path)))
                        }
                    }

                    if !request.images.isEmpty,
                       await canSeePictures(model: request.agent.model, at: request.config.ollamaURL) == false {
                        throw EngineError.cannotSeePictures(request.agent.model)
                    }

                    var urlRequest = URLRequest(url: url)
                    urlRequest.httpMethod = "POST"
                    urlRequest.timeoutInterval = 600
                    urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    let conversation = messages(for: request, excerpts: excerpts)
                    urlRequest.httpBody = try JSONSerialization.data(withJSONObject: [
                        "model": request.agent.model,
                        "stream": true,
                        "messages": body(conversation, images: request.images),
                        "options": ["num_ctx": contextSize(for: conversation)],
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

    /// The messages as Ollama takes them, with the pictures on the latest one.
    static func body(_ messages: [[String: String]], images: [Data]) -> [[String: Any]] {
        var body: [[String: Any]] = messages
        if !images.isEmpty, !body.isEmpty {
            body[body.count - 1]["images"] = images.map { $0.base64EncodedString() }
        }
        return body
    }

    /// Whether the model takes pictures. Nil when Ollama does not say.
    static func canSeePictures(model: String, at address: String) async -> Bool? {
        guard let url = baseURL(address)?.appendingPathComponent("api/show"),
              let body = try? JSONSerialization.data(withJSONObject: ["model": model]) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 5
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return parseCanSeePictures(data)
    }

    static func parseCanSeePictures(_ data: Data) -> Bool? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let capabilities = object["capabilities"] as? [String] else { return nil }
        return capabilities.contains("vision")
    }

    /// Room for the conversation: more when files were attached, so they are not cut silently.
    static func contextSize(for messages: [[String: String]]) -> Int {
        let characters = messages.reduce(0) { $0 + ($1["content"]?.count ?? 0) }
        return characters > 80_000 ? 32_768 : characters > 22_000 ? 16_384 : 8_192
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
