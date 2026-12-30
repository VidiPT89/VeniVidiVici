import CryptoKit
import Foundation

/// Remembers what each note of the Second Brain is about, as a vector, so a local model
/// can be handed the notes closest in meaning to a question, whatever words they use.
/// Only notes that are new or changed are read again.
actor BrainIndex {
    static let shared = BrainIndex()

    /// A note as it is on disk, without its content.
    struct Note: Equatable {
        let path: String
        let url: URL
        let modified: Double
        let size: Int
    }

    struct Entry: Codable, Equatable {
        var modified: Double
        var size: Int
        /// The vector, as 32-bit numbers one after the other.
        var vector: Data
    }

    /// Above this many notes the index is not built: the first pass would take too long.
    static let maximumNotes = 5000
    static let batch = 16

    /// How many batches go by between two saves, so quitting half way does not lose the work done.
    static let batchesPerSave = 10

    typealias Embed = @Sendable ([String]) async -> [[Double]]?

    /// What is known of each vault and model, kept between questions.
    private var known: [String: [String: Entry]] = [:]
    /// The reading going on for each vault and model, and how far it has gone.
    private var reading: [String: Task<Void, Never>] = [:]
    private var state: [String: (done: Int, total: Int)] = [:]

    /// The vector of every note in `notes`, reading first the ones that are new or changed.
    /// The reading goes on in the background and is shared by everyone asking: whoever asked waits
    /// for it up to `patience`, and stops waiting at once when cancelled. Nil when the vectors are
    /// not all there yet, or could not be made.
    func vectors(
        for notes: [Note],
        folders: [String],
        key: String,
        folder: URL,
        patience: Duration = .seconds(25),
        embed: @escaping Embed,
        progress: @escaping @Sendable (_ done: Int, _ total: Int) -> Void
    ) async -> [String: [Float]]? {
        let file = folder.appendingPathComponent(Self.name(for: key) + ".plist")
        if known[key] == nil { known[key] = Self.load(file) }
        forget(notes: notes, folders: folders, key: key, file: file)

        let deadline = ContinuousClock.now + patience
        var started = false
        while true {
            let entries = known[key] ?? [:]
            let stale = notes.filter { note in
                guard let entry = entries[note.path] else { return true }
                return entry.modified != note.modified || entry.size != note.size
            }
            if stale.isEmpty {
                var vectors: [String: [Float]] = [:]
                for note in notes {
                    if let entry = entries[note.path] { vectors[note.path] = Self.unpack(entry.vector) }
                }
                return vectors
            }
            if reading[key] == nil {
                // The reading this question started ended and notes are still missing: it failed.
                if started { return nil }
                started = true
                state[key] = (0, stale.count)
                reading[key] = Task { [weak self] in
                    await self?.read(stale, key: key, file: file, embed: embed)
                }
            }
            if let now = state[key], now.total > 0 { progress(now.done, now.total) }
            if Task.isCancelled || ContinuousClock.now >= deadline { return nil }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    /// Reads the notes in batches, keeping what was learned as it goes.
    private func read(_ stale: [Note], key: String, file: URL, embed: Embed) async {
        var batches = 0
        for start in stride(from: 0, to: stale.count, by: Self.batch) {
            let group = Array(stale[start..<min(start + Self.batch, stale.count)])
            let texts = await Task.detached { group.map { Self.text(of: $0) } }.value
            guard let found = await embed(texts), found.count == group.count else { break }
            for (note, vector) in zip(group, found) {
                known[key, default: [:]][note.path] = Entry(modified: note.modified, size: note.size, vector: Self.pack(vector))
            }
            state[key]?.done += group.count
            batches += 1
            if batches % Self.batchesPerSave == 0 { Self.save(known[key] ?? [:], to: file) }
        }
        if batches > 0 { Self.save(known[key] ?? [:], to: file) }
        reading[key] = nil
    }

    /// Notes that are gone from the folders being looked at are forgotten.
    private func forget(notes: [Note], folders: [String], key: String, file: URL) {
        guard reading[key] == nil, var entries = known[key] else { return }
        let present = Set(notes.map(\.path))
        let gone = entries.keys.filter { path in
            guard !present.contains(path) else { return false }
            return folders.isEmpty || folders.contains(String(path.split(separator: "/").first ?? ""))
        }
        guard !gone.isEmpty else { return }
        for path in gone { entries[path] = nil }
        known[key] = entries
        Self.save(entries, to: file)
    }

    #if DEBUG
    /// Whether notes are still being read for this vault and model. Only the tests ask.
    func isReading(_ key: String) -> Bool {
        reading[key] != nil
    }
    #endif

    /// What stands for a note: its name and how it begins, past the properties at the top.
    static func text(of note: Note, length: Int = 1500) -> String {
        let name = note.url.deletingPathExtension().lastPathComponent
        let body = (try? String(contentsOf: note.url, encoding: .utf8)) ?? ""
        return name + "\n" + String(withoutProperties(body).prefix(length))
    }

    /// The note without the block of properties some notes open with, between two lines of dashes.
    static func withoutProperties(_ text: String) -> Substring {
        guard text.hasPrefix("---\n"), let end = text.range(of: "\n---", range: text.index(text.startIndex, offsetBy: 3)..<text.endIndex) else {
            return Substring(text)
        }
        let rest = text[end.upperBound...]
        // Only a real block: the closing dashes end their line.
        guard rest.isEmpty || rest.hasPrefix("\n") else { return Substring(text) }
        return rest.drop { $0.isNewline }
    }

    static func pack(_ vector: [Double]) -> Data {
        vector.map { Float($0) }.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    static func unpack(_ data: Data) -> [Float] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    /// A file name that tells one vault and one model from another, without showing the path.
    static func name(for key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    static func load(_ file: URL) -> [String: Entry] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        // An index that cannot be read is only a cache: it is built again.
        return (try? PropertyListDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    static func save(_ entries: [String: Entry], to file: URL) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    static func cosine(_ left: [Float], _ right: [Float]) -> Double {
        guard left.count == right.count, !left.isEmpty else { return 0 }
        var dot: Float = 0, leftLength: Float = 0, rightLength: Float = 0
        for index in left.indices {
            dot += left[index] * right[index]
            leftLength += left[index] * left[index]
            rightLength += right[index] * right[index]
        }
        guard leftLength > 0, rightLength > 0 else { return 0 }
        return Double(dot / (leftLength.squareRoot() * rightLength.squareRoot()))
    }

    /// The notes to hand over, best first: closest in meaning, with shared words as a small push.
    /// No note is left out for scoring low: how far apart scores fall depends on the model and the language.
    /// The note that shares most words with the question always has a place: a vector only covers how a note begins.
    static func rank(
        question: [Float],
        vectors: [String: [Float]],
        wordScores: [String: Int],
        limit: Int
    ) -> [String] {
        let best = Double(wordScores.values.max() ?? 0)
        var scored: [(path: String, score: Double)] = []
        for (path, vector) in vectors {
            let words = best > 0 ? 0.08 * Double(wordScores[path] ?? 0) / best : 0
            scored.append((path, cosine(question, vector) + words))
        }
        scored.sort { $0.score == $1.score ? $0.path < $1.path : $0.score > $1.score }
        var chosen = scored.prefix(limit).map(\.path)
        let wordiest = wordScores
            .filter { $0.value > 0 && vectors[$0.key] != nil }
            .max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key
        if let wordiest, limit > 1, chosen.count == limit, !chosen.contains(wordiest) {
            chosen[chosen.count - 1] = wordiest
        }
        return chosen
    }
}
