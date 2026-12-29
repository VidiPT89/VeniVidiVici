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
        let original = URL(fileURLWithPath: vaultPath).appendingPathComponent(relative)
        let values = try? original.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values?.isRegularFile == true, (values?.fileSize ?? 0) <= sizeLimit else { return nil }
        let copy = runFolder.appendingPathComponent(relative)
        do {
            try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: original, to: copy)
            return (relative, copy.path)
        } catch {
            return nil
        }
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
