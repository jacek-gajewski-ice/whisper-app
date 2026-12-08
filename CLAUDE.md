# Engineering notes — WhisperDictate

Companion to `README.md` (user docs). This file is the operational log: what got built differently than planned, what we hit along the way, and how to debug it next time. (The original design doc, `PLAN.md`, has been retired — see "What's been added since the original plan" below for a summary of what changed.)

## TL;DR architecture

- **App type:** SwiftUI menu-bar agent (`MenuBarExtra` + `WindowGroup` dashboard scenes), `LSUIElement=YES`. The dashboard is auto-closed on launch via `AppDelegate` so the app stays a pure menu-bar agent until the user reopens it — but only when `SetupStatus.current().isComplete`; otherwise the window is brought to the front with its "Finish setup" card. There is no `Settings` scene: the menu's "Settings…" item and an app-level ⌘, command (`CommandGroup(replacing: .appSettings)`) open the dashboard on its Settings page.
- **Trigger:** configurable global hotkey (default: hold ⌥, either side) via `NSEvent.addGlobalMonitorForEvents`. Bindings persist to UserDefaults. Push-to-talk is always a single bare modifier; the other shortcuts (toggle, re-paste, cancel, re-enhance) are key combos. (Original plan was a `KeyboardShortcuts`-based toggle; see "Hotkey rework" below.)
- **Audio:** `AVAudioRecorder` writes 16 kHz mono Int16 WAV directly. (Originally `AVAudioEngine` + `AVAudioConverter`; see "AVAudioEngine 'stop'" below.)
- **Transcription:** invokes `whisper-cli` as a subprocess (`Process`), reads `<prefix>.txt`, then lays it out: dictation collapses all whitespace to one line, file transcription keeps whisper's segment lines (`Transcriber.Layout`). File input other than WAV/MP3/FLAC is first converted to 16 kHz mono WAV with `/usr/bin/afconvert`. Optional flags: `--vad -vm <ggml-silero-*.bin>` when "Skip silence" is on and a Silero model is installed, and `--prompt` built from the dictionary's replacement strings. `-t` is the performance-core count, capped at 8. A transcript that is a single annotation (`[BLANK_AUDIO]`, `(silence)`, `*cisza*`) becomes empty. The subprocess runner is cancellable: cancelling the calling task terminates the process and throws `CancellationError`. The whisper.cpp runtime is one statically linked `whisper-cli`, built from source and bundled into `Contents/Resources/whisper/bin/`, so the recipient doesn't need Homebrew.
- **Paste:** `NSPasteboard` + synthetic ⌘V via `CGEvent`. With "Restore clipboard after pasting" on (default), `Paster` snapshots every pasteboard item first, writes the transcript with the `org.nspasteboard.TransientType` marker (clipboard managers that honour it skip the item), and puts the snapshot back 0.5 s after ⌘V (`Paster.defaultRestoreDelay`) — only if the pasteboard's `changeCount` shows nobody else wrote in between.
- **Build:** Swift Package Manager only — no Xcode, no `.xcodeproj`. Tests run through `./scripts/test.sh` (plain `swift test` does not work here — see #12 and #13). `build.sh` gets `whisper-cli` from `scripts/build-whisper.sh` (cmake build of a pinned whisper.cpp tag, cached in `.whisper/`), wraps the SPM binary in a hand-assembled `.app` bundle, and codesigns with a self-signed cert (`setup-cert.sh`). `scripts/release.sh` tests, builds, smoke-tests and zips a release. `.github/workflows/test.yml` runs `./scripts/test.sh` on `macos-latest` for every push and pull request.

## State machine

`DictationController.State`: `.idle → .recording → .transcribing → .idle` (or `.error`).

Push-to-talk gestures route through `DictationController.handlePttTrigger`: a long-hold (≥350 ms, no chord) fires `startRecording(fromPtt: true)` from `.idle`/`.error` (or promotes a silent key-down capture, below); either gesture (quick-tap or long-hold) fires `stopAndTranscribe()` from `.recording`. Releasing the modifier after a long-hold is deliberately a no-op — recording continues until the next tap. A quick-tap from idle is ignored (no accidental starts). The manual menu-bar button uses `toggle()` for the same transitions.

- **Chord after a long-hold:** a key-down, mouse-down, extra modifier or scroll (trackpad momentum scroll excluded) within `PushToTalkMonitor.defaultChordGrace` (1.5 s) of the long-hold, while the key is still down, fires `onChordAfterHold`. `handlePttChordAfterHold()` calls `cancel()` — but only when that long-hold *started* the recording (`pttStartedRecording`), so a long-hold that stopped a recording never cancels the transcription that follows. After the grace window, chords are ignored, so clicking while dictating keeps working.
- **Minimum duration:** `stopAndTranscribe()` calls `cancel()` instead when the recording is shorter than `DictationController.minimumRecordingDuration` (0.3 s); whisper never runs.
- **Capture from key-down (optional, `captureOnKeyDown`, off by default):** `onPressBegan` starts `AVAudioRecorder` silently on every press of the push-to-talk key — no state change, sound, HUD or history — if the mic is already authorized and a complete model and whisper-cli are present (`dictationBlocker` is nil). The long-hold promotes it to `.recording` with `recordingStart` = key-down time (`promoteSilentCapture`). A quick tap, a chord before the long-hold, or a press dropped mid-way (binding reload, shortcut recorder pausing the monitor) fires `onPressAborted`, which stops the recorder and deletes the file. `beginCapture` discards any silent capture first, so toggle/menu starts while ⌥ is held never call `recorder.start` twice.
- **Setup pre-check:** `startRecording` refuses with `.error` and the notice "Setup incomplete: …" when `SetupStatus.dictationBlocker` reports no complete model or no executable whisper-cli; the microphone never starts. Key-down capture is skipped in the same case.
- **Empty result:** a transcript that is empty (VAD found no speech, or annotation-only) goes to `.idle` with no paste, no history row and no Basso, and leaves `lastTranscript` / `lastRawTranscript` untouched so re-paste and re-enhance still work.
- **Notices:** `notify()` (Basso + error log) also sets `lastNotice` ("title: body"), shown as one line under the status in the menu-bar dropdown except in `.error`; it clears when the next recording starts.

The cancel shortcut (Esc by default) calls `cancel()`: in `.recording` it discards the audio; in `.transcribing` while whisper-cli runs (`transcriptionTask` set) it kills the subprocess. Both return to `.idle` with the Funk sound, no paste and no history row. During an LLM enhancement (`enhancementTask`) it cancels the request; after a dictation the raw transcript is then pasted. A cancelled re-enhance returns to `.idle` silently (info log, no notice, no Basso).

Menu-bar icon binds to state: `mic` → `mic.fill` → `waveform` → `exclamationmark.triangle`.

## Permissions (TCC)

Three required, all granted once and persistent across rebuilds because of the stable signing identity:

| Service           | TCC name           | Triggered by                                      |
|-------------------|--------------------|---------------------------------------------------|
| Microphone        | `Microphone`       | `AVCaptureDevice.requestAccess(for: .audio)` proactive call before first record |
| Input Monitoring  | `ListenEvent`      | `addGlobalMonitorForEvents(matching: .flagsChanged)` (auto on first call) |
| Accessibility     | `Accessibility`    | `AXIsProcessTrustedWithOptions([prompt: true])` on first paste attempt |

The Permissions panel surfaces all three with live status (refreshed via `IOHIDCheckAccess`, `AVCaptureDevice.authorizationStatus`, `AXIsProcessTrusted`).

## Bundled whisper.cpp runtime

`build.sh` calls `scripts/build-whisper.sh`, which builds `whisper-cli` from source, and copies the result into the `.app`. Layout:

```
WhisperDictate.app/Contents/Resources/whisper/
└── bin/
    └── whisper-cli
```

That one file is the whole runtime: libwhisper and ggml are linked statically, the Metal shaders are embedded, BLAS comes from Accelerate, and it links only system frameworks and libraries. There is no `lib/`, no dylib and no backend `.so`.

How `scripts/build-whisper.sh` builds it:

- **Pinned source** — `WHISPER_TAG` at the top of the script (currently `v1.9.4`, the version Homebrew's whisper-cpp had; its vendored ggml is 0.23.0, while Homebrew links ggml 0.24.0). It shallow-clones `github.com/ggml-org/whisper.cpp` into the git-ignored `.whisper/whisper.cpp-<tag>/`, so the first build needs network access and `cmake`. Without cmake it stops with "error: cmake not found; install it with: brew install cmake"; it never falls back to Homebrew's binary.
- **Cache** — output goes to `.whisper/build-<tag>-macos<LSMinimumSystemVersion>/bin/whisper-cli`. If that binary exists the script just prints its path, so rebuilds cost nothing. To bump whisper.cpp, edit `WHISPER_TAG` and run `./build.sh`. The cache is keyed only on tag and target, so after changing CMake flags with the same tag, delete `.whisper/build-*`.
- **CMake flags** — `BUILD_SHARED_LIBS=OFF` (one file), `GGML_METAL=ON` + `GGML_METAL_EMBED_LIBRARY=ON`, `GGML_NATIVE=OFF` (no `-mcpu=native`, so the CPU code targets the compiler's default Apple Silicon baseline and runs on any M-series Mac), `GGML_OPENMP=OFF` (Apple clang has no OpenMP; on it would link Homebrew's `libomp`), arm64 only, `CMAKE_OSX_DEPLOYMENT_TARGET` from Info.plist's `LSMinimumSystemVersion` (27.0). SDL, curl, tests and the server are off; only the `whisper-cli` target is built.
- **SDK** — `build.sh` runs it *before* sourcing `scripts/clt-sdk.sh`, so whisper.cpp always builds against the default SDK, whether started from `build.sh` or on its own.

Build-time check: `build.sh` inspects every Mach-O file in the `.app` and fails the build if any references `/opt/homebrew` (`otool -L`) or has an `LC_BUILD_VERSION` minos newer than `LSMinimumSystemVersion` (`otool -l`, compared with `sort -V`). Both kinds of file work on the build machine and fail on a recipient's (see #21).

The embedded Metal shaders are compiled when whisper-cli first runs: on the dev Mac the first run took about 18 s ("loaded 20 libraries from embedded data"), later runs about 1 s.

`Defaults.bundledWhisperCliPath` checks `Bundle.main.bundleURL/Contents/Resources/whisper/bin/whisper-cli` and prefers it; falls back to `/opt/homebrew/bin/whisper-cli` for `swift run` dev sessions where the bundle isn't assembled. That fallback is the only remaining use of Homebrew's whisper-cpp.

Codesigning: `codesign --deep` does not sign executables under `Resources/`, so `build.sh` signs `whisper-cli` explicitly with the app's identity (replacing the linker's ad-hoc signature) before the final `codesign --deep` on the `.app`.

`scripts/smoke-runtime.sh <app>` checks a built bundle: it speaks a sentence with `say`, converts it with `afconvert`, and runs the bundled whisper-cli under `sandbox-exec` with reads of `/opt/homebrew` denied. It passes when one installed model (from `~/.local/share/whisper`, `ggml-base.bin` first, Silero files skipped) gives exit 0, a non-empty transcript and `using MTL0 backend` on stderr. It omits `-np`, which would hide that line. It tries each model in turn because a truncated model fails the same way a broken runtime does (see #27).

## Distribution

Public GitHub repo: <https://github.com/jacek-gajewski-ice/whisper-app>. Releases live at `/releases`; each release attaches a `WhisperDictate.zip` (the prebuilt `.app`).

`.gitignore` excludes:
- `.build/`, `.swiftpm/`, `Package.resolved` — SPM artifacts
- `WhisperDictate.app/`, `*.zip`, `AppIcon.icns` — built outputs
- `.whisper/` — whisper.cpp source and build (`scripts/build-whisper.sh`)
- `voiceink/`, `voiceink-redesign/` — UI reference material (screenshots / mocks of the app we drew design inspiration from). Local-only, never push.
- `.DS_Store`

Cutting a new release:

```bash
# 1. Bump the version in Info.plist (build.sh copies it into the bundle; the sidebar shows it)
#    CFBundleShortVersionString -> X.Y.Z of the tag being cut
#    CFBundleVersion            -> previous build number + 1

# 2. Commit and push everything (release.sh refuses a dirty tree)
git commit -am "..."
git push

# 3. Dry run: guards, tests, build, smoke test, WhisperDictate.zip; prints the publish commands
./scripts/release.sh

# 4. Same again, then tag, push the tag and create the GitHub release
./scripts/release.sh --publish
```

`scripts/release.sh` takes the tag from `CFBundleShortVersionString` (`v<version>`). Before doing anything it refuses (exit 1) on a dirty working tree (untracked files included), a branch with no upstream or one that is ahead of or behind it (after `git fetch --no-tags`), and a tag that already exists locally or on origin. It then runs `./scripts/test.sh`, `./build.sh` and `./scripts/smoke-runtime.sh WhisperDictate.app`, and writes `WhisperDictate.zip` with `ditto -c -k --sequesterRsrc --keepParent`. With `--publish` it also runs `git tag -a vX.Y.Z -m vX.Y.Z`, `git push origin vX.Y.Z` and `gh release create vX.Y.Z WhisperDictate.zip --title vX.Y.Z --generate-notes` (GitHub's auto-generated notes). The smoke step needs a working whisper model in `~/.local/share/whisper`. Bumping Info.plist and committing/pushing stay manual.

Direct download URL pattern (stable across releases — handy for `curl` / Homebrew cask formulas):

```
https://github.com/jacek-gajewski-ice/whisper-app/releases/download/vX.Y.Z/WhisperDictate.zip
```

Recipients still need to strip the quarantine attribute (`xattr -dr com.apple.quarantine /Applications/WhisperDictate.app`) — the bundle is self-signed, so Gatekeeper rejects it on first launch otherwise. Two ways to remove that friction:

1. **Personal Homebrew tap** (free) — publish a `homebrew-whisperdictate` repo with a `Casks/whisperdictate.rb` formula pointing at the GitHub Release. Homebrew auto-strips quarantine when installing via cask, so users just `brew tap` + `brew install --cask`. Self-signed is still fine because cask doesn't enforce notarization for personal taps.
2. **Apple Developer ID + notarization** ($99/yr) — eliminates the quarantine warning entirely on any install path. Required for the official `homebrew-cask` repo.

Neither is set up yet; if/when adding the tap, remember to bump `version` + `sha256` in the cask formula on every release.

## Useful commands

```bash
# Full app log (info + error)
log show --last 5m --predicate 'subsystem == "com.gajewskij.WhisperDictate"' --info --style compact

# Live tail
log stream --predicate 'subsystem == "com.gajewskij.WhisperDictate"' --info --style compact

# Run the tests (always through the wrapper)
./scripts/test.sh

# Build (or print the cached path of) the bundled whisper-cli
./scripts/build-whisper.sh

# Prove the bundled runtime transcribes on Metal with /opt/homebrew unreadable
./scripts/smoke-runtime.sh WhisperDictate.app

# Release dry run (add --publish to tag, push and create the GitHub release)
./scripts/release.sh

# Minimum macOS and linked libraries of the bundled whisper-cli (minos must not exceed LSMinimumSystemVersion)
otool -l WhisperDictate.app/Contents/Resources/whisper/bin/whisper-cli | grep -A3 LC_BUILD_VERSION
otool -L WhisperDictate.app/Contents/Resources/whisper/bin/whisper-cli

# Input device a recording switched away from (set only until restored; see #24)
defaults read com.gajewskij.WhisperDictate inputDeviceToRestore

# Reset TCC for a clean re-prompt cycle
tccutil reset Microphone com.gajewskij.WhisperDictate
tccutil reset Accessibility com.gajewskij.WhisperDictate
tccutil reset ListenEvent com.gajewskij.WhisperDictate

# Inspect signature
codesign -dvv WhisperDictate.app
# Authority should read "WhisperDictate Local Sign" — if it reads nothing, ./setup-cert.sh wasn't run
# and TCC will re-prompt on every rebuild.

# Inspect TCC db (read-only; needs Full Disk Access for terminal to read all rows)
sqlite3 ~/Library/Application\ Support/com.apple.TCC/TCC.db \
    "SELECT service, client, auth_value FROM access WHERE client='com.gajewskij.WhisperDictate';"
```

## Troubleshooting log

Each entry: **Symptom → Root cause → Fix**.

### 1. Build failed: `external macro implementation type 'PreviewsMacros.SwiftUIView' could not be found`

**Symptom:** `swift build` aborted while compiling the `KeyboardShortcuts` SPM dependency at `Recorder.swift:172` on `#Preview { … }`.

**Root cause:** `#Preview` is a SwiftUI macro that needs Xcode's `PreviewsMacros` plugin, which isn't shipped with Command Line Tools.

**Fix (initial):** patched the checkout in `build.sh` with `sed '/^#Preview {/,/^}$/d'`.

**Fix (final):** removed the `KeyboardShortcuts` dependency entirely when we switched to push-to-talk. `NSEvent` global monitors handle modifier-only triggers natively, which `KeyboardShortcuts` does not.

### 2. `AVAudioEngine.start()` fails with `com.apple.coreaudio.avfaudio error 1937010544`

**Symptom:** Pressing "Start Recording" triggered a CoreAudio error. `1937010544` decodes to FourCC `'stop'`.

**Root cause:** `AVAudioEngine` is finicky about input-node topology and code-signing context. For ad-hoc-signed apps run outside `/Applications`, it sometimes refuses to start even with mic permission granted.

**Fixes attempted:**
- Recreating the engine per recording (so input topology is fresh post-permission). Did not help.
- Explicit `AVCaptureDevice.requestAccess` before `start()`. Did not help.

**Fix (final):** **switched to `AVAudioRecorder`**, the higher-level CoreAudio wrapper. It accepts an explicit settings dict (`AVFormatIDKey: kAudioFormatLinearPCM`, `AVSampleRateKey: 16_000`, `AVLinearPCMBitDepthKey: 16`, etc.) and writes the WAV directly. No converter, no engine, no flake.

### 3. macOS log shows `<private>` instead of error details

**Symptom:** `log show` output was `recorder.start failed: <private>` — the actual error was redacted.

**Root cause:** macOS `Logger` redacts string interpolations by default — strings need to be marked `public` to appear in `log show`.

**Fix:** annotate sensitive interpolations with `\(value, privacy: .public)`. Used selectively for error messages, file paths, and diagnostic context. Standard for any Swift app whose logs you actually want to read from the terminal.

### 4. TCC permission prompts re-fire after every rebuild

**Symptom:** Even though Accessibility / Input Monitoring were toggled on in System Settings, every rebuild triggered the prompt again. The toggle stayed on but the OS treated the new binary as untrusted.

**Root cause:** TCC stores grants against a code-signing **designated requirement**. For ad-hoc-signed binaries (`codesign --sign -`), the designated requirement effectively reduces to the binary's `cdhash`. Every rebuild changes the cdhash → grant becomes orphaned → re-prompt.

**Fix:** `setup-cert.sh` creates a 10-year self-signed RSA cert with `extendedKeyUsage = codeSigning` in the login keychain. `build.sh` detects it and signs with that identity instead of ad-hoc. The certificate hash stays stable across rebuilds → designated requirement is stable → TCC keeps the grants.

Verify with `codesign -dvv WhisperDictate.app` — `Authority` should read `WhisperDictate Local Sign`.

### 5. `setup-cert.sh` failed: `MAC verification failed during PKCS12 import (wrong password?)`

**Symptom:** `security import bundle.p12` rejected the PKCS12 file even though the password was correct (empty).

**Root cause:** Modern OpenSSL writes PKCS12 files with a SHA-256 MAC by default. macOS's `security` CLI only supports the older PKCS12 v1 algorithms (SHA-1 MAC, PBE-SHA1-3DES).

**Fix:** skip PKCS12 entirely. `security import` accepts `.pem` directly — import the certificate and private key as separate PEM files. No algorithm negotiation, no `-legacy` flag, no friction.

### 6. Push-to-talk release event sometimes missed

**Symptom:** Holding ⌥ started recording, but releasing ⌥ didn't always stop it. Pressing again logged "PTT press ignored in state Recording…", proving our state machine never saw the release.

**Root cause:** `addGlobalMonitorForEvents(matching: .flagsChanged)` events occasionally arrive out of order or get dropped under audio activity. The press for left ⌥ has `keyCode == 58` and `modifierFlags.option == true`; the release has the same `keyCode == 58` and `modifierFlags.option == false`.

**Mitigation:** added per-event diagnostic logging (`flagsChanged kc=… optionDown=… holding=…`) so the actual event sequence is visible. With Input Monitoring properly granted via the stable signing identity, the issue went away — earlier symptoms were largely from missing permission silently dropping events.

### 7. Pasting failed silently after transcription

**Symptom:** Transcription succeeded (`recording.txt` had the text) but the foreground app didn't get pasted into.

**Root cause:** `Paster.pasteText` was checking `AXIsProcessTrusted()` and bailing silently if false. The Accessibility prompt was never shown, so the user never knew anything needed to be granted.

**Fix:** switch to `AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt: true])` — this surfaces the system prompt the first time. The text always lands on the clipboard before the trust check, so even on the first call (with prompt up) the user can paste manually with ⌘V.

**Current state:** since clipboard restore (TL;DR "Paste"), `Paster.pasteText` checks trust first. When untrusted it writes the transcript with a plain `copyOnly` and never restores, so the clipboard still holds it for a manual ⌘V.

### 8. `NSUserNotification` deprecation warnings

**Symptom:** Build warnings about `NSUserNotification` and `NSUserNotificationCenter` being deprecated since macOS 11.

**Fix:** replaced with `Logger.error` + `NSSound(named: "Basso").play()`. The menu bar icon already flips to `.error` and the dropdown shows the message; we don't need a banner. The full `UserNotifications` framework would require auth-prompt plumbing for what amounts to a beep.

### 9. Build pulled `~/Projects/whisper/` source by accident

Not a real issue but worth noting: this app lives at `~/Projects/whisper-app/`, not `~/Projects/whisper/` (the bash-script-based predecessor). Both directories coexist; the bash script is kept as a debugging fallback.

### 10. Window painted but every click was a no-op (and Cmd-Q ignored)

**Symptom:** After wiring the dashboard to real backends, the window rendered correctly — sidebar, hero, stat tiles, all visible — but every button was dead. Sidebar nav, Quick Actions, even the menu bar's `Quit WhisperDictate` did nothing. The app couldn't be quit through normal channels.

**Root cause:** The `WhisperDictateApp` struct grew a custom `init()` that did three things at once:

1. Manually assigned two `@StateObject`s via `_property = StateObject(wrappedValue:)` (because the second one had a dependency on the first).
2. Created a `private let shortcuts: ShortcutManager` plain stored property.
3. Called `shortcuts.start()` synchronously inside that init — installing an `NSEvent.addGlobalMonitorForEvents` for `.keyDown`.

This combo scrambled SwiftUI's `App` lifecycle. The scene came up but never wired its event-routing properly, so SwiftUI buttons never received clicks and `NSApp.terminate(nil)` from the menu bar didn't reach the runloop.

**Fix:** Drop the custom init entirely. Let `@StateObject` use its default-init expression form, and have `DictationController` own its `HistoryStore` directly (`let history = HistoryStore()`) so no cross-StateObject dependency exists. Move `ShortcutManager.start()` into the window's `.onAppear`, gated by a `@State` so it runs exactly once:

```swift
@StateObject private var controller = DictationController()
@StateObject private var deviceCatalog = AudioDeviceCatalog()
@State private var shortcuts: ShortcutManager?

WindowGroup(...) {
    DashboardWindow()
        ...
        .onAppear {
            if shortcuts == nil {
                let mgr = ShortcutManager(controller: controller)
                mgr.start()
                shortcuts = mgr
            }
        }
}
```

**Rule of thumb:** if you find yourself writing `init()` in a SwiftUI `App` to assign StateObjects and run side effects, you've probably built a future hang. Side-effecting setup (event monitors, hardware probes, file watchers) belongs in `.onAppear`, not in `App.init`.

**Current state:** the code has moved on from the snippet above. `ShortcutManager` and `PushToTalkMonitor` are now created and started in `DictationController.init()`, which `@StateObject` runs lazily rather than from `App.init`. The controller also owns `history`, `enhancementService` and `promptStore`; `WhisperDictateApp` has no `.onAppear` wiring and injects those as environment objects (see #16). It does have an `init()` again, limited to one UserDefaults write (`Defaults.storeLanguageAtLaunchIfUnset()`, which must run before `FileTranscription` copies `Defaults.language`); it assigns no StateObjects and installs nothing. App-level StateObjects now include `ModelDownloader` (#20) and `FileTranscription`.

### 11. Bundled whisper-cli loaded backends from the wrong place

**Superseded** by #21: the bundle now holds one static whisper-cli with no backend `.so` files, so the layout below no longer exists.

**Symptom:** After bundling whisper-cli + dylibs into the `.app`, smoke-testing the bundled binary still showed log lines like:

```
load_backend: loaded BLAS backend from /opt/homebrew/Cellar/ggml/0.10.1/libexec/libggml-blas.so
```

The dev machine has Homebrew, so this works there, but on a recipient's machine that path doesn't exist and ggml would fall through to its other search paths.

**Initial wrong fix:** assumed `GGML_BACKEND_PATH` was the env var to redirect the search. Set it on the spawned `Process` in `Transcriber`. Backends still loaded from Homebrew — env var ignored for the standard search.

**Root cause:** `GGML_BACKEND_PATH` is for loading an *extra* out-of-tree backend, not for overriding where the standard set is searched. The standard search uses, in order: a compile-time `GGML_BACKEND_DIR` macro (Homebrew path), the **executable's directory**, then cwd. Verified by reading `ggml_backend_load_best` in `src/ggml-backend-reg.cpp`.

**Fix:** put the backend `.so` files in `Contents/Resources/whisper/bin/` next to `whisper-cli` — that's the executable directory ggml probes when the compile-time path fails. Removed the `GGML_BACKEND_PATH` plumbing in `Transcriber`. Layout invariant going forward: backends live next to whisper-cli, dylibs live one level up in `lib/` (where `@rpath` resolves via the existing `@loader_path/../lib` rpath).

### 12. Build fails on every `@State`: `plugin for module 'SwiftUIMacros' not found`

**Symptom:** after Command Line Tools updated to the macOS 27 SDK (Swift 6.4), `swift build` fails on every `@State` property (about 50) with `external macro implementation type 'SwiftUIMacros.StateMacro' could not be found for macro 'State()'`.

**Root cause:** the macOS 27 SDK declares `State()` as a macro next to the `State` property wrapper, and the compiler picks the macro. Its plugin ships only with Xcode — the same class of problem as #1.

**Fix:** `scripts/clt-sdk.sh` (sourced by `build.sh` and `scripts/test.sh`) sets `SDKROOT` to `/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk`, where `@State` is still a plain property wrapper. It does nothing when `SDKROOT` is already set, when Xcode is the active toolchain, or when that SDK is missing. A bare `swift build` still fails; use the scripts, or `export SDKROOT=…` first. This lasts only as long as Command Line Tools keep shipping the 26 SDK.

### 13. Tests fail to compile: `plugin for module 'TestingMacros' not found`

**Symptom:** `@Test` and `#expect` stop resolving under Swift 6.4, even with the framework search paths `scripts/test.sh` already passed.

**Root cause:** SwiftPM's default build system changed (build products now land in `.build/out/`) and no longer adds `usr/lib/swift/host/plugins/testing/` to the compiler's plugin search path. Confirmed by running the suite with `--build-system native` and no plugin path: it compiles and passes.

**Fix:** `scripts/test.sh` passes `-Xswiftc -plugin-path -Xswiftc <CLT>/usr/lib/swift/host/plugins/testing`.

### 14. Bundled runtime linked Homebrew's `libomp` by absolute path

**Superseded** by #21: whisper-cli is now built from source with OpenMP off and no Homebrew libraries, so the rewrite described here is gone (the `/opt/homebrew` check remains).

**Symptom:** `otool -L` on the bundled files showed `/opt/homebrew/opt/libomp/lib/libomp.dylib` — on the three `libggml-cpu-*.so` backends with ggml 0.10, and on `libggml-base.0.dylib` as well from ggml 0.24. It loads on the build machine and cannot load on a Mac without Homebrew.

**Root cause:** `build.sh` rewrote only the two ggml references it knew by name. Homebrew's ggml gained an OpenMP dependency and nothing noticed.

**Fix:** the generic rewrite described under "Bundled whisper.cpp runtime", plus the build-time check for leftover `/opt/homebrew` references. On the build machine ggml still loads its backends from the Homebrew Cellar first (see #11), so two copies of `libomp` end up in the process; whisper-cli transcribes correctly that way.

**How it was checked:** running the bundled CLI under `sandbox-exec -p '(version 1)(allow default)(deny file-read* (subpath "/opt/homebrew"))'` makes Homebrew unreadable. The rebuilt bundle loads all three backends from inside the `.app` and transcribes; the bundle built before this fix aborts with `GGML_ASSERT(device) failed` (no CPU backend). A denied read is not identical to a missing path, so a run on a Mac that really has no Homebrew is still worth doing before the next release.

### 15. File transcription wrote `<name>.txt` next to the source file

**Symptom:** transcribing `~/Documents/notes.mp3` from the Transcribe panel overwrote `~/Documents/notes.txt`. For a file whisper-cli cannot read (`.m4a`, `.mp4`, `.aiff`), the panel showed the contents of an existing `notes.txt` as the transcript.

**Root cause:** `Transcriber` passed the input path minus its extension as whisper-cli's `-of` prefix. whisper-cli also exits 0 without writing anything when it cannot read the input, so whatever `.txt` was already at that path got read back. The dictation path had the same hole: a failed run would re-paste the previous `recording.txt`.

**Fix:** output always goes to `~/Library/Caches/WhisperDictate/<name>.txt`, and that file is deleted before each run, so a run that produces nothing surfaces as `TranscriberError.noOutput`. A user's file gets a unique `file-<UUID>` stem there, so a file named `recording.wav` cannot collide with the dictation's cache files. `noOutput` carries whisper-cli's stderr, and the message shows its `error:` line instead of a cache path.

### 16. Enhancement silently skipped until a window or the menu had been opened

**Symptom:** with "Auto-enhance every transcription" on, a dictation made right after launch was pasted raw, with no error. Once the dashboard or the menu-bar menu had been opened, enhancement worked.

**Root cause:** `PromptStore` and `EnhancementService` were `@StateObject`s of `WhisperDictateApp`, handed to the controller from `.onAppear` on the dashboard and the menu content. Until one of those appeared, the controller's optional references were nil and `runEnhancementOrPaste` took the raw path.

**Fix:** `DictationController` owns both (`let enhancementService`, `let promptStore`), like `history`; the app injects `controller.promptStore` / `controller.enhancementService` as environment objects. Nothing the hotkey path needs may depend on a view having appeared.

### 17. File transcription: "No transcript produced" for `.m4a` / `.mp4` / `.aiff`

**Symptom:** the Transcribe panel accepted these formats and then failed with "No transcript produced".

**Root cause:** whisper-cli reads only WAV, MP3 and FLAC. For anything else it exits 0 and writes no `.txt` (see #15).

**Fix:** `Transcriber` converts every other supported type to 16 kHz mono WAV in the cache dir with `afconvert -f WAVE -d LEI16@16000 -c 1 --mix` (without `--mix`, `-c 1` keeps only the first channel of uncompressed stereo input) and deletes the copy afterwards; a failed conversion surfaces as `TranscriberError.conversionFailed`. `afconvert` reads movie containers, including ones with a video track, but not WebM (`Couldn't open input file ('typ?')`), so `.webm` is not in `Transcriber.supportedExtensions`.

### 18. OpenAI enhancement about to break: model IDs retired, GPT-6 rejects `temperature`

**Symptom:** the OpenAI picker offered only gpt-5 / gpt-4.1 IDs, which OpenAI retires between Dec 11, 2026 and Jan 14, 2027.

**Root cause:** the model lists are hardcoded, and `OpenAIChatClient` always sent `temperature`, which GPT-6 models reject at their default reasoning effort.

**Fix:** `EnhancementProviderKind.hardcodedModels` was checked against provider documentation and the OpenAI default is now `gpt-6-luna`; `OpenAIChatClient` omits `temperature` for `gpt-6*`. A stored model no longer in the list still shows in the picker (`modelChoices(including:)`).

### 19. Date-grouping test failed only in another time zone

**Symptom:** a history-grouping test passed locally and failed under `TZ=America/Los_Angeles`.

**Root cause:** `HistoryStore.grouped` bucketed records with the injected calendar, but the heading `DateFormatter` used the system time zone, so a heading could name a different day than its bucket.

**Fix:** the formatter takes `calendar.timeZone`. Running the suite under another zone (`TZ=America/Los_Angeles ./scripts/test.sh`) catches this class of bug.

### 20. Model download progress lost on navigation, downloaders never freed

**Symptom:** leaving the AI Models page during a download hid its progress, and coming back allowed the same download to be started again.

**Root cause:** each `ModelsPanel` created its own `ModelDownloader` as a `@StateObject`. `URLSession` holds its delegate strongly until the session is invalidated, which never happened, so every panel visit also leaked a downloader.

**Fix:** one app-level `ModelDownloader` (`@StateObject` in `WhisperDictateApp`, injected as an environment object), so its existing "already downloading" guard in `start` now covers every visit, and the panel refreshes on the published `completedCount` instead of an `onComplete` closure.

### 21. Bundled runtime required macOS 27 while Info.plist promised 14

**Symptom:** in the 2.0 bundle built on the dev Mac (macOS 27), `otool -l` showed `minos 27.0` on `whisper-cli`, every dylib and every backend `.so` copied from Homebrew, against `LSMinimumSystemVersion` 14.0 and a 14.0 app binary. A copy of the new `build.sh` made to bundle those files fails with four errors (both reference `/opt/homebrew`, both need macOS 27.0). Nothing has been run on macOS 14 to 26, so that they fail to load there is inferred from the minos value, not observed.

**Root cause:** Homebrew's builds carry minos 27.0, and `build.sh` copied them unchanged and checked only for `/opt/homebrew` references.

**Fix:** `scripts/build-whisper.sh` builds whisper-cli from a pinned whisper.cpp tag with `CMAKE_OSX_DEPLOYMENT_TARGET` from Info.plist, statically, so there is one file and no Homebrew library (see "Bundled whisper.cpp runtime"). `build.sh` fails on any Mach-O file in the `.app` whose minos is newer than `LSMinimumSystemVersion`. The bundled whisper-cli and the app binary then showed minos 14.0 and linked only system libraries. The minimum was later raised to 27.0 (see "Design decisions"), so whisper-cli is now built for 27.0. The check uses `grep >/dev/null`, not `grep -q`: under `pipefail` an early `grep -q` exit can SIGPIPE `otool` and hide a match.

### 22. A chord just after the long-hold started a recording

**Symptom (found by reading the code):** ⌥-click or ⌥-scroll that came a moment after the 350 ms hold started a recording and kept it. Scroll events were not watched at all.

**Root cause:** chord detection (`markDirty`) only suppressed the gestures *before* the long-hold fired; afterwards a chord changed nothing. The intervening-event mask had no `.scrollWheel`.

**Fix:** the chord grace window and `pttStartedRecording` check described under "State machine". `.scrollWheel` is in the mask, and `PushToTalkMonitor.isChordEvent(type:momentumPhase:)` ignores trackpad momentum scroll, so a flick-scroll finishing on its own does not count. Covered by monitor tests; the in-app recording branch needs a real microphone and has not been exercised.

### 23. History or prompts overwritten after a failed decode

**Symptom (found by reading the code):** if `history.json` or the stored enhancement prompts could not be decoded, the next save would replace them.

**Root cause:** `HistoryStore.load()` logged the error and started with no records, so the next `append` wrote a file holding only the new record. `PromptStore.loadAndReseed` decoded with `try?`, fell back to an empty list and saved the seeds over the stored data.

**Fix:** an unreadable history file is moved aside to `history.unreadable-<yyyyMMdd-HHmmss>.json` in the same directory before anything can write, and the new path is logged (category `History`). Undecodable prompt data is copied to the UserDefaults key `enhancement.customPrompts.unreadable` (latest copy only) before reseeding.

### 24. System default input left switched after a quit or crash

**Symptom (found by reading the code; the quit and crash paths have not been tried):** with a pinned non-default input device, quitting or crashing mid-recording would leave the macOS default input on the pinned device.

**Root cause:** `AudioRecorder` put the previous default input back only in `stop()`, which a quit or crash mid-recording never reached.

**Fix:** `DictationController.init` observes `NSApplication.willTerminateNotification` and calls `recorder.stop()` (this also covers a silent key-down capture). When `AudioRecorder.start` switches the default input it stores the previous device's UID under `inputDeviceToRestore`, which `stop()` removes; at the next launch `AudioRecorder.restoreInputLeftByPreviousRun()` sets that device back, if it still exists, and clears the key.

### 25. Silence transcribed as words

**Symptom:** whisper-cli on 4 s of silence without VAD returned "you"; with a `--prompt` and no VAD it returned "Sous-titrage Société Radio-Canada".

**Root cause:** whisper invents text for audio that has no speech.

**Fix:** three parts. Recordings under 0.3 s are discarded before whisper runs (`minimumRecordingDuration`). With "Skip silence" on and a `ggml-silero-*.bin` in `~/.local/share/whisper` (the last by name, `ModelRegistry.vadModel(in:)`), whisper-cli gets `--vad -vm <file>`; whisper-cli 1.9.4 then exits 0 and writes an empty `.txt` for pure silence, which becomes "" — while unreadable input still writes no `.txt` and stays `TranscriberError.noOutput`. A transcript that is exactly one annotation becomes "" (`Transcriber.isAnnotationOnly`); `-sns` is deliberately not used. The annotation filter does not catch invented words like "you"; only VAD does, and the app cannot download a Silero model.

### 26. Re-paste and re-enhance lost the transcript after a silent take

**Symptom (found by reading the code):** dictating, then dictating silence, then pressing re-paste pasted nothing.

**Root cause:** the transcription task set `lastRawTranscript` to the empty result, and `runEnhancementOrPaste`'s empty guard set `lastTranscript = ""`.

**Fix:** an empty result leaves both untouched.

### 27. Smoke test failed like a broken runtime on a truncated model

**Symptom:** `scripts/smoke-runtime.sh` failed with exit 134, an empty transcript and no Metal line. `~/.local/share/whisper/ggml-base.bin` on the dev Mac was 83,456,000 bytes, about 148 MB in the catalog; both Homebrew's and the bundled whisper-cli abort on it with `not all tensors loaded from model file - expected 245, got 78`.

**Root cause:** the smoke test used `ggml-base.bin` whenever it existed. A truncated model and a broken runtime produce the same failure.

**Fix:** the script tries every installed `ggml-*.bin` (Silero files skipped, `ggml-base.bin` first) and passes when one transcribes on Metal. The app shows such a file as "Incomplete download" (`ModelRegistry.isIncomplete`): delete it, press Refresh on AI Models and download it again.

### 28. Anthropic enhancement could paste a cut-off text

**Symptom (found by reading the code; not exercised against the API):** an Anthropic reply that hit the 4096-token `max_tokens` limit was used as the enhanced text.

**Root cause:** `AnthropicClient` ignored `stop_reason`.

**Fix:** `stop_reason == "max_tokens"` throws `EnhancementError.invalidResponse("output was truncated at the N-token limit")`, which is not retried, so the raw transcript is pasted with an "Enhancement failed" notice. `verify()` passes `acceptTruncated: true`, since its 1-token probe always stops on the limit.

### 29. Transcription crashed: a stored override pointed at another copy's whisper-cli

**Symptom:** a new build run from the repo recorded, then failed with "Transcription failed: whisper-cli exited 11", and nothing was pasted. The logged stderr began with `load_backend: loaded BLAS backend from /opt/homebrew/Cellar/ggml/0.24.0/libexec/libggml-blas.so`, a line the static bundled binary never prints.

**Root cause:** UserDefaults held `whisperCliPath = /Applications/WhisperDictate.app/Contents/Resources/whisper/bin/whisper-cli` (the Settings "whisper-cli override"), so the new build ran the binary inside the installed 11 Nov bundle. That binary segfaults when given `--vad` (exit 139 from a shell) and transcribes the same recording without it; Homebrew's `/opt/homebrew/bin/whisper-cli` and the new bundled binary both work with `--vad`.

**Fix:** `defaults delete com.gajewskij.WhisperDictate whisperCliPath` (or empty the override field in Settings). No code change. When a transcription fails, check the override first: `defaults read com.gajewskij.WhisperDictate whisperCliPath`.

## Design decisions worth remembering

- **macOS 27 only.** `LSMinimumSystemVersion` is 27.0 because the app has never run on an older macOS, and older versions are deliberately unsupported. Only Info.plist enforces it: `Package.swift` still says `.macOS(.v14)` (the build uses the macOS 26 SDK, see #12), so the app binary's minos stays 14.0.

- **No Xcode.** Plan originally specified an `.xcodeproj`; we switched to SPM + manual `.app` because the user wanted to build with Command Line Tools only. Trade-off: no SwiftUI Previews, no Interface Builder, no automatic asset catalog compilation. We don't need any of those for this app.

- **No asset catalog.** SF Symbols accessed directly via `Image(systemName:)`. Avoids needing `actool` (Xcode-only).

- **Push-to-talk on a bare modifier.** Unconventional — most apps require a modifier+key combo. Trade-off: ⌥ alone is overloaded in macOS (special characters, ⌥-click). User explicitly preferred this; we can add a hold-debounce if it gets noisy.

- **Self-signed cert in user keychain, not ad-hoc.** Many "personal use" Mac app guides recommend ad-hoc, but ad-hoc kills TCC persistence the moment you change a single line of code. Self-signed in login keychain is one extra step (`setup-cert.sh`) and removes a recurring pain point.

- **Subprocess `whisper-cli` per transcription, not a long-lived `whisper-server`.** Keeps the architecture simple. ~2s model-load cost per dictation is acceptable. v2 candidate: link `libwhisper.dylib` directly or run `whisper-server` on localhost.

## What's been added since the original plan

The app outgrew the menu-bar-plus-Settings-window scope. Now ships with a full SwiftUI dashboard (sidebar + per-page panels) — `Sources/WhisperDictate/UI/{Sidebar,Topbar,DashboardWindow,Router}.swift` + `UI/Panels/*.swift`. Major capabilities wired through:

- **Configurable shortcuts** (`Input/ShortcutBinding.swift`, `Input/ShortcutManager.swift`) — push-to-dictate, toggle-dictation, re-paste, cancel. Bindings persist to UserDefaults; `ShortcutManager` caches the four key-combo bindings and reloads them on `.shortcutBindingsChanged`, and the match decision is the pure `ShortcutManager.action(keyCode:eventFlags:bindings:)`. Replaces the original ⌥-hardcoded design.
- **Two-gesture push-to-dictate** (`PushToTalkMonitor.swift`) — a 350 ms `holdThreshold` splits bare-modifier presses into **long-hold** (starts recording; the subsequent release is a no-op) and **quick-tap** (stops an active recording; ignored from idle). Any intervening keyDown / mouseDown / extra modifier while the bound modifier is down marks the press as a chord and suppresses both gestures — this is what keeps ⌥-e and ⌥-click from triggering recordings. Scroll counts too (momentum scroll excluded), and a chord within 1.5 s *after* the long-hold discards the recording it started (#22). Optional capture from key-down (`captureOnKeyDown`) uses the monitor's `onPressBegan` / `onPressAborted` callbacks; see "State machine". Replaces the original 150 ms hold-debounce with release-to-stop.
- **Transcription history** — persisted at `~/Library/Application Support/WhisperDictate/history.json` (`HistoryStore.defaultFileURL`) via `History/HistoryStore.swift`. Records change on the main actor; `save()` hands a snapshot to a private serial queue (`com.gajewskij.WhisperDictate.history-write`) that encodes it and writes atomically, and the quit handler waits for that queue (`waitForPendingWrites()`) so the last dictation is not lost. An unreadable file is moved aside (#23). Retention: `historyRetentionDays` (Settings → Behavior → "Keep history": Forever / 30 / 90 / 365 days, default 0 = forever), applied by `HistoryStore.pruned(_:retentionDays:now:)` at launch and on each append, as a cut at days × 86,400 s before now. The History page has "Clear all…" with a confirmation (`clearAll()`), renders a `LazyVStack` of `Section`s, and offers chips All / Today / This week plus up to three language chips, the most frequent `HistoryRecord.language` codes (`HistoryStore.topLanguages`). `History/StatsService.swift` derives weekly/daily aggregates; each dashboard stat tile draws its own daily series via `dailyBuckets(records:metric:)` (`DailyMetric`: sessions / words / wpm / keystrokes; WPM is a per-day ratio of totals). Date grouping for the history list is one function, `HistoryStore.grouped(_:now:calendar:)`: it buckets by `calendar.startOfDay`, headed Today, Yesterday, `MMM d`, or `MMM d, yyyy` for a year other than `now`'s.
- **Custom dictionary** — `UI/Panels/DictionaryPanel.swift` + `Defaults.{load,save}DictionaryRules`. Rules applied in `Transcriber.swift` via `applyDictionaryRules()` before the result returns. Their replacement strings also go to whisper-cli as `--prompt` (`Transcriber.vocabularyPrompt`: trimmed, de-duplicated in order, comma-joined, cut before the term that passes `promptCharacterBudget` = 600 characters; omitted when empty; visible in the "invoking whisper-cli" log line). The rule type is `DictionaryRule` (`Transcription/DictionaryRule.swift`, seed list `DictionaryRule.seedRules`). Rules can be added and deleted, not edited in place.
- **Audio device picker** — `Audio/AudioDeviceCatalog.swift` enumerates inputs and listens for hotplug; `Audio/CoreAudioInputSwitcher.swift` temporarily swaps the system default input for the duration of a recording when the user has pinned a non-default device. The replaced device's UID is kept in `inputDeviceToRestore` until it is put back (#24). With `captureOnKeyDown` on, every push-to-talk press switches the default input briefly, which can affect calls in other apps.
- **Model browser & downloader** — `Models/ModelDownloader.swift` (URLSessionDownloadDelegate, atomic move into `~/.local/share/whisper/`) + `Models/ModelRegistry.swift` (scans the install dir, hides Silero VAD files `ggml-silero-*.bin`, and flags a file named like a catalog entry but under 90% of its size as `isIncomplete`, which the card shows as "Incomplete download" and refuses to select). UI in `UI/Panels/ModelsPanel.swift`; the downloader is app-level (see #20). Selection writes `Defaults.modelPathKey`; `Transcriber` re-reads it per run, so switching takes effect on the next dictation with no restart. When a download finishes and the configured model is missing or truncated, `ModelDownloader.selectIfConfiguredMissing` makes the downloaded file the model, so a fresh install's first download becomes active even if the page was left. `ModelRegistry.vadModel(in:)` picks the Silero file used for "Skip silence".
- **Live permissions panel** — `UI/Panels/PermissionsPanel.swift` reflects real `Permissions.{micGranted,inputMonitoringGranted,accessibilityGranted}` and CTAs deep-link to the right System Settings pane.
- **Launch at login** — `LaunchAtLogin` enum in `Helpers.swift` wraps `SMAppService.mainApp`; toggle in Settings → Behavior. The login-item registration is bound to the app's signing identity, so the stable cert from `setup-cert.sh` keeps it valid across rebuilds (same mechanism as TCC).
- **LLM enhancement subsystem** — `Sources/WhisperDictate/Enhancement/` provides post-processing of every transcript via 5 providers (Anthropic, OpenAI, OpenRouter, Ollama, Claude Code CLI). The `EnhancementPanel` manages a list of user-editable prompts (5 seeded defaults: Default, Email, Slack/Chat, Code comment, Verbatim) with stable predefined UUIDs so re-seeding refreshes shipped defaults without losing user edits. The `AIProvidersPanel` configures keys (Keychain-backed via `KeychainStore`), models, base URLs, and CLI command templates; "Verify & save" writes a typed key only after it verifies, and "Set as default" (not a successful verify) picks the active provider. Every client is built by `EnhancementProviderKind.makeProvider(apiKey:)`, and each provider's default/probe model is `defaultModel`. `EnhancementService` orchestrates dispatch with retry/backoff (3 attempts on `.serverError` / `.rateLimitExceeded` / `.networkError`), 1-req/sec rate-limit, and `OutputFilter` post-processing to strip `<thinking>`/`<think>`/`<reasoning>` blocks. A new `.reEnhance` shortcut (default unbound) re-runs enhancement on the last raw transcript using the currently active prompt — useful for trying a different style without re-recording. Failure of enhancement never blocks the raw paste (fail-soft per design doc §5.1); an Anthropic reply cut off at `max_tokens` counts as a failure (#28). The language lock appended to the system message has its own text for `pl` and `en`; every other language in `Defaults.whisperLanguages` gets "The user is dictating in <Name>. Your output MUST be in <Name> — do not translate or switch languages.", and `auto` gets none. Wired through `DictationController.runEnhancementOrPaste` between transcription and paste. The codebase gained its first SwiftPM test target along the way (swift-testing — XCTest is unavailable on CLT-only setups, so the suite uses the `Testing.framework` shipped with Command Line Tools via the `scripts/test.sh` wrapper).

- **Floating recording HUD** — `UI/RecordingHUD/`. A non-activating `NSPanel` (`FloatingHUDWindowController`) shown above the active screen while `.recording`/`.transcribing`; the SwiftUI pill (`FloatingHUD`) swaps between live audio bars and a spinner. Levels come from `AVAudioRecorder.isMeteringEnabled` + `averagePower(forChannel:)`, polled at 30 Hz with EMA smoothing in `DictationController.startLevelMetering()` and published by `controller.audioLevel` (`Audio/AudioLevel.swift`), a separate `ObservableObject` observed only by the HUD bars, so recording does not re-render every view. The sidebar's MM:SS timer runs its own one-second `TimelineView` off `controller.recordingStart`. The pill's cancel hint shows the configured cancel binding and is hidden when that binding cannot fire.

- **First-run setup** — `SetupStatus.swift` checks five things: microphone, Input Monitoring, Accessibility, a model at `Defaults.modelPath` that exists and is not `isIncomplete`, and an executable at `Defaults.whisperCliPath`. The Dashboard shows a "Finish setup" card listing only what is missing, each with an "Open <page>" button (permissions → Permissions, model → AI Models, whisper-cli → Settings, where the override lives). It re-checks on appear, when the app becomes active again, when a download completes, and on Refresh. The same check keeps the dashboard open at launch and blocks dictation (see "State machine").
- **File transcription page** — the job is the app-level `Transcription/FileTranscription.swift` (`@StateObject` in `WhisperDictateApp`, injected as an environment object, the same pattern as #20), so a running job and its result survive navigation. Phases: idle / running / finished / failed. A Cancel button kills whisper-cli and keeps the file; the X button (`clear()`) also stops a running job, as does picking another file. File transcripts use `Transcriber.Layout.lines` (one whisper segment per line; dictionary rules before layout, annotation filter after) and have Copy and Save… (UTF-8 `.txt`, suggested `<source name>.txt`). The language is per job; while no file is picked, each visit to the page resets it to the dictation language. File transcripts are not saved to history.
- **Clipboard restore** — `restoreClipboardAfterPaste` (Settings → Behavior, default on); mechanics in the TL;DR "Paste" bullet. Nothing is restored when no paste happened (auto-paste off, or Accessibility missing). Re-paste uses `lastTranscript`, not the clipboard.
- **Transcription quality** — "Skip silence (voice activity detection)" (`vadEnabled`, Settings → Behavior, default on; its subtitle names the Silero file in use or says none was found), the annotation-only filter, the 0.3 s minimum, the dictionary prompt, and `-t` = `Transcriber.threadCount` (`hw.perflevel0.physicalcpu`, else `activeProcessorCount`, clamped to 1…8). See #25.
- **Languages** — `Defaults.whisperLanguages` lists the 100 codes whisper-cli accepts for `-l`, with English names (Javanese is `jw`, Cantonese `yue`); macOS codes are mapped `nb→no`, `jv→jw`, `fil→tl`. Every language picker (Enhancement page, menu bar, Transcribe page) uses `languageChoices`: Auto-detect, then the whisper-supported languages from `Locale.preferredLanguages`, then the rest alphabetically, plus a stored code no longer offered. At launch `WhisperDictateApp.init()` stores a language when none is stored: `pl` if `history.json` exists (installs from when `pl` was the hardcoded default), otherwise the first supported system language, else `auto`.
- **Menu-bar notice** — `DictationController.lastNotice`; see "State machine".
- **Accessibility labels** — `IconButton` and `DSToggle` (`DesignSystem/BrandButton.swift`) take a required `label` (used for `.help` / `.accessibilityLabel`; `DSToggle` also reports the toggle trait and On/Off). Icon-only buttons, the tap-gesture prompt rows and shortcut pills, the formerly untitled pickers (kept visually hidden) and the menu-bar icon ("WhisperDictate, <state>") are labelled.
- **CI** — `.github/workflows/test.yml` runs `./scripts/test.sh` on `macos-latest` for push and pull_request.

## What's still open

- File transcription cannot read `.webm` (`afconvert` cannot open WebM, see #17). File transcripts are not saved to history, have no progress percentage, and cannot be exported as SRT/VTT. A file with no speech ends with nothing on screen: the panel shows no result and no message for an empty transcript.
- There is no About screen; the app version shows only in the sidebar ("Ready · v<version>").
- Enhancement metadata (`promptName`, `provider`, `enhancementModel`, `enhancementDurationSec`) is stored in history but no panel shows it, and an enhanced row's raw transcript cannot be viewed (lists show `displayText`).
- The newly listed Claude 5.5 and GPT-6 models reason by default, but the 15 s cloud timeout and Anthropic's fixed `max_tokens` (4096; `verify()` probes with 1) were sized for non-reasoning models — which is why the Anthropic default stayed on `claude-haiku-4-5`. A reply cut off at 4096 tokens is now detected (#28), but the limit itself is unchanged. Model IDs are documentation-checked, not call-tested.
- `.github/workflows/test.yml` has never run. `scripts/test.sh` hardcodes Command Line Tools paths (Testing.framework, the testing macro plugin), and GitHub's macOS runners select Xcode, so those paths may not exist there.
- Nothing has run on a Mac without Homebrew (the `sandbox-exec` read-deny stands in for that).
- Whether the ~18 s first-run Metal shader compile repeats after every app update has not been checked.
- `scripts/release.sh --publish` has never run: tag creation, tag push and `gh release create` are untested.
- The Silero VAD model cannot be downloaded from inside the app (AI Models hides `ggml-silero-*` files), so without one placed by hand in `~/.local/share/whisper`, "Skip silence" has no effect and silence is still transcribed (#25). Repeated annotations such as `[BLANK_AUDIO] [BLANK_AUDIO]` are not stripped. The Settings subtitle naming the Silero file is computed on render and does not refresh live.
- A changed "Keep history" setting takes effect at the next launch or the next transcription, not when it is picked.
- History records store the language *setting*, not the detected language, so `auto` can appear as a language chip ("Auto-detect").
- History row buttons (Copy, Delete) and a non-active prompt row's edit, reset and delete buttons appear only on hover, so VoiceOver may not reach them. Whether the menu-bar icon's accessibility label reaches the status item is untested.
- With `captureOnKeyDown` on, a 350 ms long-hold followed by an immediate tap already exceeds the 0.3 s minimum (it counts from key-down), so it is transcribed.
- An incomplete model has no in-app repair (delete the file, Refresh, download again), and `ModelDownloader` does not verify size or checksum after a download.
- The AI Providers CLI-argument rows are keyed by index: removing a row while another is being edited could write text into the wrong row (the bounds-checked bindings prevent the crash, not the mix-up).
- `HistoryGroupReal` keeps a "Real" suffix from the mock-data era.
