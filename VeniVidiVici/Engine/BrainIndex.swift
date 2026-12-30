import CryptoKit
import Foundation

/// Remembers what each note of the Second Brain is about, as vectors, so a local model
/// can be handed the passages closest in meaning to a question, whatever words they use.
/// Long notes are read in parts, each with a vector of its own.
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
        /// One vector for each part of the note, as 32-bit numbers one after the other.
        var vectors: [Data]
    }

    /// A note to hand over, and the part of it closest to the question. No part when the note
    /// was chosen for its words.
    struct Pick: Equatable {
        let path: String
        let part: Int?
    }

    /// Above this many notes the index is not built: the first pass would take too long.
    static let maximumNotes = 5000
    /// How many texts are sent to the model at a time, and how many notes are read at a time.
    static let batch = 16
    static let notesPerBatch = 8
    /// A long note is read in parts of about this many characters, up to this many parts.
    static let partLength = 1200
    static let maximumParts = 10
    /// An index nobody used for this long belongs to a vault or a model that is gone.
    static let daysKept = 60.0

    /// How many batches go by between two saves, so quitting half way does not lose the work done.
    static let batchesPerSave = 10

    typealias Embed = @Sendable ([String]) async -> [[Double]]?

    /// What is known of each vault and model, kept between questions.
    private var known: [String: [String: Entry]] = [:]
    /// The reading going on for each vault and model, and how far it has gone.
    private var reading: [String: Task<Void, Never>] = [:]
    private var state: [String: (done: Int, total: Int)] = [:]

    /// The vectors of every note in `notes`, one for each part, reading first the ones that are new or changed.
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
    ) async -> [String: [[Float]]]? {
        let file = Self.file(for: key, in: folder)
        if known[key] == nil {
            known[key] = Self.load(file)
            Self.tidy(folder, keeping: file)
        }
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
                var vectors: [String: [[Float]]] = [:]
                for note in notes {
                    if let entry = entries[note.path] { vectors[note.path] = entry.vectors.map(Self.unpack) }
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
        reading: for start in stride(from: 0, to: stale.count, by: Self.notesPerBatch) {
            let group = Array(stale[start..<min(start + Self.notesPerBatch, stale.count)])
            let texts = await Task.detached { group.map { Self.texts(of: $0) } }.value
            let all = texts.flatMap { $0 }
            var found: [[Double]] = []
            for from in stride(from: 0, to: all.count, by: Self.batch) {
                let some = Array(all[from..<min(from + Self.batch, all.count)])
                guard let vectors = await embed(some), vectors.count == some.count else { break reading }
                found += vectors
            }
            var next = 0
            for (note, parts) in zip(group, texts) {
                let vectors = found[next..<next + parts.count].map(Self.pack)
                known[key, default: [:]][note.path] = Entry(modified: note.modified, size: note.size, vectors: vectors)
                next += parts.count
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

    /// What stands for a note: its name with each of its parts.
    static func texts(of note: Note) -> [String] {
        let name = note.url.deletingPathExtension().lastPathComponent
        let body = (try? String(contentsOf: note.url, encoding: .utf8)) ?? ""
        let parts = parts(of: body)
        return parts.isEmpty ? [name] : parts.map { name + "\n" + $0 }
    }

    /// The note in parts, past the properties at the top. A part ends where a heading begins,
    /// once it is half full, or where it would grow too long. What lies beyond the last part is left out.
    static func parts(of text: String, length: Int = partLength, limit: Int = maximumParts) -> [String] {
        var parts: [String] = []
        var current = ""
        func close() {
            let part = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !part.isEmpty { parts.append(part) }
            current = ""
        }
        // Notes written on Windows end their lines with two characters, which Swift reads as one.
        let plain = text.replacingOccurrences(of: "\r\n", with: "\n")
        for whole in withoutProperties(plain).split(separator: "\n", omittingEmptySubsequences: false) {
            guard parts.count < limit else { break }
            var line = whole
            if (line.hasPrefix("#") && current.count >= length / 2) || current.count + line.count + 1 > length { close() }
            // A line longer than a part is cut where a part ends.
            while parts.count < limit, let cut = line.index(line.startIndex, offsetBy: length, limitedBy: line.endIndex), cut < line.endIndex {
                current = String(line[..<cut])
                close()
                line = line[cut...]
            }
            current += line + "\n"
        }
        if parts.count < limit { close() }
        return Array(parts.prefix(limit))
    }

    /// What is handed over of a note: all of it when short, otherwise the part that was picked.
    /// When that part has none of the question's words and the note has them elsewhere, or when
    /// no part was picked, it is the passage around those words. A very short part comes with its neighbour.
    static func passage(from text: String, part: Int?, terms: [String]) -> String {
        guard text.count > partLength else { return text }
        let parts = parts(of: text)
        guard let part, parts.indices.contains(part) else { return BrainVault.passage(from: text, terms: terms) }
        if !terms.isEmpty {
            let picked = BrainVault.fold(parts[part])
            if !terms.contains(where: { picked.contains($0) }) {
                let whole = BrainVault.fold(text)
                if terms.contains(where: { whole.contains($0) }) { return BrainVault.passage(from: text, terms: terms) }
            }
        }
        guard parts[part].count < partLength / 4, parts.count > 1 else { return parts[part] }
        return part + 1 < parts.count ? parts[part] + "\n" + parts[part + 1] : parts[part - 1] + "\n" + parts[part]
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

    static let fileEnding = ".parts.plist"

    static func file(for key: String, in folder: URL) -> URL {
        folder.appendingPathComponent(name(for: key) + fileEnding)
    }

    /// Marks the index as in use, and removes the ones left behind: those of an earlier version
    /// of the app, and those of a vault or a model nobody asked about for a long time.
    static func tidy(_ folder: URL, keeping file: URL, now: Date = Date()) {
        let manager = FileManager.default
        try? manager.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        let files = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for other in files where other.pathExtension == "plist" && other.lastPathComponent != file.lastPathComponent {
            let modified = (try? other.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now
            let old = now.timeIntervalSince(modified) > daysKept * 86400
            if old || !other.lastPathComponent.hasSuffix(fileEnding) { try? manager.removeItem(at: other) }
        }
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

    /// The notes to hand over, best first: closest in meaning by their closest part, with shared words as a small push.
    /// No note is left out for scoring low: how far apart scores fall depends on the model and the language.
    /// The note that shares most words with the question always has a place: parts do not cover a very long note to its end.
    static func rank(
        question: [Float],
        vectors: [String: [[Float]]],
        wordScores: [String: Int],
        limit: Int
    ) -> [Pick] {
        let best = Double(wordScores.values.max() ?? 0)
        var scored: [(path: String, part: Int, score: Double)] = []
        for (path, parts) in vectors {
            var closest = 0
            var most = -Double.infinity
            for (index, vector) in parts.enumerated() {
                let near = cosine(question, vector)
                if near > most {
                    most = near
                    closest = index
                }
            }
            guard !parts.isEmpty else { continue }
            let words = best > 0 ? 0.08 * Double(wordScores[path] ?? 0) / best : 0
            scored.append((path, closest, most + words))
        }
        scored.sort { $0.score == $1.score ? $0.path < $1.path : $0.score > $1.score }
        var chosen = scored.prefix(limit).map { Pick(path: $0.path, part: $0.part) }
        let wordiest = wordScores
            .filter { $0.value > 0 && vectors[$0.key] != nil }
            .max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key
        if let wordiest, limit > 1, chosen.count == limit, !chosen.contains(where: { $0.path == wordiest }) {
            chosen[chosen.count - 1] = Pick(path: wordiest, part: nil)
        }
        return chosen
    }
}
