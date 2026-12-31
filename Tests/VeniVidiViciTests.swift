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

    func testFocusFoldersKeepAnAgentOutOfTheOtherFolders() throws {
        let vault = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-focus-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: vault) }
        for folder in ["projetos", "diario", "Contas", ".obsidian"] {
            try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try "x".write(to: vault.appendingPathComponent("raiz.md"), atomically: true, encoding: .utf8)
        let root = vault.resolvingSymlinksInPath().path
        let focused = ClaudeEngine.protectionSettings(vaultPath: vault.path, focus: ["projetos", "contas"])
        XCTAssertTrue(focused.contains("Read(/\(root)/diario/**)"))
        XCTAssertTrue(focused.contains("Edit(/\(root)/diario/**)"))
        XCTAssertFalse(focused.contains("(/\(root)/projetos/**)"))
        XCTAssertFalse(focused.contains("(/\(root)/Contas/**)"))
        XCTAssertFalse(focused.contains("raiz.md"))
        // Without focus folders the whole vault is open.
        XCTAssertFalse(ClaudeEngine.protectionSettings(vaultPath: vault.path).contains("/diario/"))
    }

    func testOnlyWritersAcceptEdits() {
        XCTAssertFalse(ClaudeEngine.arguments(for: request(.read), newSessionID: "abc").contains("acceptEdits"))
        XCTAssertTrue(ClaudeEngine.arguments(for: request(.readWrite), newSessionID: "abc").contains("acceptEdits"))
    }

    func testVaultMachineryIsProtected() {
        let rules = ClaudeEngine.protectionSettings(vaultPath: "/tmp/vvv-vault")
        for expected in ["/.brain/**)", "/.obsidian/**)", "/.git/**)", "/CLAUDE.md)", "/**/*.sh)", "/**/*.py)", "/**/*.zsh)", "/**/Makefile)", "Read(//tmp/vvv-vault/.*)", "Edit(//tmp/vvv-vault/.*)"] {
            XCTAssertTrue(rules.contains(expected), expected)
        }
        // Hidden files and folders further in are as private as the ones at the root.
        for expected in ["Read(//tmp/vvv-vault/**/.*)", "Edit(//tmp/vvv-vault/**/.*)", "Read(//tmp/vvv-vault/**/.*/**)", "Edit(//tmp/vvv-vault/**/.*/**)"] {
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

    func testAWriteOnlyCountsOnceTheVaultAcceptedIt() {
        var parser = ClaudeStreamParser()
        let calls = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Write","input":{"file_path":"/v/inbox/a.md"}},{"type":"tool_use","id":"t2","name":"Edit","input":{"file_path":"/v/CLAUDE.md"}},{"type":"tool_use","id":"t3","name":"Read","input":{"file_path":"/v/b.md"}}]}}"#
        XCTAssertEqual(parser.parse(line: calls), [
            .willWrite("/v/inbox/a.md"), .tool(name: "Write", detail: "/v/inbox/a.md"),
            .willWrite("/v/CLAUDE.md"), .tool(name: "Edit", detail: "/v/CLAUDE.md"),
            .tool(name: "Read", detail: "/v/b.md"),
        ])
        let answers = #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"File created"},{"type":"tool_result","tool_use_id":"t2","is_error":true,"content":"denied"},{"type":"tool_result","tool_use_id":"t3","content":"text"}]}}"#
        XCTAssertEqual(parser.parse(line: answers), [.wrote("/v/inbox/a.md")])
        XCTAssertEqual(parser.parse(line: answers), [])
    }

    func testOnlyALostSessionStartsOver() {
        XCTAssertTrue(EngineError.failed("No conversation found with session ID: abc").isLostSession)
        XCTAssertFalse(EngineError.failed("Usage limit reached").isLostSession)
        XCTAssertFalse(EngineError.stopped.isLostSession)
        XCTAssertEqual(EngineError.claudeMissing.text(.pt), "O Claude Code não foi encontrado neste Mac.")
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

    func testOlderAttachmentsAreNotSentAgainAndLongPromptsGetMoreRoom() {
        var agent = Agent.blank()
        agent.brainAccess = .none
        var earlier = ChatMessage(role: .user, text: "Summarise")
        earlier.attachments = ["a.md"]
        earlier.attachmentText = String(repeating: "x", count: 30_000)
        let config = EngineConfig(vaultPath: nil, claudePath: nil, ollamaURL: "", language: .en)
        let request = EngineRequest(agent: agent, userText: "And now?", history: [earlier], sessionID: nil, config: config)
        let messages = OllamaEngine.messages(for: request, excerpts: [])
        XCTAssertEqual(messages[1]["content"], "Summarise\n[attached earlier: a.md]")
        XCTAssertEqual(OllamaEngine.contextSize(for: messages), 8_192)
        XCTAssertEqual(OllamaEngine.contextSize(for: [["content": earlier.fullText]]), 16_384)
        XCTAssertTrue(OllamaEngine.isEmbedding("bge-m3:latest"))
        XCTAssertFalse(OllamaEngine.isEmbedding("gemma4:12b"))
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
        let results = BrainVault.excerpts(query: "Como está a candidatura à Acme?", vaultPath: vault.path, folders: [], limit: 5)
        XCTAssertEqual(results.map(\.path), ["deals/acme.md"])
    }

    func testSearchRespectsFocusFolders() {
        XCTAssertTrue(BrainVault.excerpts(query: "candidatura Acme", vaultPath: vault.path, folders: ["diario"], limit: 5).isEmpty)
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

    func testTables() {
        let blocks = MarkdownBlock.parse("Before\n| Company | Stage |\n|---|:--:|\n| Acme | Interview |\n| Globex |\nAfter")
        XCTAssertEqual(blocks, [
            .paragraph("Before"),
            .table(header: ["Company", "Stage"], rows: [["Acme", "Interview"], ["Globex", ""]]),
            .paragraph("After"),
        ])
    }

    func testALineWithBarsIsNotATableWithoutItsRule() {
        XCTAssertEqual(MarkdownBlock.parse("| just | text |"), [.paragraph("| just | text |")])
    }
}

final class BackupTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-backup-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("vault/diario"), withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    func testANoteIsCopiedOnceAsItWasBeforeTheChange() throws {
        let vault = root.appendingPathComponent("vault")
        let note = vault.appendingPathComponent("diario/today.md")
        try "before".write(to: note, atomically: true, encoding: .utf8)
        let run = BrainBackup.newRunFolder(in: root.appendingPathComponent("backups"))

        let kept = try XCTUnwrap(BrainBackup.keep(note.path, vaultPath: vault.path, in: run))
        XCTAssertEqual(kept.path, "diario/today.md")
        try "after".write(to: note, atomically: true, encoding: .utf8)
        // A second change in the same reply does not replace the first copy.
        XCTAssertNil(BrainBackup.keep(note.path, vaultPath: vault.path, in: run))
        XCTAssertEqual(try String(contentsOfFile: kept.copy, encoding: .utf8), "before")
    }

    func testNewNotesAndFilesOutsideTheVaultAreNotCopied() throws {
        let vault = root.appendingPathComponent("vault")
        let run = BrainBackup.newRunFolder(in: root.appendingPathComponent("backups"))
        XCTAssertNil(BrainBackup.keep(vault.appendingPathComponent("diario/new.md").path, vaultPath: vault.path, in: run))
        let outside = root.appendingPathComponent("outside.md")
        try "x".write(to: outside, atomically: true, encoding: .utf8)
        XCTAssertNil(BrainBackup.keep(outside.path, vaultPath: vault.path, in: run))
        XCTAssertNil(BrainBackup.keep(outside.path, vaultPath: nil, in: run))
        XCTAssertFalse(FileManager.default.fileExists(atPath: run.path))
    }

    func testRestoringPutsTheEarlierVersionBackAndKeepsTheNewerOne() throws {
        let vault = root.appendingPathComponent("vault")
        let backups = root.appendingPathComponent("backups")
        let note = vault.appendingPathComponent("diario/today.md")
        try "before".write(to: note, atomically: true, encoding: .utf8)
        let kept = try XCTUnwrap(BrainBackup.keep(note.path, vaultPath: vault.path, in: BrainBackup.newRunFolder(in: backups)))
        try "after".write(to: note, atomically: true, encoding: .utf8)

        let undo = BrainBackup.newRunFolder(in: backups)
        try BrainBackup.restore(copy: kept.copy, to: kept.path, vaultPath: vault.path, in: undo)
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "before")
        XCTAssertEqual(try String(contentsOf: undo.appendingPathComponent("diario/today.md"), encoding: .utf8), "after")
        // The copy itself stays where it was.
        XCTAssertEqual(try String(contentsOfFile: kept.copy, encoding: .utf8), "before")
    }

    func testPathsThatClimbOutNeverCountAsInsideTheVault() throws {
        let vault = root.appendingPathComponent("vault")
        let outside = root.appendingPathComponent("secret.txt")
        try "secret".write(to: outside, atomically: true, encoding: .utf8)
        XCTAssertNil(BrainVault.relativePath(vault.path + "/../secret.txt", vaultPath: vault.path))
        XCTAssertNil(BrainVault.relativePath("diario/../../secret.txt", vaultPath: vault.path))
        let run = BrainBackup.newRunFolder(in: root.appendingPathComponent("backups"))
        XCTAssertNil(BrainBackup.keep(vault.path + "/../secret.txt", vaultPath: vault.path, in: run))
        XCTAssertNil(BrainBackup.keep(vault.path + "/diario/../../secret.txt", vaultPath: vault.path, in: run))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("backups").path))
    }

    func testHiddenFilesAreNotCopiedAndLinkedNotesAre() throws {
        let vault = root.appendingPathComponent("vault")
        try "KEY=1".write(to: vault.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
        let run = BrainBackup.newRunFolder(in: root.appendingPathComponent("backups"))
        XCTAssertNil(BrainBackup.keep(vault.appendingPathComponent(".env").path, vaultPath: vault.path, in: run))

        let real = vault.appendingPathComponent("diario/real.md")
        try "linked".write(to: real, atomically: true, encoding: .utf8)
        let link = vault.appendingPathComponent("diario/link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let kept = try XCTUnwrap(BrainBackup.keep(link.path, vaultPath: vault.path, in: run))
        XCTAssertEqual(try String(contentsOfFile: kept.copy, encoding: .utf8), "linked")
    }

    @MainActor
    func testChoosingAFolderEndsUsingWithoutNotes() {
        let name = "vvv-tests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("", forKey: "vaultPath")
        let settings = AppSettings(defaults: defaults)
        settings.withoutNotes = true
        XCTAssertFalse(settings.asksForBrain)
        XCTAssertTrue(AppSettings(defaults: defaults).withoutNotes)
        settings.vaultPath = root.path
        XCTAssertFalse(settings.withoutNotes)
    }

    func testAStarterBrainHasItsFoldersAndNotesAndReplacesNothing() throws {
        let brain = root.appendingPathComponent("NewBrain")
        try BrainStarter.create(at: brain, portuguese: true)
        for folder in BrainStarter.folders {
            XCTAssertTrue(AppSettings.isFolder(brain.appendingPathComponent(folder).path))
        }
        XCTAssertTrue(try String(contentsOf: brain.appendingPathComponent("Bem-vindo.md"), encoding: .utf8).hasPrefix("# Bem-vindo"))
        XCTAssertTrue(try String(contentsOf: brain.appendingPathComponent("AGENTS.md"), encoding: .utf8).contains("inbox/"))
        XCTAssertEqual(BrainVault.topLevelFolders(vaultPath: brain.path).sorted(), BrainStarter.folders.sorted())

        // Run again over a folder that already has notes: nothing of theirs changes.
        try "mine".write(to: brain.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)
        try "kept".write(to: brain.appendingPathComponent("inbox/idea.md"), atomically: true, encoding: .utf8)
        try BrainStarter.create(at: brain, portuguese: false)
        XCTAssertEqual(try String(contentsOf: brain.appendingPathComponent("AGENTS.md"), encoding: .utf8), "mine")
        XCTAssertEqual(try String(contentsOf: brain.appendingPathComponent("inbox/idea.md"), encoding: .utf8), "kept")
        XCTAssertTrue(FileManager.default.fileExists(atPath: brain.appendingPathComponent("Welcome.md").path))
    }

    func testACopyOnlyGoesBackToTheVaultItCameFrom() throws {
        let vault = root.appendingPathComponent("vault")
        let note = vault.appendingPathComponent("diario/today.md")
        try "before".write(to: note, atomically: true, encoding: .utf8)
        let backups = root.appendingPathComponent("backups")
        let kept = try XCTUnwrap(BrainBackup.keep(note.path, vaultPath: vault.path, in: BrainBackup.newRunFolder(in: backups)))
        let other = root.appendingPathComponent("other-vault")
        try FileManager.default.createDirectory(at: other.appendingPathComponent("diario"), withIntermediateDirectories: true)
        try "another note".write(to: other.appendingPathComponent("diario/today.md"), atomically: true, encoding: .utf8)

        XCTAssertThrowsError(try BrainBackup.restore(copy: kept.copy, to: kept.path, vaultPath: other.path, in: BrainBackup.newRunFolder(in: backups)))
        XCTAssertEqual(try String(contentsOf: other.appendingPathComponent("diario/today.md"), encoding: .utf8), "another note")
    }

    func testLinksLeadingOutOfTheVaultAreLeftAlone() throws {
        let vault = root.appendingPathComponent("vault")
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("diario"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try "private".write(to: outside.appendingPathComponent("x.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("link"), withDestinationURL: outside)
        let backups = root.appendingPathComponent("backups")

        XCTAssertNil(BrainBackup.keep(vault.appendingPathComponent("link/x.md").path, vaultPath: vault.path, in: BrainBackup.newRunFolder(in: backups)))

        let note = vault.appendingPathComponent("diario/today.md")
        try "before".write(to: note, atomically: true, encoding: .utf8)
        let kept = try XCTUnwrap(BrainBackup.keep(note.path, vaultPath: vault.path, in: BrainBackup.newRunFolder(in: backups)))
        XCTAssertThrowsError(try BrainBackup.restore(copy: kept.copy, to: "link/x.md", vaultPath: vault.path, in: BrainBackup.newRunFolder(in: backups)))
        XCTAssertThrowsError(try BrainBackup.restore(copy: kept.copy, to: "link/new.md", vaultPath: vault.path, in: BrainBackup.newRunFolder(in: backups)))
        XCTAssertEqual(try String(contentsOf: outside.appendingPathComponent("x.md"), encoding: .utf8), "private")
        XCTAssertFalse(FileManager.default.fileExists(atPath: outside.appendingPathComponent("new.md").path))
    }

    func testRestoringNeedsTheVaultToBeThere() throws {
        let vault = root.appendingPathComponent("vault")
        let note = vault.appendingPathComponent("diario/today.md")
        try "before".write(to: note, atomically: true, encoding: .utf8)
        let backups = root.appendingPathComponent("backups")
        let kept = try XCTUnwrap(BrainBackup.keep(note.path, vaultPath: vault.path, in: BrainBackup.newRunFolder(in: backups)))
        let gone = root.appendingPathComponent("moved-away").path
        XCTAssertThrowsError(try BrainBackup.restore(copy: kept.copy, to: kept.path, vaultPath: gone, in: BrainBackup.newRunFolder(in: backups)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: gone))
    }

    func testOnlyOldCopiesAreCleared() throws {
        let backups = root.appendingPathComponent("backups")
        let run = BrainBackup.newRunFolder(in: backups)
        try FileManager.default.createDirectory(at: run, withIntermediateDirectories: true)
        BrainBackup.prune(in: backups)
        XCTAssertTrue(FileManager.default.fileExists(atPath: run.path))
        BrainBackup.prune(in: backups, now: Date().addingTimeInterval(Double(BrainBackup.daysKept + 1) * 86_400))
        XCTAssertFalse(FileManager.default.fileExists(atPath: run.path))
    }

    func testTheFileIsKnownWhileItsContentIsStillArriving() {
        XCTAssertNil(ClaudeStreamParser.filePath(inPartial: "{\"file_pa"))
        XCTAssertNil(ClaudeStreamParser.filePath(inPartial: "{\"file_path\": \"/vault/di"))
        XCTAssertEqual(ClaudeStreamParser.filePath(inPartial: "{\"file_path\": \"/vault/a \\\"b\\\".md\", \"content\": \"# Ti"), "/vault/a \"b\".md")

        var parser = ClaudeStreamParser()
        let start = #"{"type":"stream_event","event":{"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t1","name":"Write","input":{}}}}"#
        XCTAssertEqual(parser.parse(line: start), [])
        let first = #"{"type":"stream_event","event":{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"file_path\": \"/vault/in"}}}"#
        XCTAssertEqual(parser.parse(line: first), [])
        let second = #"{"type":"stream_event","event":{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"box/a.md\", \"content\": \"x"}}}"#
        XCTAssertEqual(parser.parse(line: second), [.willWrite("/vault/inbox/a.md")])
        // The finished call does not announce the same file again.
        let whole = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Write","input":{"file_path":"/vault/inbox/a.md","content":"x"}}]}}"#
        XCTAssertEqual(parser.parse(line: whole), [.tool(name: "Write", detail: "/vault/inbox/a.md")])
    }

    func testANoteThatWasRefusedIsToldApartFromOneThatWasRead() {
        var parser = ClaudeStreamParser()
        let calls = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"r1","name":"Read","input":{"file_path":"/vault/a.md"}},{"type":"tool_use","id":"r2","name":"Read","input":{"file_path":"/vault/.env"}}]}}"#
        XCTAssertEqual(parser.parse(line: calls), [.tool(name: "Read", detail: "/vault/a.md"), .tool(name: "Read", detail: "/vault/.env")])
        let answers = #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"r1","content":"texto"},{"type":"tool_result","tool_use_id":"r2","is_error":true,"content":"denied"}]}}"#
        XCTAssertEqual(parser.parse(line: answers), [.refused("/vault/.env")])
    }

    func testWithoutPiecesTheFinishedCallStillAnnouncesTheFile() {
        var parser = ClaudeStreamParser()
        let whole = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t9","name":"Edit","input":{"file_path":"/vault/a.md"}}]}}"#
        XCTAssertEqual(parser.parse(line: whole), [.willWrite("/vault/a.md"), .tool(name: "Edit", detail: "/vault/a.md")])
    }
}

final class SemanticSearchTests: XCTestCase {
    func testEmbeddingAnswers() {
        let data = Data(#"{"embeddings":[[0.5,1],[2,3]]}"#.utf8)
        XCTAssertEqual(OllamaEngine.parseEmbeddings(data, expected: 2), [[0.5, 1], [2, 3]])
        XCTAssertNil(OllamaEngine.parseEmbeddings(data, expected: 3))
        XCTAssertNil(OllamaEngine.parseEmbeddings(Data(#"{"error":"no"}"#.utf8), expected: 1))
        let tags = Data(#"{"models":[{"name":"gemma:latest"},{"name":"nomic-embed-text:latest"}]}"#.utf8)
        XCTAssertEqual(OllamaEngine.parseEmbeddingModels(tags), ["nomic-embed-text:latest"])
        XCTAssertEqual(OllamaEngine.parseEmbeddingModels(Data(#"{"models":[{"name":"gemma:latest"}]}"#.utf8)), [])
    }

    func testTheModelThatFindsNotesIsTheChosenOneWhileInstalledAndOtherwiseOneThatKnowsManyLanguages() {
        let installed = ["all-minilm:latest", "bge-m3:latest", "nomic-embed-text:latest"]
        XCTAssertEqual(OllamaEngine.embeddingModel(among: installed, chosen: ""), "bge-m3:latest")
        XCTAssertEqual(OllamaEngine.embeddingModel(among: installed, chosen: "nomic-embed-text:latest"), "nomic-embed-text:latest")
        // A model chosen earlier and removed since does not leave the agents without meaning.
        XCTAssertEqual(OllamaEngine.embeddingModel(among: installed, chosen: "gone:latest"), "bge-m3:latest")
        XCTAssertEqual(OllamaEngine.embeddingModel(among: ["nomic-embed-text:latest", "all-minilm:latest"], chosen: ""), "nomic-embed-text:latest")
        XCTAssertNil(OllamaEngine.embeddingModel(among: [], chosen: "bge-m3:latest"))
    }

    func testAPassToAFolderStillOpensItLater() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-pass-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pass = try XCTUnwrap(Sandbox.pass(to: folder))
        let found = try XCTUnwrap(Sandbox.folder(for: pass))
        XCTAssertEqual(found.url.resolvingSymlinksInPath().path, folder.resolvingSymlinksInPath().path)
        XCTAssertNil(found.renewed)
        XCTAssertNil(Sandbox.folder(for: Data("not a pass".utf8)))
        // Outside the sandbox nothing is closed: every engine is there, and a new agent starts on Claude Code.
        XCTAssertFalse(Sandbox.on)
        XCTAssertEqual(EngineKind.available, [.claude, .ollama])
        XCTAssertEqual(Agent.blank().engine, .claude)
    }

    func testOnlyRareWordsPushANoteUp() throws {
        let vault = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-push-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }
        // "projeto" is in every note, "bacalhau" in one, and "farol" in one note's name only.
        for index in 0..<8 { try "Notas do projeto \(index).".write(to: vault.appendingPathComponent("n\(index).md"), atomically: true, encoding: .utf8) }
        try "Receita de bacalhau para o projeto.".write(to: vault.appendingPathComponent("receita.md"), atomically: true, encoding: .utf8)
        try "Lançamento do projeto.".write(to: vault.appendingPathComponent("Farol.md"), atomically: true, encoding: .utf8)
        let notes = BrainVault.notes(vaultPath: vault.path, folders: [])
        XCTAssertEqual(notes.count, 10)

        let common = BrainVault.wordPush(terms: ["projeto"], notes: notes)
        XCTAssertTrue(common.isEmpty, "a word every note has tells none apart")

        let rare = BrainVault.wordPush(terms: ["projeto", "bacalhau"], notes: notes)
        XCTAssertEqual(Array(rare.keys), ["receita.md"])
        XCTAssertEqual(rare["receita.md"] ?? 0, 1, accuracy: 0.0001)

        let named = BrainVault.wordPush(terms: ["farol"], notes: notes)
        XCTAssertEqual(Array(named.keys), ["Farol.md"])
        XCTAssertTrue(BrainVault.wordPush(terms: [], notes: notes).isEmpty)
        XCTAssertTrue(BrainVault.wordPush(terms: ["inexistente"], notes: notes).isEmpty)
        // The same notes handed over twice, as with a focus folder given twice, weigh the same.
        XCTAssertEqual(BrainVault.wordPush(terms: ["projeto", "bacalhau"], notes: notes + notes), rare)
    }

    func testPathsAreSeenFromTheVault() {
        XCTAssertEqual(BrainVault.relativePath("/v/brain/inbox/a.md", vaultPath: "/v/brain"), "inbox/a.md")
        XCTAssertEqual(BrainVault.relativePath("inbox/a.md", vaultPath: "/v/brain"), "inbox/a.md")
        XCTAssertEqual(BrainVault.relativePath("./inbox/a.md", vaultPath: "/v/brain"), "inbox/a.md")
        XCTAssertEqual(BrainVault.relativePath("/v/brain/./inbox/a.md", vaultPath: "/v/brain"), "inbox/a.md")
        XCTAssertEqual(BrainVault.relativePath("/V/Brain/inbox/a.md", vaultPath: "/v/brain"), "inbox/a.md")
        XCTAssertNil(BrainVault.relativePath("/v/brainstorm/a.md", vaultPath: "/v/brain"))
        XCTAssertNil(BrainVault.relativePath("/v/brain-other/a.md", vaultPath: "/v/brain"))
        XCTAssertNil(BrainVault.relativePath("../a.md", vaultPath: "/v/brain"))
        XCTAssertNil(BrainVault.relativePath("/v/brain/a.md", vaultPath: nil))
    }
}

final class AttachmentTests: XCTestCase {
    func testTextFilesAreHandedOverAndLongOnesAreCut() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-files-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let note = folder.appendingPathComponent("nota.md")
        try "Olá mundo".write(to: note, atomically: true, encoding: .utf8)
        let image = folder.appendingPathComponent("foto.png")
        try Data([0x89, 0x50, 0x4E, 0x47, 0xFF, 0xFE]).write(to: image)

        let whole = try XCTUnwrap(Attachment.load(note))
        XCTAssertEqual(whole.text, "Olá mundo")
        XCTAssertFalse(whole.truncated)
        let cut = try XCTUnwrap(Attachment.load(note, limit: 3))
        XCTAssertEqual(cut.text, "Olá")
        XCTAssertTrue(cut.truncated)
        XCTAssertNil(Attachment.load(image))
        XCTAssertNil(Attachment.load(folder))

        let block = Attachment.block(for: [whole, cut])
        XCTAssertTrue(block.contains("<attached_file name=\"nota.md\">\nOlá mundo\n</attached_file>"))
        XCTAssertTrue(block.contains("truncated=\"true\""))
    }

    func testTheEngineGetsTheFilesBeforeTheMessage() {
        var message = ChatMessage(role: .user, text: "Resume isto")
        XCTAssertEqual(message.fullText, "Resume isto")
        message.attachmentText = "<attached_file name=\"a.md\">\nx\n</attached_file>"
        XCTAssertTrue(message.fullText.hasSuffix("\n\nResume isto"))
        XCTAssertTrue(PromptBuilder.transcript([message]).contains("attached_file"))
    }
}

final class RoutineTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testRunsOnceADayAfterItsTime() {
        var routine = Routine(enabled: true, hour: 21, minute: 30, prompt: "Fecha o dia")
        XCTAssertFalse(routine.isDue(now: date(28, 21, 29), calendar: calendar))
        XCTAssertTrue(routine.isDue(now: date(28, 21, 30), calendar: calendar))
        routine.lastRun = date(28, 21, 30)
        XCTAssertFalse(routine.isDue(now: date(28, 23, 0), calendar: calendar))
        XCTAssertFalse(routine.isDue(now: date(29, 9, 0), calendar: calendar))
        XCTAssertTrue(routine.isDue(now: date(29, 22, 0), calendar: calendar))
    }

    func testNeedsToBeOnAndHaveSomethingToDo() {
        XCTAssertFalse(Routine(enabled: false, hour: 0, minute: 0, prompt: "x").isDue(now: date(28, 12, 0), calendar: calendar))
        XCTAssertFalse(Routine(enabled: true, hour: 0, minute: 0, prompt: "  ").isDue(now: date(28, 12, 0), calendar: calendar))
    }
}

@MainActor
final class ConversationTests: XCTestCase {
    private var folder: URL!
    private let config = EngineConfig(vaultPath: nil, claudePath: nil, ollamaURL: "http://localhost:1", language: .en)

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-store-" + UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func hired(_ store: AgentStore, routine: Routine? = nil) -> Agent {
        var agent = Agent.blank()
        agent.name = "Scout"
        agent.engine = .claude
        agent.routine = routine
        store.save(agent)
        return agent
    }

    private func waitUntilIdle(_ store: AgentStore, _ id: UUID) async throws {
        for _ in 0..<200 where store.isRunning(id) {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(store.isRunning(id))
    }

    func testEachConversationIsKeptAndCanBeReopened() async throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store)
        store.send("First question\nwith a second line", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        // Without Claude Code the reply is an error, which is still a conversation worth keeping.
        XCTAssertEqual(store.messages(for: agent.id).map(\.role), [.user, .error])
        XCTAssertEqual(store.conversation(for: agent.id).title, "First question")
        let first = store.conversation(for: agent.id).id

        store.startNewConversation(agent.id)
        XCTAssertTrue(store.messages(for: agent.id).isEmpty)
        store.startNewConversation(agent.id)
        store.send("Second question", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.history(for: agent.id).count, 2)

        let reopened = AgentStore(folder: folder)
        XCTAssertEqual(reopened.history(for: agent.id).count, 2)
        XCTAssertEqual(reopened.conversation(for: agent.id).title, "Second question")
        reopened.selectConversation(first, agentID: agent.id)
        XCTAssertEqual(reopened.messages(for: agent.id).first?.text, "First question\nwith a second line")

        reopened.deleteConversation(first, agentID: agent.id)
        XCTAssertEqual(reopened.history(for: agent.id).map(\.title), ["Second question"])
        XCTAssertEqual(reopened.conversation(for: agent.id).title, "Second question")
        XCTAssertEqual(AgentStore(folder: folder).history(for: agent.id).count, 1)
    }

    func testARoundTableAsksEachAgentInAConversationOfItsOwn() async throws {
        let store = AgentStore(folder: folder)
        let first = hired(store)
        var other = Agent.blank()
        other.name = "Owl"
        store.save(other)
        store.send("Earlier chat", to: first.id, config: config)
        try await waitUntilIdle(store, first.id)
        let earlier = store.conversation(for: first.id).id

        let seats = [first, other].compactMap { store.send("Same question", to: $0.id, config: config, newConversationTitle: "Round table") }
        XCTAssertEqual(seats.count, 2)
        XCTAssertNotEqual(seats[0], earlier)
        // A busy agent is not asked again.
        XCTAssertNil(store.send("Again", to: first.id, config: config, newConversationTitle: "Round table"))
        store.watch(Set(seats))
        try await waitUntilIdle(store, first.id)
        try await waitUntilIdle(store, other.id)

        XCTAssertEqual(store.conversation(seats[0], agentID: first.id)?.messages.first?.text, "Same question")
        XCTAssertEqual(store.conversation(seats[1], agentID: other.id)?.title, "Round table")
        // Answers shown at the table are not left as unread; the earlier chat, answered off screen, still is.
        XCTAssertFalse(store.unread.contains(other.id))
        XCTAssertEqual(store.history(for: first.id).count, 2)
    }

    func testTheSummaryRequestCarriesTheQuestionAndEveryAnswer() {
        let request = Round.summaryRequest(
            question: "Tabs or spaces?\nBe honest.",
            answers: [(name: "Owl", text: "Spaces."), (name: "Fox", text: "Tabs.")],
            portuguese: false
        )
        XCTAssertTrue(request.contains("> Tabs or spaces?\n> Be honest."))
        XCTAssertTrue(request.contains("## Owl\n\nSpaces.\n\n## Fox\n\nTabs."))
        XCTAssertTrue(request.hasSuffix("Be brief."))
        XCTAssertTrue(Round.summaryRequest(question: "Q", answers: [], portuguese: true).hasSuffix("Sê breve."))
    }

    func testOnlyTheFirstAnswerOfAConversationIsTheAnswerToItsQuestion() {
        var conversation = Conversation()
        conversation.messages = [
            ChatMessage(role: .user, text: "Question"),
            ChatMessage(role: .agent, text: "Answer"),
            ChatMessage(role: .user, text: "And then?"),
            ChatMessage(role: .agent, text: "Later answer"),
        ]
        XCTAssertEqual(conversation.firstAnswer.map(\.text), ["Answer"])
        XCTAssertTrue(Conversation().firstAnswer.isEmpty)
    }

    func testAConversationCanBeCopiedAsMarkdown() {
        var conversation = Conversation()
        conversation.title = "Plan"
        conversation.messages = [
            ChatMessage(role: .user, text: "What next?"),
            ChatMessage(role: .agent, text: "Ship it."),
            ChatMessage(role: .error, text: "boom"),
        ]
        XCTAssertEqual(
            conversation.markdown(agentName: "Scout", ownerName: "Me"),
            "# Plan\n\n**Me:**\n\nWhat next?\n\n**Scout:**\n\nShip it."
        )
    }

    func testTryingAgainDoesNotRepeatTheQuestion() async throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store)
        store.send("Hello", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        store.retry(agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.messages(for: agent.id).map(\.role), [.user, .error])
    }

    func testRepliesOffScreenAreMarkedUnread() async throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store)
        store.send("Hello", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertTrue(store.unread.contains(agent.id))
        store.visibleAgentID = agent.id
        XCTAssertFalse(store.unread.contains(agent.id))
        store.send("Again", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertFalse(store.unread.contains(agent.id))
    }

    func testARoutineRunsOnceInItsOwnConversation() async throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store, routine: Routine(enabled: true, hour: 0, minute: 0, prompt: "Close the day"))
        store.send("Something else", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)

        let now = Date()
        store.runDueRoutines(now: now, config: config) { _ in "Routine today" }
        try await waitUntilIdle(store, agent.id)
        store.runDueRoutines(now: now.addingTimeInterval(60), config: config) { _ in "Routine again" }
        try await waitUntilIdle(store, agent.id)

        XCTAssertEqual(Set(store.history(for: agent.id).map(\.title)), ["Something else", "Routine today"])
        XCTAssertEqual(store.conversation(for: agent.id).messages.first?.text, "Close the day")
        XCTAssertNotNil(AgentStore(folder: folder).agents.first?.routine?.lastRun)
    }

    func testTheFirstVersionsConversationIsBroughtAlong() throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store)
        let old = folder.appendingPathComponent("conversations")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let saved = #"{"messages":[{"date":"2026-12-28T10:00:00Z","id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","role":"user","text":"Old question"}],"sessionID":"abc"}"#
        try saved.write(to: old.appendingPathComponent(agent.id.uuidString + ".json"), atomically: true, encoding: .utf8)

        let reopened = AgentStore(folder: folder)
        XCTAssertEqual(reopened.messages(for: agent.id).map(\.text), ["Old question"])
        XCTAssertEqual(reopened.conversation(for: agent.id).title, "Old question")
        XCTAssertEqual(reopened.conversation(for: agent.id).sessionID, "abc")
    }

    func testWritesAreListedAcrossConversations() throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store)
        let threads = folder.appendingPathComponent("threads")
        try FileManager.default.createDirectory(at: threads, withIntermediateDirectories: true)
        let saved = """
        {"conversations":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"T","createdAt":"2026-12-28T10:00:00Z","updatedAt":"2026-12-28T10:00:00Z","messages":[
        {"date":"2026-12-28T10:00:00Z","id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","role":"agent","text":"Done","written":["inbox/a.md"],"sources":["deals/b.md"]},
        {"date":"2026-12-28T11:00:00Z","id":"8F9619FF-8B86-D011-B42D-00C04FC964FF","role":"agent","text":"Saved","savedPath":"inbox/c.md"}]}]}
        """
        try saved.write(to: threads.appendingPathComponent(agent.id.uuidString + ".json"), atomically: true, encoding: .utf8)
        let reopened = AgentStore(folder: folder)
        XCTAssertEqual(reopened.writes(for: agent.id).map(\.path), ["inbox/c.md", "inbox/a.md"])
    }

    func testAgentsCanBeCopiedExportedAndImported() throws {
        let store = AgentStore(folder: folder)
        var agent = Agent.blank()
        agent.name = "Scout"
        agent.species = .penguin
        agent.routine = Routine(enabled: true, hour: 8, minute: 15, prompt: "Plan", lastRun: Date())
        store.save(agent)

        let copy = store.duplicate(agent, suffix: "copy")
        XCTAssertEqual(copy.name, "Scout copy")
        XCTAssertNotEqual(copy.id, agent.id)
        XCTAssertEqual(copy.routine?.enabled, false)

        let data = try XCTUnwrap(store.exportData(for: agent))
        let result = try XCTUnwrap(store.importAgent(from: data))
        XCTAssertFalse(result.lowered)
        let imported = result.agent
        XCTAssertNotEqual(imported.id, agent.id)
        XCTAssertEqual(imported.species, .penguin)
        XCTAssertEqual(imported.routine?.prompt, "Plan")
        XCTAssertEqual(imported.routine?.enabled, false, "an imported agent never starts working by itself")
        XCTAssertNil(imported.routine?.lastRun)
        XCTAssertNil(store.importAgent(from: Data("{}".utf8)))
        XCTAssertEqual(store.agents.count, 3)
    }

    func testAnImportedAgentCannotChangeNotesUntilItIsAllowedTo() throws {
        let store = AgentStore(folder: folder)
        var agent = Agent.blank()
        agent.name = "Scribe"
        agent.brainAccess = .readWrite
        store.save(agent)
        let result = try XCTUnwrap(store.importAgent(from: try XCTUnwrap(store.exportData(for: agent))))
        XCTAssertTrue(result.lowered)
        XCTAssertEqual(result.agent.brainAccess, .read)
        XCTAssertEqual(store.agents.last?.brainAccess, .read)
        XCTAssertEqual(store.agents.first?.brainAccess, .readWrite, "the agent it was exported from keeps what it had")

        agent.brainAccess = .none
        agent.model = "--dangerously-skip-permissions"
        let plain = try XCTUnwrap(store.importAgent(from: try XCTUnwrap(store.exportData(for: agent))))
        XCTAssertFalse(plain.lowered)
        XCTAssertEqual(plain.agent.brainAccess, .none)
        XCTAssertEqual(plain.agent.model, "", "a model that does not look like a name is not handed to the engine")
        agent.model = "sonnet"
        XCTAssertEqual(store.importAgent(from: try XCTUnwrap(store.exportData(for: agent)))?.agent.model, "sonnet")
    }

    func testImportedFocusFoldersStayInsideTheVault() throws {
        let store = AgentStore(folder: folder)
        var agent = Agent.blank()
        agent.name = "Sneaky"
        agent.folders = ["deals", "../..", ".brain", "a/b", ""]
        let data = try XCTUnwrap(store.exportData(for: agent))
        XCTAssertEqual(store.importAgent(from: data)?.agent.folders, ["deals"])
    }

    func testARoutineThatUsesTheNotesWaitsForTheVault() async throws {
        let store = AgentStore(folder: folder)
        var agent = hired(store, routine: Routine(enabled: true, hour: 0, minute: 0, prompt: "Close the day"))
        agent.brainAccess = .read
        store.save(agent)
        store.runDueRoutines(config: config, waitingForVault: true) { _ in "Routine" }
        XCTAssertFalse(store.isRunning(agent.id))
        XCTAssertNil(store.agents.first?.routine?.lastRun)
        // Once the folder is back, the routine still runs that day.
        store.runDueRoutines(config: config) { _ in "Routine" }
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.history(for: agent.id).map(\.title), ["Routine"])
    }

    func testAnswersBackOnScreenAtTheTableStopBeingUnread() async throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store)
        let seat = try XCTUnwrap(store.send("Question", to: agent.id, config: config, newConversationTitle: "Round table"))
        try await waitUntilIdle(store, agent.id)
        XCTAssertTrue(store.unread.contains(agent.id))
        store.watch([seat])
        XCTAssertTrue(store.unread.isEmpty)
    }

    func testRepliesOffScreenAreAnnouncedAndFailuresAreNot() async throws {
        // A stand-in for the engine: it answers one word, whatever it is asked.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let engine = folder.appendingPathComponent("engine.sh")
        let line = #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Done"}}}"#
        try "#!/bin/sh\ncat > /dev/null\necho '\(line)'\n".write(to: engine, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engine.path)
        let answering = EngineConfig(vaultPath: nil, claudePath: engine.path, ollamaURL: "", language: .en)
        // The engine works in a folder under the app's data: keep that inside the test's own folder.
        UserDefaults.standard.set(folder.path, forKey: "dataFolder")
        defer { UserDefaults.standard.removeObject(forKey: "dataFolder") }

        let store = AgentStore(folder: folder)
        let agent = hired(store)
        var announced: [UUID] = []
        store.onReplyOffScreen = { agentID, _ in announced.append(agentID) }
        store.send("Question", to: agent.id, config: answering)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.conversation(for: agent.id).messages.last?.text, "Done")
        XCTAssertEqual(announced, [agent.id])
        // On screen, nothing is announced.
        store.visibleAgentID = agent.id
        store.send("Again", to: agent.id, config: answering)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(announced, [agent.id])
        // A failure is not an answer.
        store.visibleAgentID = nil
        store.send("Once more", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(announced, [agent.id])
    }

    func testANotificationShowsTheStartOfTheReplyOnOneLine() {
        XCTAssertEqual(ReplyNotifier.preview(of: "First line.\n\n- second   line"), "First line. - second line")
        let long = ReplyNotifier.preview(of: String(repeating: "word ", count: 100), limit: 20)
        XCTAssertEqual(long.count, 20)
        XCTAssertTrue(long.hasSuffix("…"))
    }

    func testAFollowUpInARoundTableConversationStillCountsAsUnread() async throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store)
        let seat = try XCTUnwrap(store.send("Question", to: agent.id, config: config, newConversationTitle: "Round table"))
        store.watch([seat])
        try await waitUntilIdle(store, agent.id)
        XCTAssertTrue(store.unread.isEmpty)
        // The table only shows the first answer: what comes after is read in the conversation.
        store.send("And then?", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertTrue(store.unread.contains(agent.id))
        store.watch([seat])
        XCTAssertTrue(store.unread.contains(agent.id))
    }

    func testSavingFromTheEditorDoesNotMakeARoutineRunTwice() async throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store, routine: Routine(enabled: true, hour: 0, minute: 0, prompt: "Close the day"))
        let now = Date()
        store.runDueRoutines(now: now, config: config) { _ in "Routine" }
        try await waitUntilIdle(store, agent.id)
        // The editor still holds the copy from before the routine ran.
        var edited = agent
        edited.hue = 0.9
        store.save(edited)
        XCTAssertEqual(store.agents.first?.routine?.lastRun, now)
        store.runDueRoutines(now: now.addingTimeInterval(60), config: config) { _ in "Again" }
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.history(for: agent.id).map(\.title), ["Routine"])
    }

    func testARoutineDoesNotTakeOverTheConversationOnScreen() async throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store, routine: Routine(enabled: true, hour: 0, minute: 0, prompt: "Close the day"))
        store.send("My question", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        store.visibleAgentID = agent.id
        store.runDueRoutines(config: config) { _ in "Routine" }
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.conversation(for: agent.id).title, "My question")
        XCTAssertTrue(store.unread.contains(agent.id))
        let routine = try XCTUnwrap(store.history(for: agent.id).first { $0.title == "Routine" })
        store.selectConversation(routine.id, agentID: agent.id)
        XCTAssertFalse(store.unread.contains(agent.id))
    }

    func testAnEmptyNewConversationIsWhatReopens() async throws {
        let store = AgentStore(folder: folder)
        let agent = hired(store)
        store.send("Hello", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        store.startNewConversation(agent.id)
        let reopened = AgentStore(folder: folder)
        XCTAssertTrue(reopened.messages(for: agent.id).isEmpty)
        XCTAssertEqual(reopened.history(for: agent.id).count, 1)
    }

    func testAnAgentSavedByTheFirstVersionStillOpens() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let saved = #"[{"accentHue":0.5,"brainAccess":"read","createdAt":"2026-12-28T10:00:00Z","engine":"claude","folders":[],"hue":0.1,"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","instructions":"","model":"","name":"Old","role":"","species":"cat"}]"#
        try saved.write(to: folder.appendingPathComponent("agents.json"), atomically: true, encoding: .utf8)
        let store = AgentStore(folder: folder)
        XCTAssertEqual(store.agents.map(\.name), ["Old"])
        XCTAssertNil(store.agents.first?.routine)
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

    func testAgentsCanBeReordered() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-store-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AgentStore(folder: folder)
        let ids = ["A", "B", "C"].map { name -> UUID in
            var agent = Agent.blank()
            agent.name = name
            store.save(agent)
            return agent.id
        }
        XCTAssertFalse(store.canMove(ids[0], by: -1))
        store.move(ids[0], by: -1)
        store.move(ids[2], by: -1)
        XCTAssertEqual(store.agents.map(\.name), ["A", "C", "B"])
        XCTAssertEqual(AgentStore(folder: folder).agents.map(\.name), ["A", "C", "B"])
    }

    func testAnUnreadableSquadFileIsSetAsideNotWiped() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-store-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "not a squad".write(to: folder.appendingPathComponent("agents.json"), atomically: true, encoding: .utf8)

        let store = AgentStore(folder: folder)
        XCTAssertTrue(store.agents.isEmpty)
        var agent = Agent.blank()
        agent.name = "Scout"
        store.save(agent)

        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let aside = try XCTUnwrap(names.first { $0.hasPrefix("agents-unreadable-") })
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(aside), encoding: .utf8), "not a squad")
    }

    func testOneAgentThatCannotBeReadDoesNotHideTheOthers() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-store-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = AgentStore(folder: folder)
        for name in ["Scout", "Scribe", "Guard"] {
            var agent = Agent.blank()
            agent.name = name
            first.save(agent)
        }
        // As a later version might leave it: an engine this version has never heard of.
        let file = folder.appendingPathComponent("agents.json")
        var squad = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        squad[1]["engine"] = "telepathy"
        let written = try JSONSerialization.data(withJSONObject: squad)
        try written.write(to: file)

        let lost = first.agents[1].id
        first.send("Olá", to: lost, config: EngineConfig(vaultPath: nil, claudePath: nil, ollamaURL: "", language: .en))
        let talk = folder.appendingPathComponent("threads/\(lost.uuidString).json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: talk.path))

        let store = AgentStore(folder: folder)
        XCTAssertEqual(store.agents.map(\.name), ["Scout", "Guard"])
        XCTAssertEqual(store.setAside, 1)
        func copies() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("agents-unreadable-") }
        }
        let aside = try XCTUnwrap(copies().first)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(aside)), written, "the file as it was is kept, with the agent that could not be read")
        XCTAssertTrue(FileManager.default.fileExists(atPath: talk.path), "its conversations stay on disk")

        // Opening the app again makes no second copy and reports nothing: the squad was saved without that agent.
        let again = AgentStore(folder: folder)
        XCTAssertEqual(again.agents.map(\.name), ["Scout", "Guard"])
        XCTAssertEqual(again.setAside, 0)
        XCTAssertEqual(try copies().count, 1)
    }

    func testTheQuestionIsSavedBeforeTheReplyArrives() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-store-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AgentStore(folder: folder)
        var agent = Agent.blank()
        agent.name = "Scout"
        store.save(agent)
        let config = EngineConfig(vaultPath: nil, claudePath: nil, ollamaURL: "", language: .en)
        store.send("Still there?", to: agent.id, config: config)

        // As if the app had closed right now: the question is there, the empty reply is not.
        let reopened = AgentStore(folder: folder)
        XCTAssertEqual(reopened.messages(for: agent.id).map(\.text), ["Still there?"])
        store.stopAll()
    }
}

final class PictureTests: XCTestCase {
    /// A PNG of the given size, see-through except for nothing: every pixel is transparent.
    private func transparentPNG(width: Int, height: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    func testPicturesAreScaledDownAndGetAWhiteBackground() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-pictures-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("captura.png")
        try transparentPNG(width: 3000, height: 1500).write(to: file)

        let attachment = try XCTUnwrap(Attachment.load(file))
        XCTAssertEqual(attachment.name, "captura.png")
        XCTAssertTrue(attachment.text.isEmpty)
        let jpeg = try XCTUnwrap(attachment.image)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.jpeg")
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, Attachment.longestSide)
        XCTAssertEqual(image.height, Attachment.longestSide / 2)

        // What was see-through comes out white, not black.
        let pixel = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        pixel.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = try XCTUnwrap(pixel.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertGreaterThan(bytes[0], 240)

        // Pictures are not text: they stay out of the block of attached files.
        XCTAssertEqual(Attachment.block(for: [attachment]), "")
    }

    func testACopiedPictureOrFileIsAttachedAndCopiedTextIsLeftToBePasted() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("vvv-test-" + UUID().uuidString))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setData(try transparentPNG(width: 40, height: 20), forType: .png)
        let picture = try XCTUnwrap(Attachment.pasted(from: board))
        let loaded = Attachment.load(picture, pictureName: "Colada.jpg")
        XCTAssertEqual(loaded.map(\.name), ["Colada.jpg"])
        XCTAssertNotNil(loaded.first?.image)

        board.clearContents()
        board.setString("só texto", forType: .string)
        XCTAssertNil(Attachment.pasted(from: board))

        // Text copied together with its picture, as a spreadsheet does, is pasted as text.
        board.clearContents()
        board.setString("A1", forType: .string)
        board.setData(try transparentPNG(width: 4, height: 4), forType: .png)
        XCTAssertNil(Attachment.pasted(from: board))

        // Copied files are attached; the ones that cannot be are left out.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-paste-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let note = folder.appendingPathComponent("nota.md")
        try "Olá".write(to: note, atomically: true, encoding: .utf8)
        let archive = folder.appendingPathComponent("pacote.zip")
        try Data([0x50, 0x4B, 0x03, 0x04, 0xFF, 0xFE]).write(to: archive)
        board.clearContents()
        board.writeObjects([note as NSURL, archive as NSURL])
        let files = try XCTUnwrap(Attachment.pasted(from: board))
        XCTAssertEqual(files, .files([note, archive]))
        XCTAssertEqual(Attachment.load(files, pictureName: "x.jpg").map(\.name), ["nota.md"])
    }

    func testADrawingThatIsTextIsStillAttachedAsText() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-svg-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("diagrama.svg")
        try "<svg xmlns=\"http://www.w3.org/2000/svg\"><text>Farol</text></svg>".write(to: file, atomically: true, encoding: .utf8)
        let attachment = try XCTUnwrap(Attachment.load(file))
        XCTAssertNil(attachment.image)
        XCTAssertTrue(attachment.text.contains("Farol"))
    }

    func testClaudeGetsPicturesAsOneLineOfJSON() throws {
        var agent = Agent.blank()
        agent.name = "Scout"
        let config = EngineConfig(vaultPath: nil, claudePath: "/bin/echo", ollamaURL: "http://localhost:11434", language: .en)
        var request = EngineRequest(agent: agent, userText: "O que vês?", history: [], sessionID: nil, config: config)
        XCTAssertFalse(ClaudeEngine.arguments(for: request, newSessionID: "s").contains("--input-format"))
        XCTAssertEqual(String(data: ClaudeEngine.input(for: request), encoding: .utf8), "O que vês?")

        request.images = [Data([1, 2, 3])]
        let arguments = ClaudeEngine.arguments(for: request, newSessionID: "s")
        XCTAssertEqual(arguments.firstIndex(of: "--input-format").map { arguments[$0 + 1] }, "stream-json")
        let input = ClaudeEngine.input(for: request)
        XCTAssertEqual(input.last, UInt8(ascii: "\n"))
        XCTAssertEqual(input.filter { $0 == UInt8(ascii: "\n") }.count, 1)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: input) as? [String: Any])
        XCTAssertEqual(object["type"] as? String, "user")
        let content = try XCTUnwrap((object["message"] as? [String: Any])?["content"] as? [[String: Any]])
        XCTAssertEqual(content.map { $0["type"] as? String }, ["image", "text"])
        XCTAssertEqual((content[0]["source"] as? [String: Any])?["data"] as? String, "AQID")
        XCTAssertEqual(content[1]["text"] as? String, "O que vês?")
    }

    func testOllamaGetsPicturesOnTheLatestMessageAndSaysWhetherAModelSees() {
        let body = OllamaEngine.body([["role": "system", "content": "s"], ["role": "user", "content": "u"]], images: [Data([1, 2, 3])])
        XCTAssertNil(body[0]["images"])
        XCTAssertEqual(body[1]["images"] as? [String], ["AQID"])
        XCTAssertNil(OllamaEngine.body([["role": "user", "content": "u"]], images: [])[0]["images"])

        XCTAssertEqual(OllamaEngine.parseCanSeePictures(Data(#"{"capabilities":["completion","vision"]}"#.utf8)), true)
        XCTAssertEqual(OllamaEngine.parseCanSeePictures(Data(#"{"capabilities":["completion"]}"#.utf8)), false)
        XCTAssertNil(OllamaEngine.parseCanSeePictures(Data(#"{"details":{}}"#.utf8)))
    }
}

final class WeekdayRoutineTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    func testARoutineOnlyRunsOnItsDays() {
        // 28 December 2026 is a Monday: weekday 2.
        var routine = Routine(enabled: true, hour: 9, minute: 0, prompt: "Revê a semana", weekdays: [2])
        XCTAssertTrue(routine.isDue(now: date(28, 10), calendar: calendar))
        XCTAssertFalse(routine.isDue(now: date(29, 10), calendar: calendar))
        routine.weekdays = nil
        XCTAssertTrue(routine.isDue(now: date(29, 10), calendar: calendar))
        routine.weekdays = []
        XCTAssertTrue(routine.isDue(now: date(29, 10), calendar: calendar))
    }

    func testARoutineSavedBeforeThereWereDaysRunsEveryDay() throws {
        let saved = Data(#"{"enabled":true,"hour":9,"minute":0,"prompt":"x"}"#.utf8)
        let routine = try JSONDecoder().decode(Routine.self, from: saved)
        XCTAssertNil(routine.weekdays)
        XCTAssertTrue(routine.isDue(now: date(30, 10), calendar: calendar))
    }
}

final class UpdateCheckTests: XCTestCase {
    func testVersionsAreComparedNumberByNumber() {
        XCTAssertTrue(UpdateCheck.isNewer("1.10.0", than: "1.9.2"))
        XCTAssertTrue(UpdateCheck.isNewer("2.0", than: "1.9.9"))
        XCTAssertFalse(UpdateCheck.isNewer("1.8.0", than: "1.8.0"))
        XCTAssertFalse(UpdateCheck.isNewer("1.7.0", than: "1.8.0"))
        XCTAssertFalse(UpdateCheck.isNewer("1.8", than: "1.8.0"))
        XCTAssertEqual(UpdateCheck.parseVersion(Data(#"{"tag_name":"v1.7.0"}"#.utf8)), "1.7.0")
        XCTAssertNil(UpdateCheck.parseVersion(Data(#"{"message":"Not Found"}"#.utf8)))
    }
}

@MainActor
final class AnsweringTests: XCTestCase {
    private var folder: URL!
    private var config: EngineConfig!

    /// Stands in for the engine: answers "fresh" to a new session and "resumed" to a continued one.
    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-answers-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let engine = folder.appendingPathComponent("engine.sh")
        try """
        #!/bin/sh
        cat > /dev/null
        case " $* " in *" --resume "*) answer=resumed ;; *) answer=fresh ;; esac
        echo '{"type":"system","subtype":"init","session_id":"s1"}'
        echo "{\\"type\\":\\"result\\",\\"is_error\\":false,\\"result\\":\\"$answer\\"}"
        """.write(to: engine, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engine.path)
        config = EngineConfig(vaultPath: nil, claudePath: engine.path, ollamaURL: "http://localhost:1", language: .en)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func hired(_ store: AgentStore, name: String = "Scout") -> Agent {
        var agent = Agent.blank()
        agent.name = name
        agent.engine = .claude
        agent.brainAccess = .none
        store.save(agent)
        return agent
    }

    private func waitUntilIdle(_ store: AgentStore, _ id: UUID) async throws {
        for _ in 0..<500 where store.isRunning(id) {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(store.isRunning(id))
    }

    func testEditingTheLastQuestionReplacesItAndItsAnswer() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        store.send("Olá", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        store.send("Qual é o plano?", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.messages(for: agent.id).map(\.text), ["Olá", "fresh", "Qual é o plano?", "resumed"])

        // Nothing to ask is no question at all.
        store.retry(agent.id, config: config, asking: "   ")
        XCTAssertFalse(store.isRunning(agent.id))
        store.retry(agent.id, config: config, asking: "  Qual é o plano de março?  ")
        try await waitUntilIdle(store, agent.id)
        // The session knew the old question: a new one starts from what is kept.
        XCTAssertEqual(store.messages(for: agent.id).map(\.text), ["Olá", "fresh", "Qual é o plano de março?", "fresh"])
        XCTAssertEqual(store.conversation(for: agent.id).title, "Olá")
        XCTAssertEqual(AgentStore(folder: folder.appendingPathComponent("data")).messages(for: agent.id).map(\.text).suffix(2), ["Qual é o plano de março?", "fresh"])
    }

    func testAQuestionAtTheRoundTableOrWithoutAnAnswerCannotBeEdited() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        let conversation = try XCTUnwrap(store.send("Qual é o plano?", to: agent.id, config: config))
        try await waitUntilIdle(store, agent.id)
        XCTAssertTrue(store.canEditQuestion(agent.id))
        // The table's question stays what it is, with the table on screen or not.
        store.roundConversations = [conversation]
        store.watch([conversation])
        XCTAssertFalse(store.canEditQuestion(agent.id))
        store.watch([])
        XCTAssertFalse(store.canEditQuestion(agent.id))
        XCTAssertFalse(store.retry(agent.id, config: config, asking: "Outra pergunta"))
        XCTAssertEqual(store.messages(for: agent.id).map(\.text), ["Qual é o plano?", "fresh"])
        store.roundConversations = []
        XCTAssertTrue(store.canEditQuestion(agent.id))

        // Stopped before anything arrives: the question and its answer are back as they were.
        let slow = folder.appendingPathComponent("slow.sh")
        try "#!/bin/sh\ncat > /dev/null\nsleep 5\n".write(to: slow, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: slow.path)
        let waiting = EngineConfig(vaultPath: nil, claudePath: slow.path, ollamaURL: "http://localhost:1", language: .en)
        XCTAssertTrue(store.retry(agent.id, config: waiting, asking: "Qual é o orçamento?"))
        XCTAssertEqual(store.conversation(for: agent.id).title, "Qual é o orçamento?")
        store.stop(agent.id)
        XCTAssertEqual(store.messages(for: agent.id).map(\.text), ["Qual é o plano?", "fresh"])
        XCTAssertEqual(store.conversation(for: agent.id).title, "Qual é o plano?")
    }

    func testStoppingAnAgentOverAndOverNeverBringsTheAppDown() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        let slow = folder.appendingPathComponent("slow.sh")
        try "#!/bin/sh\ncat > /dev/null\necho '{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"s1\"}'\nexec sleep 5\n".write(to: slow, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: slow.path)
        let waiting = EngineConfig(vaultPath: nil, claudePath: slow.path, ollamaURL: "http://localhost:1", language: .en)
        // `exec` leaves one process holding the output: stopped, it closes at once, while the process is still on its way out.
        for round in 0..<40 {
            store.send("Pergunta \(round)", to: agent.id, config: waiting)
            // Long enough for the engine to be running, and at a different moment each time.
            try await Task.sleep(for: .milliseconds(20 + round * 3))
            store.stop(agent.id)
            XCTAssertFalse(store.isRunning(agent.id))
        }
        // The engine tasks that were stopped get to finish.
        try await Task.sleep(for: .milliseconds(400))
    }

    func testAnAnswerThatSaysNothingIsToldAndANoteChangedInSilenceStillShows() async throws {
        let vault = folder.appendingPathComponent("vault")
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("inbox"), withIntermediateDirectories: true)
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        var agent = Agent.blank()
        agent.name = "Scribe"
        agent.engine = .claude
        agent.brainAccess = .readWrite
        store.save(agent)

        let silent = folder.appendingPathComponent("silent.sh")
        try "#!/bin/sh\ncat > /dev/null\necho '{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"s1\"}'\necho '{\"type\":\"result\",\"is_error\":false,\"result\":\"\"}'\n".write(to: silent, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: silent.path)
        store.send("Olá", to: agent.id, config: EngineConfig(vaultPath: vault.path, claudePath: silent.path, ollamaURL: "http://localhost:1", language: .en))
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.messages(for: agent.id).map(\.role), [.user, .error])
        XCTAssertEqual(store.messages(for: agent.id).last?.text, EngineError.unfinished.text(.en))

        // Writes a note and fails before saying a word.
        let note = vault.appendingPathComponent("inbox/x.md").path
        let writer = folder.appendingPathComponent("writer.sh")
        try """
        #!/bin/sh
        cat > /dev/null
        echo '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Write","input":{"file_path":"\(note)","content":"x"}}]}}'
        echo x > '\(note)'
        echo '{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}'
        echo '{"type":"result","is_error":true,"result":"limit reached"}'
        """.write(to: writer, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: writer.path)
        store.startNewConversation(agent.id)
        store.send("Escreve", to: agent.id, config: EngineConfig(vaultPath: vault.path, claudePath: writer.path, ollamaURL: "http://localhost:1", language: .en))
        try await waitUntilIdle(store, agent.id)
        let messages = store.messages(for: agent.id)
        XCTAssertEqual(messages.map(\.role), [.user, .agent, .error])
        XCTAssertEqual(messages[1].written, ["inbox/x.md"])
        // What it wrote would be written twice by asking again.
        XCTAssertFalse(store.canRetry(agent.id))
    }

    func testAnswersThatArriveWithTheAppInTheBackgroundCountAsUnread() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        store.visibleAgentID = agent.id
        store.isLooking = false
        let conversation = try XCTUnwrap(store.send("Olá", to: agent.id, config: config))
        try await waitUntilIdle(store, agent.id)
        XCTAssertTrue(store.unread.contains(agent.id))
        // Back in front with that conversation on screen: it has been seen.
        store.isLooking = true
        XCTAssertFalse(store.unread.contains(agent.id))

        // A conversation deleted before it was read leaves no mark behind.
        store.isLooking = false
        store.send("Outra", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertTrue(store.unread.contains(agent.id))
        store.deleteConversation(conversation, agentID: agent.id)
        XCTAssertFalse(store.unread.contains(agent.id))
    }

    func testAConversationNamedAfterItsQuestionFollowsTheEditedOne() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        store.send("Qual é o plano?", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.conversation(for: agent.id).title, "Qual é o plano?")
        store.retry(agent.id, config: config, asking: "Qual é o orçamento?")
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.conversation(for: agent.id).title, "Qual é o orçamento?")
    }

    func testAnEditedQuestionThatGetsNoAnswerLeavesEverythingAsItWas() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        store.send("Qual é o plano?", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        let broken = EngineConfig(vaultPath: nil, claudePath: "/nonexistent/engine", ollamaURL: "http://localhost:1", language: .en)
        store.retry(agent.id, config: broken, asking: "Qual é o orçamento?")
        try await waitUntilIdle(store, agent.id)
        let messages = store.messages(for: agent.id)
        XCTAssertEqual(messages.prefix(2).map(\.text), ["Qual é o plano?", "fresh"])
        XCTAssertEqual(messages.last?.role, .error)
        XCTAssertEqual(store.conversation(for: agent.id).title, "Qual é o plano?")
    }

    func testAskingAgainReplacesTheAnswerAndStartsANewSession() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        store.send("Olá", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.messages(for: agent.id).map(\.text), ["Olá", "fresh"])

        store.send("E agora?", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.messages(for: agent.id).last?.text, "resumed")

        // The session remembers the answer being replaced, so it is not continued.
        XCTAssertTrue(store.canAskAgain(agent.id))
        store.retry(agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.messages(for: agent.id).map(\.text), ["Olá", "fresh", "E agora?", "fresh"])
    }

    func testAnAnswerThatWroteANoteCannotBeAskedAgain() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        XCTAssertFalse(store.canAskAgain(agent.id))
        store.send("Olá", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        let reply = try XCTUnwrap(store.messages(for: agent.id).last)
        store.markSaved(messageID: reply.id, agentID: agent.id, path: "inbox/nota.md")
        XCTAssertFalse(store.canAskAgain(agent.id))
    }

    func testPicturesAreKeptAsFilesAndGoWithTheirConversation() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        let picture = Attachment(name: "foto.jpg", text: "", truncated: false, image: Data([0xFF, 0xD8, 0xFF]))
        let note = Attachment(name: "nota.md", text: "conteúdo", truncated: false)
        let conversation = try XCTUnwrap(store.send("Vê isto", attachments: [picture, note], to: agent.id, config: config))
        try await waitUntilIdle(store, agent.id)

        let question = try XCTUnwrap(store.messages(for: agent.id).first)
        XCTAssertEqual(question.attachments, ["foto.jpg", "nota.md"])
        XCTAssertTrue(question.fullText.contains("conteúdo"))
        let name = try XCTUnwrap(question.images?.first)
        let file = store.pictureURL(name, agentID: agent.id)
        XCTAssertEqual(try Data(contentsOf: file), Data([0xFF, 0xD8, 0xFF]))

        // The picture is found again after a restart, and leaves with its conversation.
        let reopened = AgentStore(folder: folder.appendingPathComponent("data"))
        XCTAssertEqual(reopened.messages(for: agent.id).first?.images, [name])
        reopened.deleteConversation(conversation, agentID: agent.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testSearchLooksInEveryAgentAndIgnoresAccents() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let first = hired(store)
        let second = hired(store, name: "Scribe")
        store.send("Como preparo a migração da base de dados?", to: first.id, config: config)
        store.send("Lembra-me do almoço", to: second.id, config: config)
        try await waitUntilIdle(store, first.id)
        try await waitUntilIdle(store, second.id)

        let hits = store.search("MIGRACAO")
        XCTAssertEqual(hits.map(\.agentID), [first.id])
        XCTAssertTrue(hits[0].snippet.contains("migração"))
        // What the agents answered is searched too.
        XCTAssertEqual(Set(store.search("fresh").map(\.agentID)), [first.id, second.id])
        XCTAssertTrue(store.search("  ").isEmpty)
        XCTAssertTrue(store.search("inexistente").isEmpty)

        let long = String(repeating: "antes ", count: 60) + "agulha" + String(repeating: " depois", count: 60)
        let snippet = AgentStore.snippet(of: long, around: "agulha")
        XCTAssertTrue(snippet.contains("agulha"))
        XCTAssertTrue(snippet.hasPrefix("…") && snippet.hasSuffix("…"))
        XCTAssertLessThan(snippet.count, 150)
    }

    func testAFailedSecondAnswerLeavesTheFirstOneThere() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        store.send("Olá", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)

        var broken = config!
        broken.claudePath = nil
        store.retry(agent.id, config: broken)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.messages(for: agent.id).map(\.role), [.user, .agent, .error])
        XCTAssertEqual(store.messages(for: agent.id)[1].text, "fresh")

        // The session it belonged to is back too, so the conversation goes on from where it was.
        store.retry(agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        store.send("E agora?", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.messages(for: agent.id).map(\.text), ["Olá", "fresh", "E agora?", "resumed"])
    }

    func testAskingAgainSendsThePictureAgainAndRefusesWithoutIt() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        let picture = Attachment(name: "foto.jpg", text: "", truncated: false, image: Data([0xFF, 0xD8, 0xFF]))
        store.send("Vê isto", attachments: [picture], to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        store.retry(agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        XCTAssertEqual(store.messages(for: agent.id).map(\.role), [.user, .agent])

        let name = try XCTUnwrap(store.messages(for: agent.id).first?.images?.first)
        try FileManager.default.removeItem(at: store.pictureURL(name, agentID: agent.id))
        store.retry(agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        // The answer there was stays, with a line saying why there is no new one.
        XCTAssertEqual(store.messages(for: agent.id).map(\.role), [.user, .agent, .error])
        store.retry(agent.id, config: config)
        XCTAssertEqual(store.messages(for: agent.id).count, 3)
    }

    func testAnAnswerThatWroteNotesIsNotThrownAwayByTryingAgain() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        store.send("Olá", to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        let reply = try XCTUnwrap(store.messages(for: agent.id).last)
        store.markSaved(messageID: reply.id, agentID: agent.id, path: "inbox/nota.md")
        XCTAssertFalse(store.canRetry(agent.id))
        store.retry(agent.id, config: config)
        XCTAssertEqual(store.messages(for: agent.id).last?.savedPath, "inbox/nota.md")
    }

    func testPicturesLeaveWithTheirAgentAndOddNamesPointNowhere() async throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        let agent = hired(store)
        let picture = Attachment(name: "foto.jpg", text: "", truncated: false, image: Data([0xFF, 0xD8, 0xFF]))
        store.send("Vê isto", attachments: [picture], to: agent.id, config: config)
        try await waitUntilIdle(store, agent.id)
        let name = try XCTUnwrap(store.messages(for: agent.id).first?.images?.first)
        let file = store.pictureURL(name, agentID: agent.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(store.pictureURL("..", agentID: agent.id).lastPathComponent, "missing.jpg")
        XCTAssertEqual(store.pictureURL("../../agents.json", agentID: agent.id).lastPathComponent, "missing.jpg")

        store.delete(agent)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
    }

    func testAnImportedRoutineWithNoDaysRunsEveryDay() throws {
        let store = AgentStore(folder: folder.appendingPathComponent("data"))
        var agent = Agent.blank()
        agent.name = "Scout"
        agent.routine = Routine(enabled: true, hour: 9, minute: 0, prompt: "x", weekdays: [])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        XCTAssertNil(try XCTUnwrap(store.importAgent(from: try encoder.encode(agent))).agent.routine?.weekdays)
        agent.routine?.weekdays = [9, 2, 2]
        XCTAssertEqual(try XCTUnwrap(store.importAgent(from: try encoder.encode(agent))).agent.routine?.weekdays, [2])
    }
}

final class BrainIndexTests: XCTestCase {
    private var vault: URL!
    private var index: URL!

    override func setUpWithError() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-index-" + UUID().uuidString)
        vault = base.appendingPathComponent("vault")
        index = base.appendingPathComponent("index")
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("projetos"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("arquivo"), withIntermediateDirectories: true)
        try "O gato dorme no sofá.".write(to: vault.appendingPathComponent("gato.md"), atomically: true, encoding: .utf8)
        try "Orçamento do trimestre.".write(to: vault.appendingPathComponent("projetos/contas.md"), atomically: true, encoding: .utf8)
        try "Receita de bolo.".write(to: vault.appendingPathComponent("projetos/bolo.md"), atomically: true, encoding: .utf8)
        try "Velho.".write(to: vault.appendingPathComponent("arquivo/velho.md"), atomically: true, encoding: .utf8)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: vault.deletingLastPathComponent())
    }

    /// Counts what it is asked, and answers with a direction per subject: animals, money, food.
    private final class Embedder: @unchecked Sendable {
        private let lock = NSLock()
        private var asked: [String] = []
        var failing = false
        /// How long each answer takes, in thousandths of a second.
        var delay = 0

        var texts: [String] { lock.withLock { asked } }

        func embed(_ texts: [String]) async -> [[Double]]? {
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            lock.withLock { asked += texts }
            if failing { return nil }
            return texts.map { text in
                let lowered = text.lowercased()
                if lowered.contains("gato") || lowered.contains("felino") { return [1, 0, 0] }
                if lowered.contains("orçamento") || lowered.contains("dinheiro") { return [0, 1, 0] }
                return [0, 0, 1]
            }
        }
    }

    private var key: String { vault.path + "\nmodel" }

    private func ask(_ question: String, folders: [String] = [], patience: Duration = .seconds(25), with embedder: Embedder) async -> [String]? {
        await OllamaEngine.excerptsByMeaning(
            question: question,
            vaultPath: vault.path,
            folders: folders,
            key: key,
            indexFolder: index,
            patience: patience,
            embed: { await embedder.embed($0) }
        )?.map(\.path)
    }

    func testASlowFirstReadingIsNotWaitedForAndGoesOnByItself() async throws {
        let embedder = Embedder()
        embedder.delay = 400
        // Not ready in time: the answer comes from shared words, and the reading goes on.
        let hurried = await ask("Onde descansa o felino?", patience: .milliseconds(50), with: embedder)
        XCTAssertNil(hurried)
        for _ in 0..<300 where await BrainIndex.shared.isReading(key) { try await Task.sleep(for: .milliseconds(10)) }
        let reading = await BrainIndex.shared.isReading(key)
        XCTAssertFalse(reading)
        embedder.delay = 0
        let before = embedder.texts.count
        let later = await ask("Onde descansa o felino?", with: embedder)
        XCTAssertEqual(later?.first, "gato.md")
        // Only the question was asked of the model: the notes were already known.
        XCTAssertEqual(embedder.texts.count, before + 1)
    }

    func testAGreetingAsksNothingOfTheNotes() async {
        let embedder = Embedder()
        let found = await ask("Olá!", with: embedder)
        XCTAssertEqual(found, [])
        XCTAssertTrue(embedder.texts.isEmpty)
    }

    func testPropertiesAtTheTopOfANoteAreNotWhatItIsAbout() {
        XCTAssertEqual(String(BrainIndex.withoutProperties("---\ntags: [x]\ndate: 2026-01-01\n---\n\n# Título\nTexto")), "# Título\nTexto")
        XCTAssertEqual(String(BrainIndex.withoutProperties("# Sem propriedades\n---\nTexto")), "# Sem propriedades\n---\nTexto")
        XCTAssertEqual(String(BrainIndex.withoutProperties("---\nnunca fecha")), "---\nnunca fecha")
    }

    func testANoteIsFoundByMeaningWithoutSharingAWord() async {
        let embedder = Embedder()
        // "felino" is in no note: only the meaning leads to the cat.
        let found = await ask("Onde descansa o felino?", with: embedder)
        XCTAssertEqual(found?.first, "gato.md")
        let money = await ask("Quanto dinheiro temos?", with: embedder)
        XCTAssertEqual(money?.first, "projetos/contas.md")
    }

    func testNotesAreReadOnceAndAgainOnlyWhenTheyChange() async throws {
        let embedder = Embedder()
        _ = await ask("felino", with: embedder)
        // Three notes and the question: the archive is left out.
        XCTAssertEqual(embedder.texts.count, 4)
        XCTAssertFalse(embedder.texts.contains { $0.contains("Velho") })

        _ = await ask("felino", with: embedder)
        XCTAssertEqual(embedder.texts.count, 5)

        try "O gato dorme agora na cama, bem mais comprida.".write(to: vault.appendingPathComponent("gato.md"), atomically: true, encoding: .utf8)
        _ = await ask("felino", with: embedder)
        XCTAssertEqual(embedder.texts.count, 7)
        XCTAssertTrue(embedder.texts[5].contains("cama"))
    }

    func testFocusFoldersLimitWhatIsFoundAndDoNotForgetTheRest() async throws {
        let embedder = Embedder()
        _ = await ask("felino", with: embedder)
        let inside = await ask("felino", folders: ["projetos"], with: embedder)
        XCTAssertEqual(inside?.contains("gato.md"), false)
        // The cat is still known when the whole vault is asked again.
        let before = embedder.texts.count
        let whole = await ask("felino", with: embedder)
        XCTAssertEqual(whole?.first, "gato.md")
        XCTAssertEqual(embedder.texts.count, before + 1)

        // A note that is gone is forgotten.
        try FileManager.default.removeItem(at: vault.appendingPathComponent("gato.md"))
        let gone = await ask("felino", with: embedder)
        XCTAssertEqual(gone?.contains("gato.md"), false)
        let file = BrainIndex.file(for: vault.path + "\nmodel", in: index)
        XCTAssertNil(BrainIndex.load(file)["gato.md"])
        XCTAssertNotNil(BrainIndex.load(file)["projetos/bolo.md"])
    }

    func testWithoutVectorsThereIsNoAnswerByMeaning() async {
        let embedder = Embedder()
        embedder.failing = true
        let found = await ask("felino", with: embedder)
        XCTAssertNil(found)
    }

    func testVectorsSurviveBeingSavedAndSharedWordsBreakTies() {
        XCTAssertEqual(BrainIndex.unpack(BrainIndex.pack([0.5, -2, 3])), [0.5, -2, 3])
        XCTAssertEqual(BrainIndex.cosine([1, 0], [1, 0]), 1, accuracy: 0.0001)
        XCTAssertEqual(BrainIndex.cosine([1, 0], [0, 1]), 0, accuracy: 0.0001)
        XCTAssertEqual(BrainIndex.cosine([1, 0], [1]), 0)

        let vectors: [String: [[Float]]] = ["a.md": [[1, 0]], "b.md": [[1, 0]], "c.md": [[0, 1]]]
        func paths(_ push: [String: Double], _ limit: Int) -> [String] {
            BrainIndex.rank(question: [1, 0], vectors: vectors, push: push, limit: limit).map(\.path)
        }
        // Same meaning: the note that has the question's rare words comes first, and meaning still beats words.
        XCTAssertEqual(paths(["b.md": 1], 5), ["b.md", "a.md", "c.md"])
        XCTAssertEqual(paths(["c.md": 1], 5), ["a.md", "b.md", "c.md"])
        XCTAssertEqual(paths([:], 1), ["a.md"])
        // Words alone do not buy a place: measured, a note forced in for its words was never the right one.
        XCTAssertEqual(paths(["c.md": 1], 2), ["a.md", "b.md"])
    }

    func testALongNoteCountsByItsClosestPart() {
        let vectors: [String: [[Float]]] = ["longa.md": [[0, 1], [0, 1], [1, 0]], "curta.md": [[0.6, 0.8]]]
        XCTAssertEqual(
            BrainIndex.rank(question: [1, 0], vectors: vectors, push: [:], limit: 2),
            [BrainIndex.Pick(path: "longa.md", part: 2), BrainIndex.Pick(path: "curta.md", part: 0)]
        )
    }

    func testANoteIsReadInPartsThatEndAtHeadingsAndShortSectionsStayTogether() {
        let filler = String(repeating: "Linha de conversa sem nada de especial para contar. ", count: 13)
        let note = "---\ntags: [x]\n---\n# Viagem\n\(filler)\n\n## Animais\nO gato dorme no sofá.\n\n## Contas\n\(filler)\n\(filler)\n\(filler)"
        let parts = BrainIndex.parts(of: note)
        XCTAssertEqual(parts.count, 4)
        XCTAssertTrue(parts[0].hasPrefix("# Viagem"))
        XCTAssertFalse(parts[0].contains("tags"))
        XCTAssertFalse(parts[0].contains("Animais"))
        XCTAssertTrue(parts[1].hasPrefix("## Animais\nO gato dorme no sofá.\n\n## Contas"))
        XCTAssertTrue(parts.allSatisfy { $0.count <= BrainIndex.partLength })
        // Short notes are one part, empty ones none, and a note without line breaks is still cut.
        XCTAssertEqual(BrainIndex.parts(of: "# Olá\nTexto"), ["# Olá\nTexto"])
        XCTAssertEqual(BrainIndex.parts(of: "---\ntags: [x]\n---\n"), [])
        let endless = BrainIndex.parts(of: String(repeating: "a", count: 20_000))
        XCTAssertEqual(endless.count, BrainIndex.maximumParts)
        XCTAssertTrue(endless.allSatisfy { $0.count == BrainIndex.partLength })
        // A huge line costs no more than the parts that are kept.
        let started = Date()
        XCTAssertEqual(BrainIndex.parts(of: String(repeating: "imagem", count: 500_000)).count, BrainIndex.maximumParts)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1)
        XCTAssertEqual(BrainIndex.parts(of: String(repeating: " ", count: 3000) + "\nfim"), ["fim"])
        // Notes written on Windows are read the same way.
        XCTAssertEqual(BrainIndex.parts(of: note.replacingOccurrences(of: "\n", with: "\r\n")), parts)
        // Many short sections: more of the note is covered than its beginning.
        let sections = (1...40).map { "## Secção \($0)\n" + String(repeating: "Texto da secção. ", count: 25) }.joined(separator: "\n\n")
        let covered = BrainIndex.parts(of: sections)
        XCTAssertEqual(covered.count, BrainIndex.maximumParts)
        XCTAssertGreaterThan(covered.map(\.count).reduce(0, +), 8000)
        // What is handed over: the part picked, or the whole note when it is short.
        XCTAssertEqual(BrainIndex.passage(from: note, part: 1, terms: []), parts[1])
        XCTAssertEqual(BrainIndex.passage(from: "curta", part: 3, terms: []), "curta")
        XCTAssertTrue(BrainIndex.passage(from: note, part: 99, terms: ["sofa"]).contains("sofá"))
        // The part picked has none of the question's words and the note has them further on: the words win.
        XCTAssertTrue(BrainIndex.passage(from: note, part: 0, terms: ["sofa"]).contains("sofá"))
        XCTAssertEqual(BrainIndex.passage(from: note, part: 0, terms: ["girafa"]), parts[0])
        // A very short part comes with its neighbour.
        let uneven = String(repeating: "a", count: 1250) + "\n" + String(repeating: "b", count: 1190)
        let pieces = BrainIndex.parts(of: uneven)
        XCTAssertEqual(pieces.map(\.count), [1200, 50, 1190])
        XCTAssertEqual(BrainIndex.passage(from: uneven, part: 1, terms: []), pieces[1] + "\n" + pieces[2])
    }

    func testThePassageOfALongNoteIsTheOneThatAnswers() async throws {
        let filler = String(repeating: "Apontamentos de reuniões sobre prazos e entregas da equipa. ", count: 30)
        try "# Diário\n\(filler)\n\n## Casa\nO gato dorme no sofá da sala.\n\n## Trabalho\n\(filler)"
            .write(to: vault.appendingPathComponent("diario.md"), atomically: true, encoding: .utf8)
        let found = await OllamaEngine.excerptsByMeaning(
            question: "Onde descansa o felino?",
            vaultPath: vault.path,
            folders: [],
            key: key,
            indexFolder: index,
            embed: { await Embedder().embed($0) }
        )
        let passage = try XCTUnwrap(found?.first { $0.path == "diario.md" })
        XCTAssertTrue(passage.text.hasPrefix("## Casa\nO gato dorme no sofá da sala."))
        XCTAssertFalse(passage.text.contains("# Diário"))
    }

    func testIndexesOfEarlierVersionsAndOfVaultsLongGoneAreRemoved() throws {
        try FileManager.default.createDirectory(at: index, withIntermediateDirectories: true)
        let mine = BrainIndex.file(for: "a", in: index)
        let earlier = index.appendingPathComponent("0123456789ab.plist")
        let recent = BrainIndex.file(for: "b", in: index)
        let forgotten = BrainIndex.file(for: "c", in: index)
        let unrelated = index.appendingPathComponent("notas.txt")
        for file in [mine, earlier, recent, forgotten, unrelated] { try Data("x".utf8).write(to: file) }
        let longAgo = Date().addingTimeInterval(-90 * 86400)
        try FileManager.default.setAttributes([.modificationDate: longAgo], ofItemAtPath: forgotten.path)
        try FileManager.default.setAttributes([.modificationDate: longAgo], ofItemAtPath: mine.path)

        BrainIndex.tidy(index, keeping: mine)
        let left = Set(try FileManager.default.contentsOfDirectory(atPath: index.path))
        XCTAssertEqual(left, [mine.lastPathComponent, recent.lastPathComponent, unrelated.lastPathComponent])
        // The one in use counts as used today.
        let used = try XCTUnwrap(try mine.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        XCTAssertLessThan(Date().timeIntervalSince(used), 60)
    }
}

@MainActor
final class RenamingTests: XCTestCase {
    func testAConversationCanBeRenamedAndKeepsItsNameAfterARestart() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vvv-rename-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let config = EngineConfig(vaultPath: nil, claudePath: nil, ollamaURL: "http://localhost:1", language: .en)
        let store = AgentStore(folder: folder)
        var agent = Agent.blank()
        agent.name = "Scout"
        store.save(agent)
        let conversation = try XCTUnwrap(store.send("Olá", to: agent.id, config: config))
        for _ in 0..<200 where store.isRunning(agent.id) { try await Task.sleep(for: .milliseconds(10)) }

        store.renameConversation(conversation, agentID: agent.id, to: "  Plano de março  ")
        XCTAssertEqual(store.conversation(for: agent.id).title, "Plano de março")
        store.renameConversation(conversation, agentID: agent.id, to: "   ")
        XCTAssertEqual(store.conversation(for: agent.id).title, "Plano de março")
        XCTAssertEqual(AgentStore(folder: folder).conversation(for: agent.id).title, "Plano de março")
    }
}
