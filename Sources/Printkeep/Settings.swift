import Foundation
import Security
import PrintkeepCore

enum SettingsKey {
    static let libraryPath = "libraryPath"
    static let watchPath = "watchPath"
    static let autoOpen = "autoOpen"
    static let provider = "aiProvider"
    static let claudeModel = "claudeModel"
    static let ollamaModel = "ollamaModel"
    static let ollamaURL = "ollamaURL"
    static let bambuPath = "bambuPath"
    static let paused = "paused"
    /// Set once the welcome window has been finished; nothing is watched before that.
    static let setupDone = "setupDone"
}

enum Defaults {
    static let library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("3D Prints").path
    static let watch = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].path
    static let claudeModel = ClaudeCategorizer.defaultModel
    static let ollamaModel = OllamaCategorizer.defaultModel
    static let ollamaURL = OllamaCategorizer.defaultURL
    static let bambu = "/Applications/BambuStudio.app"

    static func register() {
        UserDefaults.standard.register(defaults: [
            SettingsKey.libraryPath: library,
            SettingsKey.watchPath: watch,
            SettingsKey.autoOpen: FileManager.default.fileExists(atPath: bambu),
            SettingsKey.provider: AIProvider.automatic.rawValue,
            SettingsKey.claudeModel: claudeModel,
            SettingsKey.ollamaModel: ollamaModel,
            SettingsKey.ollamaURL: ollamaURL,
            SettingsKey.bambuPath: bambu,
            SettingsKey.paused: false,
            SettingsKey.setupDone: false,
        ])
        // Older versions had "apple" and "openAI" providers; move anyone on those back to Automatic.
        let d = UserDefaults.standard
        if AIProvider(rawValue: d.string(forKey: SettingsKey.provider) ?? "") == nil {
            d.set(AIProvider.automatic.rawValue, forKey: SettingsKey.provider)
        }
    }
}

/// The Anthropic API key lives in the login Keychain, not in UserDefaults.
enum Keychain {
    static let service = "Printkeep.Anthropic"
    static let account = "api-key"

    static func read() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Updates the key in place (or adds it), so a failed write never loses the old key.
    /// An empty key removes it. Returns false if the Keychain refused.
    @discardableResult
    static func save(_ key: String) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        guard !key.isEmpty else {
            let status = SecItemDelete(base as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let data = Data(key.utf8)
        let status = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = base
            add[kSecValueData as String] = data
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
}
