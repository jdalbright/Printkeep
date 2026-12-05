import Foundation
import Testing
@testable import PrintSorterCore

/// A harder, larger head-to-head eval than LiveAITests. Opt in; it makes ~150 calls per model:
///   PRINTSORTER_HARD_EVAL=1 PRINTSORTER_OLLAMA_MODEL=gemma4:12b-mlx ANTHROPIC_API_KEY=... swift test --filter HardEvalTests
/// Covers the real library in ~/3D Prints (filed folder = expected category), custom folders, foreign-language
/// titles, junk titles, ambiguous objects, name quality and run-to-run consistency.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["PRINTSORTER_HARD_EVAL"] == "1"), .serialized)
struct HardEvalTests {
    struct Case {
        var label: String
        var info: ModelInfo
        var ok: Set<String>
        var existing: [String] = []
        /// Skip the junk-word check when the junk word is part of the object's real name.
        var checkName = true
    }

    static func c(_ title: String, _ desc: String? = nil, _ ok: Set<String>, existing: [String] = [], checkName: Bool = true) -> Case {
        Case(label: title, info: ModelInfo(title: title, description: desc), ok: ok, existing: existing, checkName: checkName)
    }

    static let hard: [Case] = [
        // Folders the user made themselves should win over the built-in list.
        c("Gridfinity Baseplate 4x4 Magnet", nil, ["Gridfinity"], existing: ["Gridfinity", "Warhammer"]),
        c("Space Marine Intercessor 32mm", "Tabletop miniature for Warhammer 40k.", ["Warhammer"], existing: ["Gridfinity", "Warhammer"]),
        c("Moon Lithophane Lamp", "Lithophane moon with an LED base.", ["Lithophanes", "Art & Sculpture", "Home Decor"], existing: ["Lithophanes"]),
        // Seasonal beats function.
        c("Halloween Skull Candy Bowl", nil, ["Holiday"]),
        c("Easter Egg Holder Bunny", nil, ["Holiday"]),
        c("Christmas Tree Cookie Cutter", nil, ["Holiday", "Kitchen"]),
        // Pets
        c("Dog Leash Hook Wall Mount", nil, ["Pets", "Household"]),
        c("Bird Feeder Hanging", nil, ["Pets", "Garden & Outdoor"]),
        c("Aquarium Filter Intake Cover", "Stops shrimp getting sucked into the filter.", ["Pets"]),
        // Printer
        c("AMS Spool Holder Riser Bambu X1C", nil, ["Printer Parts & Upgrades"], checkName: false),
        c("Filament Dryer Box Lid Adapter", nil, ["Printer Parts & Upgrades"]),
        c("Calibration Cube 20mm XYZ", "Dimensional accuracy test print.", ["Printer Parts & Upgrades", "Calibration", "Test Prints", "Calibration & Tests"]),
        // Tech / desk
        c("Raspberry Pi 5 Case with Fan", nil, ["Gadgets & Tech"]),
        c("iPhone 16 Pro MagSafe Stand", nil, ["Gadgets & Tech", "Desk & Office"]),
        c("Monitor Light Bar Clamp", nil, ["Desk & Office", "Gadgets & Tech"]),
        // Storage / tools / parts
        c("Pegboard Hooks IKEA Skadis", nil, ["Organization & Storage", "Household", "Tools"]),
        c("Drill Bit Organizer Index", nil, ["Tools", "Organization & Storage"]),
        c("Clamp for 2020 Extrusion", "T-slot clamp for aluminium profiles.", ["Functional Parts", "Tools", "Printer Parts & Upgrades"]),
        c("Replacement Dishwasher Wheel", nil, ["Functional Parts", "Household", "Kitchen"]),
        // Household / kitchen
        c("Shower Caddy Corner Shelf", nil, ["Household", "Organization & Storage"]),
        c("Toothbrush Holder", nil, ["Household"]),
        c("Coffee Scoop 10g", nil, ["Kitchen"]),
        c("Bag Clip Chip Clip Strong", nil, ["Kitchen", "Household"]),
        // Garden / vehicles
        c("Plant Pot with Drainage Saucer", nil, ["Garden & Outdoor", "Home Decor"]),
        c("Tent Stake Heavy Duty", nil, ["Garden & Outdoor"]),
        c("Bike Bottle Cage", nil, ["Vehicles", "Garden & Outdoor"]),
        c("Tesla Model 3 Cup Holder Insert", nil, ["Vehicles"]),
        c("DJI Mini 4 Pro Propeller Guard", nil, ["Vehicles", "Gadgets & Tech"]),
        // Cosplay / art / decor
        c("Iron Man Mark 85 Helmet Wearable", nil, ["Cosplay & Props"]),
        c("Master Sword Full Size Replica", nil, ["Cosplay & Props"]),
        c("Voronoi Vase Spiral Mode", nil, ["Home Decor", "Art & Sculpture"]),
        c("Geometric Wall Art Hexagon Panels", nil, ["Home Decor", "Art & Sculpture"]),
        c("David Bust Michelangelo", nil, ["Art & Sculpture", "Figures & Miniatures"]),
        c("Baby Groot Flowerpot", nil, ["Home Decor", "Garden & Outdoor", "Figures & Miniatures"]),
        // Fashion / fidgets / toys / education
        c("Heart Pendant Necklace", nil, ["Fashion & Jewelry"]),
        c("Belt Buckle Mountain", nil, ["Fashion & Jewelry"]),
        c("Infinity Cube Fidget", nil, ["Fidgets"]),
        c("Flexi Rex", nil, ["Toys & Games", "Fidgets", "Figures & Miniatures"]),
        c("Marble Run Modular Set", nil, ["Toys & Games", "Education"]),
        c("DNA Double Helix Model", "For biology class.", ["Education"]),
        c("Solar System Orrery Gear Driven", nil, ["Education", "Model Kits", "Art & Sculpture"]),
        // Signs / kits
        c("Name Plate Desk Custom Text", nil, ["Signs & Plaques", "Desk & Office"]),
        c("Keychain with your name", nil, ["Signs & Plaques", "Fashion & Jewelry"]),
        c("Wifi QR Code Sign", nil, ["Signs & Plaques"]),
        c("Saturn V Rocket 1:200 Kit", "Multi-part kit, assemble with glue.", ["Model Kits"]),
        // Other languages
        c("Portacandele Natalizio a Stella", nil, ["Holiday"]),
        c("Gewürzregal für Schublade", nil, ["Kitchen", "Organization & Storage"]),
        c("Maceta Autorriego", nil, ["Garden & Outdoor"]),
        c("Porte-clés Tour Eiffel", nil, ["Signs & Plaques", "Fashion & Jewelry", "Art & Sculpture"]),
        c("猫の置物", nil, ["Figures & Miniatures", "Home Decor", "Art & Sculpture"]),
        // Junk titles
        c("IMG_2034_final_FINAL (2)", nil, ["Uncategorized"], checkName: false),
        c("model_v3_fixed", nil, ["Uncategorized"], checkName: false),
        c("xk-77b", "A wall hook for hanging keys by the front door.", ["Household", "Organization & Storage"], checkName: false),
        c("Untitled", "Gridfinity compatible bin for SD cards.", ["Organization & Storage"], checkName: false),
        c("🔥🔥 BEST SELLER 🔥 Ultimate Cable Management Box v4.2 (P1S/X1C/A1) MULTICOLOR NO SUPPORTS",
          "Hide your power strip and messy cables under your desk.",
          ["Organization & Storage", "Desk & Office", "Household", "Gadgets & Tech"]),
    ]

    /// Every .3mf in the real library; the category folder it sits in is the expected answer.
    static func libraryCases() -> [Case] {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("3D Prints")
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        let categories = ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.sorted()
        var out: [Case] = []
        for case let url as URL in e where url.pathExtension.lowercased() == "3mf" {
            guard let info = try? ThreeMFReader.read(url) else { continue }
            let category = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
            out.append(Case(label: "[library] " + info.title, info: info, ok: [category], existing: categories))
        }
        return out.sorted { $0.label < $1.label }
    }

    static func fixtureCases() -> [Case] {
        var out: [Case] = []
        for (name, ok) in [("boost", Set(["Holiday", "Signs & Plaques"])), ("cipher", Set(["Model Kits"]))] {
            if let url = try? fixture(name), let info = try? ThreeMFReader.read(url) {
                out.append(Case(label: "[fixture] " + info.title, info: info, ok: ok))
            }
        }
        return out
    }

    nonisolated(unsafe) static let junk = try! Regex(#"(?i)\b(multi-?colou?r|multipart|remix|no ?ams|no supports|v\d+(\.\d+)?|final)\b"#)

    func run(_ categorizer: any Categorizer) async {
        let cases = Self.fixtureCases() + Self.libraryCases() + Self.hard
        var correct = 0, stable = 0, cleanNames = 0, nameChecks = 0, fellBack = 0, errors = 0
        var times: [Double] = []
        var misses: [String] = []
        for c in cases {
            var answers: [CategoryResult] = []
            for _ in 0..<2 {
                let start = Date()
                do {
                    let raw = try await categorizer.categorize(c.info, existing: c.existing)
                    times.append(Date().timeIntervalSince(start))
                    let r = Categories.normalize(raw, existing: c.existing, info: c.info)
                    if r.cleanName != raw.cleanName.trimmed { fellBack += 1 }
                    answers.append(r)
                } catch {
                    errors += 1
                    answers.append(CategoryResult(category: "ERROR", cleanName: error.localizedDescription, source: ""))
                }
            }
            let first = answers[0]
            let hit = c.ok.contains(first.category)
            if hit { correct += 1 } else { misses.append("\(c.label) → \(first.category) (want \(c.ok.sorted().joined(separator: " / ")))") }
            if answers[0].category == answers[1].category { stable += 1 }
            var nameOK = true
            if c.checkName {
                nameChecks += 1
                nameOK = first.cleanName.firstMatch(of: Self.junk) == nil
                    && !first.cleanName.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) && first.cleanName.count <= 60 && !first.cleanName.isEmpty
                if nameOK { cleanNames += 1 }
            }
            print("HARD \(categorizer.name) | \(hit ? "✓" : "✗")\(nameOK ? " " : "n") | \(c.label) → \(first.category) / \(first.cleanName)"
                  + (answers[1].category != first.category ? "  [2nd run: \(answers[1].category)]" : ""))
        }
        times.sort()
        let median = times.isEmpty ? 0 : times[times.count / 2]
        let p90 = times.isEmpty ? 0 : times[min(times.count - 1, Int(Double(times.count) * 0.9))]
        print("HARD SUMMARY \(categorizer.name): category \(correct)/\(cases.count), same answer twice \(stable)/\(cases.count), "
              + "clean names \(cleanNames)/\(nameChecks), name fallbacks \(fellBack)/\(cases.count * 2), errors \(errors), "
              + String(format: "median %.1fs, p90 %.1fs", median, p90))
        for m in misses { print("HARD MISS \(categorizer.name): \(m)") }
    }

    @Test func ollama() async throws {
        let model = ProcessInfo.processInfo.environment["PRINTSORTER_OLLAMA_MODEL"] ?? OllamaCategorizer.defaultModel
        let installed = try #require(await OllamaCategorizer.installedModels(), "Ollama is not running")
        try #require(installed.contains(model), "\(model) is not installed")
        await run(OllamaCategorizer(model: model))
    }

    @Test(.enabled(if: !(ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"] ?? "").isEmpty)) func claude() async throws {
        let env = ProcessInfo.processInfo.environment
        await run(ClaudeCategorizer(apiKey: env["ANTHROPIC_API_KEY"]!, model: env["PRINTSORTER_CLAUDE_MODEL"] ?? ClaudeCategorizer.defaultModel))
    }
}
