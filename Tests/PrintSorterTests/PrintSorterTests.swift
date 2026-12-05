import Foundation
import Testing
@testable import PrintSorterCore

func fixture(_ name: String) throws -> URL {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "3mf", subdirectory: "Fixtures"),
                           "Missing fixture \(name).3mf (fixtures are kept out of git)")
    return url
}

func tempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("PrintSorterTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

struct StubCategorizer: Categorizer {
    let name = "Stub"
    var result: CategoryResult?
    func categorize(_ info: ModelInfo, existing: [String]) async throws -> CategoryResult {
        guard let result else { throw CocoaError(.featureUnsupported) }
        return result
    }
}

@Suite struct ReaderTests {
    @Test func readsBambuMetadata() throws {
        let info = try ThreeMFReader.read(fixture("boost"))
        #expect(info.title == "Grinch Christmas Directional Sign Multipart NO AMS")
        #expect(info.designer == "Nexori Design")
        #expect(info.designModelId == "US1f16d8a7958cf")
        #expect(info.profileTitle == "less time, optimized print profile")
        #expect(info.thumbnail?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true) // PNG
        let desc = try #require(info.description)
        #expect(desc.contains("Grinch Christmas Directional Sign"))
        #expect(!desc.contains("<"))
        #expect(!desc.contains("&amp;"))
    }

    @Test func readsSecondFile() throws {
        let info = try ThreeMFReader.read(fixture("cipher"))
        #expect(info.title == "Cipher Prime - Spaceship Model Kit")
        #expect(info.designer == "Kit Crafters")
        #expect(info.description?.contains("Cipher Prime Spaceship") == true)
        #expect(info.description?.contains("It's another mega model kit") == true)
    }

    @Test func rejectsNonZip() throws {
        let dir = try tempDir()
        let bad = dir.appendingPathComponent("bad.3mf")
        try Data("not a zip".utf8).write(to: bad)
        #expect(throws: ThreeMFError.self) { try ThreeMFReader.read(bad) }
        #expect(!ThreeMFReader.isCompleteArchive(bad))
    }

    @Test func cleansDoubleEscapedHTML() {
        let raw = "&amp;lt;p&amp;gt;It&amp;amp;#39;s a &amp;lt;strong&amp;gt;kit&amp;lt;/strong&amp;gt;!&amp;lt;/p&amp;gt;&amp;lt;p&amp;gt;&amp;amp;nbsp;&amp;lt;/p&amp;gt;&amp;lt;p&amp;gt;Two&amp;lt;/p&amp;gt;"
        #expect(ThreeMFReader.cleanDescription(raw) == "It's a kit!\n\nTwo")
    }

    @Test func fallbackTitleFromFilename() {
        #expect(ThreeMFReader.fallbackTitle(for: URL(fileURLWithPath: "/x/__cipher_prime_H3C.3mf")) == "cipher prime H3C")
    }
}

@Suite struct NameTests {
    @Test func removesPrinterNoise() {
        #expect(NameCleaner.clean("Grinch Christmas Directional Sign Multipart NO AMS") == "Grinch Christmas Directional Sign")
        #expect(NameCleaner.clean("Cipher Prime - Spaceship Model Kit") == "Cipher Prime - Spaceship Model Kit")
        #expect(NameCleaner.clean("🎄 Tree Ornament v2 - Multi-Color (A1 mini)") == "Tree Ornament")
    }

    @Test func folderSafe() {
        #expect(NameCleaner.folderSafe("a/b:c") == "a-b-c")
        #expect(NameCleaner.folderSafe("..hidden") == "hidden")
        #expect(NameCleaner.folderSafe("   ") == "Untitled")
        #expect(NameCleaner.folderSafe(String(repeating: "x", count: 200)).count == 80)
    }
}

@Suite struct CategorizerTests {
    @Test func fallsBackToUncategorized() async {
        let chain = CategorizerChain([StubCategorizer(result: nil)])
        let r = await chain.categorize(ModelInfo(title: "Benchy NO AMS"), existing: [])
        #expect(r.category == "Uncategorized")
        #expect(r.cleanName == "Benchy")
    }

    @Test func usesFirstWorkingAndNormalizesCase() async {
        let chain = CategorizerChain([
            StubCategorizer(result: nil),
            StubCategorizer(result: CategoryResult(category: "holiday", cleanName: "Sign", source: "Stub")),
        ])
        let r = await chain.categorize(ModelInfo(title: "Sign v2"), existing: ["Holiday"])
        #expect(r.category == "Holiday")
        #expect(r.cleanName == "Sign")
    }

    @Test func unknownMapsToUncategorized() async {
        for word in ["Unknown", "misc", "Other"] {
            let chain = CategorizerChain([StubCategorizer(result: CategoryResult(category: word, cleanName: "Asdf", source: "Stub"))])
            let r = await chain.categorize(ModelInfo(title: "asdf_final_v7"), existing: [])
            #expect(r.category == "Uncategorized")
        }
    }

    @Test func rejectsNamesWithWordsNotInTitle() async {
        let info = ModelInfo(title: "Mandalorian Helmet - Wearable", description: "Full size cosplay helmet.")
        let bad = CategorizerChain([StubCategorizer(result: CategoryResult(category: "Cosplay & Props", cleanName: "Mandararian Helmet", source: "Stub"))])
        #expect(await bad.categorize(info, existing: []).cleanName == "Mandalorian Helmet - Wearable")
        let good = CategorizerChain([StubCategorizer(result: CategoryResult(category: "Cosplay & Props", cleanName: "Mandalorian Helmet", source: "Stub"))])
        #expect(await good.categorize(info, existing: []).cleanName == "Mandalorian Helmet")
    }

    @Test func ollamaNotRunningFallsThrough() async {
        let chain = CategorizerChain([
            OllamaCategorizer(baseURL: "http://127.0.0.1:9", model: "nope"),
            StubCategorizer(result: CategoryResult(category: "Holiday", cleanName: "Sign", source: "Stub")),
        ])
        let start = Date()
        let r = await chain.categorize(ModelInfo(title: "Sign"), existing: [])
        #expect(r.category == "Holiday")
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test func promptListsExistingCategories() {
        let p = Categories.prompt(for: ModelInfo(title: "Sign"), existing: ["My Custom Stuff"])
        #expect(p.contains("My Custom Stuff"))
        #expect(p.contains("Title: Sign"))
    }
}

@Suite struct OrganizerTests {
    func copyFixture(_ name: String, to dir: URL, as filename: String? = nil) throws -> URL {
        let dest = dir.appendingPathComponent(filename ?? "\(name).3mf")
        try FileManager.default.copyItem(at: fixture(name), to: dest)
        return dest
    }

    @Test func filesIntoCategoryFolder() throws {
        let downloads = try tempDir(), library = try tempDir()
        let src = try copyFixture("boost", to: downloads)
        let info = try ThreeMFReader.read(src)
        let out = try LibraryOrganizer(root: library).organize(
            source: src, info: info,
            result: CategoryResult(category: "Holiday", cleanName: "Grinch Christmas Directional Sign", source: "Stub"))

        #expect(out.kind == .filed)
        #expect(out.fileURL.path == library.path + "/Holiday/Grinch Christmas Directional Sign/boost.3mf")
        #expect(!FileManager.default.fileExists(atPath: src.path))
        #expect(FileManager.default.fileExists(atPath: out.folderURL.appendingPathComponent("thumbnail.png").path))
        let md = try String(contentsOf: out.folderURL.appendingPathComponent("info.md"), encoding: .utf8)
        #expect(md.contains("Designer: Nexori Design"))
        #expect(md.contains("Design ID: US1f16d8a7958cf"))
        #expect(LibraryOrganizer(root: library).existingCategories() == ["Holiday"])
    }

    @Test func duplicateDownloadIsNotFiledTwice() throws {
        let downloads = try tempDir(), library = try tempDir()
        let org = LibraryOrganizer(root: library)
        let r = CategoryResult(category: "Holiday", cleanName: "Sign", source: "Stub")
        let first = try copyFixture("boost", to: downloads)
        let a = try org.organize(source: first, info: ThreeMFReader.read(first), result: r)
        let second = try copyFixture("boost", to: downloads, as: "boost (1).3mf")
        // AI picked a different category the second time: still recognized as the same file.
        let b = try org.organize(source: second, info: ThreeMFReader.read(second),
                                 result: CategoryResult(category: "Signs", cleanName: "Sign", source: "Stub"))
        #expect(b.kind == .duplicate)
        #expect(b.fileURL.resolvingSymlinksInPath() == a.fileURL.resolvingSymlinksInPath())
        #expect(b.category == "Holiday")
        #expect(!FileManager.default.fileExists(atPath: second.path))
        #expect(org.existingCategories() == ["Holiday"])
    }

    @Test func differentModelWithSameNameGetsSuffix() throws {
        let downloads = try tempDir(), library = try tempDir()
        let org = LibraryOrganizer(root: library)
        let r = CategoryResult(category: "Stuff", cleanName: "Thing", source: "Stub")
        let a = try copyFixture("boost", to: downloads)
        let b = try copyFixture("cipher", to: downloads)
        let outA = try org.organize(source: a, info: ThreeMFReader.read(a), result: r)
        let outB = try org.organize(source: b, info: ThreeMFReader.read(b), result: r)
        #expect(outA.folderURL.lastPathComponent == "Thing")
        #expect(outB.folderURL.lastPathComponent == "Thing (2)")
    }

    @Test func sameDesignDifferentProfileSharesFolder() throws {
        let downloads = try tempDir(), library = try tempDir()
        let org = LibraryOrganizer(root: library)
        let r = CategoryResult(category: "Holiday", cleanName: "Sign", source: "Stub")
        let a = try copyFixture("boost", to: downloads)
        let info = try ThreeMFReader.read(a)
        _ = try org.organize(source: a, info: info, result: r)
        // Fake a second profile of the same design: different bytes, same DesignModelId.
        let b = downloads.appendingPathComponent("boost.3mf")
        try FileManager.default.copyItem(at: fixture("cipher"), to: b)
        let out = try org.organize(source: b, info: info, result: r)
        #expect(out.folderURL.lastPathComponent == "Sign")
        #expect(out.fileURL.lastPathComponent == "boost (2).3mf")
        let md = try String(contentsOf: out.folderURL.appendingPathComponent("info.md"), encoding: .utf8)
        #expect(md.contains("boost (2).3mf"))
    }
}

@Suite struct WatcherTests {
    @Test func picksUpOnlyNewCompleteFiles() async throws {
        let downloads = try tempDir()
        let existing = downloads.appendingPathComponent("old.3mf")
        try FileManager.default.copyItem(at: fixture("cipher"), to: existing)

        let seen = Seen()
        let watcher = DownloadWatcher(folder: downloads, settleInterval: 0.2) { await seen.add($0) }
        try watcher.start()
        defer { watcher.stop() }

        // Simulate a browser: write a temp name, then rename when finished.
        let partial = downloads.appendingPathComponent("new.3mf.crdownload")
        try FileManager.default.copyItem(at: fixture("boost"), to: partial)
        try await Task.sleep(for: .seconds(1))
        #expect(await seen.urls.isEmpty)
        try FileManager.default.moveItem(at: partial, to: downloads.appendingPathComponent("new.3mf"))

        for _ in 0..<40 where await seen.urls.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(await seen.urls.map(\.lastPathComponent) == ["new.3mf"])
    }
}

actor Seen {
    var urls: [URL] = []
    func add(_ url: URL) { urls.append(url) }
}

/// Live comparison of the AI backends on typical titles. Opt in, because it is slow:
///   PRINTSORTER_EVAL=1 swift test --filter LiveAITests
///   PRINTSORTER_EVAL=1 PRINTSORTER_OLLAMA_MODEL=gemma4:26b swift test --filter LiveAITests
///   PRINTSORTER_EVAL=1 ANTHROPIC_API_KEY=... swift test --filter LiveAITests/claude
@Suite(.enabled(if: ProcessInfo.processInfo.environment["PRINTSORTER_EVAL"] == "1"), .serialized)
struct LiveAITests {
    /// title, description, acceptable categories
    static let cases: [(String, String?, Set<String>)] = [
        ("Articulated Dragon - Print in Place V3 (A1 mini) 🐉", "Flexible articulated dragon, prints in place with no supports.", ["Toys & Games", "Figures & Miniatures"]),
        ("Gridfinity 2x3 Screwdriver Holder", "Gridfinity bin for 6 screwdrivers.", ["Organization & Storage", "Tools"]),
        ("Bambu Lab P1S Poop Chute v2 remix", "Improved purge waste chute for the P1S.", ["Printer Parts & Upgrades"]),
        ("Pumpkin Jack-o-Lantern Tealight MULTICOLOR AMS", nil, ["Holiday"]),
        ("Wall Mounted Headphone Hook", "Screw-mount headphone hanger.", ["Household", "Organization & Storage", "Desk & Office", "Gadgets & Tech"]),
        ("Cable Clip Set (5 sizes)", "Desk cable management clips.", ["Desk & Office", "Organization & Storage", "Gadgets & Tech"]),
        ("D&D Dice Tower - Castle", "Dice tower for tabletop RPGs.", ["Toys & Games"]),
        ("Low Poly Bulbasaur", nil, ["Figures & Miniatures", "Art & Sculpture", "Toys & Games"]),
        ("Spice Rack Drawer Insert", "Fits IKEA kitchen drawers.", ["Kitchen", "Organization & Storage"]),
        ("Mandalorian Helmet - Wearable", "Full size cosplay helmet.", ["Cosplay & Props"]),
        ("Self Watering Planter Small", "Two-part planter with reservoir.", ["Garden & Outdoor"]),
        ("Cat Food Bowl Stand Elevated", nil, ["Pets"]),
        ("Fidget Gear Spinner NO AMS", nil, ["Fidgets"]),
        ("Phone Stand Adjustable", "Desk phone stand, multiple angles.", ["Desk & Office", "Gadgets & Tech"]),
        ("NEMA17 Motor Mount Bracket", "Bracket for stepper motor.", ["Functional Parts", "Printer Parts & Upgrades"]),
        ("asdf_final_v7", nil, ["Uncategorized"]),
    ]

    func evaluate(_ categorizer: any Categorizer, minimum: Int) async throws {
        var correct = 0
        for (title, desc, ok) in Self.cases {
            let info = ModelInfo(title: title, description: desc)
            let start = Date()
            let r = await CategorizerChain([categorizer]).categorize(info, existing: [])
            let hit = ok.contains(r.category)
            if hit { correct += 1 }
            print(String(format: "EVAL %@ | %@ | %@ → %@ / %@ | %.1fs", categorizer.name, hit ? "✓" : "✗",
                         title, r.category, r.cleanName, Date().timeIntervalSince(start)))
        }
        print("EVAL \(categorizer.name): \(correct)/\(Self.cases.count) correct")
        #expect(correct >= minimum)
    }

    /// Needs ANTHROPIC_API_KEY. PRINTSORTER_CLAUDE_MODEL picks another model.
    @Test(.enabled(if: !(ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"] ?? "").isEmpty)) func claude() async throws {
        let env = ProcessInfo.processInfo.environment
        let model = env["PRINTSORTER_CLAUDE_MODEL"] ?? ClaudeCategorizer.defaultModel
        try await evaluate(ClaudeCategorizer(apiKey: env["ANTHROPIC_API_KEY"]!, model: model), minimum: 13)
    }

    @Test func ollama() async throws {
        let model = ProcessInfo.processInfo.environment["PRINTSORTER_OLLAMA_MODEL"] ?? OllamaCategorizer.defaultModel
        let installed = try #require(await OllamaCategorizer.installedModels(), "Ollama is not running")
        try #require(installed.contains(model), "\(model) is not installed")
        try await evaluate(OllamaCategorizer(model: model), minimum: 13)
    }
}
