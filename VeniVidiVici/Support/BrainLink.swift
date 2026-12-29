import AppKit

/// Opens notes of the Second Brain outside the app.
enum BrainLink {
    static func obsidianURL(for file: URL) -> URL? {
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "path", value: file.path)]
        return components.url
    }

    /// Shows in the Finder the copy of a note as it was before an agent changed it.
    static func reveal(copy path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    /// Opens a note in Obsidian when it is installed, and shows it in the Finder otherwise.
    static func open(_ relativePath: String, vaultPath: String) {
        let file = URL(fileURLWithPath: vaultPath).appendingPathComponent(relativePath)
        if let url = obsidianURL(for: file), NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }
}
