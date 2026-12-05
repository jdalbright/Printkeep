# PrintSorter

A menu bar app that watches `~/Downloads` for new `.3mf` files, files each one into a library and opens it in Bambu Studio.

```
~/3D Prints/
  Holiday/
    Grinch Christmas Directional Sign/
      boost.3mf
      thumbnail.png   (also used as the folder's Finder icon)
      info.md         (designer, license, profile, description)
```

## How it works
1. It notices a new `.3mf` in Downloads and waits until the download has finished.
2. It reads the title, designer, description and thumbnail that are stored inside the 3MF.
3. An AI picks a category and tidies the name. In Automatic mode it tries these in order and uses the first one that works:
   1. **Claude** (`claude-haiku-5-5`): needs an Anthropic API key. The most accurate: 73/73 on the harder test set, about 1 second per file, roughly $0.0001 per file.
   2. **Ollama** with `gemma4:12b-mlx`: the local, free backup when there's no key, no internet or an API error. 67/73 on the harder test set (it tends to file holiday items by what they do), about 2 seconds per file, loads in a few seconds and uses about 10 GB of memory. Switch models in Settings → AI.

   If none of them work, the file goes to `Uncategorized`. If the AI's name contains words that aren't in the title, the app uses a rule-based cleanup of the title instead.
4. The file is moved to `<Library>/<Category>/<Name>/`. Another print profile of the same design goes into the same folder. A file that is already in your library is not filed again: the download is moved to Trash and the existing copy is opened.
5. The file opens in Bambu Studio.

.3mf files that were already in Downloads when the app started are left alone. To sort them, choose **Sort .3mf Files Already in Downloads** from the menu.

## Install
```sh
./scripts/build-app.sh     # builds and installs ~/Applications/PrintSorter.app
open ~/Applications/PrintSorter.app
```
The first time it runs, macOS asks for permission to access your Downloads folder. Click **Allow**. Then open **Settings… → Launch PrintSorter at login**.

The app has no developer certificate, so macOS asks for that permission again after each rebuild. If the menu says "Needs permission…", use its **Grant Access** button. The log is at `~/Library/Logs/PrintSorter.log`.

## Settings
- **General**: the library folder, the watched folder, the Bambu Studio app, whether files open automatically, and launch at login.
- **AI**: Automatic, Ollama only, Claude only, or off. You can also choose the Ollama model and server. Also the Anthropic API key, which is kept in your Keychain, and the Claude model (default `claude-haiku-5-5`). Only text is sent to Anthropic, never the file.
- **Activity**: a log of what happened to each file.

## Development
```sh
swift test   # parser, naming, organizer and watcher tests

# Compare AI backends on 16 typical titles (slow, opt-in):
PRINTSORTER_EVAL=1 swift test --filter LiveAITests
PRINTSORTER_EVAL=1 PRINTSORTER_OLLAMA_MODEL=gemma4:26b swift test --filter LiveAITests
PRINTSORTER_EVAL=1 ANTHROPIC_API_KEY=... swift test --filter LiveAITests/claude

# Harder head-to-head on ~73 cases, including everything in ~/3D Prints (a few minutes):
PRINTSORTER_HARD_EVAL=1 PRINTSORTER_OLLAMA_MODEL=gemma4:12b-mlx ANTHROPIC_API_KEY=... swift test --filter HardEvalTests
```
The test fixtures in `Tests/PrintSorterTests/Fixtures/*.3mf` are copies of downloaded models. They are kept out of git because they are the designers' licensed files.
