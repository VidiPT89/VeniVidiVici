import Foundation
import PDFKit

/// A file handed to an agent together with a message.
struct Attachment: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let text: String
    /// True when the file was longer than what is handed over.
    let truncated: Bool

    static let limit = 40_000
    static let maximumCount = 5

    static func == (left: Attachment, right: Attachment) -> Bool {
        left.id == right.id
    }

    /// Reads a text file or a PDF. Returns nil for anything that is not text.
    static func load(_ url: URL, limit: Int = Attachment.limit) -> Attachment? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return nil
        }
        let content: String?
        if url.pathExtension.lowercased() == "pdf" {
            content = PDFDocument(url: url)?.string
        } else {
            content = try? String(contentsOf: url, encoding: .utf8)
        }
        guard let content, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return Attachment(
            name: url.lastPathComponent,
            text: String(content.prefix(limit)),
            truncated: content.count > limit
        )
    }

    /// The files as one block of text, placed before the message.
    static func block(for attachments: [Attachment]) -> String {
        attachments
            .map { file in
                let note = file.truncated ? " truncated=\"true\"" : ""
                return "<attached_file name=\"\(file.name)\"\(note)>\n\(file.text)\n</attached_file>"
            }
            .joined(separator: "\n\n")
    }
}
