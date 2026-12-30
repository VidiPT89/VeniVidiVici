import Foundation

/// Reads from and writes to the Second Brain: a folder of Markdown notes.
enum BrainVault {
    struct Excerpt: Equatable {
        let path: String
        let text: String
    }

    /// Folders that are never searched: tooling, templates and the archive.
    static let skippedFolders: Set<String> = ["arquivo", "archive", "templates", "node_modules"]

    static func topLevelFolders(vaultPath: String) -> [String] {
        let url = URL(fileURLWithPath: vaultPath)
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return contents
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(\.lastPathComponent)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// The vault's own rules, when it has a CLAUDE.md or AGENTS.md at the root.
    static func constitution(vaultPath: String, limit: Int = 9000) -> String? {
        for name in ["CLAUDE.md", "AGENTS.md"] {
            let url = URL(fileURLWithPath: vaultPath).appendingPathComponent(name)
            if let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty {
                return String(text.prefix(limit))
            }
        }
        return nil
    }

    // MARK: Search

    static func keywords(in query: String) -> [String] {
        let folded = fold(query)
        let words = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        var seen = Set<String>()
        return words.filter { $0.count >= 4 && !stopWords.contains($0) && seen.insert($0).inserted }
    }

    struct Candidate: Equatable {
        let excerpt: Excerpt
        /// How often the question's words appear in the note and its name.
        let score: Int
    }

    /// Every note in the vault, or in the focus folders, without reading any of them.
    static func notes(vaultPath: String, folders: [String]) -> [BrainIndex.Note] {
        let root = URL(fileURLWithPath: vaultPath)
        let roots = folders.isEmpty ? [root] : folders.map { root.appendingPathComponent($0) }
        var found: [BrainIndex.Note] = []
        for start in roots {
            guard let walker = FileManager.default.enumerator(
                at: start,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let url as URL in walker {
                if skippedFolders.contains(url.lastPathComponent.lowercased()) {
                    walker.skipDescendants()
                    continue
                }
                guard url.pathExtension.lowercased() == "md",
                      let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let size = values.fileSize, size > 0 else { continue }
                found.append(BrainIndex.Note(
                    path: relativePath(of: url, in: root),
                    url: url,
                    modified: values.contentModificationDate?.timeIntervalSince1970 ?? 0,
                    size: size
                ))
            }
        }
        return found
    }

    /// The notes that share words with the question, best first.
    static func candidates(query: String, vaultPath: String, folders: [String], limit: Int) -> [Candidate] {
        let terms = keywords(in: query)
        return scored(terms: terms, vaultPath: vaultPath, folders: folders)
            .sorted { $0.score == $1.score ? $0.path < $1.path : $0.score > $1.score }
            .prefix(limit)
            .map { Candidate(excerpt: Excerpt(path: $0.path, text: passage(from: $0.text, terms: terms)), score: $0.score) }
    }

    /// How often the question's words appear in each note that has any of them.
    static func wordScores(query: String, vaultPath: String, folders: [String]) -> [String: Int] {
        var scores: [String: Int] = [:]
        for note in scored(terms: keywords(in: query), vaultPath: vaultPath, folders: folders) {
            scores[note.path] = max(scores[note.path] ?? 0, note.score)
        }
        return scores
    }

    private static func scored(terms: [String], vaultPath: String, folders: [String]) -> [(score: Int, path: String, text: String)] {
        guard !terms.isEmpty else { return [] }
        let root = URL(fileURLWithPath: vaultPath)
        let roots = folders.isEmpty ? [root] : folders.map { root.appendingPathComponent($0) }

        var scored: [(score: Int, path: String, text: String)] = []
        for start in roots {
            guard let walker = FileManager.default.enumerator(
                at: start,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let url as URL in walker {
                if skippedFolders.contains(url.lastPathComponent.lowercased()) {
                    walker.skipDescendants()
                    continue
                }
                guard url.pathExtension.lowercased() == "md",
                      let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                let name = fold(url.deletingPathExtension().lastPathComponent)
                let body = fold(text)
                var score = 0
                for term in terms {
                    if name.contains(term) { score += 6 }
                    score += min(occurrences(of: term, in: body), 5)
                }
                if score > 0 {
                    scored.append((score, relativePath(of: url, in: root), text))
                }
            }
        }
        return scored
    }

    /// Orders candidates by how close their meaning is to the question, with the shared words as a tiebreaker.
    /// `vectors` holds the question first, then one vector per candidate.
    static func rerank(_ candidates: [Candidate], vectors: [[Double]], limit: Int) -> [Excerpt] {
        guard vectors.count == candidates.count + 1, let question = vectors.first else {
            return Array(candidates.prefix(limit).map(\.excerpt))
        }
        let best = Double(candidates.map(\.score).max() ?? 1)
        let ranked = candidates.enumerated().map { index, candidate -> (Double, Int) in
            let meaning = cosine(question, vectors[index + 1])
            return (meaning + 0.08 * Double(candidate.score) / max(best, 1), index)
        }
        return ranked
            .sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 > $1.0 }
            .prefix(limit)
            .map { candidates[$0.1].excerpt }
    }

    static func cosine(_ left: [Double], _ right: [Double]) -> Double {
        guard left.count == right.count, !left.isEmpty else { return 0 }
        var dot = 0.0, leftLength = 0.0, rightLength = 0.0
        for index in left.indices {
            dot += left[index] * right[index]
            leftLength += left[index] * left[index]
            rightLength += right[index] * right[index]
        }
        guard leftLength > 0, rightLength > 0 else { return 0 }
        return dot / (leftLength.squareRoot() * rightLength.squareRoot())
    }

    static func passage(from text: String, terms: [String], length: Int = 1100) -> String {
        guard text.count > length else { return text }
        let folded = fold(text)
        var start = text.startIndex
        for term in terms {
            if let hit = folded.range(of: term) {
                let offset = folded.distance(from: folded.startIndex, to: hit.lowerBound)
                let begin = max(0, min(offset - length / 4, text.count - length))
                start = text.index(text.startIndex, offsetBy: begin)
                break
            }
        }
        let end = text.index(start, offsetBy: length, limitedBy: text.endIndex) ?? text.endIndex
        return String(text[start..<end])
    }

    // MARK: Writing

    enum SaveError: LocalizedError {
        case noVault

        var errorDescription: String? { "The Second Brain folder was not found." }
    }

    /// Saves a note in the vault's inbox and returns its vault-relative path.
    /// Never replaces a file: an existing name gets a numeric suffix.
    @discardableResult
    static func saveToInbox(text: String, agentName: String, vaultPath: String, date: Date = Date()) throws -> String {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: vaultPath, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw SaveError.noVault
        }
        let inbox = URL(fileURLWithPath: vaultPath).appendingPathComponent("inbox")
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: date)

        let title = noteTitle(from: text)
        let base = "\(day)-\(slug(agentName))-\(slug(title))"
        var url = inbox.appendingPathComponent(base + ".md")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = inbox.appendingPathComponent("\(base)-\(counter).md")
            counter += 1
        }

        let note = """
        ---
        tags: [inbox]
        date: \(day)
        source: VeniVidiVici
        agent: \(agentName)
        ---

        # \(title)

        \(text.trimmingCharacters(in: .whitespacesAndNewlines))

        """
        try note.write(to: url, atomically: true, encoding: .utf8)
        return "inbox/" + url.lastPathComponent
    }

    static func noteTitle(from text: String) -> String {
        let firstLine = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#*-_> `").union(.whitespaces)) }
            .first { !$0.isEmpty } ?? "Note"
        let words = firstLine.split(separator: " ").prefix(8).joined(separator: " ")
        return String(words.prefix(70))
    }

    static func slug(_ text: String) -> String {
        let folded = fold(text)
        let pieces = folded.split { !$0.isLetter && !$0.isNumber }.prefix(6)
        let joined = pieces.joined(separator: "-")
        return joined.isEmpty ? "note" : String(joined.prefix(48))
    }

    // MARK: Helpers

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }

    private static func occurrences(of term: String, in text: String) -> Int {
        var count = 0
        var searchStart = text.startIndex
        while count < 5, let hit = text.range(of: term, range: searchStart..<text.endIndex) {
            count += 1
            searchStart = hit.upperBound
        }
        return count
    }

    /// A path inside the vault as the vault sees it. Nil when it points somewhere else.
    static func relativePath(_ path: String, vaultPath: String?) -> String? {
        guard let vaultPath, !path.isEmpty else { return nil }
        // A path that climbs with ".." could end anywhere, whatever it starts with.
        guard !path.split(separator: "/").contains("..") else { return nil }
        guard path.hasPrefix("/") else { return path }
        let roots = [vaultPath, URL(fileURLWithPath: vaultPath).resolvingSymlinksInPath().path]
        for root in roots where path.hasPrefix(root + "/") {
            return String(path.dropFirst(root.count + 1))
        }
        return nil
    }

    private static func relativePath(of url: URL, in root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath) else { return url.lastPathComponent }
        return String(path.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static let stopWords: Set<String> = [
        "about", "also", "com", "como", "dessa", "desse", "does", "para", "pelo", "pela", "from", "have",
        "isso", "isto", "mais", "muito", "onde", "quais", "qual", "quando", "quero", "sobre", "that",
        "this", "what", "when", "where", "which", "with", "will", "your", "esta", "este", "estou",
        "tenho", "fazer", "podes", "pode", "preciso", "there", "their", "would", "could", "should",
        "minha", "meus", "minhas", "numa", "uma", "umas", "been", "were", "they", "them", "then",
    ]
}
