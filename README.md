# WhisperDictate

A native macOS menu-bar dictation app. Hold **Option (⌥)** to start recording, tap it again to transcribe and paste.

Backed by [whisper.cpp](https://github.com/ggerganov/whisper.cpp) running locally — no cloud, no telemetry, no subscription. The one exception is the optional Enhancement step (off by default): when enabled, the transcript is sent to the LLM provider you configure.

## Requirements

- macOS 27 or newer.
- Apple Silicon (Metal acceleration in whisper.cpp; the bundled `whisper-cli` is built for arm64 only).

That's it for end users. Models are downloaded from inside the app (AI Models tab). The whisper.cpp runtime is bundled inside the `.app`.

**Building from source** additionally needs:
- Apple Command Line Tools: `xcode-select --install`. Xcode is not needed; when the tools default to the macOS 27 SDK, `build.sh` and `scripts/test.sh` build against the bundled macOS 26 SDK instead (see `CLAUDE.md`, troubleshooting #12).
- `cmake` (`brew install cmake`) and network access on the first build: `build.sh` clones a pinned whisper.cpp release from GitHub and builds `whisper-cli` from source into `.whisper/` (later builds reuse it).
- Homebrew's `whisper-cpp` is no longer needed to build or run the app. It only matters for `swift run` dev sessions, where no bundle exists and the app falls back to `/opt/homebrew/bin/whisper-cli`.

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

The app appears in your menu bar (mic icon). No Dock icon — `LSUIElement=YES`.

**First run.** Until everything dictation needs is in place, the dashboard window opens at launch with a **Finish setup** card listing what is missing — Microphone, Input Monitoring, Accessibility, a speech model, `whisper-cli` — each with a button to the page that fixes it. The card re-checks when you come back to the app (for example from System Settings), when a download finishes, or on **Refresh**. While the configured model is missing or incomplete, a model you download becomes the active one when it finishes, even if you left the AI Models page. Once setup is complete, launches stay menu-bar only. Starting a dictation without a complete model or `whisper-cli` gives an error ("Setup incomplete: …") without turning the microphone on.

## Usage

- **Hold the push-to-dictate key** (default: ⌥, either side) for ~⅓ second → recording starts (Tink sound). You can let go — recording keeps running.
- **Tap the key again** (quick tap or another hold) → recording stops, whisper.cpp transcribes (~1–2s for short utterances on M-series), text is pasted into the foreground app.
- Pasting goes through the clipboard. By default your previous clipboard contents come back half a second after the paste, unless something else was copied in the meantime; the transcript is marked so clipboard managers that honour the nspasteboard.org convention skip it. Turn **Restore clipboard after pasting** off to keep the transcript on the clipboard. If auto-paste is disabled or Accessibility is denied, nothing is restored and you can paste manually with ⌘V. The re-paste shortcut works either way.
- **Press Esc** (the cancel shortcut) to abort: while recording it discards the audio, while whisper.cpp is transcribing it stops the transcription — nothing is pasted and nothing is saved to History. While an Enhancement request is running, Esc cancels just that request; after a dictation the raw transcript is pasted instead.
- Recordings shorter than 0.3 s are discarded like a cancel. A take with no speech (see **Skip silence** below) pastes nothing and adds no History row; re-paste still gives you the previous transcript.

While a dictation is in flight, a floating pill near the bottom of the active screen shows the live input level (recording) or a spinner (transcribing), with a hint naming your cancel shortcut. The menu bar dropdown shows the currently bound hotkey and exposes a manual "Start Recording" item, plus "Open WhisperDictate…" for the full dashboard window. When something fails or is skipped (for example "Enhancement failed: …"), the dropdown keeps that message on one line under the status until the next recording starts.

The 350 ms hold threshold plus chord detection filter out incidental modifier use (⌥-e for special characters, ⌥-click, ⌥-scroll, ⌥+key shortcuts) — chords and brief taps never start a recording; a quick tap only ever *stops* one already running. A click, key, extra modifier or scroll within 1.5 s after the hold, while the key is still down, discards the recording that hold started (it was the start of a chord); later clicks while dictating are fine.

Recording normally starts when the hold is recognised (~⅓ s after key-down), so a word spoken at once can be clipped. **Start capturing on key press** (Settings → Shortcuts) records from key-down instead; the cost is that the microphone turns on briefly on every press of the push-to-talk key, and with a pinned input device the system default input switches briefly each time.

## The dashboard window

Open via the menu-bar dropdown ("Open WhisperDictate…"). The dashboard is the canonical surface for everything beyond the hotkey loop:

| Tab          | What's there                                                                                       |
|--------------|----------------------------------------------------------------------------------------------------|
| Dashboard    | "Finish setup" checklist while something is missing (see First run), this week's stats with sparklines, recent transcriptions, quick actions. |
| Transcribe   | Drop or choose an audio or video file (M4A / MP3 / WAV / FLAC / AIFF / MP4 / MOV; not WebM) and transcribe it with the active model. The transcript keeps whisper's line breaks (one segment per line) and has **Copy** and **Save…** (plain-text `.txt`). **Cancel** stops a running job and keeps the file. A job keeps running if you leave the page. The language picker here applies to that file only; while no file is picked, it starts from the dictation language. File transcripts are not added to History. A file with no speech ends with no transcript and no message. |
| History      | Search/filter past transcriptions (persisted to `~/Library/Application Support/WhisperDictate/`). Chips: All, Today, This week, plus up to three chips for the languages you dictate in most. **Clear all…** deletes everything after a confirmation. Days from another year show the year in their heading. |
| AI Models    | Browse, download, and switch between Whisper models. Selection takes effect on the next dictation. A download keeps running if you leave the page. A partly downloaded file shows as "Incomplete download" and can't be selected: delete it, press Refresh, and download again. |
| Audio Input  | Pick a specific input device (e.g. headset mic) instead of the system default. The system default input is switched for the duration of a recording and put back afterwards — also on quit, and at the next launch if the app crashed mid-recording. |
| Dictionary   | Per-replacement rules applied post-transcription (e.g. `claude code` → `Claude Code`). The replacement spellings are also given to whisper as a hint (`--prompt`, up to 600 characters), which can help it spell names and terms right in the first place. To change a rule, delete it and add it again. |
| Enhancement  | AI post-processing: prompt picker/editor, output language, and a test-run against the active provider. |
| AI Providers | Provider for Enhancement: API key (stored in the Keychain), model, timeout. **Verify & save** checks a typed key and saves it only if the check passes (so it needs a working connection); **Set as default** makes the shown provider the one Enhancement uses. |
| Permissions  | Live status for Microphone / Input Monitoring / Accessibility, with deep links to System Settings. |
| Settings     | Shortcuts, recording feedback, and behavior toggles (table below).                                 |

## Settings

Settings live in the dashboard's Settings tab. ⌘, opens the dashboard on that tab whenever WhisperDictate is the active app, and the menu bar's "Settings…" item does the same.

| Setting                          | Default                                                          |
|----------------------------------|------------------------------------------------------------------|
| Push-to-dictate shortcut         | hold ⌥ to start, tap to stop (configurable; always a single modifier key) |
| Start capturing on key press     | off (records from key-down; see Usage)                           |
| Toggle dictation shortcut        | ⌃⌥D                                                              |
| Re-paste last transcription      | ⌃⌥V                                                              |
| Cancel current recording         | Esc (also stops a running transcription or Enhancement — see Usage) |
| Re-enhance last transcription    | unset                                                            |
| Sound cue on start & stop        | on                                                               |
| Haptic tap on Magic Trackpad     | off                                                              |
| Auto-enhance every transcription | off                                                              |
| Auto-paste after dictation       | on                                                               |
| Restore clipboard after pasting  | on (previous clipboard comes back 0.5 s after the paste)         |
| Launch at login                  | off                                                              |
| Keep history                     | Forever (choices: Forever / 30 days / 90 days / 1 year; older transcriptions are deleted at launch and after each new one) |
| Skip silence (voice activity detection) | on — has an effect only when a Silero VAD model (`ggml-silero-*.bin`) is in `~/.local/share/whisper`; the app cannot download one, so place it there yourself. Applies to dictation and to files |
| Model path                       | `~/.local/share/whisper/ggml-large-v3-turbo.bin`                 |
| `whisper-cli` path               | empty = the copy bundled inside `.app` (`/opt/homebrew/bin/whisper-cli` when running unbundled); override in Settings → Behavior |
| Language                         | set on first launch: your first macOS preferred language that whisper supports, else `auto`; `pl` for installs that already had history. 100 languages plus Auto-detect, your system languages listed first. Chosen on the Enhancement page or in the menu-bar dropdown |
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

The `.app` is self-contained. The whole whisper.cpp runtime is one file, `Contents/Resources/whisper/bin/whisper-cli`: built from source by `scripts/build-whisper.sh`, statically linked, with the Metal shaders embedded, linking only macOS system libraries, and built for the minimum macOS in Info.plist (27.0). `build.sh` refuses to finish if anything in the bundle references `/opt/homebrew` or needs a newer macOS than Info.plist promises. Recipients don't need Homebrew, don't need to download whisper.cpp, and don't need a model on disk before first launch — they pick one in the AI Models tab and the app downloads it. The very first transcription on a Mac compiles the Metal shaders and can take noticeably longer (about 18 s on the build Mac, where later runs took about 1 s).

To check a built bundle the way a recipient would run it:

```
./scripts/smoke-runtime.sh WhisperDictate.app
```

It transcribes a spoken test sentence with the bundled `whisper-cli` while `/opt/homebrew` is unreadable, and passes only if the transcript is non-empty and Metal came up. It needs at least one complete model in `~/.local/share/whisper`.

### Option A — share the pre-built `.app` (easy)

```
# You: zip with metadata preserved
cd ~/Projects/whisper-app
ditto -c -k --sequesterRsrc --keepParent WhisperDictate.app WhisperDictate.zip
```

To publish it as a GitHub release instead, `./scripts/release.sh` runs the tests, `build.sh` and the smoke test and writes `WhisperDictate.zip` (a dry run that prints the tag/push/`gh release create` commands); `./scripts/release.sh --publish` also runs them. It refuses on uncommitted changes, unpushed or unpulled commits, or an existing tag for the Info.plist version. See `CLAUDE.md` → Distribution.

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
- The bundled `whisper-cli` is arm64-only. Intel Macs won't run it.

### Option B — share the source

Recipient builds locally, ends up with their own keychain cert, clean TCC trust, no `xattr` step. Requires Apple Command Line Tools, `cmake`, and network access for the first build on their side.

```
# You: tar up the project, exclude build artifacts
cd ~/Projects
tar --exclude='whisper-app/.build' \
    --exclude='whisper-app/.whisper' \
    --exclude='whisper-app/WhisperDictate.app' \
    --exclude='whisper-app/AppIcon.icns' \
    -czf whisper-app.tar.gz whisper-app/

# They: unpack and build
tar -xzf whisper-app.tar.gz
cd whisper-app
brew install cmake         # build.sh builds whisper-cli from source with it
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
rm -rf ~/Library/Application\ Support/WhisperDictate     # history.json + any history.unreadable-<date>.json kept aside
rm -rf ~/Library/Caches/WhisperDictate                   # last recording + whisper-cli output
rm -rf ~/Library/Caches/com.gajewskij.WhisperDictate
rm -rf ~/Projects/whisper-app/.whisper                   # whisper.cpp source + build (only if you built from source)

# 4. Preferences (model path, shortcuts, dictionary rules, language, prompts
#    incl. a copy of any that failed to load, the input device to restore, etc.)
defaults delete com.gajewskij.WhisperDictate 2>/dev/null
rm -f ~/Library/Preferences/com.gajewskij.WhisperDictate.plist

# 5. TCC grants — forces fresh prompts on next install
tccutil reset Microphone     com.gajewskij.WhisperDictate
tccutil reset Accessibility  com.gajewskij.WhisperDictate
tccutil reset ListenEvent    com.gajewskij.WhisperDictate
```

API keys saved for Enhancement stay in the login keychain (service `com.gajewskij.WhisperDictate.enhancement`); remove them in Keychain Access.

**Don't delete unless you mean to:**
- `~/.local/share/whisper/*.bin` — downloaded models (1.6 GB+ each), and the Silero VAD model `ggml-silero-*.bin` if you placed one there. Wipe only if you want to redownload.
- `WhisperDictate Local Sign` cert in your login keychain — keep it; otherwise `setup-cert.sh` reruns and TCC re-prompts on every rebuild.

## Project layout

```
~/Projects/whisper-app/
├── Package.swift                       # SPM manifest, no external deps
├── Info.plist                          # bundle metadata, NSMicrophoneUsageDescription
├── setup-cert.sh                       # one-time: self-signed code-signing cert
├── build.sh                            # swift build → .app (+ bundled whisper-cli) → bundle checks → codesign
├── generate-icon.sh                    # builds AppIcon.icns (run by build.sh when missing)
├── scripts/build-whisper.sh            # builds whisper-cli from a pinned whisper.cpp tag into .whisper/ (run by build.sh)
├── scripts/smoke-runtime.sh            # transcribes with the bundled whisper-cli while /opt/homebrew is unreadable
├── scripts/release.sh                  # test → build → smoke test → zip; --publish tags and creates the GitHub release
├── scripts/test.sh                     # run the tests — plain `swift test` does not work on a CLT-only setup
├── scripts/clt-sdk.sh                  # SDK selection shared by build.sh and test.sh
├── .github/workflows/test.yml          # CI: scripts/test.sh on push and pull request
├── .whisper/                           # git-ignored whisper.cpp source + build cache
├── Tests/WhisperDictateTests/          # swift-testing suite
├── Sources/WhisperDictate/
│   ├── WhisperDictateApp.swift         # @main, MenuBarExtra + WindowGroup (dashboard) scenes
│   ├── DictationController.swift       # state machine (idle/recording/transcribing/error)
│   ├── SetupStatus.swift               # first-run checks behind the "Finish setup" card and the dictation pre-check
│   ├── Helpers.swift                   # Defaults (incl. the language table), Permissions, SystemSettings, LaunchAtLogin
│   ├── Audio/                          # AVAudioRecorder, Core Audio device catalog + input switcher, AudioLevel (HUD meter)
│   ├── Transcription/                  # Transcriber (whisper-cli Process, afconvert for other formats, VAD, prompt, dictionary rules), DictionaryRule, FileTranscription (Transcribe page job)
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
