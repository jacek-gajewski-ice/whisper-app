# WhisperDictate

A native macOS menu-bar dictation app. Hold **Option (⌥)** to start recording, tap it again to transcribe and paste.

Backed by [whisper.cpp](https://github.com/ggerganov/whisper.cpp) running locally — no cloud, no telemetry, no subscription. The one exception is the optional Enhancement step (off by default): when enabled, the transcript is sent to the LLM provider you configure.

## Requirements

- macOS 14 (Sonoma) or newer — uses SwiftUI `MenuBarExtra`.
- Apple Silicon (Metal acceleration in whisper.cpp; bundled `.so` backends are arm64-only).

That's it for end users. Models are downloaded from inside the app (AI Models tab). The whisper.cpp runtime is bundled inside the `.app`.

**Building from source** additionally needs:
- Apple Command Line Tools: `xcode-select --install`. Xcode is not needed; when the tools default to the macOS 27 SDK, `build.sh` and `scripts/test.sh` build against the bundled macOS 26 SDK instead (see `CLAUDE.md`, troubleshooting #12).
- `brew install whisper-cpp` — only at build time; `build.sh` copies whisper-cli + dylibs + ggml backends from `/opt/homebrew/...` into the `.app`. Recipients of the built app don't need Homebrew.

## Build & install

The app is built as a Swift Package executable, then wrapped in a hand-assembled `.app` bundle. No Xcode IDE is needed.

```
cd ~/Projects/whisper-app

# One-time: create a self-signed cert in your login keychain so TCC permission
# grants survive across rebuilds. May prompt for your login password.
./setup-cert.sh

# Build the .app bundle.
./build.sh

# Install — or just run from the project directory.
cp -R WhisperDictate.app /Applications/
open /Applications/WhisperDictate.app
```

The app appears in your menu bar (mic icon). No Dock icon, no main window — `LSUIElement=YES`.

## Usage

- **Hold the push-to-dictate key** (default: ⌥, either side) for ~⅓ second → recording starts (Tink sound). You can let go — recording keeps running.
- **Tap the key again** (quick tap or another hold) → recording stops, whisper.cpp transcribes (~1–2s for short utterances on M-series), text is pasted into the foreground app.
- The transcript also goes to the clipboard, so if auto-paste is disabled or Accessibility is denied you can paste manually with ⌘V.
- **Press Esc** (the cancel shortcut) to abort: while recording it discards the audio, while whisper.cpp is transcribing it stops the transcription — nothing is pasted and nothing is saved to History. While an Enhancement request is running, Esc cancels just that request; after a dictation the raw transcript is pasted instead.

While a dictation is in flight, a floating pill near the bottom of the active screen shows the live input level (recording) or a spinner (transcribing), with a hint naming your cancel shortcut. The menu bar dropdown shows the currently bound hotkey and exposes a manual "Start Recording" item, plus "Open WhisperDictate…" for the full dashboard window.

The 350 ms hold threshold plus chord detection filter out incidental modifier use (⌥-e for special characters, ⌥-click, ⌥+key shortcuts) — chords and brief taps never start a recording; a quick tap only ever *stops* one already running.

## The dashboard window

Open via the menu-bar dropdown ("Open WhisperDictate…"). The dashboard is the canonical surface for everything beyond the hotkey loop:

| Tab          | What's there                                                                                       |
|--------------|----------------------------------------------------------------------------------------------------|
| Dashboard    | This week's stats with sparklines, recent transcriptions, quick actions.                           |
| Transcribe   | Drop or choose an audio or video file (M4A / MP3 / WAV / FLAC / AIFF / MP4 / MOV; not WebM) and transcribe it with the active model. The language picker here applies to that file only. |
| History      | Search/filter past transcriptions (persisted to `~/Library/Application Support/WhisperDictate/`).  |
| AI Models    | Browse, download, and switch between Whisper models. Selection takes effect on the next dictation. A download keeps running if you leave the page. A partly downloaded file shows as "Incomplete download" and can't be selected: delete it, press Refresh, and download again. |
| Audio Input  | Pick a specific input device (e.g. headset mic) instead of the system default.                     |
| Dictionary   | Per-replacement rules applied post-transcription (e.g. `claude code` → `Claude Code`). To change a rule, delete it and add it again. |
| Enhancement  | AI post-processing: prompt picker/editor, output language, and a test-run against the active provider. |
| AI Providers | Provider for Enhancement: API key (stored in the Keychain), model, timeout. **Verify & save** checks a typed key and saves it only if the check passes (so it needs a working connection); **Set as default** makes the shown provider the one Enhancement uses. |
| Permissions  | Live status for Microphone / Input Monitoring / Accessibility, with deep links to System Settings. |
| Settings     | Shortcuts, recording feedback, and behavior toggles (table below).                                 |

## Settings

Settings live in the dashboard's Settings tab. ⌘, opens the dashboard on that tab whenever WhisperDictate is the active app, and the menu bar's "Settings…" item does the same.

| Setting                          | Default                                                          |
|----------------------------------|------------------------------------------------------------------|
| Push-to-dictate shortcut         | hold ⌥ to start, tap to stop (configurable; always a single modifier key) |
| Toggle dictation shortcut        | ⌃⌥D                                                              |
| Re-paste last transcription      | ⌃⌥V                                                              |
| Cancel current recording         | Esc (also stops a running transcription or Enhancement — see Usage) |
| Re-enhance last transcription    | unset                                                            |
| Sound cue on start & stop        | on                                                               |
| Haptic tap on Magic Trackpad     | off                                                              |
| Auto-enhance every transcription | off                                                              |
| Auto-paste after dictation       | on                                                               |
| Launch at login                  | off                                                              |
| Model path                       | `~/.local/share/whisper/ggml-large-v3-turbo.bin`                 |
| `whisper-cli` path               | empty = the copy bundled inside `.app` (`/opt/homebrew/bin/whisper-cli` when running unbundled); override in Settings → Behavior |
| Language                         | `pl` (Polish). Choices: `pl` / `en` / `auto`                     |
| Audio input device               | System default                                                   |

## Permissions

You'll be prompted for three TCC permissions on first use. Grant each once; they persist across rebuilds thanks to the stable signing identity from `setup-cert.sh`. Live status is visible in the Permissions tab.

| Permission        | Why                                                            | Restart needed after grant |
|-------------------|----------------------------------------------------------------|----------------------------|
| Microphone        | Recording audio (`AVAudioRecorder`)                            | No                         |
| Input Monitoring  | Detecting the configured hotkey globally (`NSEvent`)           | Yes                        |
| Accessibility     | Synthesizing ⌘V to paste into other apps (`CGEvent`)           | Yes                        |

## Rebuilding after code changes

```
./build.sh
pkill -x WhisperDictate
open ~/Projects/whisper-app/WhisperDictate.app
```

Permissions persist — no re-grant needed.

## Sharing the app with someone else

The `.app` is self-contained. `build.sh` bundles whisper-cli, the three dylibs (`libwhisper`, `libggml`, `libggml-base`) plus any Homebrew library those link (currently `libomp`), and the ggml backend `.so` files (Metal, BLAS, CPU variants for M1/M2-M3/M4) into `Contents/Resources/whisper/`. Recipients don't need Homebrew, don't need to download whisper.cpp, and don't need a model on disk before first launch — they pick one in the AI Models tab and the app downloads it.

### Option A — share the pre-built `.app` (easy)

```
# You: zip with metadata preserved
cd ~/Projects/whisper-app
ditto -c -k --sequesterRsrc --keepParent WhisperDictate.app WhisperDictate.zip
```

Recipient install (Apple Silicon Mac):

1. Unzip → drag `WhisperDictate.app` to `/Applications`.
2. **Strip quarantine.** Your self-signed cert isn't trusted on their machine, so without this Gatekeeper shows *"WhisperDictate is damaged and can't be opened"*:
   ```
   xattr -dr com.apple.quarantine /Applications/WhisperDictate.app
   ```
3. Open the app → grant Microphone / Input Monitoring / Accessibility on first prompt.
4. AI Models tab → click **Download** on the model they want (Large v3 Turbo is a good default at 1.6 GB).
5. Hold the push-to-dictate key (default ⌥) → speak → tap the key again → text pastes.

Limitations:
- Every rebuild you ship, they redo step 2 (`xattr`).
- TCC grants live against your cdhash on their machine; they'll re-grant whenever you push a new build. To eliminate the `xattr` step *and* the re-grants, see Option C.
- Bundled `.so` backends are arm64-only. Intel Macs won't run it.

### Option B — share the source

Recipient builds locally, ends up with their own keychain cert, clean TCC trust, no `xattr` step. Requires Apple Command Line Tools and `brew install whisper-cpp` on their side.

```
# You: tar up the project, exclude build artifacts
cd ~/Projects
tar --exclude='whisper-app/.build' \
    --exclude='whisper-app/WhisperDictate.app' \
    --exclude='whisper-app/AppIcon.icns' \
    -czf whisper-app.tar.gz whisper-app/

# They: unpack and build
tar -xzf whisper-app.tar.gz
cd whisper-app
brew install whisper-cpp   # so build.sh can copy the runtime into the .app
xcode-select --install     # if Command Line Tools aren't installed yet
./setup-cert.sh            # one-time: self-signed cert in their login keychain
./build.sh
cp -R WhisperDictate.app /Applications/
open /Applications/WhisperDictate.app
```

### Option C — Apple Developer ID (proper distribution)

$99/year Apple Developer Program → sign with a Developer ID Application certificate → notarize via `xcrun notarytool` → staple. Result: any Mac runs it without `xattr` workarounds, TCC grants persist across updates, no scary dialogs.

Worth it only if you want to share publicly. Overkill for one or two friends.

## Uninstall

```
# 1. Kill any running instance
pkill -x WhisperDictate

# 2. Remove the app
rm -rf /Applications/WhisperDictate.app
rm -rf ~/Projects/whisper-app/WhisperDictate.app   # local build artifact

# 3. App data and caches
rm -rf ~/Library/Application\ Support/WhisperDictate     # history.json
rm -rf ~/Library/Caches/WhisperDictate                   # last recording + whisper-cli output
rm -rf ~/Library/Caches/com.gajewskij.WhisperDictate

# 4. Preferences (model path, shortcuts, dictionary rules, language, etc.)
defaults delete com.gajewskij.WhisperDictate 2>/dev/null
rm -f ~/Library/Preferences/com.gajewskij.WhisperDictate.plist

# 5. TCC grants — forces fresh prompts on next install
tccutil reset Microphone     com.gajewskij.WhisperDictate
tccutil reset Accessibility  com.gajewskij.WhisperDictate
tccutil reset ListenEvent    com.gajewskij.WhisperDictate
```

API keys saved for Enhancement stay in the login keychain (service `com.gajewskij.WhisperDictate.enhancement`); remove them in Keychain Access.

**Don't delete unless you mean to:**
- `~/.local/share/whisper/*.bin` — downloaded models (1.6 GB+ each). Wipe only if you want to redownload.
- `WhisperDictate Local Sign` cert in your login keychain — keep it; otherwise `setup-cert.sh` reruns and TCC re-prompts on every rebuild.

## Project layout

```
~/Projects/whisper-app/
├── Package.swift                       # SPM manifest, no external deps
├── Info.plist                          # bundle metadata, NSMicrophoneUsageDescription
├── setup-cert.sh                       # one-time: self-signed code-signing cert
├── build.sh                            # swift build → .app → codesign (incl. bundled whisper-cli + dylibs + ggml backends)
├── generate-icon.sh                    # builds AppIcon.icns (run by build.sh when missing)
├── scripts/test.sh                     # run the tests — plain `swift test` does not work on a CLT-only setup
├── scripts/clt-sdk.sh                  # SDK selection shared by build.sh and test.sh
├── Tests/WhisperDictateTests/          # swift-testing suite
├── Sources/WhisperDictate/
│   ├── WhisperDictateApp.swift         # @main, MenuBarExtra + WindowGroup (dashboard) scenes
│   ├── DictationController.swift       # state machine (idle/recording/transcribing/error)
│   ├── Helpers.swift                   # Defaults, Permissions, SystemSettings, LaunchAtLogin
│   ├── Audio/                          # AVAudioRecorder, Core Audio device catalog + input switcher, AudioLevel (HUD meter)
│   ├── Transcription/                  # Transcriber (whisper-cli Process, afconvert for other formats, dictionary rules), DictionaryRule
│   ├── Input/                          # ShortcutBinding/Manager (configurable hotkeys), PushToTalkMonitor, Paster
│   ├── Models/                         # ModelDownloader (URLSession) + ModelRegistry (~/.local/share/whisper)
│   ├── History/                        # HistoryStore (~/Library/Application Support/WhisperDictate/history.json), StatsService
│   ├── Enhancement/                    # LLM post-processing: service, prompts, Keychain store, provider clients
│   ├── DesignSystem/                   # tokens, typography, gradients, panel/button styles
│   └── UI/
│       ├── DashboardWindow.swift       # main window: sidebar + routed detail panels
│       ├── Sidebar.swift, Topbar.swift, Router.swift, SidebarRecordingHUD.swift
│       ├── MenuBarView.swift
│       ├── RecordingHUD/               # floating pill shown while recording / transcribing
│       └── Panels/                     # Dashboard, Transcribe, History, Models, Dictionary,
│                                       #   Enhancement, AIProviders, AudioInput, Permissions, Settings
├── CLAUDE.md                           # engineering notes & troubleshooting log
└── README.md                           # this file
```

See `CLAUDE.md` for the troubleshooting log, the rationale behind specific design choices, and the list of post-plan additions / remaining gaps.
