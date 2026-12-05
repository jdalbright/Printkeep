import Foundation
import CryptoKit

public enum NameCleaner {
    /// Rule-based title cleanup, used when no AI is available and to sanity-check AI names.
    public static func clean(_ title: String) -> String {
        var s = title
        let noise = [
            "\\bmulti[- ]?part\\b", "\\bno ams\\b", "\\bams\\b", "\\bmulti[- ]?colou?r\\b",
            "\\bfull[- ]colou?r\\b", "\\bsingle[- ]colou?r\\b",
            "\\b(bambu(lab)?|x1c?|x1e|p1[ps]|p2s|a1( mini)?|h2[dcs]?|h3c?)\\b",
            "\\bv\\d+(\\.\\d+)*\\b", "\\bremix\\b", "\\bprint[- ]in[- ]place\\b",
        ]
        for pattern in noise {
            s = s.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        // Drop emoji and other symbols.
        s = String(s.unicodeScalars.filter { !$0.properties.isEmojiPresentation && !($0.properties.isEmoji && $0.value > 0xFF) })
        s = s.replacingOccurrences(of: "[_|]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\(\\s*\\)|\\[\\s*\\]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " -–—,.:;+&"))
        return s.isEmpty ? title.trimmed : s
    }

    /// Makes a string safe to use as a single folder name.
    public static func folderSafe(_ name: String, maxLength: Int = 80) -> String {
        var s = name.replacingOccurrences(of: "[/:\\\\]", with: "-", options: .regularExpression)
        s = s.replacingOccurrences(of: "[\\p{Cc}\"<>|?*]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmed
        while s.hasPrefix(".") { s.removeFirst() }
        if s.count > maxLength { s = String(s.prefix(maxLength)).trimmed }
        return s.isEmpty ? "Untitled" : s
    }
}

public struct OrganizeOutcome: Sendable {
    public enum Kind: Sendable { case filed, duplicate }
    public var kind: Kind
    /// Final location of the .3mf file (for duplicates, the copy already in the library).
    public var fileURL: URL
    public var folderURL: URL
    public var category: String
    public var name: String
    /// Set when the model was filed but something minor failed afterwards (e.g. writing info.md).
    public var warning: String? = nil
}

public struct LibraryOrganizer: Sendable {
    public let root: URL
    public init(root: URL) { self.root = root }

    static let infoFile = "info.md"
    static let thumbnailFile = "thumbnail.png"

    /// Category folders already in the library.
    public func existingCategories() -> [String] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: [.skipsHiddenFiles]) else { return [] }
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(\.lastPathComponent).sorted()
    }

    /// Moves `source` into `<root>/<category>/<name>/` and writes info.md + thumbnail.
    public func organize(source: URL, info: ModelInfo, result: CategoryResult) throws -> OrganizeOutcome {
        let fm = FileManager.default
        let category = NameCleaner.folderSafe(result.category)
        let name = NameCleaner.folderSafe(result.cleanName)
        let categoryURL = root.appendingPathComponent(category, isDirectory: true)

        if let existing = try findDuplicate(of: source, in: root) {
            var warning: String?
            do {
                try fm.trashItem(at: source, resultingItemURL: nil)
            } catch {
                warning = "Couldn't move the duplicate download to the Trash; it's still at \(source.path)"
            }
            return OrganizeOutcome(kind: .duplicate, fileURL: existing,
                                   folderURL: existing.deletingLastPathComponent(),
                                   category: existing.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent,
                                   name: existing.deletingLastPathComponent().lastPathComponent, warning: warning)
        }

        try fm.createDirectory(at: categoryURL, withIntermediateDirectories: true)

        // Pick a folder: reuse one for the same design (another profile of it), else a fresh name.
        var folder = categoryURL.appendingPathComponent(name, isDirectory: true)
        var n = 2
        while fm.fileExists(atPath: folder.path), !folderBelongsToSameDesign(folder, info: info) {
            folder = categoryURL.appendingPathComponent("\(name) (\(n))", isDirectory: true)
            n += 1
        }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        let dest = uniqueFile(in: folder, named: source.lastPathComponent)
        try fm.moveItem(at: source, to: dest)

        // The move is the import. From here on, failures are reported but don't undo it.
        if let png = info.thumbnail, !fm.fileExists(atPath: folder.appendingPathComponent(Self.thumbnailFile).path) {
            try? png.write(to: folder.appendingPathComponent(Self.thumbnailFile))
        }
        var warning: String?
        do {
            try writeInfo(info, file: dest, result: result, in: folder)
        } catch {
            warning = "Couldn't write \(Self.infoFile): \(error.localizedDescription)"
        }

        return OrganizeOutcome(kind: .filed, fileURL: dest, folderURL: folder,
                               category: category, name: folder.lastPathComponent, warning: warning)
    }

    // MARK: helpers

    /// Same bytes already somewhere in the library?
    func findDuplicate(of source: URL, in searchRoot: URL) throws -> URL? {
        let fm = FileManager.default
        let size = (try fm.attributesOfItem(atPath: source.path)[.size] as? NSNumber)?.int64Value
        guard let enumerator = fm.enumerator(at: searchRoot, includingPropertiesForKeys: [.fileSizeKey],
                                             options: [.skipsHiddenFiles]) else { return nil }
        // If the watched folder is inside the library, the source itself must not count as its own duplicate.
        let sourceID = try? source.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        var sourceHash: String?
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "3mf" {
            if let sourceID, let id = try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
               (id as? NSObject)?.isEqual(sourceID) == true { continue }
            let otherSize = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard let otherSize, Int64(otherSize) == size else { continue }
            if sourceHash == nil { sourceHash = try Self.sha256(source) }
            if try Self.sha256(url) == sourceHash { return url }
        }
        return nil
    }

    func folderBelongsToSameDesign(_ folder: URL, info: ModelInfo) -> Bool {
        guard let id = info.designModelId,
              let text = try? String(contentsOf: folder.appendingPathComponent(Self.infoFile), encoding: .utf8)
        else { return false }
        // Compare whole lines in the header only, so "ABC" doesn't match "ABC123" or text in the description.
        let header = text.components(separatedBy: "\n## ").first ?? text
        return header.split(separator: "\n").contains { String($0).trimmed == "- Design ID: \(id)" }
    }

    func uniqueFile(in folder: URL, named filename: String) -> URL {
        let fm = FileManager.default
        var url = folder.appendingPathComponent(filename)
        let base = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var n = 2
        while fm.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) (\(n)).\(ext)")
            n += 1
        }
        return url
    }

    func writeInfo(_ info: ModelInfo, file: URL, result: CategoryResult, in folder: URL) throws {
        let infoURL = folder.appendingPathComponent(Self.infoFile)
        let date = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        var entry = "- \(file.lastPathComponent)"
        if let p = info.profileTitle { entry += " — profile: \(p)" }
        entry += " (added \(date))\n"

        if FileManager.default.fileExists(atPath: infoURL.path) {
            // Another file for the same design: append it to the file list.
            let handle = try FileHandle(forWritingTo: infoURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(entry.utf8))
            return
        }

        // Header fields are one line each, so text in one field can never look like another field.
        func line(_ s: String) -> String { s.components(separatedBy: .newlines).joined(separator: " ").trimmed }
        var md = "# \(line(result.cleanName))\n\n"
        md += "- Original title: \(line(info.title))\n"
        if let d = info.designer { md += "- Designer: \(line(d))\n" }
        if let l = info.license { md += "- License: \(line(l))\n" }
        if let id = info.designModelId { md += "- Design ID: \(line(id))\n" }
        md += "- Category: \(line(result.category)) (chosen by \(result.source))\n"
        if let desc = info.description { md += "\n## Description\n\n\(desc)\n" }
        md += "\n## Files\n\n" + entry
        try md.write(to: infoURL, atomically: true, encoding: .utf8)
    }

    static func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
