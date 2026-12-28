import Foundation
import SwiftUI

/// What an agent is doing right now.
struct RunState: Equatable {
    var activity: Activity?
    var sources: [String] = []
    var hasText = false

    struct Activity: Equatable {
        var tool: String
        var detail: String
    }
}

/// The squad: agents, their conversations and the work in progress.
@MainActor
final class AgentStore: ObservableObject {
    @Published private(set) var agents: [Agent] = []
    @Published private(set) var conversations: [UUID: Conversation] = [:]
    @Published private(set) var runs: [UUID: RunState] = [:]

    private var tasks: [UUID: Task<Void, Never>] = [:]
    private let folder: URL

    nonisolated static var supportFolder: URL {
        #if DEBUG
        if let override = UserDefaults.standard.string(forKey: "dataFolder") {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        #endif
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("VeniVidiVici", isDirectory: true)
    }

    init(folder: URL = AgentStore.supportFolder) {
        self.folder = folder
        load()
    }

    // MARK: Agents

    func agent(_ id: UUID?) -> Agent? {
        guard let id else { return nil }
        return agents.first { $0.id == id }
    }

    func save(_ agent: Agent) {
        if let index = agents.firstIndex(where: { $0.id == agent.id }) {
            if agent.changesBriefing(comparedTo: agents[index]) {
                // The engine session was briefed with the old instructions.
                conversations[agent.id]?.sessionID = nil
                persistConversation(agent.id)
            }
            agents[index] = agent
        } else {
            agents.append(agent)
        }
        persistAgents()
    }

    func delete(_ agent: Agent) {
        stop(agent.id)
        agents.removeAll { $0.id == agent.id }
        conversations[agent.id] = nil
        try? FileManager.default.removeItem(at: conversationURL(agent.id))
        persistAgents()
    }

    // MARK: Conversations

    func messages(for id: UUID) -> [ChatMessage] {
        conversations[id]?.messages ?? []
    }

    func isRunning(_ id: UUID) -> Bool {
        runs[id] != nil
    }

    func mood(for id: UUID) -> SpriteMood {
        guard let run = runs[id] else { return .idle }
        return run.hasText ? .talking : .thinking
    }

    func clearConversation(_ id: UUID) {
        stop(id)
        conversations[id] = Conversation()
        persistConversation(id)
    }

    func markSaved(messageID: UUID, agentID: UUID, path: String) {
        guard let index = conversations[agentID]?.messages.firstIndex(where: { $0.id == messageID }) else { return }
        conversations[agentID]?.messages[index].savedPath = path
        persistConversation(agentID)
    }

    func send(_ text: String, to agentID: UUID, config: EngineConfig) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, runs[agentID] == nil, let agent = agent(agentID) else { return }

        var conversation = conversations[agentID] ?? Conversation()
        let history = conversation.messages
        conversation.messages.append(ChatMessage(role: .user, text: trimmed))
        let reply = ChatMessage(role: .agent, text: "")
        conversation.messages.append(reply)
        conversations[agentID] = conversation
        runs[agentID] = RunState()

        tasks[agentID] = Task { [weak self] in
            await self?.perform(agent: agent, text: trimmed, history: history, replyID: reply.id, config: config, mayRetry: true)
        }
    }

    func stop(_ agentID: UUID) {
        tasks[agentID]?.cancel()
        tasks[agentID] = nil
        if runs[agentID] != nil {
            runs[agentID] = nil
            dropEmptyReply(agentID)
            persistConversation(agentID)
        }
    }

    private func perform(agent: Agent, text: String, history: [ChatMessage], replyID: UUID, config: EngineConfig, mayRetry: Bool) async {
        let id = agent.id
        let session = agent.engine == .claude ? conversations[id]?.sessionID : nil
        let request = EngineRequest(agent: agent, userText: text, history: history, sessionID: session, config: config)
        var received = false

        do {
            for try await event in AgentRunner.run(request) {
                if Task.isCancelled { return }
                switch event {
                case .text(let piece):
                    received = true
                    append(piece, to: replyID, agentID: id)
                    runs[id]?.hasText = true
                    runs[id]?.activity = nil
                case .tool(let name, let detail):
                    runs[id]?.activity = .init(tool: name, detail: detail)
                    runs[id]?.hasText = false
                case .sources(let paths):
                    runs[id]?.sources = paths
                case .session(let sessionID):
                    conversations[id]?.sessionID = sessionID
                }
            }
        } catch {
            if Task.isCancelled { return }
            if session != nil, !received, mayRetry {
                // The saved session could not be continued: start a new one with the history.
                conversations[id]?.sessionID = nil
                await perform(agent: agent, text: text, history: history, replyID: replyID, config: config, mayRetry: false)
                return
            }
            if session == nil, !received {
                conversations[id]?.sessionID = nil
            }
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            conversations[id]?.messages.append(ChatMessage(role: .error, text: message))
        }

        if Task.isCancelled { return }
        runs[id] = nil
        tasks[id] = nil
        dropEmptyReply(id)
        persistConversation(id)
    }

    private func append(_ piece: String, to messageID: UUID, agentID: UUID) {
        guard let index = conversations[agentID]?.messages.lastIndex(where: { $0.id == messageID }) else { return }
        conversations[agentID]?.messages[index].text += piece
    }

    private func dropEmptyReply(_ agentID: UUID) {
        conversations[agentID]?.messages.removeAll {
            $0.role == .agent && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    // MARK: Persistence

    private var agentsURL: URL { folder.appendingPathComponent("agents.json") }

    private func conversationURL(_ id: UUID) -> URL {
        folder.appendingPathComponent("conversations", isDirectory: true)
            .appendingPathComponent(id.uuidString + ".json")
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: agentsURL),
           let saved = try? decoder.decode([Agent].self, from: data) {
            agents = saved
        }
        for agent in agents {
            if let data = try? Data(contentsOf: conversationURL(agent.id)),
               let saved = try? decoder.decode(Conversation.self, from: data) {
                conversations[agent.id] = saved
            }
        }
    }

    private func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private func persistAgents() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? encoder().encode(agents) {
            try? data.write(to: agentsURL, options: .atomic)
        }
    }

    private func persistConversation(_ id: UUID) {
        guard let conversation = conversations[id] else { return }
        let url = conversationURL(id)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? encoder().encode(conversation) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
