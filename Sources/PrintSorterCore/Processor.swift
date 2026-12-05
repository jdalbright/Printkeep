import Foundation

/// Reads a downloaded .3mf, decides where it goes and files it.
public struct Processor: Sendable {
    public let organizer: LibraryOrganizer
    public let chain: CategorizerChain

    public init(organizer: LibraryOrganizer, chain: CategorizerChain) {
        self.organizer = organizer
        self.chain = chain
    }

    public func process(_ url: URL, log: @escaping @Sendable (String) -> Void = { _ in }) async throws -> OrganizeOutcome {
        let info = try ThreeMFReader.read(url)
        log("Read \(url.lastPathComponent): \"\(info.title)\"")
        let result = await chain.categorize(info, existing: organizer.existingCategories(), log: log)
        log("Category \(result.category) / \(result.cleanName) via \(result.source)")
        return try organizer.organize(source: url, info: info, result: result)
    }
}
