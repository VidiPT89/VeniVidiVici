import Foundation

/// The copy of the app that comes from the Mac App Store runs closed in a sandbox: it reaches only
/// the folders its owner hands it, and cannot run a program installed elsewhere on the Mac.
enum Sandbox {
    static let on = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    /// A pass to a folder the owner chose, that still opens it after the app is quit and opened again.
    static func pass(to folder: URL) -> Data? {
        try? folder.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// The folder a pass opens, and a new pass when the old one is wearing out. Nil when it no longer opens anything.
    static func folder(for pass: Data) -> (url: URL, renewed: Data?)? {
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: pass, options: [.withSecurityScope, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale
        ) else { return nil }
        return (url, stale ? self.pass(to: url) : nil)
    }
}
