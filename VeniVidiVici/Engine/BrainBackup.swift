import Foundation

/// Keeps a copy of a note as it was before an agent changed it.
/// The copies live in the app's own folder, never in the vault.
enum BrainBackup {
    /// Notes larger than this are not copied.
    static let sizeLimit = 5_000_000
    /// Copies older than this many days are cleared when the app opens.
    static let daysKept = 30

    static var folder: URL {
        AgentStore.supportFolder.appendingPathComponent("backups", isDirectory: true)
    }

    /// Copies the note at `path` into `runFolder`, when it exists and belongs to the vault.
    /// Returns the vault-relative path and where the copy is.
    static func keep(_ path: String, vaultPath: String?, in runFolder: URL) -> (path: String, copy: String)? {
        guard let vaultPath, let relative = BrainVault.relativePath(path, vaultPath: vaultPath) else { return nil }
        // Hidden files and folders are off limits to agents: the engine is told to refuse them, so nothing is copied.
        guard !relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else { return nil }
        // A note that is a link is copied as the file it points to, as long as that is still in the vault.
        guard let original = resolved(relative, vaultPath: vaultPath) else { return nil }
        let values = try? original.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values?.isRegularFile == true, (values?.fileSize ?? 0) <= sizeLimit else { return nil }
        let copy = runFolder.appendingPathComponent(relative).standardizedFileURL
        guard copy.path.hasPrefix(runFolder.standardizedFileURL.path + "/") else { return nil }
        do {
            try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: original, to: copy)
            try? Data(vaultPath.utf8).write(to: runFolder.appendingPathComponent(origin))
            return (relative, copy.path)
        } catch {
            return nil
        }
    }

    /// Puts a kept copy back in the vault. The note as it is now is kept first, so this can be undone too.
    static func restore(copy: String, to relativePath: String, vaultPath: String, in runFolder: URL = newRunFolder()) throws {
        guard AppSettings.isFolder(vaultPath),
              BrainVault.relativePath(relativePath, vaultPath: vaultPath) != nil,
              let note = resolved(relativePath, vaultPath: vaultPath) else { throw RestoreError.noVault }
        // A copy only goes back to the folder it came from.
        if copy.hasSuffix("/" + relativePath),
           let from = try? String(contentsOfFile: String(copy.dropLast(relativePath.count)) + origin, encoding: .utf8),
           URL(fileURLWithPath: from).resolvingSymlinksInPath().path != URL(fileURLWithPath: vaultPath).resolvingSymlinksInPath().path {
            throw RestoreError.otherVault
        }
        let earlier = try Data(contentsOf: URL(fileURLWithPath: copy))
        // Nothing is replaced unless the version being replaced was kept first.
        if FileManager.default.fileExists(atPath: note.path),
           keep(note.path, vaultPath: vaultPath, in: runFolder) == nil {
            throw RestoreError.currentVersionNotKept
        }
        try FileManager.default.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true)
        try earlier.write(to: note, options: .atomic)
    }

    /// Where a note really is once links are followed. Nil when that is outside the vault.
    private static func resolved(_ relative: String, vaultPath: String) -> URL? {
        let root = URL(fileURLWithPath: vaultPath).resolvingSymlinksInPath()
        var existing = URL(fileURLWithPath: vaultPath).appendingPathComponent(relative)
        // A note that is not there yet has no links of its own: the folders above it are followed.
        var missing: [String] = []
        while !FileManager.default.fileExists(atPath: existing.path), existing.pathComponents.count > 1 {
            missing.insert(existing.lastPathComponent, at: 0)
            existing.deleteLastPathComponent()
        }
        let url = missing.reduce(existing.resolvingSymlinksInPath()) { $0.appendingPathComponent($1) }
        return url.path.hasPrefix(root.path + "/") ? url : nil
    }

    /// Kept beside the copies of one reply: the vault they came from.
    private static let origin = ".vault"

    enum RestoreError: Error {
        case noVault
        case otherVault
        case currentVersionNotKept
    }

    /// A folder of its own for the copies of one reply.
    static func newRunFolder(in folder: URL = BrainBackup.folder, date: Date = Date()) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let name = formatter.string(from: date) + "-" + UUID().uuidString.prefix(6).lowercased()
        return folder.appendingPathComponent(name, isDirectory: true)
    }

    /// Clears the copies made more than `daysKept` days ago.
    static func prune(in folder: URL = BrainBackup.folder, now: Date = Date()) {
        let runs = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.creationDateKey]
        )) ?? []
        let limit = now.addingTimeInterval(-Double(daysKept) * 86_400)
        for run in runs {
            if let made = try? run.resourceValues(forKeys: [.creationDateKey]).creationDate, made < limit {
                try? FileManager.default.removeItem(at: run)
            }
        }
    }
}
