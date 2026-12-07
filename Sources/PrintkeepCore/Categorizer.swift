import Foundation

public struct CategoryResult: Sendable, Equatable {
    public var category: String
    public var cleanName: String
    public var source: String

    public init(category: String, cleanName: String, source: String) {
        self.category = category
        self.cleanName = cleanName
        self.source = source
    }
}

public protocol Categorizer: Sendable {
    var name: String { get }
    func categorize(_ info: ModelInfo, existing: [String]) async throws -> CategoryResult
}

public enum AIProvider: String, CaseIterable, Sendable, Identifiable {
    case automatic, ollama, claude, off
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .automatic: "Automatic (Claude, then Ollama)"
        case .ollama: "Ollama only"
        case .claude: "Claude only"
        case .off: "Off (everything goes to Uncategorized)"
        }
    }
}

public enum Categories {
    public static let fallback = "Uncategorized"

    /// The standard categories, with a hint for each. The AI must pick one of these, a folder the user
    /// made in their library, or Uncategorized; it can't make up new ones.
    public static let described: [(String, String)] = [
        ("Holiday", "anything themed for Christmas, Halloween, Easter or another holiday, even if it's also decor, a toy or kitchenware"),
        ("Toys & Games", "toys, articulated/flexi creatures, board games, dice towers, puzzles"),
        ("Fidgets", "fidget spinners, clickers, sliders and other sensory toys"),
        ("Model Kits", "multi-part kits you assemble, scale models of vehicles or buildings"),
        ("Figures & Miniatures", "statues of characters, busts, tabletop minis"),
        ("Cosplay & Props", "helmets, masks, armor, wearable or replica props"),
        ("Art & Sculpture", "abstract sculptures, lithophanes, artistic pieces"),
        ("Home Decor", "purely decorative items: vases, wall art, ornaments, lamps"),
        ("Household", "useful things around the house: hooks, hangers, bathroom, cleaning, laundry"),
        ("Kitchen", "anything used in the kitchen or for food and drink, including kitchen storage"),
        ("Organization & Storage", "bins, boxes, Gridfinity, drawer organizers, racks, pegboard, when not for one room above"),
        ("Desk & Office", "pen holders, desk organizers, monitor and keyboard accessories (including monitor light bars and their clamps), desk cable clips"),
        ("Gadgets & Tech", "electronics cases, phone/tablet/controller stands and mounts, chargers, Raspberry Pi and Arduino"),
        ("Tools", "hand-tool holders and accessories, jigs, workshop aids"),
        ("Printer Parts & Upgrades", "parts and mods for 3D printers, AMS and filament handling, calibration and test prints"),
        ("Functional Parts", "generic brackets, hinges, knobs and replacement parts that fit nowhere more specific"),
        ("Garden & Outdoor", "planters, plant pots, garden, camping and outdoor items"),
        ("Pets", "anything for animals: bowls, feeders, toys, aquarium and cat/dog accessories"),
        ("Vehicles", "car, bike and drone parts or accessories"),
        ("Fashion & Jewelry", "wearable accessories, jewelry, buckles"),
        ("Signs & Plaques", "signs, name plates, plaques, text keychains"),
        ("Education", "teaching models, science and math aids"),
    ]
    public static var suggested: [String] { described.map(\.0) }

    /// Folders in the library that aren't standard categories: ones the user made (or older versions created).
    static func ownFolders(_ existing: [String]) -> [String] {
        existing.filter { e in
            e.caseInsensitiveCompare(fallback) != .orderedSame
                && !suggested.contains { $0.caseInsensitiveCompare(e) == .orderedSame }
        }
    }

    /// Every answer the AI may give: the standard categories, the user's own folders, and Uncategorized.
    public static func allowed(existing: [String]) -> [String] {
        suggested + ownFolders(existing) + [fallback]
    }

    /// JSON schema for the AI's answer. The category is limited to `allowed(existing:)`.
    static func schema(existing: [String]) -> [String: Any] {
        [
            "type": "object",
            "properties": [
                "category": ["type": "string", "enum": allowed(existing: existing)],
                "cleanName": ["type": "string"],
            ],
            "required": ["category", "cleanName"],
            "additionalProperties": false,
        ]
    }

    static func prompt(for info: ModelInfo, existing: [String]) -> String {
        var p = """
        A 3D printing model has been downloaded. Choose the best category folder for it and give it a clean, short name.

        Title: \(info.title)
        """
        if let d = info.designer { p += "\nDesigner: \(d)" }
        if let profile = info.profileTitle { p += "\nPrint profile: \(profile)" }
        if let desc = info.description {
            p += "\nDescription: \(String(desc.prefix(600)))"
        }
        let extra = ownFolders(existing)
        p += "\n\nCategories (pick the most specific one that fits what the object is FOR):\n"
        p += described.map { "- \($0.0): \($0.1)" }.joined(separator: "\n")
        if !extra.isEmpty { p += "\n" + extra.map { "- \($0): (your own folder)" }.joined(separator: "\n") }
        p += """


        Category rules:
        - Answer with one of the categories above, spelled exactly as listed. Never make up a new category.
        - The user's own folders are more specific than the standard ones: use one whenever the object belongs in it.
        - If the title is meaningless (random letters, just a file name) and there is no description, or nothing above fits, use "\(fallback)".

        Name rules:
        - Keep the real name of the object, spelled exactly as in the title (e.g. "Grinch Christmas Directional Sign").
        - Remove printer models, AMS/multi-color notes, "multipart", "remix", version numbers, file jargon and emoji.
        - Do not add words that are not in the title. Title Case, at most 60 characters.
        """
        return p
    }

    static let unknownWords: Set<String> = ["unknown", "other", "misc", "miscellaneous", "none", "n/a", "uncategorized", "unsorted"]

    /// Matches the library's spelling of a category, maps "Unknown"-style answers to Uncategorized,
    /// and rejects AI names that contain words the title never had (e.g. misspellings).
    static func normalize(_ result: CategoryResult, existing: [String], info: ModelInfo) -> CategoryResult {
        var r = result
        let cat = r.category.trimmed
        if cat.isEmpty || unknownWords.contains(cat.lowercased()) {
            r.category = fallback
        } else if let match = (existing + suggested).first(where: { $0.caseInsensitiveCompare(cat) == .orderedSame }) {
            r.category = match
        } else {
            // Not a category we offered (the schema should prevent this): don't create a new folder.
            r.category = fallback
        }
        let name = r.cleanName.trimmed
        r.cleanName = name.isEmpty || !nameIsFaithful(name, to: info) ? NameCleaner.clean(info.title) : name
        return r
    }

    /// Every word in the AI's name must appear in the title (or description).
    static func nameIsFaithful(_ name: String, to info: ModelInfo) -> Bool {
        let source = (info.title + " " + (info.description ?? "")).lowercased()
        let sourceWords = Set(words(source))
        return words(name.lowercased()).allSatisfy { $0.count < 3 || sourceWords.contains($0) || source.contains($0) }
    }

    static func words(_ s: String) -> [String] {
        s.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }
}

// MARK: - Ollama (local models)

public struct OllamaCategorizer: Categorizer {
    public var name: String { "Ollama (\(model))" }
    public static let defaultURL = "http://localhost:11434"
    public static let defaultModel = "gemma4:12b-mlx"
    /// nil when the server setting isn't a valid http(s) address.
    let baseURL: URL?
    let model: String
    /// How long Ollama keeps the model in memory after a request.
    let keepAlive: String

    public init(baseURL: String = defaultURL, model: String = defaultModel, keepAlive: String = "10m") {
        self.baseURL = Self.validURL(baseURL.trimmed.isEmpty ? Self.defaultURL : baseURL.trimmed)
        self.model = model.trimmed.isEmpty ? Self.defaultModel : model.trimmed
        self.keepAlive = keepAlive
    }

    static func validURL(_ string: String) -> URL? {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host?.isEmpty == false else { return nil }
        return url
    }

    public func categorize(_ info: ModelInfo, existing: [String]) async throws -> CategoryResult {
        guard let baseURL else {
            throw NSError(domain: "Ollama", code: -4,
                          userInfo: [NSLocalizedDescriptionKey: "The Ollama server address in Settings isn't a valid http(s) URL"])
        }
        let body: [String: Any] = [
            "model": model,
            "stream": false,
            "think": false,
            "keep_alive": keepAlive,
            "options": ["temperature": 0],
            "format": Categories.schema(existing: existing),
            "messages": [
                ["role": "system", "content": "You organize a library of downloaded 3D printing files into folders."],
                ["role": "user", "content": Categories.prompt(for: info, existing: existing)],
            ],
        ]
        var req = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
        req.httpMethod = "POST"
        // Large models can take a minute or more to load into memory the first time.
        req.timeoutInterval = 240
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            let msg = String(decoding: data.prefix(300), as: UTF8.self)
            throw NSError(domain: "Ollama", code: (resp as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Ollama request failed: \(msg)"])
        }
        struct Chat: Decodable { struct Msg: Decodable { let content: String }; let message: Msg }
        struct Payload: Decodable { let category: String; let cleanName: String }
        let content = try JSONDecoder().decode(Chat.self, from: data).message.content
        let payload = try JSONDecoder().decode(Payload.self, from: Data(content.utf8))
        return CategoryResult(category: payload.category, cleanName: payload.cleanName, source: name)
    }

    /// Names of models installed in Ollama, or nil if Ollama isn't running.
    public static func installedModels(baseURL: String = defaultURL) async -> [String]? {
        guard let base = validURL(baseURL.trimmed.isEmpty ? defaultURL : baseURL.trimmed) else { return nil }
        let url = base.appendingPathComponent("api/tags")
        var req = URLRequest(url: url)
        req.timeoutInterval = 2
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        struct Tags: Decodable { struct M: Decodable { let name: String }; let models: [M] }
        return (try? JSONDecoder().decode(Tags.self, from: data))?.models.map(\.name)
    }
}

// MARK: - Claude (cloud backup)

public struct ClaudeCategorizer: Categorizer {
    public let name = "Claude"
    public static let defaultModel = "claude-haiku-5-5"
    let apiKey: String
    let model: String

    public init(apiKey: String, model: String = defaultModel) {
        self.apiKey = apiKey
        self.model = model.trimmed.isEmpty ? Self.defaultModel : model.trimmed
    }

    public func categorize(_ info: ModelInfo, existing: [String]) async throws -> CategoryResult {
        let schema = Categories.schema(existing: existing)
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 2048,
            "system": "You organize a library of downloaded 3D printing files into folders.",
            "messages": [
                ["role": "user", "content": Categories.prompt(for: info, existing: existing)],
            ],
            // Low effort is plenty for picking a folder; the schema guarantees parseable JSON.
            "output_config": [
                "effort": "low",
                "format": ["type": "json_schema", "schema": schema],
            ],
        ]
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            let msg = String(decoding: data.prefix(300), as: UTF8.self)
            throw NSError(domain: "Claude", code: (resp as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Claude request failed: \(msg)"])
        }
        struct Message: Decodable {
            struct Block: Decodable { let type: String; let text: String? }
            let content: [Block]
            let stop_reason: String?
        }
        struct Payload: Decodable { let category: String; let cleanName: String }
        let message = try JSONDecoder().decode(Message.self, from: data)
        guard message.stop_reason == "end_turn" else {
            throw NSError(domain: "Claude", code: -3,
                          userInfo: [NSLocalizedDescriptionKey: "Claude stopped early (\(message.stop_reason ?? "unknown"))"])
        }
        // Thinking blocks may come first; the answer is the text block.
        guard let text = message.content.first(where: { $0.type == "text" })?.text else {
            throw NSError(domain: "Claude", code: -2, userInfo: [NSLocalizedDescriptionKey: "Empty Claude response"])
        }
        let payload = try JSONDecoder().decode(Payload.self, from: Data(text.utf8))
        return CategoryResult(category: payload.category, cleanName: payload.cleanName, source: name)
    }
}

// MARK: - Chain

/// Tries each categorizer in turn; if all fail, files under "Uncategorized" with a cleaned title.
public struct CategorizerChain: Sendable {
    let categorizers: [any Categorizer]
    public init(_ categorizers: [any Categorizer]) { self.categorizers = categorizers }

    public static func make(provider: AIProvider, ollamaModel: String, ollamaURL: String = OllamaCategorizer.defaultURL,
                            claudeKey: String?, claudeModel: String) -> CategorizerChain {
        var list: [any Categorizer] = []
        let ollama = OllamaCategorizer(baseURL: ollamaURL, model: ollamaModel)
        let claude = claudeKey.flatMap { $0.trimmed.isEmpty ? nil : ClaudeCategorizer(apiKey: $0.trimmed, model: claudeModel) }
        switch provider {
        case .automatic:
            // Claude first: on HardEvalTests both score about 94%, but Claude is faster and needs no local setup;
            // Ollama covers no API key, no network, or an API error.
            if let claude { list.append(claude) }
            list.append(ollama)
        case .ollama: list.append(ollama)
        case .claude: if let claude { list.append(claude) }
        case .off: break
        }
        return CategorizerChain(list)
    }

    public func categorize(_ info: ModelInfo, existing: [String], log: @Sendable (String) -> Void = { _ in }) async -> CategoryResult {
        for c in categorizers {
            do {
                let r = try await c.categorize(info, existing: existing)
                return Categories.normalize(r, existing: existing, info: info)
            } catch {
                log("\(c.name) failed: \(error.localizedDescription)")
            }
        }
        return CategoryResult(category: Categories.fallback, cleanName: NameCleaner.clean(info.title), source: "none")
    }
}
