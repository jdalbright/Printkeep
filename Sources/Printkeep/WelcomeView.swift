import AppKit
import PrintkeepCore
import SwiftUI

/// First-run setup: where the library lives, which folder to watch, AI, and launch at login.
/// Also reachable later from the menu ("Setup Guide…").
struct WelcomeView: View {
    static let windowID = "welcome"

    @Bindable var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @AppStorage(SettingsKey.libraryPath) private var libraryPath = ""
    @AppStorage(SettingsKey.watchPath) private var watchPath = ""
    @AppStorage(SettingsKey.openAfter) private var openAfter = OpenAfterSorting.always.rawValue
    @State private var apiKey = Keychain.read() ?? ""
    @State private var keySaveFailed = false
    @State private var launchAtLogin = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to Printkeep").font(.title2.bold())
                    Text("Printkeep watches for .3mf files you download, reads what's inside, and files each one into a tidy library folder with a clean name and its preview picture.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding([.horizontal, .top], 24)
            .padding(.bottom, 8)

            Form {
                Section("1. Folders") {
                    FolderRow(title: "Keep my library in", path: $libraryPath)
                    FolderRow(title: "Watch for downloads in", path: $watchPath)
                    Text("macOS will ask to let Printkeep read this folder. Click Allow.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("2. AI (recommended)") {
                    SecureField("Anthropic API key", text: $apiKey)
                        .onChange(of: apiKey) { keySaveFailed = !Keychain.save(apiKey) }
                    if keySaveFailed {
                        Text("Couldn't save the key to the Keychain.").font(.caption).foregroundStyle(.orange)
                    }
                    Text("Printkeep uses Claude to pick a category and a clean name. It costs about $0.0001 per file, billed to your own key. Only text is sent (title, designer, description, print profile and your folder names), never the file.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Link("Get an API key from Anthropic", destination: URL(string: "https://platform.claude.com/settings/keys")!)
                        .font(.caption)
                    Text("No key? Printkeep can use Ollama on your Mac instead (see Settings → AI), or skip AI and file everything under Uncategorized.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Section("3. Options") {
                    Picker("After sorting a file", selection: $openAfter) {
                        ForEach(OpenAfterSorting.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    Toggle("Launch Printkeep at login", isOn: $launchAtLogin)
                }
            }
            .formStyle(.grouped)

            HStack {
                Text("You can change all of this later in Settings.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(model.setupDone ? "Done" : "Start Sorting") {
                    try? FileManager.default.createDirectory(at: model.libraryURL, withIntermediateDirectories: true)
                    model.finishSetup(launchAtLogin: launchAtLogin)
                    dismissWindow(id: Self.windowID)
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .frame(width: 560, height: 720)
        .onAppear {
            if model.setupDone { launchAtLogin = model.launchAtLogin }
            NSApp.activate()
        }
    }
}
