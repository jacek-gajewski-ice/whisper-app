# Engineering notes — WhisperDictate

Companion to `README.md` (user docs). This file is the operational log: what got built differently than planned, what we hit along the way, and how to debug it next time. (The original design doc, `PLAN.md`, has been retired — see "What's been added since the original plan" below for a summary of what changed.)

## TL;DR architecture

- **App type:** SwiftUI menu-bar agent (`MenuBarExtra` + `WindowGroup` dashboard scenes), `LSUIElement=YES`. The dashboard is auto-closed on launch via `AppDelegate` so the app stays a pure menu-bar agent until the user reopens it. There is no `Settings` scene: the menu's "Settings…" item and an app-level ⌘, command (`CommandGroup(replacing: .appSettings)`) open the dashboard on its Settings page.
- **Trigger:** configurable global hotkey (default: hold ⌥, either side) via `NSEvent.addGlobalMonitorForEvents`. Bindings persist to UserDefaults. Push-to-talk is always a single bare modifier; the other shortcuts (toggle, re-paste, cancel, re-enhance) are key combos. (Original plan was a `KeyboardShortcuts`-based toggle; see "Hotkey rework" below.)
- **Audio:** `AVAudioRecorder` writes 16 kHz mono Int16 WAV directly. (Originally `AVAudioEngine` + `AVAudioConverter`; see "AVAudioEngine 'stop'" below.)
- **Transcription:** invokes `whisper-cli` as a subprocess (`Process`), reads `<prefix>.txt`, collapses whitespace. File input other than WAV/MP3/FLAC is first converted to 16 kHz mono WAV with `/usr/bin/afconvert`. The subprocess runner is cancellable: cancelling the calling task terminates the process and throws `CancellationError`. The whisper.cpp runtime (whisper-cli + libwhisper + libggml + libggml-base + ggml backend `.so` files) is bundled into `Contents/Resources/whisper/` so the recipient doesn't need `brew install whisper-cpp`.
- **Paste:** `NSPasteboard` + synthetic ⌘V via `CGEvent`.
- **Build:** Swift Package Manager only — no Xcode, no `.xcodeproj`. Tests run through `./scripts/test.sh` (plain `swift test` does not work here — see #12 and #13). `build.sh` wraps the SPM binary in a hand-assembled `.app` bundle, copies the whisper.cpp runtime out of the local Homebrew install (rewriting `@rpath` references with `install_name_tool`), and codesigns with a self-signed cert (`setup-cert.sh`).

## State machine

`DictationController.State`: `.idle → .recording → .transcribing → .idle` (or `.error`).

Push-to-talk gestures route through `DictationController.handlePttTrigger`: a long-hold (≥350 ms, no chord) fires `startRecording()` from `.idle`/`.error`; either gesture (quick-tap or long-hold) fires `stopAndTranscribe()` from `.recording`. Releasing the modifier after a long-hold is deliberately a no-op — recording continues until the next tap. A quick-tap from idle is ignored (no accidental starts). The manual menu-bar button uses `toggle()` for the same transitions.

The cancel shortcut (Esc by default) calls `cancel()`: in `.recording` it discards the audio; in `.transcribing` while whisper-cli runs (`transcriptionTask` set) it kills the subprocess. Both return to `.idle` with no paste and no history row. During an LLM enhancement (`enhancementTask`) it cancels the request; after a dictation the raw transcript is then pasted.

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

`build.sh` lifts the whisper.cpp runtime out of `/opt/homebrew/...` and embeds it inside the `.app`. Layout:

```
WhisperDictate.app/Contents/Resources/whisper/
├── bin/
│   ├── whisper-cli
│   ├── libggml-blas.so
│   ├── libggml-cpu-apple_m1.so
│   ├── libggml-cpu-apple_m2_m3.so
│   ├── libggml-cpu-apple_m4.so
│   └── libggml-metal.so
└── lib/
    ├── libwhisper.1.dylib
    ├── libggml.0.dylib
    ├── libggml-base.0.dylib
    └── libomp.dylib          (whatever Homebrew dylibs the above link — see #14)
```

Why this layout works:

- **dylibs in `lib/`** — both `whisper-cli` and `libggml.0.dylib` carry an `LC_RPATH` of `@loader_path/../lib`, so any `@rpath/<name>.dylib` reference resolves to `whisper/lib/`. `build.sh` scans every bundled binary with `otool -L`, copies each `/opt/homebrew/...` dependency into `lib/` if it isn't there yet, rewrites the reference to `@rpath/...` with `install_name_tool -change`, and gives each dylib an `@rpath/...` install name. It then fails the build if any `/opt/homebrew` reference is left.
- **backend `.so` files in `bin/`, alongside `whisper-cli`** — ggml's runtime backend loader (`ggml_backend_load_best`) probes three locations in order: a compile-time `GGML_BACKEND_DIR` (the recipient's nonexistent `/opt/homebrew/Cellar/ggml/.../libexec`), the **executable's directory**, and the cwd. On the recipient's machine the first probe fails, the executable-dir probe finds our bundled `.so` files. Note: the `GGML_BACKEND_PATH` env var is *not* the right knob — that's for loading an extra out-of-tree backend, not redirecting the standard search. Verified by reading `src/ggml-backend-reg.cpp` in upstream ggml.

`Defaults.bundledWhisperCliPath` checks `Bundle.main.bundleURL/Contents/Resources/whisper/bin/whisper-cli` and prefers it; falls back to `/opt/homebrew/bin/whisper-cli` for `swift run` dev sessions where the bundle isn't assembled.

Codesigning: nested `.dylib`/`.so`/binary files have to be signed individually *after* `install_name_tool` invalidates their original signature, *before* the outer bundle signature is applied. `build.sh` does this with a `find ... | while read -r f; codesign --force ...` loop, then a final `codesign --deep` on the `.app`.

## Distribution

Public GitHub repo: <https://github.com/jacek-gajewski-ice/whisper-app>. Releases live at `/releases`; each release attaches a `WhisperDictate.zip` (the prebuilt `.app`).

`.gitignore` excludes:
- `.build/`, `.swiftpm/`, `Package.resolved` — SPM artifacts
- `WhisperDictate.app/`, `*.zip`, `AppIcon.icns` — built outputs
- `voiceink/`, `voiceink-redesign/` — UI reference material (screenshots / mocks of the app we drew design inspiration from). Local-only, never push.
- `.DS_Store`

Cutting a new release:

```bash
# 1. Bump the version in Info.plist (build.sh copies it into the bundle; the sidebar shows it)
#    CFBundleShortVersionString -> X.Y.Z of the tag being cut
#    CFBundleVersion            -> previous build number + 1

# 2. Commit any changes
git commit -am "..."
git push

# 3. Build + package
./build.sh
ditto -c -k --sequesterRsrc --keepParent WhisperDictate.app WhisperDictate.zip

# 4. Tag + release
git tag -a vX.Y.Z -m "vX.Y.Z"
git push origin vX.Y.Z
gh release create vX.Y.Z WhisperDictate.zip --title "vX.Y.Z" --notes "..."
```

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

**Current state:** the code has moved on from the snippet above. `ShortcutManager` and `PushToTalkMonitor` are now created and started in `DictationController.init()`, which `@StateObject` runs lazily rather than from `App.init`. The controller also owns `history`, `enhancementService` and `promptStore`; `WhisperDictateApp` has no `.onAppear` wiring and injects those as environment objects (see #16).

### 11. Bundled whisper-cli loaded backends from the wrong place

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

## Design decisions worth remembering

- **No Xcode.** Plan originally specified an `.xcodeproj`; we switched to SPM + manual `.app` because the user wanted to build with Command Line Tools only. Trade-off: no SwiftUI Previews, no Interface Builder, no automatic asset catalog compilation. We don't need any of those for this app.

- **No asset catalog.** SF Symbols accessed directly via `Image(systemName:)`. Avoids needing `actool` (Xcode-only).

- **Push-to-talk on a bare modifier.** Unconventional — most apps require a modifier+key combo. Trade-off: ⌥ alone is overloaded in macOS (special characters, ⌥-click). User explicitly preferred this; we can add a hold-debounce if it gets noisy.

- **Self-signed cert in user keychain, not ad-hoc.** Many "personal use" Mac app guides recommend ad-hoc, but ad-hoc kills TCC persistence the moment you change a single line of code. Self-signed in login keychain is one extra step (`setup-cert.sh`) and removes a recurring pain point.

- **Subprocess `whisper-cli` per transcription, not a long-lived `whisper-server`.** Keeps the architecture simple. ~2s model-load cost per dictation is acceptable. v2 candidate: link `libwhisper.dylib` directly or run `whisper-server` on localhost.

## What's been added since the original plan

The app outgrew the menu-bar-plus-Settings-window scope. Now ships with a full SwiftUI dashboard (sidebar + per-page panels) — `Sources/WhisperDictate/UI/{Sidebar,Topbar,DashboardWindow,Router}.swift` + `UI/Panels/*.swift`. Major capabilities wired through:

- **Configurable shortcuts** (`Input/ShortcutBinding.swift`, `Input/ShortcutManager.swift`) — push-to-dictate, toggle-dictation, re-paste, cancel. Bindings persist to UserDefaults; `ShortcutManager` caches the four key-combo bindings and reloads them on `.shortcutBindingsChanged`, and the match decision is the pure `ShortcutManager.action(keyCode:eventFlags:bindings:)`. Replaces the original ⌥-hardcoded design.
- **Two-gesture push-to-dictate** (`PushToTalkMonitor.swift`) — a 350 ms `holdThreshold` splits bare-modifier presses into **long-hold** (starts recording; the subsequent release is a no-op) and **quick-tap** (stops an active recording; ignored from idle). Any intervening keyDown / mouseDown / extra modifier while the bound modifier is down marks the press as a chord and suppresses both gestures — this is what keeps ⌥-e and ⌥-click from triggering recordings. Replaces the original 150 ms hold-debounce with release-to-stop.
- **Transcription history** — persisted at `~/Library/Application Support/WhisperDictate/history.json` via `History/HistoryStore.swift`. `History/StatsService.swift` derives weekly/daily aggregates; each dashboard stat tile draws its own daily series via `dailyBuckets(records:metric:)` (`DailyMetric`: sessions / words / wpm / keystrokes; WPM is a per-day ratio of totals). Date grouping for the history list is one function, `HistoryStore.grouped(_:now:calendar:)`.
- **Custom dictionary** — `UI/Panels/DictionaryPanel.swift` + `Defaults.{load,save}DictionaryRules`. Rules applied in `Transcriber.swift` via `applyDictionaryRules()` before the result returns. The rule type is `DictionaryRule` (`Transcription/DictionaryRule.swift`, seed list `DictionaryRule.seedRules`). Rules can be added and deleted, not edited in place.
- **Audio device picker** — `Audio/AudioDeviceCatalog.swift` enumerates inputs and listens for hotplug; `Audio/CoreAudioInputSwitcher.swift` temporarily swaps the system default input for the duration of a recording when the user has pinned a non-default device.
- **Model browser & downloader** — `Models/ModelDownloader.swift` (URLSessionDownloadDelegate, atomic move into `~/.local/share/whisper/`) + `Models/ModelRegistry.swift` (scans the install dir, hides Silero VAD files `ggml-silero-*.bin`, and flags a file named like a catalog entry but under 90% of its size as `isIncomplete`, which the card shows as "Incomplete download" and refuses to select). UI in `UI/Panels/ModelsPanel.swift`; the downloader is app-level (see #20). Selection writes `Defaults.modelPathKey`; `Transcriber` re-reads it per run, so switching takes effect on the next dictation with no restart.
- **Live permissions panel** — `UI/Panels/PermissionsPanel.swift` reflects real `Permissions.{micGranted,inputMonitoringGranted,accessibilityGranted}` and CTAs deep-link to the right System Settings pane.
- **Launch at login** — `LaunchAtLogin` enum in `Helpers.swift` wraps `SMAppService.mainApp`; toggle in Settings → Behavior. The login-item registration is bound to the app's signing identity, so the stable cert from `setup-cert.sh` keeps it valid across rebuilds (same mechanism as TCC).
- **LLM enhancement subsystem** — `Sources/WhisperDictate/Enhancement/` provides post-processing of every transcript via 5 providers (Anthropic, OpenAI, OpenRouter, Ollama, Claude Code CLI). The `EnhancementPanel` manages a list of user-editable prompts (5 seeded defaults: Default, Email, Slack/Chat, Code comment, Verbatim) with stable predefined UUIDs so re-seeding refreshes shipped defaults without losing user edits. The `AIProvidersPanel` configures keys (Keychain-backed via `KeychainStore`), models, base URLs, and CLI command templates; "Verify & save" writes a typed key only after it verifies, and "Set as default" (not a successful verify) picks the active provider. Every client is built by `EnhancementProviderKind.makeProvider(apiKey:)`, and each provider's default/probe model is `defaultModel`. `EnhancementService` orchestrates dispatch with retry/backoff (3 attempts on `.serverError` / `.rateLimitExceeded` / `.networkError`), 1-req/sec rate-limit, and `OutputFilter` post-processing to strip `<thinking>`/`<think>`/`<reasoning>` blocks. A new `.reEnhance` shortcut (default unbound) re-runs enhancement on the last raw transcript using the currently active prompt — useful for trying a different style without re-recording. Failure of enhancement never blocks the raw paste (fail-soft per design doc §5.1). Wired through `DictationController.runEnhancementOrPaste` between transcription and paste. The codebase gained its first SwiftPM test target along the way (swift-testing — XCTest is unavailable on CLT-only setups, so the suite uses the `Testing.framework` shipped with Command Line Tools via the `scripts/test.sh` wrapper).

- **Floating recording HUD** — `UI/RecordingHUD/`. A non-activating `NSPanel` (`FloatingHUDWindowController`) shown above the active screen while `.recording`/`.transcribing`; the SwiftUI pill (`FloatingHUD`) swaps between live audio bars and a spinner. Levels come from `AVAudioRecorder.isMeteringEnabled` + `averagePower(forChannel:)`, polled at 30 Hz with EMA smoothing in `DictationController.startLevelMetering()` and published by `controller.audioLevel` (`Audio/AudioLevel.swift`), a separate `ObservableObject` observed only by the HUD bars, so recording does not re-render every view. The sidebar's MM:SS timer runs its own one-second `TimelineView` off `controller.recordingStart`. The pill's cancel hint shows the configured cancel binding and is hidden when that binding cannot fire.

## What's still open

- File transcription cannot read `.webm` (`afconvert` cannot open WebM, see #17). The Transcribe panel has no cancel button, although the `Transcriber` runner is cancellable.
- There is no About screen; the app version shows only in the sidebar ("Ready · v<version>").
- Nothing in the UI checks that `whisper-cli` exists; a missing binary surfaces only when a transcription fails (`TranscriberError.binaryMissing`).
- Enhancement metadata (`promptName`, `provider`, `enhancementModel`, `enhancementDurationSec`) is stored in history but no panel shows it, and an enhanced row's raw transcript cannot be viewed (lists show `displayText`).
- The newly listed Claude 5.5 and GPT-6 models reason by default, but the 15 s cloud timeout and Anthropic's fixed `max_tokens` (4096; `verify()` probes with 1) were sized for non-reasoning models — which is why the Anthropic default stayed on `claude-haiku-4-5`. Model IDs are documentation-checked, not call-tested.
- An incomplete model has no in-app repair (delete the file, Refresh, download again), and `ModelDownloader` does not verify size or checksum after a download.
- The AI Providers CLI-argument rows are keyed by index: removing a row while another is being edited could write text into the wrong row (the bounds-checked bindings prevent the crash, not the mix-up).
- `HistoryGroupReal` keeps a "Real" suffix from the mock-data era.
