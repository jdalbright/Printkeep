import Foundation

/// Metadata pulled out of a .3mf project file.
public struct ModelInfo: Sendable, Equatable {
    public var title: String
    public var designer: String?
    public var profileTitle: String?
    public var license: String?
    public var designModelId: String?
    public var description: String?
    public var application: String?
    /// PNG data for a preview image, if the file has one.
    public var thumbnail: Data?

    public init(title: String, designer: String? = nil, profileTitle: String? = nil,
                license: String? = nil, designModelId: String? = nil,
                description: String? = nil, application: String? = nil, thumbnail: Data? = nil) {
        self.title = title
        self.designer = designer
        self.profileTitle = profileTitle
        self.license = license
        self.designModelId = designModelId
        self.description = description
        self.application = application
        self.thumbnail = thumbnail
    }
}

public enum ThreeMFError: Error, LocalizedError {
    case notAZip(URL)

    public var errorDescription: String? {
        switch self {
        case .notAZip(let url): "\(url.lastPathComponent) is not a valid 3MF (zip) file"
        }
    }
}

public enum ThreeMFReader {
    static let unzip = URL(fileURLWithPath: "/usr/bin/unzip")

    /// Preview images in order of preference.
    static let thumbnailCandidates = [
        "Auxiliaries/.thumbnails/thumbnail_middle.png",
        "Auxiliaries/.thumbnails/thumbnail_3mf.png",
        "Metadata/plate_1.png",
        "Metadata/thumbnail.png",
        "Thumbnails/thumbnail.png",
    ]

    /// True when the file is a complete, readable zip archive.
    public static func isCompleteArchive(_ url: URL) -> Bool {
        (try? withLiteralPath(url) { try run(["-tqq", $0]) })?.status == 0
    }

    /// unzip treats `[ ] * ?` in the archive name as a wildcard, so "Cube [A].3mf" can open "Cube A.3mf".
    /// Give it a symlink with a plain name instead.
    static func withLiteralPath<T>(_ url: URL, _ body: (String) throws -> T) throws -> T {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("PrintSorter-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let link = dir.appendingPathComponent("archive.3mf")
        try fm.createSymbolicLink(at: link, withDestinationURL: url.standardizedFileURL)
        return try body(link.path)
    }

    public static func read(_ url: URL) throws -> ModelInfo {
        try withLiteralPath(url) { try read(url, archivePath: $0) }
    }

    /// `url` is the real file (for the fallback title); `archivePath` is what unzip opens.
    static func read(_ url: URL, archivePath: String) throws -> ModelInfo {
        let listing = try run(["-Z1", archivePath], maxBytes: 4 << 20)
        guard listing.status == 0 else { throw ThreeMFError.notAZip(url) }
        let entries = String(decoding: listing.output, as: UTF8.self)
            .split(separator: "\n").map(String.init)

        var info = ModelInfo(title: fallbackTitle(for: url))

        // The metadata is at the top of the model file, before the mesh, which can be hundreds of MB.
        if entries.contains("3D/3dmodel.model"),
           let model = try? run(["-p", archivePath, "3D/3dmodel.model"], maxBytes: 4 << 20),
           model.status == 0 || model.truncated {
            let meta = MetadataParser.parse(model.output)
            if let t = meta["Title"]?.trimmed, !t.isEmpty { info.title = t }
            info.designer = meta["Designer"]?.trimmed.nilIfEmpty
            info.profileTitle = meta["ProfileTitle"]?.trimmed.nilIfEmpty
            info.license = meta["License"]?.trimmed.nilIfEmpty
            info.designModelId = meta["DesignModelId"]?.trimmed.nilIfEmpty
            info.application = meta["Application"]?.trimmed.nilIfEmpty
            if let d = meta["Description"] { info.description = cleanDescription(d).nilIfEmpty }
        }

        let thumbPath = thumbnailCandidates.first(where: entries.contains)
            ?? entries.first { $0.hasPrefix("Metadata/plate_") && $0.hasSuffix(".png") && !$0.contains("small") }
        if let thumbPath, let png = try? run(["-p", archivePath, thumbPath], maxBytes: 16 << 20),
           png.status == 0, !png.truncated, !png.output.isEmpty {
            info.thumbnail = png.output
        }
        return info
    }

    /// "__cipher_prime_H3C.3mf" -> "cipher prime H3C"
    static func fallbackTitle(for url: URL) -> String {
        let base = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        return base.split(separator: " ").joined(separator: " ").nilIfEmpty ?? "Untitled"
    }

    /// Bambu/MakerWorld descriptions are HTML that has been entity-escaped more than once.
    public static func cleanDescription(_ raw: String) -> String {
        var s = raw
        for _ in 0..<3 {
            let next = decodeEntities(s)
            if next == s { break }
            s = next
        }
        // Turn block-level tags into line breaks, then drop all tags.
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "</(p|h[1-6]|li|div)>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = decodeEntities(s)
        s = s.replacingOccurrences(of: "\u{00A0}", with: " ")
        let lines = s.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        // Collapse runs of blank lines.
        var out: [String] = []
        for line in lines where !(line.isEmpty && (out.last?.isEmpty ?? true)) { out.append(line) }
        return out.joined(separator: "\n").trimmed
    }

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var result = s
        let named = ["&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&nbsp;": "\u{00A0}"]
        for (k, v) in named { result = result.replacingOccurrences(of: k, with: v) }
        // Numeric entities: &#39; &#x27;
        let regex = try! NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);")
        let ns = result as NSString
        var rebuilt = ""
        var last = 0
        for m in regex.matches(in: result, range: NSRange(location: 0, length: ns.length)) {
            rebuilt += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let hex = ns.substring(with: m.range(at: 1)) == "x"
            let num = ns.substring(with: m.range(at: 2))
            if let code = UInt32(num, radix: hex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                rebuilt += String(Character(scalar))
            } else {
                rebuilt += ns.substring(with: m.range)
            }
            last = m.range.location + m.range.length
        }
        rebuilt += ns.substring(from: last)
        // &amp; last so "&amp;lt;" becomes "&lt;" for the next pass, not "<".
        return rebuilt.replacingOccurrences(of: "&amp;", with: "&")
    }

    struct ProcessResult { var status: Int32; var output: Data; var truncated = false }

    /// Runs unzip. With `maxBytes`, stops reading (and stops unzip) once that much output has arrived.
    static func run(_ args: [String], maxBytes: Int? = nil) throws -> ProcessResult {
        let p = Process()
        p.executableURL = unzip
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try p.run()
        let handle = out.fileHandleForReading
        var data = Data()
        var truncated = false
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            data.append(chunk)
            if let maxBytes, data.count >= maxBytes {
                truncated = true
                p.terminate()
                break
            }
        }
        p.waitUntilExit()
        return ProcessResult(status: p.terminationStatus, output: data, truncated: truncated)
    }
}

/// Reads `<metadata name="...">value</metadata>` from the start of a 3MF model file
/// and stops at `<resources>` so large mesh data is never parsed.
final class MetadataParser: NSObject, XMLParserDelegate {
    private var values: [String: String] = [:]
    private var currentName: String?
    private var buffer = ""

    static func parse(_ data: Data) -> [String: String] {
        let delegate = MetadataParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.values
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        if elementName == "metadata", let name = attributes["name"] {
            currentName = name
            buffer = ""
        } else if elementName == "resources" || elementName == "build" {
            parser.abortParsing()
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if currentName != nil { buffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "metadata", let name = currentName {
            values[name] = buffer
            currentName = nil
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
