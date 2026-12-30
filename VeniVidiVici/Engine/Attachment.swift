import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// A file handed to an agent together with a message.
struct Attachment: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let text: String
    /// True when the file was longer than what is handed over.
    let truncated: Bool
    /// A picture, already scaled down, as JPEG. Nil for files that are text.
    var image: Data?

    static let limit = 40_000
    static let maximumCount = 5
    /// Longest side of a picture handed to an engine, in pixels.
    static let longestSide = 1568

    static func == (left: Attachment, right: Attachment) -> Bool {
        left.id == right.id
    }

    /// Reads a text file, a PDF or a picture. Returns nil for anything else.
    static func load(_ url: URL, limit: Int = Attachment.limit) -> Attachment? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return nil
        }
        let kind = url.pathExtension.lowercased()
        // A picture that cannot be drawn, such as an SVG, may still be text.
        if UTType(filenameExtension: kind)?.conforms(to: .image) == true,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = picture(from: source) {
            return Attachment(name: url.lastPathComponent, text: "", truncated: false, image: image)
        }
        let content: String?
        if kind == "pdf" {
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

    /// What the clipboard holds that can be attached.
    enum Pasted: Equatable {
        /// Files that were copied, in the Finder for example.
        case files([URL])
        /// A copied picture, such as a screenshot, as PNG or TIFF.
        case picture(Data)
    }

    /// What pasting would attach. Nil when the clipboard holds something to paste as text.
    /// Only looks: reading the files is left to `load`, away from the main thread.
    static func pasted(from pasteboard: NSPasteboard) -> Pasted? {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { return .files(files) }
        guard pasteboard.string(forType: .string) == nil,
              let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) else { return nil }
        return .picture(data)
    }

    /// Reads what was pasted. Files that cannot be attached are left out.
    static func load(_ pasted: Pasted, pictureName: String) -> [Attachment] {
        switch pasted {
        case .files(let urls):
            return urls.compactMap { load($0) }
        case .picture(let data):
            guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = picture(from: source) else { return [] }
            return [Attachment(name: pictureName, text: "", truncated: false, image: image)]
        }
    }

    /// The picture as JPEG on a white background, no larger than `longestSide`.
    static func picture(from source: CGImageSource, longestSide: Int = Attachment.longestSide) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ]
        guard let scaled = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let context = CGContext(
                  data: nil,
                  width: scaled.width,
                  height: scaled.height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return nil }
        // JPEG has no transparency: without the white, a see-through background would come out black.
        let frame = CGRect(x: 0, y: 0, width: scaled.width, height: scaled.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(frame)
        context.draw(scaled, in: frame)
        let data = NSMutableData()
        guard let flat = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, flat, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The text files as one block, placed before the message.
    static func block(for attachments: [Attachment]) -> String {
        attachments
            .filter { $0.image == nil }
            .map { file in
                let note = file.truncated ? " truncated=\"true\"" : ""
                return "<attached_file name=\"\(file.name)\"\(note)>\n\(file.text)\n</attached_file>"
            }
            .joined(separator: "\n\n")
    }
}
