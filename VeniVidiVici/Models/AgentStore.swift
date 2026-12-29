import AppKit
import Foundation
import SwiftUI

/// What an agent is doing right now.
struct RunState: Equatable {
    /// The conversation the reply is being written into.
    var conversationID: UUID
    /// The reply being written.
    var replyID: UUID
    /// Notes changed so far, and where the earlier version of each one was kept.
    var written: [String] = []
    var kept: [String: String] = [:]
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
    /// Every conversation of each agent.
    @Published private(set) var threads: [UUID: [Conversation]] = [:]
    /// The conversation open for each agent.
    @Published private(set) var current: [UUID: UUID] = [:]
    @Published private(set) var runs: [UUID: RunState] = [:]
    /// Agents that have just finished a reply and are celebrating.
    @Published private(set) var celebrating: Set<UUID> = []
    /// Agents with a finished reply the user has not looked at yet.
    @Published private(set) var unread: Set<UUID> = [] {
        didSet {
            guard unread.count != oldValue.count else { return }
            NSApp?.dockTile.badgeLabel = unread.isEmpty ? nil : "\(unread.count)"
        }
    }

    /// The agent whose conversation is on screen, so its replies do not count as unread.
    var visibleAgentID: UUID? {
        didSet {
            if let visibleAgentID, unread.contains(visibleAgentID), current[visibleAgentID] == unreadConversation[visibleAgentID] {
                markRead(visibleAgentID)
            }
        }
    }

    /// Conversations shown side by side at the round table, whose replies are read as they arrive.
    private(set) var watched: Set<UUID> = []
    /// Called when an agent answers in a conversation that is not on screen.
    var onReplyOffScreen: ((_ agentID: UUID, _ conversationID: UUID) -> Void)?

    /// Says which conversations the round table is showing. Their replies stop counting as unread.
    func watch(_ conversations: Set<UUID>) {
        watched = conversations
        for (agentID, conversationID) in unreadConversation where showsAtTable(conversationID, agentID: agentID) {
            markRead(agentID)
        }
    }

    /// The table shows only the answer to its own question: once a conversation goes on, the rest is read elsewhere.
    private func showsAtTable(_ conversationID: UUID, agentID: UUID) -> Bool {
        guard watched.contains(conversationID), let conversation = conversation(conversationID, agentID: agentID) else { return false }
        return conversation.messages.filter { $0.role == .user }.count <= 1
    }

    /// The conversation holding the reply each unread mark is about.
    private var unreadConversation: [UUID: UUID] = [:]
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
        let backups = folder.appendingPathComponent("backups", isDirectory: true)
        Task.detached(priority: .utility) { BrainBackup.prune(in: backups) }
    }

    // MARK: Agents

    func agent(_ id: UUID?) -> Agent? {
        guard let id else { return nil }
        return agents.first { $0.id == id }
    }

    func save(_ agent: Agent) {
        var agent = agent
        if let index = agents.firstIndex(where: { $0.id == agent.id }) {
            // The editor works on a copy: a routine that ran meanwhile must not run again.
            if let ran = agents[index].routine?.lastRun, ran > (agent.routine?.lastRun ?? .distantPast) {
                agent.routine?.lastRun = ran
            }
            if agent.changesBriefing(comparedTo: agents[index]) {
                // The engine sessions were briefed with the old instructions.
                for position in (threads[agent.id] ?? []).indices {
                    threads[agent.id]?[position].sessionID = nil
                }
                persistThreads(agent.id)
            }
            agents[index] = agent
        } else {
            agents.append(agent)
        }
        persistAgents()
    }

    /// A copy with its own identity and no history.
    @discardableResult
    func duplicate(_ agent: Agent, suffix: String) -> Agent {
        var copy = agent
        copy.id = UUID()
        copy.createdAt = Date()
        copy.name = agent.name + " " + suffix
        copy.routine?.enabled = false
        copy.routine?.lastRun = nil
        save(copy)
        return copy
    }

    /// Moves an agent one place up (-1) or down (+1) in the squad.
    func move(_ agentID: UUID, by offset: Int) {
        guard let index = agents.firstIndex(where: { $0.id == agentID }),
              agents.indices.contains(index + offset) else { return }
        agents.swapAt(index, index + offset)
        persistAgents()
    }

    func canMove(_ agentID: UUID, by offset: Int) -> Bool {
        guard let index = agents.firstIndex(where: { $0.id == agentID }) else { return false }
        return agents.indices.contains(index + offset)
    }

    func delete(_ agent: Agent) {
        stop(agent.id)
        agents.removeAll { $0.id == agent.id }
        threads[agent.id] = nil
        current[agent.id] = nil
        markRead(agent.id)
        celebrating.remove(agent.id)
        try? FileManager.default.removeItem(at: threadsURL(agent.id))
        try? FileManager.default.removeItem(at: legacyConversationURL(agent.id))
        persistAgents()
    }

    // MARK: Sharing agents

    /// The agent as a file that can be imported on another Mac.
    func exportData(for agent: Agent) -> Data? {
        var portable = agent
        portable.routine?.lastRun = nil
        return try? encoder().encode(portable)
    }

    /// Adds the agent described by an exported file. Returns nil when the file is not an agent.
    @discardableResult
    func importAgent(from data: Data) -> Agent? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var agent = try? decoder.decode(Agent.self, from: data) else { return nil }
        agent.id = UUID()
        agent.createdAt = Date()
        // A file from someone else never starts working by itself, and never points outside the vault.
        agent.routine?.enabled = false
        agent.routine?.lastRun = nil
        agent.folders = agent.folders.filter { !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("/") }
        save(agent)
        return agent
    }

    // MARK: Conversations

    /// The conversation open for an agent. Empty when it has none yet.
    func conversation(for agentID: UUID) -> Conversation {
        guard let id = current[agentID], let found = conversation(id, agentID: agentID) else { return Conversation() }
        return found
    }

    func messages(for agentID: UUID) -> [ChatMessage] {
        conversation(for: agentID).messages
    }

    /// Past conversations with something in them, most recent first.
    func history(for agentID: UUID) -> [Conversation] {
        (threads[agentID] ?? [])
            .filter { !$0.messages.isEmpty }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Notes this agent created or changed, most recent first.
    func writes(for agentID: UUID) -> [BrainWrite] {
        var found: [BrainWrite] = []
        for conversation in threads[agentID] ?? [] {
            for message in conversation.messages {
                for path in message.written ?? [] {
                    found.append(BrainWrite(path: path, date: message.date, previous: message.previous?[path]))
                }
                if let path = message.savedPath {
                    found.append(BrainWrite(path: path, date: message.date))
                }
            }
        }
        return found.sorted { $0.date > $1.date }
    }

    func isRunning(_ agentID: UUID) -> Bool {
        runs[agentID] != nil
    }

    /// True while the reply is going into the conversation on screen.
    func isRunningHere(_ agentID: UUID) -> Bool {
        guard let run = runs[agentID] else { return false }
        return run.conversationID == current[agentID]
    }

    func mood(for agentID: UUID) -> SpriteMood {
        guard let run = runs[agentID] else {
            return celebrating.contains(agentID) ? .happy : .idle
        }
        return run.hasText ? .talking : .thinking
    }

    /// Opens an empty conversation, keeping the earlier ones in the history.
    func startNewConversation(_ agentID: UUID) {
        guard !conversation(for: agentID).messages.isEmpty else { return }
        let fresh = Conversation()
        threads[agentID, default: []].append(fresh)
        current[agentID] = fresh.id
        dropEmptyConversations(agentID)
        persistThreads(agentID)
    }

    func selectConversation(_ conversationID: UUID, agentID: UUID) {
        guard conversation(conversationID, agentID: agentID) != nil else { return }
        current[agentID] = conversationID
        if unreadConversation[agentID] == conversationID { markRead(agentID) }
        dropEmptyConversations(agentID)
        persistThreads(agentID)
    }

    private func markRead(_ agentID: UUID) {
        unread.remove(agentID)
        unreadConversation[agentID] = nil
    }

    func deleteConversation(_ conversationID: UUID, agentID: UUID) {
        if runs[agentID]?.conversationID == conversationID { stop(agentID) }
        threads[agentID]?.removeAll { $0.id == conversationID }
        if current[agentID] == conversationID {
            current[agentID] = history(for: agentID).first?.id
        }
        persistThreads(agentID)
    }

    func markSaved(messageID: UUID, agentID: UUID, path: String) {
        for position in (threads[agentID] ?? []).indices {
            if let index = threads[agentID]?[position].messages.firstIndex(where: { $0.id == messageID }) {
                threads[agentID]?[position].messages[index].savedPath = path
                persistThreads(agentID)
                return
            }
        }
    }

    /// Sends a message to an agent. `newConversationTitle` starts a conversation of its own.
    /// Returns the conversation the reply goes into, or nil when nothing was sent.
    @discardableResult
    func send(
        _ text: String,
        attachments: [Attachment] = [],
        to agentID: UUID,
        config: EngineConfig,
        newConversationTitle: String? = nil
    ) -> UUID? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, runs[agentID] == nil, let agent = agent(agentID) else { return nil }

        var conversation: Conversation
        if newConversationTitle != nil, !self.conversation(for: agentID).messages.isEmpty {
            conversation = Conversation()
            threads[agentID, default: []].append(conversation)
            // When the owner is looking at another conversation with this agent, it stays where it is.
            if visibleAgentID != agentID { current[agentID] = conversation.id }
        } else if let id = current[agentID], let open = self.conversation(id, agentID: agentID) {
            conversation = open
        } else {
            conversation = Conversation()
            threads[agentID, default: []].append(conversation)
            current[agentID] = conversation.id
        }

        let history = conversation.messages
        var message = ChatMessage(role: .user, text: trimmed)
        if !attachments.isEmpty {
            message.attachments = attachments.map(\.name)
            message.attachmentText = Attachment.block(for: attachments)
        }
        if conversation.title.isEmpty {
            conversation.title = newConversationTitle ?? Conversation.title(from: trimmed)
        }
        conversation.messages.append(message)
        let reply = ChatMessage(role: .agent, text: "")
        conversation.messages.append(reply)
        conversation.updatedAt = Date()
        replace(conversation, agentID: agentID)
        persistThreads(agentID)
        start(agent: agent, text: message.fullText, question: message.text, history: history, conversationID: conversation.id, replyID: reply.id, config: config)
        return conversation.id
    }

    /// Asks again after a failed reply.
    func retry(_ agentID: UUID, config: EngineConfig) {
        guard runs[agentID] == nil, let agent = agent(agentID) else { return }
        var conversation = conversation(for: agentID)
        guard let last = conversation.messages.lastIndex(where: { $0.role == .user }) else { return }
        let question = conversation.messages[last]
        conversation.messages.removeSubrange((last + 1)...)
        let history = Array(conversation.messages[..<last])
        let reply = ChatMessage(role: .agent, text: "")
        conversation.messages.append(reply)
        conversation.updatedAt = Date()
        replace(conversation, agentID: agentID)
        persistThreads(agentID)
        start(agent: agent, text: question.fullText, question: question.text, history: history, conversationID: conversation.id, replyID: reply.id, config: config)
    }

    func stop(_ agentID: UUID) {
        tasks[agentID]?.cancel()
        tasks[agentID] = nil
        if let run = runs[agentID] {
            runs[agentID] = nil
            // A note that was being changed may or may not have been: its earlier version stays within reach.
            let touched = run.written + run.kept.keys.filter { !run.written.contains($0) }.sorted()
            if !touched.isEmpty {
                update(run.conversationID, agentID: agentID) { conversation in
                    guard let index = conversation.messages.lastIndex(where: { $0.id == run.replyID }) else { return }
                    conversation.messages[index].written = touched
                    if !run.kept.isEmpty { conversation.messages[index].previous = run.kept }
                    if conversation.messages[index].text.isEmpty { conversation.messages[index].text = "…" }
                }
            }
            dropEmptyReply(agentID, conversationID: run.conversationID)
            persistThreads(agentID)
        }
    }

    /// Stops every agent at once, when the app is about to quit.
    func stopAll() {
        for id in Array(runs.keys) { stop(id) }
        ClaudeEngine.terminateAll()
    }

    // MARK: Routines

    /// Starts the daily routine of every agent whose time has come.
    /// `waitingForVault` holds back the agents that use the notes while the folder is not there.
    func runDueRoutines(now: Date = Date(), config: EngineConfig, waitingForVault: Bool = false, title: (Date) -> String) {
        for agent in agents {
            guard let routine = agent.routine, routine.isDue(now: now), runs[agent.id] == nil else { continue }
            if waitingForVault, agent.brainAccess != .none { continue }
            if let index = agents.firstIndex(where: { $0.id == agent.id }) {
                agents[index].routine?.lastRun = now
            }
            persistAgents()
            send(routine.prompt, to: agent.id, config: config, newConversationTitle: title(now))
        }
    }

    // MARK: Running

    private func start(agent: Agent, text: String, question: String, history: [ChatMessage], conversationID: UUID, replyID: UUID, config: EngineConfig) {
        let id = agent.id
        celebrating.remove(id)
        runs[id] = RunState(conversationID: conversationID, replyID: replyID)
        tasks[id] = Task { [weak self] in
            await self?.perform(agent: agent, text: text, question: question, history: history, conversationID: conversationID, replyID: replyID, config: config, mayRetry: true)
        }
    }

    private func perform(agent: Agent, text: String, question: String, history: [ChatMessage], conversationID: UUID, replyID: UUID, config: EngineConfig, mayRetry: Bool) async {
        let id = agent.id
        let session = agent.engine == .claude ? conversation(conversationID, agentID: id)?.sessionID : nil
        let request = EngineRequest(agent: agent, userText: text, history: history, sessionID: session, config: config, question: question)
        var received = false
        var read: [String] = []
        var written: [String] = []
        var kept: [String: String] = [:]

        do {
            for try await event in AgentRunner.run(request) {
                if Task.isCancelled { return }
                switch event {
                case .text(let piece):
                    received = true
                    update(conversationID, agentID: id) { conversation in
                        if let index = conversation.messages.lastIndex(where: { $0.id == replyID }) {
                            conversation.messages[index].text += piece
                        }
                    }
                    runs[id]?.hasText = true
                    runs[id]?.activity = nil
                case .tool(let name, let detail):
                    runs[id]?.activity = .init(tool: name, detail: detail)
                    runs[id]?.hasText = false
                    if name == "Read",
                       let path = BrainVault.relativePath(detail, vaultPath: config.vaultPath),
                       !read.contains(path) {
                        read.append(path)
                    }
                case .willWrite:
                    break
                case .kept(let path, let copy):
                    // The first copy is the note as it was before this reply.
                    if kept[path] == nil { kept[path] = copy }
                    runs[id]?.kept = kept
                case .wrote(let detail):
                    if let path = BrainVault.relativePath(detail, vaultPath: config.vaultPath), !written.contains(path) {
                        written.append(path)
                        runs[id]?.written = written
                    }
                case .sources(let paths):
                    runs[id]?.sources = paths
                    for path in paths where !read.contains(path) { read.append(path) }
                case .session(let sessionID):
                    update(conversationID, agentID: id) { $0.sessionID = sessionID }
                }
            }
        } catch {
            if Task.isCancelled { return }
            if session != nil, !received, mayRetry, (error as? EngineError)?.isLostSession == true {
                // The saved session could not be continued: start a new one with the history.
                update(conversationID, agentID: id) { $0.sessionID = nil }
                await perform(agent: agent, text: text, question: question, history: history, conversationID: conversationID, replyID: replyID, config: config, mayRetry: false)
                return
            }
            if session == nil, !received {
                update(conversationID, agentID: id) { $0.sessionID = nil }
            }
            let message = (error as? EngineError)?.text(config.language)
                ?? (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            update(conversationID, agentID: id) { $0.messages.append(ChatMessage(role: .error, text: message)) }
        }

        if Task.isCancelled { return }

        // Only files that really exist count as written: a refused edit leaves nothing behind.
        if !written.isEmpty, let vault = config.vaultPath {
            let candidates = written
            written = await Task.detached {
                candidates.filter { FileManager.default.fileExists(atPath: vault + "/" + $0) }
            }.value
            if Task.isCancelled { return }
        }
        let sources = read.filter { !written.contains($0) }
        update(conversationID, agentID: id) { conversation in
            if let index = conversation.messages.lastIndex(where: { $0.id == replyID }) {
                if !sources.isEmpty { conversation.messages[index].sources = sources }
                if !written.isEmpty { conversation.messages[index].written = written }
                let previous = kept.filter { written.contains($0.key) }
                if !previous.isEmpty { conversation.messages[index].previous = previous }
            }
            conversation.updatedAt = Date()
        }

        runs[id] = nil
        tasks[id] = nil
        dropEmptyReply(id, conversationID: conversationID)
        persistThreads(id)
        if received { celebrate(id) }
        let onScreen = (visibleAgentID == id && current[id] == conversationID) || showsAtTable(conversationID, agentID: id)
        if !onScreen {
            unread.insert(id)
            unreadConversation[id] = conversationID
            if received { onReplyOffScreen?(id, conversationID) }
        }
    }

    private func celebrate(_ id: UUID) {
        celebrating.insert(id)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.3))
            self?.celebrating.remove(id)
        }
    }

    func conversation(_ conversationID: UUID, agentID: UUID) -> Conversation? {
        threads[agentID]?.first { $0.id == conversationID }
    }

    private func update(_ conversationID: UUID, agentID: UUID, _ change: (inout Conversation) -> Void) {
        guard var list = threads[agentID],
              let index = list.firstIndex(where: { $0.id == conversationID }) else { return }
        change(&list[index])
        threads[agentID] = list
    }

    private func replace(_ conversation: Conversation, agentID: UUID) {
        update(conversation.id, agentID: agentID) { $0 = conversation }
    }

    private func dropEmptyReply(_ agentID: UUID, conversationID: UUID) {
        update(conversationID, agentID: agentID) { conversation in
            conversation.messages.removeAll {
                $0.role == .agent && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }
    }

    /// Conversations left empty are forgotten, except the one that is open.
    private func dropEmptyConversations(_ agentID: UUID) {
        let open = current[agentID]
        let busy = runs[agentID]?.conversationID
        threads[agentID]?.removeAll { $0.messages.isEmpty && $0.id != open && $0.id != busy }
    }

    // MARK: Persistence

    private struct ThreadFile: Codable {
        var current: UUID?
        var conversations: [Conversation]
    }

    private var agentsURL: URL { folder.appendingPathComponent("agents.json") }

    private func threadsURL(_ id: UUID) -> URL {
        folder.appendingPathComponent("threads", isDirectory: true)
            .appendingPathComponent(id.uuidString + ".json")
    }

    /// Where the first version kept the single conversation of each agent.
    private func legacyConversationURL(_ id: UUID) -> URL {
        folder.appendingPathComponent("conversations", isDirectory: true)
            .appendingPathComponent(id.uuidString + ".json")
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: agentsURL) {
            if let saved = try? decoder.decode([Agent].self, from: data) {
                agents = saved
            } else {
                // A squad file that cannot be read is set aside, so the next save does not wipe it.
                let aside = folder.appendingPathComponent("agents-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: agentsURL, to: aside)
            }
        }
        for agent in agents {
            let url = threadsURL(agent.id)
            if let data = try? Data(contentsOf: url), (try? decoder.decode(ThreadFile.self, from: data)) == nil {
                // Conversations that cannot be read are set aside too, not written over.
                let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: url, to: aside)
            }
            if let data = try? Data(contentsOf: threadsURL(agent.id)),
               let saved = try? decoder.decode(ThreadFile.self, from: data) {
                // A reply that was still empty when the app closed is not a reply.
                threads[agent.id] = saved.conversations.map { conversation in
                    var conversation = conversation
                    conversation.messages.removeAll { $0.role == .agent && $0.text.isEmpty }
                    return conversation
                }
                current[agent.id] = saved.current
            } else if let data = try? Data(contentsOf: legacyConversationURL(agent.id)),
                      let saved = try? decoder.decode(Conversation.self, from: data),
                      !saved.messages.isEmpty {
                threads[agent.id] = [saved]
                current[agent.id] = saved.id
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

    private func persistThreads(_ id: UUID) {
        guard agents.contains(where: { $0.id == id }) else { return }
        let file = ThreadFile(
            current: current[id],
            conversations: (threads[id] ?? []).filter { !$0.messages.isEmpty }
        )
        let url = threadsURL(id)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? encoder().encode(file) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
