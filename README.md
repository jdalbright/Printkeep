# Printkeep

**Your 3D-print downloads, filed for you.** Printkeep is a small Mac menu bar app. Download a `.3mf` from MakerWorld, Printables or anywhere else, and Printkeep reads what's inside, picks a category, gives it a clean name and files it into your library, with its preview picture as the folder icon.

```
~/3D Prints/
  Holiday/
    Grinch Christmas Directional Sign/
      boost.3mf
      thumbnail.png   (also used as the folder's Finder icon)
      info.md         (designer, license, print profile, description)
  Organization & Storage/
    Cable Management Box/
      ...
```

## Install
Printkeep needs macOS 14 Sonoma or later, on Apple Silicon or Intel.

1. Download `Printkeep-<version>.dmg` from the [latest release](../../releases/latest).
2. Open it and drag **Printkeep** into **Applications**.
3. Open Printkeep. This beta isn't signed by Apple yet, so macOS will say it can't check it for malware. Close that message, open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.
4. The welcome window walks you through setup: where your library lives, which folder to watch, AI and launch at login. When macOS asks to let Printkeep access your Downloads folder, click **Allow**.

Printkeep lives in the menu bar (the printer icon), not the Dock.

### Updates
From version 0.1.2 on, Printkeep updates itself: it checks once a day and asks before installing. You can also choose **Check for Updates…** from the menu, or turn automatic checks off in Settings → General. Updates are only installed if they're signed with the project's update key.

## How it works
1. It notices a new `.3mf` in your Downloads folder and waits until the download has finished.
2. It reads the title, designer, description, print profile and preview picture stored inside the file.
3. An AI picks a category and tidies the name. It chooses from a fixed list (Holiday, Kitchen, Toys & Games, Organization & Storage, Printer Parts & Upgrades and so on), so it never makes up odd new folders. Category folders you create yourself are added to that list, so a "Gridfinity" or "Warhammer" folder you make will be used for matching models. If nothing fits, the file goes to `Uncategorized`.
4. The file is moved to `<Library>/<Category>/<Name>/`. Another print profile of the same design goes into the same folder. A file that's already in your library isn't filed twice: the new download goes to the Trash and the existing copy opens instead.
5. Then it opens the file in Bambu Studio (or whatever app opens `.3mf` files on your Mac), asks first with a notification that has an **Open** button, or leaves it alone. You choose in Settings.

Files that were already in Downloads before Printkeep started are left alone. To sort them, choose **Sort .3mf Files Already in Downloads** from the menu. Those files are only filed, not opened, and you get one notification when they're all done.

## AI and privacy
Printkeep works best with **Claude** (`claude-haiku-5-5`). You need your own [Anthropic API key](https://platform.claude.com/settings/keys); it's stored in your Mac's Keychain. Sorting costs about **$0.0001 per file**, so a thousand downloads cost about ten cents, billed to your key.

Only text is sent to Anthropic: the model's title, designer, description, print profile name and the names of your category folders. The file itself never leaves your Mac.

Other options, in **Settings → AI**:
- **Ollama** runs an AI model entirely on your Mac, free and offline. Install [Ollama](https://ollama.com), then run `ollama pull gemma4:12b-mlx` (a 7.7 GB download that uses about 10 GB of memory while running). MLX models need Apple Silicon; on an Intel Mac, pick a model without `-mlx` in its name. In Automatic mode, Printkeep uses Claude first and falls back to Ollama when there's no key or no internet.
- **Off**: everything goes to `Uncategorized`, with a name cleaned up by simple rules.

On a test set of 85 real and tricky titles, Claude and Ollama with `gemma4:12b-mlx` each filed about 94% into the expected category; the misses were mostly judgment calls, like whether a coaster belongs in Kitchen or Home Decor. Claude is faster and works on any Mac; Ollama is free, private and offline but needs Apple Silicon and about 10 GB of free memory for this model.

## Settings
- **General**: the library folder, the watched folder, what to do after sorting (open in Bambu Studio, ask first, or don't open), and launch at login.
- **AI**: which AI to use, your Anthropic API key and model, and the Ollama model and server.
- **Activity**: what happened to each file. The full log is at `~/Library/Logs/Printkeep.log`.

## Building from source
Requires Xcode 26 or the Swift 6.2 toolchain.

```sh
./scripts/build-app.sh       # development build, installs ~/Applications/Printkeep.app
./scripts/release.sh 1.0.0 notes.md   # universal DMG + Sparkle appcast.xml in build/release/
swift test                   # parser, naming, organizer and watcher tests
```

`release.sh` signs and notarizes the app when `SIGN_IDENTITY` and `NOTARY_PROFILE` are set; see the comments at the top of the script. It also signs the DMG with the Sparkle update key (kept in the maintainer's login Keychain) and writes `appcast.xml`, which must be uploaded to the same GitHub release as the DMG: installed copies read `releases/latest/download/appcast.xml`.

### AI evals (opt-in, slow)
```sh
# 16 typical titles:
PRINTKEEP_EVAL=1 swift test --filter LiveAITests
PRINTKEEP_EVAL=1 PRINTKEEP_OLLAMA_MODEL=gemma4:26b swift test --filter LiveAITests
PRINTKEEP_EVAL=1 ANTHROPIC_API_KEY=... swift test --filter LiveAITests/claude

# Harder head-to-head on ~73 cases, including everything in ~/3D Prints (a few minutes):
PRINTKEEP_HARD_EVAL=1 PRINTKEEP_OLLAMA_MODEL=gemma4:12b-mlx ANTHROPIC_API_KEY=... swift test --filter HardEvalTests
```
The test fixtures in `Tests/PrintkeepTests/Fixtures/*.3mf` are copies of downloaded models. They're kept out of git because they're the designers' licensed files; the tests that need them are skipped when they're missing.

## License
[MIT](LICENSE)
