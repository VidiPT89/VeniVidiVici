import XCTest
@testable import VeniVidiVici

final class SpriteTests: XCTestCase {
    func testEveryCharacterIsSixteenBySixteen() {
        for species in Species.allCases {
            let template = SpriteTemplate.template(for: species)
            XCTAssertEqual(template.rows.count, SpriteTemplate.size, "\(species) rows")
            for (index, row) in template.rows.enumerated() {
                XCTAssertEqual(row.count, SpriteTemplate.size, "\(species) row \(index)")
            }
        }
    }

    func testEveryCharacterHasTwoEyesAndAMouth() {
        for species in Species.allCases {
            let cells = SpriteTemplate.template(for: species).rows.flatMap { $0 }
            XCTAssertGreaterThanOrEqual(cells.filter { $0 == "e" }.count, 8, "\(species) eyes")
            XCTAssertGreaterThanOrEqual(cells.filter { $0 == "m" }.count, 2, "\(species) mouth")
            XCTAssertTrue(Set(cells).isSubset(of: Set(".OBSHAemLR")), "\(species) uses unknown cells")
        }
    }

    func testThinkingWalksAndTalkingMovesTheMouth() {
        let steps = Set((0..<20).map { SpriteFrame.at(time: Double($0) * 0.1, mood: .thinking, phase: 0).step })
        XCTAssertEqual(steps, [1, 2])
        let mouths = Set((0..<20).map { SpriteFrame.at(time: Double($0) * 0.1, mood: .talking, phase: 0).mouthOpen })
        XCTAssertEqual(mouths, [true, false])
    }

    func testLogoHasEveryLetter() {
        for letter in "VENIVIDIVICI" {
            XCTAssertEqual(PixelFont.glyphs[letter]?.count, 7)
            XCTAssertTrue(PixelFont.glyphs[letter]?.allSatisfy { $0.count == 5 } ?? false)
        }
    }
}

final class ClaudeEngineTests: XCTestCase {
    private func request(_ access: BrainAccess, vault: String? = "/tmp/vault", session: String? = nil, history: [ChatMessage] = []) -> EngineRequest {
        var agent = Agent.blank()
        agent.name = "Scout"
        agent.brainAccess = access
        let config = EngineConfig(vaultPath: vault, claudePath: "/bin/echo", ollamaURL: "http://localhost:11434", language: .en)
        return EngineRequest(agent: agent, userText: "hello", history: history, sessionID: session, config: config)
    }

    func testToolsFollowBrainAccess() {
        XCTAssertEqual(ClaudeEngine.tools(for: request(.none).agent, hasVault: true), [])
        XCTAssertEqual(ClaudeEngine.tools(for: request(.read).agent, hasVault: true), ["Read", "Glob", "Grep"])
        XCTAssertEqual(ClaudeEngine.tools(for: request(.readWrite).agent, hasVault: true), ["Read", "Glob", "Grep", "Write", "Edit"])
        XCTAssertEqual(ClaudeEngine.tools(for: request(.readWrite).agent, hasVault: false), [])
    }

    func testAgentsCanNeverRunCommandsOrBrowse() {
        for access in BrainAccess.allCases {
            let arguments = ClaudeEngine.arguments(for: request(access), newSessionID: "abc")
            XCTAssertTrue(arguments.contains("--restricted"))
            XCTAssertTrue(arguments.contains("--strict-mcp-config"))
            XCTAssertFalse(arguments.joined(separator: " ").contains("Bash"))
            XCTAssertFalse(arguments.contains("bypassPermissions"))
        }
    }

    func testOnlyWritersAcceptEdits() {
        XCTAssertFalse(ClaudeEngine.arguments(for: request(.read), newSessionID: "abc").contains("acceptEdits"))
        XCTAssertTrue(ClaudeEngine.arguments(for: request(.readWrite), newSessionID: "abc").contains("acceptEdits"))
    }

    func testVaultMachineryIsProtected() {
        let rules = ClaudeEngine.protectionSettings(vaultPath: "/tmp/vvv-vault")
        for expected in ["/.brain/**)", "/.obsidian/**)", "/.git/**)", "/CLAUDE.md)", "/**/*.sh)", "/**/*.py)"] {
            XCTAssertTrue(rules.contains(expected), expected)
        }
        XCTAssertTrue(ClaudeEngine.arguments(for: request(.read), newSessionID: "abc").contains("--settings"))
        XCTAssertFalse(ClaudeEngine.arguments(for: request(.none), newSessionID: "abc").contains("--settings"))
    }

    func testSessionIsResumedOrCreated() {
        let fresh = ClaudeEngine.arguments(for: request(.read), newSessionID: "abc")
        XCTAssertEqual(fresh.suffix(2), ["--session-id", "abc"])
        let resumed = ClaudeEngine.arguments(for: request(.read, session: "xyz"), newSessionID: "abc")
        XCTAssertEqual(resumed.suffix(2), ["--resume", "xyz"])
    }

    func testHistoryIsOnlyFoldedIntoANewSession() {
        let history = [ChatMessage(role: .user, text: "first"), ChatMessage(role: .agent, text: "answer")]
        XCTAssertTrue(ClaudeEngine.prompt(for: request(.read, history: history)).contains("Owner: first"))
        XCTAssertEqual(ClaudeEngine.prompt(for: request(.read, session: "xyz", history: history)), "hello")
    }

    func testParserStreamsTextToolsAndSession() {
        var parser = ClaudeStreamParser()
        XCTAssertEqual(parser.parse(line: #"{"type":"system","subtype":"init","session_id":"s1"}"#), [.session("s1")])
        XCTAssertEqual(parser.parse(line: #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"text","text":""}}}"#), [])
        XCTAssertEqual(parser.parse(line: #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Olá"}}}"#), [.text("Olá")])
        XCTAssertEqual(parser.parse(line: #"{"type":"assistant","message":{"content":[{"type":"text","text":"Olá"}]}}"#), [])
        XCTAssertEqual(
            parser.parse(line: #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read","input":{"file_path":"/v/deals/a.md"}}]}}"#),
            [.tool(name: "Read", detail: "/v/deals/a.md")]
        )
        XCTAssertEqual(parser.parse(line: #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"text","text":""}}}"#), [.text("\n\n")])
        XCTAssertEqual(parser.parse(line: #"{"type":"result","subtype":"success","is_error":false,"result":"Olá"}"#), [])
        XCTAssertTrue(parser.finished)
        XCTAssertNil(parser.failure)
    }

    func testParserFallsBackToTheResultAndReportsErrors() {
        var quiet = ClaudeStreamParser()
        XCTAssertEqual(quiet.parse(line: #"{"type":"result","is_error":false,"result":"Done"}"#), [.text("Done")])
        var failing = ClaudeStreamParser()
        XCTAssertEqual(failing.parse(line: #"{"type":"result","is_error":true,"result":"Limit reached"}"#), [])
        XCTAssertEqual(failing.failure, "Limit reached")
        XCTAssertEqual(failing.parse(line: "not json"), [])
    }
}

final class OllamaEngineTests: XCTestCase {
    func testParsesChunksAndErrors() {
        XCTAssertEqual(OllamaEngine.parse(line: #"{"message":{"role":"assistant","content":"Hi"},"done":false}"#), .text("Hi"))
        XCTAssertEqual(OllamaEngine.parse(line: #"{"message":{"content":""},"done":true}"#), .nothing)
        XCTAssertEqual(OllamaEngine.parse(line: #"{"error":"model not found"}"#), .failure("model not found"))
    }

    func testEmbeddingModelsAreNotOffered() {
        let data = Data(#"{"models":[{"name":"nomic-embed-text:latest"},{"name":"gemma:latest"}]}"#.utf8)
        XCTAssertEqual(OllamaEngine.parseModels(data), ["gemma:latest"])
    }
}

final class BrainVaultTests: XCTestCase {
    private var vault: URL!

    override func setUpWithError() throws {
        vault = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-" + UUID().uuidString)
        for folder in ["deals", "diario", "arquivo", ".brain"] {
            try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try "Candidatura à Acme para engenheiro backend. Entrevista marcada.".write(to: vault.appendingPathComponent("deals/acme.md"), atomically: true, encoding: .utf8)
        try "Hoje fui passear. Nada sobre trabalho.".write(to: vault.appendingPathComponent("diario/2026-01-01.md"), atomically: true, encoding: .utf8)
        try "Candidatura antiga à Acme, arquivada.".write(to: vault.appendingPathComponent("arquivo/acme-old.md"), atomically: true, encoding: .utf8)
        try "Acme acme acme".write(to: vault.appendingPathComponent(".brain/secret.md"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: vault)
    }

    func testSearchFindsTheMatchingNoteAndSkipsArchiveAndHiddenFolders() {
        let results = BrainVault.search(query: "Como está a candidatura à Acme?", vaultPath: vault.path, folders: [])
        XCTAssertEqual(results.map(\.path), ["deals/acme.md"])
    }

    func testSearchRespectsFocusFolders() {
        XCTAssertTrue(BrainVault.search(query: "candidatura Acme", vaultPath: vault.path, folders: ["diario"]).isEmpty)
    }

    func testKeywordsIgnoreAccentsAndFillerWords() {
        XCTAssertEqual(BrainVault.keywords(in: "Qual é a situação para a Entrevista?"), ["situacao", "entrevista"])
    }

    func testTopLevelFoldersHideDotFolders() {
        XCTAssertEqual(BrainVault.topLevelFolders(vaultPath: vault.path), ["arquivo", "deals", "diario"])
    }

    func testSavingNeverOverwrites() throws {
        let date = Date(timeIntervalSince1970: 1_798_000_000)
        let first = try BrainVault.saveToInbox(text: "# Ideia de post\nTexto.", agentName: "Faísca", vaultPath: vault.path, date: date)
        let second = try BrainVault.saveToInbox(text: "# Ideia de post\nOutro texto.", agentName: "Faísca", vaultPath: vault.path, date: date)
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(first.hasPrefix("inbox/"))
        XCTAssertTrue(first.contains("faisca-ideia-de-post"))
        let saved = try String(contentsOf: vault.appendingPathComponent(first), encoding: .utf8)
        XCTAssertTrue(saved.contains("tags: [inbox]"))
        XCTAssertTrue(saved.contains("Texto."))
    }

    func testSavingFailsWithoutAVault() {
        XCTAssertThrowsError(try BrainVault.saveToInbox(text: "x", agentName: "a", vaultPath: vault.path + "-missing"))
    }
}

final class PromptTests: XCTestCase {
    func testBriefingStatesAccessLimits() {
        var agent = Agent.blank()
        agent.name = "Scout"
        agent.folders = ["deals"]
        let config = EngineConfig(vaultPath: "/tmp/none", claudePath: nil, ollamaURL: "", language: .en)

        agent.brainAccess = .read
        let reader = PromptBuilder.systemPrompt(for: agent, config: config, canUseTools: true)
        XCTAssertTrue(reader.contains("read access only"))
        XCTAssertTrue(reader.contains("deals/"))

        agent.brainAccess = .readWrite
        let writer = PromptBuilder.systemPrompt(for: agent, config: config, canUseTools: true)
        XCTAssertTrue(writer.contains("Never delete"))

        agent.brainAccess = .none
        XCTAssertFalse(PromptBuilder.systemPrompt(for: agent, config: config, canUseTools: false).contains("Second Brain"))
    }

    func testChangingInstructionsEndsTheEngineSession() {
        let agent = Agent.blank()
        var recoloured = agent
        recoloured.hue = 0.5
        XCTAssertFalse(recoloured.changesBriefing(comparedTo: agent))
        var rebriefed = agent
        rebriefed.instructions = "New rules"
        XCTAssertTrue(rebriefed.changesBriefing(comparedTo: agent))
    }
}

final class MarkdownTests: XCTestCase {
    func testBlocks() {
        let blocks = MarkdownBlock.parse("# Title\n\nFirst line\nsecond line\n\n- one\n  - nested\n1. step\n\n```\nlet x = 1\n```\n> quoted\n---")
        XCTAssertEqual(blocks, [
            .heading(level: 1, text: "Title"),
            .paragraph("First line\nsecond line"),
            .item(marker: "•", indent: 0, text: "one"),
            .item(marker: "•", indent: 1, text: "nested"),
            .item(marker: "1.", indent: 0, text: "step"),
            .code("let x = 1"),
            .quote("quoted"),
            .divider,
        ])
    }

    func testUnfinishedCodeBlockStillShowsWhileStreaming() {
        XCTAssertEqual(MarkdownBlock.parse("```\nhalf"), [.code("half")])
    }
}

@MainActor
final class StoreTests: XCTestCase {
    func testAgentsSurviveARestart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-store-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var agent = Agent.blank()
        agent.name = "Scout"
        AgentStore(folder: folder).save(agent)
        let reopened = AgentStore(folder: folder)
        XCTAssertEqual(reopened.agents.map(\.name), ["Scout"])
        reopened.delete(agent)
        XCTAssertTrue(AgentStore(folder: folder).agents.isEmpty)
    }
}
