# Engineering notes — WhisperDictate

Companion to `README.md` (user docs). This file is the operational log: what got built differently than planned, what we hit along the way, and how to debug it next time. (The original design doc, `PLAN.md`, has been retired — see "What's been added since the original plan" below for a summary of what changed.)

## TL;DR architecture

- **App type:** SwiftUI menu-bar agent (`MenuBarExtra` + `WindowGroup` dashboard + `Settings` scenes), `LSUIElement=YES`. The dashboard is auto-closed on launch via `AppDelegate` so the app stays a pure menu-bar agent until the user reopens it.
- **Trigger:** configurable global hotkey (default: hold left ⌥) via `NSEvent.addGlobalMonitorForEvents`. Bindings persist to UserDefaults; bare-modifier and modifier+key combinations are both supported. (Original plan was a `KeyboardShortcuts`-based toggle; see "Hotkey rework" below.)
- **Audio:** `AVAudioRecorder` writes 16 kHz mono Int16 WAV directly. (Originally `AVAudioEngine` + `AVAudioConverter`; see "AVAudioEngine 'stop'" below.)
- **Transcription:** invokes `whisper-cli` as a subprocess (`Process`), reads `<prefix>.txt`, collapses whitespace. The whisper.cpp runtime (whisper-cli + libwhisper + libggml + libggml-base + ggml backend `.so` files) is bundled into `Contents/Resources/whisper/` so the recipient doesn't need `brew install whisper-cpp`.
- **Paste:** `NSPasteboard` + synthetic ⌘V via `CGEvent`.
- **Build:** Swift Package Manager only — no Xcode, no `.xcodeproj`. `build.sh` wraps the SPM binary in a hand-assembled `.app` bundle, copies the whisper.cpp runtime out of the local Homebrew install (rewriting `@rpath` references with `install_name_tool`), and codesigns with a self-signed cert (`setup-cert.sh`).

## State machine

`DictationController.State`: `.idle → .recording → .transcribing → .idle` (or `.error`).

Push-to-talk gestures route through `DictationController.handlePttTrigger`: a long-hold (≥350 ms, no chord) fires `startRecording()` from `.idle`/`.error`; either gesture (quick-tap or long-hold) fires `stopAndTranscribe()` from `.recording`. Releasing the modifier after a long-hold is deliberately a no-op — recording continues until the next tap. A quick-tap from idle is ignored (no accidental starts). The manual menu-bar button uses `toggle()` for the same transitions.

Menu-bar icon binds to state: `mic` → `mic.fill` → `waveform` → `exclamationmark.triangle`.

## Permissions (TCC)

Three required, all granted once and persistent across rebuilds because of the stable signing identity:

| Service           | TCC name           | Triggered by                                      |
|-------------------|--------------------|---------------------------------------------------|
| Microphone        | `Microphone`       | `AVCaptureDevice.requestAccess(for: .audio)` proactive call before first record |
| Input Monitoring  | `ListenEvent`      | `addGlobalMonitorForEvents(matching: .flagsChanged)` (auto on first call) |
| Accessibility     | `Accessibility`    | `AXIsProcessTrustedWithOptions([prompt: true])` on first paste attempt |

Settings panel surfaces all three with live status (refreshed via `IOHIDCheckAccess`, `AVCaptureDevice.authorizationStatus`, `AXIsProcessTrusted`).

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
    └── libggml-base.0.dylib
```

Why this layout works:

- **dylibs in `lib/`** — both `whisper-cli` and `libggml.0.dylib` carry an `LC_RPATH` of `@loader_path/../lib`, so any `@rpath/<name>.dylib` reference resolves to `whisper/lib/`. `build.sh` runs `install_name_tool -change` on `whisper-cli` and `libwhisper.1.dylib` to convert the absolute Homebrew references (`/opt/homebrew/opt/ggml/lib/libggml.0.dylib`, etc.) into `@rpath/...` form, and rewrites each dylib's own install name (`-id @rpath/...`).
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
# 1. Commit any changes
git commit -am "..."
git push

# 2. Build + package
./build.sh
ditto -c -k --sequesterRsrc --keepParent WhisperDictate.app WhisperDictate.zip

# 3. Tag + release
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

### 11. Bundled whisper-cli loaded backends from the wrong place

**Symptom:** After bundling whisper-cli + dylibs into the `.app`, smoke-testing the bundled binary still showed log lines like:

```
load_backend: loaded BLAS backend from /opt/homebrew/Cellar/ggml/0.10.1/libexec/libggml-blas.so
```

The dev machine has Homebrew, so this works there, but on a recipient's machine that path doesn't exist and ggml would fall through to its other search paths.

**Initial wrong fix:** assumed `GGML_BACKEND_PATH` was the env var to redirect the search. Set it on the spawned `Process` in `Transcriber`. Backends still loaded from Homebrew — env var ignored for the standard search.

**Root cause:** `GGML_BACKEND_PATH` is for loading an *extra* out-of-tree backend, not for overriding where the standard set is searched. The standard search uses, in order: a compile-time `GGML_BACKEND_DIR` macro (Homebrew path), the **executable's directory**, then cwd. Verified by reading `ggml_backend_load_best` in `src/ggml-backend-reg.cpp`.

**Fix:** put the backend `.so` files in `Contents/Resources/whisper/bin/` next to `whisper-cli` — that's the executable directory ggml probes when the compile-time path fails. Removed the `GGML_BACKEND_PATH` plumbing in `Transcriber`. Layout invariant going forward: backends live next to whisper-cli, dylibs live one level up in `lib/` (where `@rpath` resolves via the existing `@loader_path/../lib` rpath).

## Design decisions worth remembering

- **No Xcode.** Plan originally specified an `.xcodeproj`; we switched to SPM + manual `.app` because the user wanted to build with Command Line Tools only. Trade-off: no SwiftUI Previews, no Interface Builder, no automatic asset catalog compilation. We don't need any of those for this app.

- **No asset catalog.** SF Symbols accessed directly via `Image(systemName:)`. Avoids needing `actool` (Xcode-only).

- **Push-to-talk on a bare modifier.** Unconventional — most apps require a modifier+key combo. Trade-off: ⌥ alone is overloaded in macOS (special characters, ⌥-click). User explicitly preferred this; we can add a hold-debounce if it gets noisy.

- **Self-signed cert in user keychain, not ad-hoc.** Many "personal use" Mac app guides recommend ad-hoc, but ad-hoc kills TCC persistence the moment you change a single line of code. Self-signed in login keychain is one extra step (`setup-cert.sh`) and removes a recurring pain point.

- **Subprocess `whisper-cli` per transcription, not a long-lived `whisper-server`.** Keeps the architecture simple. ~2s model-load cost per dictation is acceptable. v2 candidate: link `libwhisper.dylib` directly or run `whisper-server` on localhost.

## What's been added since the original plan

The app outgrew the menu-bar-plus-Settings-window scope. Now ships with a full SwiftUI dashboard (sidebar + per-page panels) — `Sources/WhisperDictate/UI/{Sidebar,Topbar,DashboardWindow,Router}.swift` + `UI/Panels/*.swift`. Major capabilities wired through:

- **Configurable shortcuts** (`Input/ShortcutBinding.swift`, `Input/ShortcutManager.swift`) — push-to-dictate, toggle-dictation, re-paste, cancel. Bindings persist to UserDefaults and are reloaded into the global event monitor on change. Replaces the original ⌥-hardcoded design.
- **Two-gesture push-to-dictate** (`PushToTalkMonitor.swift`) — a 350 ms `holdThreshold` splits bare-modifier presses into **long-hold** (starts recording; the subsequent release is a no-op) and **quick-tap** (stops an active recording; ignored from idle). Any intervening keyDown / mouseDown / extra modifier while the bound modifier is down marks the press as a chord and suppresses both gestures — this is what keeps ⌥-e and ⌥-click from triggering recordings. Replaces the original 150 ms hold-debounce with release-to-stop.
- **Transcription history** — persisted at `~/Library/Application Support/WhisperDictate/history.json` via `History/HistoryStore.swift`. `History/StatsService.swift` derives weekly/daily aggregates that the dashboard sparkline reads from.
- **Custom dictionary** — `UI/Panels/DictionaryPanel.swift` + `Defaults.{load,save}DictionaryRules`. Rules applied in `Transcriber.swift` via `applyDictionaryRules()` before the result returns.
- **Audio device picker** — `Audio/AudioDeviceCatalog.swift` enumerates inputs and listens for hotplug; `Audio/CoreAudioInputSwitcher.swift` temporarily swaps the system default input for the duration of a recording when the user has pinned a non-default device.
- **Model browser & downloader** — `Models/ModelDownloader.swift` (URLSessionDownloadDelegate, atomic move into `~/.local/share/whisper/`) + `Models/ModelRegistry.swift` (scans the install dir). UI in `UI/Panels/ModelsPanel.swift`. Selection writes `Defaults.modelPathKey`; `Transcriber` re-reads it per run, so switching takes effect on the next dictation with no restart.
- **Live permissions panel** — `UI/Panels/PermissionsPanel.swift` reflects real `Permissions.{micGranted,inputMonitoringGranted,accessibilityGranted}` and CTAs deep-link to the right System Settings pane.
- **Launch at login** — `LaunchAtLogin` enum in `Helpers.swift` wraps `SMAppService.mainApp`; toggle in Settings → Behavior. The login-item registration is bound to the app's signing identity, so the stable cert from `setup-cert.sh` keeps it valid across rebuilds (same mechanism as TCC).
- **LLM enhancement subsystem** — `Sources/WhisperDictate/Enhancement/` provides post-processing of every transcript via 5 providers (Anthropic, OpenAI, OpenRouter, Ollama, Claude Code CLI). The `EnhancementPanel` manages a list of user-editable prompts (5 seeded defaults: Default, Email, Slack/Chat, Code comment, Verbatim) with stable predefined UUIDs so re-seeding refreshes shipped defaults without losing user edits. The `AIProvidersPanel` configures keys (Keychain-backed via `KeychainStore`), models, base URLs, and CLI command templates. `EnhancementService` orchestrates dispatch with retry/backoff (3 attempts on `.serverError` / `.rateLimitExceeded` / `.networkError`), 1-req/sec rate-limit, and `OutputFilter` post-processing to strip `<thinking>`/`<think>`/`<reasoning>` blocks. A new `.reEnhance` shortcut (default unbound) re-runs enhancement on the last raw transcript using the currently active prompt — useful for trying a different style without re-recording. Failure of enhancement never blocks the raw paste (fail-soft per design doc §5.1). Wired through `DictationController.runEnhancementOrPaste` between transcription and paste. The codebase gained its first SwiftPM test target along the way (59 tests using swift-testing — XCTest is unavailable on CLT-only setups, so the suite uses `Testing.framework` shipped with CLT 26 via the `scripts/test.sh` wrapper).

- **Floating recording HUD** — `UI/RecordingHUD/`. A non-activating `NSPanel` (`FloatingHUDWindowController`) shown above the active screen while `.recording`/`.transcribing`; the SwiftUI pill (`FloatingHUD`) swaps between live audio bars and a spinner. Levels come from `AVAudioRecorder.isMeteringEnabled` + `averagePower(forChannel:)`, polled at 30 Hz with EMA smoothing in `DictationController.startLevelMetering()` and published as `audioLevel`.

## What's still open

- `TranscribePanel.swift` still shows a placeholder `ProgressView` during recording — the live level meter only exists in the floating HUD. Wiring `controller.audioLevel` into the panel is straightforward if wanted.
