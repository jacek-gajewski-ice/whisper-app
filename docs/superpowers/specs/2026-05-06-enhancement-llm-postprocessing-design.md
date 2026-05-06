# Enhancement (LLM post-processing) — Design

**Status:** Draft for implementation
**Date:** 2026-05-06
**Owner:** Jacek Gajewski
**Related:** `CLAUDE.md` → "What's still open" → "Enhancement panel is UI-only"
**Reference:** [VoiceInk/AIEnhancement](https://github.com/Beingpax/VoiceInk/tree/main/VoiceInk/Services/AIEnhancement)

---

## 1. Goal

Wire the existing Enhancement panel + `enhanceTranscriptionKey` toggle to a real LLM post-processing pipeline so that, when enabled, every transcription is rewritten by an LLM in the user's chosen style (Email, Slack, Code comment, Verbatim, or any custom prompt the user authors) before being pasted.

Inspiration: VoiceInk's `AIEnhancementService`. We adopt the same prompt-construction pattern, output filter, and provider abstraction shape, but ship a tighter v1 surface.

## 2. Non-goals (v1)

These are explicitly **deferred** to keep v1 shippable. Each is a clean extension point in the design — not a closed door.

- **Power Modes** (app-aware / website-aware auto-switching of the active prompt). Single active prompt at a time, switched manually.
- **Screen-capture OCR context.** Adds a screen-recording permission and a non-trivial OCR pipeline.
- **Streaming output.** We're a paste-when-done UI; streaming gives no UX benefit and complicates cancellation.
- **MCP-based providers** or local LLMs other than Ollama / Claude Code CLI.
- **Trigger-word hotkey selection** (saying "email mode" to switch prompts).
- **Multi-pass enhancement** (e.g., grammar pass + style pass).

## 3. User-visible surface

### 3.1 Providers (v1)

| Provider | Auth | Wire shape | Notes |
|---|---|---|---|
| **Anthropic** | API key (Keychain) | `POST /v1/messages` | Default model: `claude-haiku-4-5` |
| **OpenAI** | API key (Keychain) | `POST /v1/chat/completions` | Default model: `gpt-5-mini` |
| **OpenRouter** | API key (Keychain) | `POST /v1/chat/completions` (OpenAI-compatible, base `openrouter.ai/api/v1`) | Default model user-typed; no fixed list |
| **Ollama** | none (local HTTP) | `POST /api/chat` at `http://localhost:11434` (configurable) | Default model: user-selected from local install |
| **Claude Code CLI** | none (uses subscription) | Subprocess invocation of `claude` | Default command template: `claude -p "{{user}}" --append-system-prompt "{{system}}"` |

A 6th "Custom OpenAI-compatible URL" provider is **not** in v1 but the `OpenAIChatClient` is structured so that adding it later is one more `ProviderKind` enum case.

### 3.2 Panels & navigation

The existing single Enhancement panel splits into two sidebar entries:

- **Enhancement** — creative-writing surface. Master toggle, prompt list with CRUD, optional context toggles (clipboard / selected text), "Test on sample text" button, debug pane showing the last system+user message sent.
- **AI Providers** — wiring surface. Provider picker, per-provider API key entry + Verify button, model picker, Ollama base URL, Claude Code CLI command template editor, "Test connection" button.

Both panels live alongside the existing ones (`Sidebar.swift` / `Router.swift` get one new entry; the existing Enhancement entry is renamed/repurposed).

### 3.3 Default seeded prompts

Seeded on first launch and every launch thereafter for any not-yet-customized seeds (same pattern as VoiceInk's `initializePredefinedPrompts`). User can edit any seed; an edited seed marks itself "modified" and stops being re-seeded. "Reset to default" reverts.

| Title | Icon (SF Symbol) | System text (verbatim, language-aware) |
|---|---|---|
| Default | `sparkles` | "Clean up the transcript: fix capitalization, punctuation, and obvious speech errors. Preserve the speaker's voice and meaning. Respond in the same language as the transcript. Output only the cleaned text — no commentary, no preamble." |
| Email | `envelope` | "Rewrite the transcript as a polished email body. Correct grammar, structure with clear paragraphs, and use a professional tone. Respond in the same language as the transcript. Output only the email body — no salutation, no signature, no commentary, unless they appear in the transcript." |
| Slack / Chat | `bubble.left` | "Rewrite the transcript as a casual chat message. Correct grammar but keep it brief and conversational. Respond in the same language as the transcript. Output only the message text — no commentary." |
| Code comment | `chevron.left.forwardslash.chevron.right` | "Rewrite the transcript as a concise code comment in imperative mood. Respond in English. Output only the comment text without comment delimiters (no `//`, no `/* */`)." |
| Verbatim | `text.alignleft` | "Clean up the transcript with minimal changes. Fix only obvious word-level transcription errors and add basic punctuation. Preserve all phrasing. Respond in the same language as the transcript. Output only the cleaned text — no commentary." |

Note "Code comment" pins to English because comments in the user's codebase are English; everything else stays language-agnostic. The user can override any of these.

### 3.4 New shortcut

Adds a 5th `ShortcutKind`: **`.reEnhance`** ("Re-enhance last transcript"). Default unbound. When fired, re-runs enhancement on `lastRawTranscript` using the **currently active prompt** (not the prompt that was active when the original transcription happened — the user explicitly asked for this so they can switch prompts then re-trigger). Behaves identically to a fresh transcription's post-enhance step from there.

Existing `.cancel` (Esc by default) extends to also abort an in-flight enhancement: `URLSession` task cancelled, subprocess terminated, controller falls back to pasting the raw transcript with a log/notification.

### 3.5 History

`HistoryRecord` gains 5 new optional fields: `enhancedText`, `promptName`, `provider`, `enhancementModel`, `enhancementDurationSec`. The History panel shows `enhancedText` when present (with a "show original" toggle in the row's expanded view), else falls back to `text`.

`recordHistory` writes both the raw and the enhanced text. Re-paste continues to paste whichever the panel currently shows. Re-enhance reads `text` (raw) as input.

## 4. Module layout

New code lives under `Sources/WhisperDictate/Enhancement/`. Convention matches existing folders (`Audio/`, `Transcription/`, `Models/`).

```
Sources/WhisperDictate/Enhancement/
├── EnhancementService.swift        # orchestration: build messages, dispatch, retry, output filter
├── EnhancementProvider.swift       # protocol + ProviderKind enum + EnhancementError
├── PromptStore.swift               # CustomPrompt CRUD, persists to UserDefaults JSON
├── CustomPrompt.swift              # struct CustomPrompt: Codable, Identifiable
├── KeychainStore.swift             # SecItem wrapper, keyed by ProviderKind
├── OutputFilter.swift              # strips <thinking>/<think>/<reasoning>
└── Providers/
    ├── AnthropicClient.swift
    ├── OpenAIChatClient.swift      # also serves OpenRouter via baseURL injection
    ├── OllamaClient.swift
    └── ClaudeCodeCLIClient.swift   # Process subprocess, configurable command template
```

**Touched modules (existing):**

- `DictationController.swift` — insert enhancement stage; wire `reEnhanceLast()`; add `lastRawTranscript`
- `Helpers.swift` (`Defaults`) — new keys (see §6)
- `Input/ShortcutBinding.swift` + `Input/ShortcutManager.swift` — new `.reEnhance` `ShortcutKind`
- `History/HistoryRecord.swift` — new optional fields
- `History/HistoryStore.swift` — append/load handle the new fields (Codable-compatible, additive)
- `UI/Panels/EnhancementPanel.swift` — full rewrite
- `UI/Panels/AIProvidersPanel.swift` — new
- `UI/Panels/SettingsPanel.swift` — link the existing "Auto-enhance every transcription" toggle to the same `enhanceTranscriptionKey` AppStorage (already does — verify); keep "Re-enhance last" shortcut row in Additional Shortcuts
- `UI/Sidebar.swift` + `UI/Router.swift` — new `AIProviders` route
- `WhisperDictateApp.swift` — instantiate `EnhancementService`, inject into `DictationController`

## 5. Pipeline / sequence

### 5.1 Steady-state flow with enhancement enabled

```
User holds push-to-talk hotkey
  ↓
recorder.start (existing)
  ↓
User releases
  ↓
recorder.stop  →  state = .transcribing
  ↓
Transcriber.transcribe(wav)        ← whisper-cli + applyDictionaryRules
  ↓ raw text
DictationController stores lastRawTranscript = raw
  ↓
if Defaults.enhanceTranscription && PromptStore.activePrompt != nil:
    state stays .transcribing       ← visible to user as "Transcribing…" still
    enhanced = EnhancementService.enhance(raw, activePrompt) async throws
  ↓ on success: text = enhanced
  ↓ on cancel:  text = raw, log + soft notification ("enhancement cancelled, pasted raw")
  ↓ on failure: text = raw, log + Basso beep + notify(title: "Enhancement failed", body: ...)
state = .idle
recordHistory(raw: raw, enhanced: enhanced?)
handleResult(text)                   ← existing paste path (auto-paste or copy-only)
```

Failure of enhancement **never** blocks the paste of the raw transcript. This is a hard rule: a network blip must not make the whole feature feel broken. Any provider error that's not a user-cancel falls back to raw with a non-modal notification.

### 5.2 Re-enhance shortcut

```
User hits the .reEnhance shortcut
  ↓
guard !lastRawTranscript.isEmpty (else: log "nothing to re-enhance")
guard PromptStore.activePrompt != nil (else: surface "no prompt selected")
  ↓
state = .transcribing                 ← reuse existing busy state
enhanced = EnhancementService.enhance(lastRawTranscript, activePrompt)
  ↓ on success: lastTranscript = enhanced; recordHistory(...) updates the most recent row
state = .idle
handleResult(enhanced)               ← pastes / copies as usual
```

History updates the most recent row in place rather than appending a new one (re-enhances of the same recording aren't separate transcriptions). New `HistoryStore.replaceLast` method.

### 5.3 Cancel during enhancement

`DictationController.cancel()` extends:

- If state is `.recording`: existing behavior (stop recorder, delete wav, idle).
- If state is `.transcribing` and an `enhancementTask` is in flight: cancel that task (`Task<…, Error>.cancel()`); the in-flight `URLSession.dataTask` and any subprocess get cleaned up by the provider's cancellation handler. Falls back to pasting `lastRawTranscript` (the raw is already in hand by the time we're enhancing).
- If state is `.transcribing` and whisper-cli is running: existing behavior (no change — we don't currently kill whisper-cli mid-flight; that's orthogonal).

## 6. Data model

### 6.1 `CustomPrompt`

```swift
struct CustomPrompt: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var systemText: String
    var icon: String                  // SF Symbol name
    var isPredefined: Bool            // seeded by initializePredefinedPrompts
    var isCustomized: Bool            // user has edited the seed; stop re-seeding it
}
```

No `triggerWords`, no `useSystemInstructions`, no per-prompt model override (deferred). Predefined prompts have stable hardcoded UUIDs (so re-seeding finds them across launches) — see `PredefinedPromptIds` enum in `PromptStore.swift`.

### 6.2 `EnhancementProviderKind`

```swift
enum EnhancementProviderKind: String, Codable, CaseIterable {
    case anthropic
    case openAI
    case openRouter
    case ollama
    case claudeCodeCLI

    var requiresAPIKey: Bool {
        switch self {
        case .ollama, .claudeCodeCLI: return false
        default: return true
        }
    }

    var displayName: String { /* "Anthropic", "OpenAI", "OpenRouter", "Ollama", "Claude Code CLI" */ }
}
```

### 6.3 `EnhancementResult`

```swift
struct EnhancementResult {
    let enhancedText: String
    let provider: EnhancementProviderKind
    let modelName: String
    let promptName: String
    let durationSec: Double
}
```

### 6.4 `EnhancementError`

```swift
enum EnhancementError: LocalizedError {
    case notConfigured(String)              // missing key, missing CLI binary, Ollama unreachable
    case invalidResponse(String)            // 200 OK but no content / unparseable
    case rateLimitExceeded
    case serverError(Int, String)           // 5xx
    case clientError(Int, String)           // 4xx other than 429
    case timeout
    case networkError(String)
    case cancelled
    case providerError(String)              // generic catchall
}
```

### 6.5 New `Defaults` (`UserDefaults`) keys

| Key constant | Type | Default |
|---|---|---|
| `enhancementProviderKey` | `String` (raw value of `EnhancementProviderKind`) | `"anthropic"` |
| `enhancementModelKey` (per provider via `"enhancementModel.\(providerRawValue)"`) | `String` | provider's default model |
| `enhancementSelectedPromptIdKey` | `String` (UUID) | predefined `Default` prompt's UUID |
| `enhancementCustomPromptsKey` | `Data` (JSON `[CustomPrompt]`) | seeded set |
| `enhancementUseClipboardContextKey` | `Bool` | `false` |
| `enhancementUseSelectedTextContextKey` | `Bool` | `false` |
| `enhancementOllamaBaseURLKey` | `String` | `"http://localhost:11434"` |
| `enhancementClaudeCodeCLIArgsKey` | `Data` (JSON `[String]`) | `["claude", "-p", "{{user}}", "--append-system-prompt", "{{system}}"]` |
| `enhancementTimeoutSecondsKey` (per provider via `"enhancementTimeoutSeconds.\(providerRawValue)"`) | `Int` | `15` for cloud (Anthropic / OpenAI / OpenRouter); `60` for local (Ollama / Claude Code CLI) |
| `enhancementRetryOnTimeoutKey` | `Bool` | `false` |

`Defaults` gets static accessors for each (matching the existing pattern). `enhanceTranscriptionKey` already exists and stays.

### 6.6 Keychain layout

`KeychainStore.swift` is a thin SecItem wrapper. One entry per provider that needs a key.

- Service: `"com.gajewskij.WhisperDictate.enhancement"`
- Account: `providerKind.rawValue` (e.g. `"anthropic"`, `"openAI"`, `"openRouter"`)
- Generic password: the API key, UTF-8

API:

```swift
enum KeychainStore {
    static func saveAPIKey(_ key: String, for provider: EnhancementProviderKind) throws
    static func loadAPIKey(for provider: EnhancementProviderKind) -> String?
    static func deleteAPIKey(for provider: EnhancementProviderKind) throws
    static func hasAPIKey(for provider: EnhancementProviderKind) -> Bool
}
```

Errors during save/delete are surfaced into the panel as inline error text. Load returns `nil` on miss — never throws.

### 6.7 `HistoryRecord` additions

```swift
struct HistoryRecord: Codable, Identifiable {
    // existing
    let id: UUID
    let timestamp: Date
    let text: String                         // raw transcript (post-dictionary, pre-enhancement)
    let words: Int
    let durationSec: Double
    let modelName: String                    // whisper model
    let language: String

    // new (all optional, additive — old records decode fine)
    var enhancedText: String?
    var promptName: String?
    var provider: String?                    // displayName of EnhancementProviderKind
    var enhancementModel: String?
    var enhancementDurationSec: Double?
}
```

Preserve `text` semantics for existing history. New `displayText` computed property: `enhancedText ?? text`.

## 7. System message assembly

Constructed by `EnhancementService.buildSystemMessage(prompt:)`. Mirrors VoiceInk's `getSystemMessage` shape but trimmed to v1.

```
{prompt.systemText}
{ optional <CURRENTLY_SELECTED_TEXT>...</CURRENTLY_SELECTED_TEXT> if AX granted AND useSelectedTextContext AND fetched non-empty }
{ optional <CLIPBOARD_CONTEXT>...</CLIPBOARD_CONTEXT> if useClipboardContext AND clipboard non-empty }
{ optional <CUSTOM_VOCABULARY>\n<rule.trigger> -> <rule.replacement>\n...\n</CUSTOM_VOCABULARY> if dictionary rules exist — always-on signal, no toggle }
```

User message (verbatim):

```
\n<TRANSCRIPT>\n{rawText}\n</TRANSCRIPT>
```

The leading `\n` is intentional — matches VoiceInk and helps separate the wrapping tag from any preceding content the model might see.

Selected-text capture: only attempted if `AXIsProcessTrusted()` returns true (no auto-prompt) and the user enabled the toggle. We use the existing accessibility plumbing (`Paster` already trusts AX), but selected-text fetch needs a small helper — `SelectedTextService` (~30 lines, uses `AXUIElement` + `kAXSelectedTextAttribute` of the focused element). If fetch fails or returns empty, the block is omitted silently.

Clipboard capture: `NSPasteboard.general.string(forType: .string)` at the moment enhancement starts.

Custom vocabulary block: rendered only when `Defaults.loadDictionaryRules()` is non-empty. One rule per line, format `<trigger> -> <replacement>`. Caps at 100 rules; if more, truncate with a `... (truncated)` line. (Realistically users won't have 100, but defensive.)

## 8. Output filter

Before returning to the controller, every provider's response goes through `OutputFilter.filter`:

```swift
enum OutputFilter {
    static func filter(_ text: String) -> String {
        let patterns = [
            #"(?s)<thinking>(.*?)</thinking>"#,
            #"(?s)<think>(.*?)</think>"#,
            #"(?s)<reasoning>(.*?)</reasoning>"#,
        ]
        var out = text
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                out = regex.stringByReplacingMatches(
                    in: out,
                    options: [],
                    range: NSRange(out.startIndex..., in: out),
                    withTemplate: ""
                )
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
```

Verbatim from VoiceInk's `AIEnhancementOutputFilter.swift`. Reasoning-model output (gpt-5, claude-opus, etc.) emits chain-of-thought inside these tags; we don't want it pasted into the user's text field.

## 9. Provider clients

Each conforms to:

```swift
protocol EnhancementProvider {
    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String
    func verify() async -> (isValid: Bool, message: String?)  // for the "Verify" / "Test connection" button
}
```

`EnhancementService` owns the dispatch and is the only caller. Providers are stateless structs constructed per request (no shared mutable state).

### 9.1 AnthropicClient

- Endpoint: `POST https://api.anthropic.com/v1/messages`
- Headers: `x-api-key: <key>`, `anthropic-version: 2023-06-01`, `content-type: application/json`
- Body:
  ```json
  {
    "model": "claude-haiku-4-5",
    "max_tokens": 4096,
    "system": "...",
    "messages": [{"role": "user", "content": "..."}]
  }
  ```
- Response: `content[0].text` (only handle `type == "text"` blocks; concatenate if multiple).
- Available models: `["claude-opus-4-7", "claude-sonnet-4-6", "claude-haiku-4-5"]` (hardcoded for v1; we don't fetch from the API).
- Default model: `claude-haiku-4-5` (fast, cheap, good at the cleanup task).
- Verify: `POST` with `max_tokens: 1` and a trivial message; success on 200; bubble error text on 4xx.

### 9.2 OpenAIChatClient

Serves both **OpenAI** and **OpenRouter**. Constructor takes a `baseURL` and an `authHeaderStyle` (always `"Bearer"`).

- Endpoint: `POST {baseURL}/chat/completions`
- Headers: `Authorization: Bearer <key>`, `content-type: application/json`. For OpenRouter, also send `HTTP-Referer: https://github.com/jacek-gajewski-ice/whisper-app` and `X-Title: WhisperDictate` (OpenRouter requests this for attribution).
- Body:
  ```json
  {
    "model": "...",
    "messages": [
      {"role": "system", "content": "..."},
      {"role": "user", "content": "..."}
    ],
    "temperature": 0.3
  }
  ```
- Temperature override: if model lowercase starts with `"gpt-5"`, use `1.0` (gpt-5 family rejects non-default temp). Mirrors VoiceInk.
- Response: `choices[0].message.content`.
- OpenAI default model: `gpt-5-mini`. Available: `["gpt-5", "gpt-5-mini", "gpt-5-nano", "gpt-4.1", "gpt-4.1-mini"]` (hardcoded list for v1).
- OpenRouter: no fixed model list. The AI Providers panel exposes a free-text field with placeholder `"openai/gpt-oss-120b"`.
- Verify: same `POST` with a tiny user message and `max_tokens: 1`; success on 200.

### 9.3 OllamaClient

- Endpoint: `POST {baseURL}/api/chat` (default `http://localhost:11434`)
- No auth
- Body:
  ```json
  {
    "model": "...",
    "messages": [
      {"role": "system", "content": "..."},
      {"role": "user", "content": "..."}
    ],
    "stream": false,
    "options": {"temperature": 0.3}
  }
  ```
- Response: `message.content`
- Available models: fetched at panel-open time from `GET {baseURL}/api/tags` (`models[*].name`).
- Verify: `GET {baseURL}/api/version` → 200 OK means Ollama is up. The panel shows "Connected · 3 models" or "Not running" with a refresh button.
- Effective timeout: 60 s (local but model-load can be slow). Configurable.

### 9.4 ClaudeCodeCLIClient

- Default args (stored as `[String]` in `Defaults.enhancementClaudeCodeCLIArgs`): `["claude", "-p", "{{user}}", "--append-system-prompt", "{{system}}"]`.
- Substitute `{{user}}` and `{{system}}` placeholders into individual arg slots **without shell parsing** — `Process` directly executes argv. Avoids quoting/injection concerns entirely.
- Resolve the binary: first arg goes through `which {arg}` via `/usr/bin/env -S` lookup; if absolute path, used directly; else searched in `PATH`. The panel surfaces "claude: not found in PATH" with a CTA to type an absolute path (`/usr/local/bin/claude` or `~/.npm-global/bin/claude` etc.).
- Stdout = response. Stderr captured for error reporting only. Non-zero exit → `EnhancementError.providerError(stderr)`.
- Cancellation: `proc.terminate()` from the `Task` cancellation handler.
- Verify: invoke with placeholders substituted with a `"ping"` system / `"ping"` user; if the process exits 0 and produces output, mark valid. The panel can also expose a "Send test message" button that just runs the full pipeline against "Hello, can you hear me?".
- Effective timeout: 60 s default. The user can extend it (`enhancementTimeoutSecondsKey` is per-provider via the AI Providers panel — small UX decision, see §10).

The same `ClaudeCodeCLIClient` could later host other CLIs (`codex`, `gemini`, `pi`) by editing the args template — but v1 ships labelled "Claude Code CLI" with the default `claude` template. If we want to broaden later we rename the provider to `localCLI` and add a "Template" picker. Designed-for, not v1.

## 10. Retry, timeout, rate-limit, cancellation

`EnhancementService.enhance` wraps each provider call with:

- **Per-provider timeout.** Cloud (Anthropic, OpenAI, OpenRouter): 15 s. Local (Ollama, Claude Code CLI): 60 s. User-configurable via the AI Providers panel (one numeric field per provider, persisted under `enhancementTimeoutSecondsKey.\(rawValue)`). Implementation: `URLSessionConfiguration.timeoutIntervalForRequest` for HTTP; `Task.sleep` race against the subprocess for the CLI client.
- **Retry with exponential backoff** on `networkError`, `serverError(5xx)`, `rateLimitExceeded`. Max 3 attempts, initial 1 s delay, doubling. (Mirrors VoiceInk.) Not retried: 4xx, `notConfigured`, `cancelled`, `invalidResponse`.
- **Optional retry on timeout**, off by default (`enhancementRetryOnTimeoutKey`).
- **Rate-limit gate.** 1 request/sec across all providers (single shared `Date?` "last request" timestamp inside `EnhancementService`). Mirrors VoiceInk. The re-enhance shortcut respects this gate too.
- **Cancellation.** `EnhancementService.enhance` runs inside a Swift `Task` owned by `DictationController`. Cancel → controller cancels the task → provider's cancellation handler tears down its `URLSessionDataTask` or `Process`. The fallback path then pastes `lastRawTranscript`.

## 11. UI changes

### 11.1 Enhancement panel rewrite

Replaces all of `UI/Panels/EnhancementPanel.swift`.

**Layout (top to bottom):**

1. **Header** — "Enhancement" / subtitle "AI post-processing rewrites raw transcripts in the tone you choose." (existing)
2. **Master toggle row** — "Auto-enhance every transcription" + sub "Runs the active prompt after each dictation." Bound to `enhanceTranscriptionKey`. (replaces current "Enhance grammar & punctuation")
3. **"Active prompt" section** — list of `CustomPrompt` rows. Each row: SF Symbol icon + title + small "predefined" or "custom" badge + (modified seed has a "modified" pill) + radio-style selection indicator (one active at a time). Click to set active. Click the row's chevron / pencil to expand-edit (title + system text + icon picker). User-added rows have a delete button; modified seed rows have "Reset to default."
4. **"+ Add custom prompt"** — button at bottom of the list.
5. **Context section** — two toggles: "Include current selection" (sub: "Sends the highlighted text in the foreground app along with your transcript. Requires Accessibility.") + "Include clipboard contents" (sub: "Sends your last clipboard text along with your transcript."). Both default off.
6. **Test section** — collapsible. Multiline text field with default text "Let's push the release window to next Tuesday so QA has time to verify the playback fixes umm and run the regression suite end to end." + "Test enhancement" button. Output appears below in a read-only box. Reuses `EnhancementService.enhance` against the active prompt with no history side-effects.
7. **Debug** — collapsible, default closed. "Last system message sent" (read-only multiline, copyable). "Last user message sent" (read-only multiline). For prompt iteration. Mirrors VoiceInk's `lastSystemMessageSent`/`lastUserMessageSent`.

**Empty state:** if `enhance` is on but `selectedPromptId` is `nil` (theoretically impossible given seeds, but defensive): show inline warning "Select a prompt above to use enhancement."

**Provider not configured state:** if `enhance` is on but the active provider has no key / Ollama is down / CLI not found: show inline warning "<Provider> is not configured." with a "Configure provider →" link that switches to the AI Providers panel.

### 11.2 AI Providers panel (new)

`UI/Panels/AIProvidersPanel.swift`. New sidebar entry "AI Providers" (icon: `cpu`).

**Layout:**

1. **Provider picker** — segmented or list selector for the 5 providers. Selecting a provider scopes the rest of the panel to that provider.
2. **Provider-specific config** (one of):
   - **Anthropic / OpenAI / OpenRouter**: secure-text API key field + "Verify & save" button + status pill ("Connected · model: claude-haiku-4-5" / "Not connected"). Model picker (popup). For OpenRouter, model is a free-text field.
   - **Ollama**: base URL field (default `http://localhost:11434`) + "Test connection" button + model picker (populated from `/api/tags`). Status pill ("Connected · 3 models" / "Not running").
   - **Claude Code CLI**: command template editor. Multi-arg field (one row per arg, plus "+ arg" button) with inline help: "{{user}} and {{system}} are substituted at runtime. No shell parsing." + "Resolve binary" button (runs `which <first-arg>` or stat for absolute paths). Status pill ("Found at /opt/homebrew/bin/claude" / "Binary not found").
3. **"Set as default"** button at the bottom — makes the currently-displayed provider the active one (`enhancementProviderKey`). Also auto-flips on the first successful Verify.
4. **Per-provider timeout** (advanced, collapsible) — numeric stepper.
5. **Retry on timeout** (advanced, collapsible) — toggle.

A sticky footer shows the currently active provider + model: "Active: Anthropic · claude-haiku-4-5" — so the user always knows what runs when they hit dictate.

### 11.3 Sidebar / Router

`Sidebar.swift` and `UI/Router.swift` get one new route:

- New: `Route.aiProviders` with icon `cpu`, label "AI Providers", positioned between "Models" and "Permissions" in the sidebar.

### 11.4 Settings panel

The existing "Auto-enhance every transcription" toggle in Settings binds to `enhanceTranscriptionKey` already — confirm and leave. Settings gets a new shortcut row in "Additional Shortcuts": "Re-enhance last transcription" with sub "Re-runs the active prompt against your last raw transcript." Default unbound.

## 12. Defaults & first-launch behavior

On `WhisperDictateApp.init` (or first access of `PromptStore.shared`):

1. Load `enhancementCustomPrompts` from UserDefaults. If absent, seed with the 5 predefined prompts from §3.3.
2. For each predefined-by-id prompt: if the loaded entry has `isCustomized == false`, replace its `title`, `systemText`, and `icon` from the latest seed definitions (so we can ship better default prompts in updates without users losing their customizations). Otherwise keep verbatim.
3. If `selectedPromptId` is unset OR points to a missing prompt, set it to the predefined `Default` prompt's UUID.

Provider initialization:
- `enhancementProviderKey` defaults to `"anthropic"`.
- The active provider's API key is loaded from Keychain on first use (lazy). If missing and the user has `enhanceTranscriptionKey` on, the panel shows the "not configured" warning; transcription still works (raw paste). No auto-disable of `enhanceTranscriptionKey` — fail soft, let the user fix it.

## 13. Permissions, signing, sandbox

- **No new TCC.** Selected-text capture uses the existing Accessibility grant; clipboard read needs nothing; HTTP needs nothing; subprocess needs nothing.
- **No App Sandbox.** WhisperDictate doesn't ship sandboxed (LSUIElement agent, self-signed). `Process` and `URLSession` to arbitrary endpoints work without entitlements.
- **No code-signing changes.** Existing `setup-cert.sh` identity covers the Keychain item ACL — entries created by this build will be readable by future builds with the same designated requirement, identical to TCC's stability mechanism.
- **Outbound network.** No `Info.plist` changes needed (we're not sandboxed; ATS allows HTTPS by default; localhost HTTP for Ollama needs `NSAllowsLocalNetworking = YES` which is already a sensible thing to add — flagged as a build.sh task).

## 14. Testing strategy

The codebase has no test target today. The test scope here is targeted:

- **`OutputFilter`** — pure function. Unit-test all 3 tag types, nested cases, no-tag passthrough, surrounding whitespace.
- **`PromptStore`** — round-trip `[CustomPrompt]` through JSON; first-launch seeding; "edited seed survives re-seed"; "deleted custom is gone after relaunch."
- **`EnhancementService.buildSystemMessage`** — given mock context state (selected text on/off, clipboard on/off, vocab present/absent), produces the expected concatenated string. Snapshot-style.
- **Provider clients** — happy-path `enhance` returning a known string against a stubbed `URLSession` (`URLProtocol` mock). Error mapping for 401 / 429 / 500 / network drop / cancellation. Subprocess client uses `/bin/cat` or a small test script as a stand-in for `claude`.
- **`EnhancementService.enhance` retry/backoff** — feed the orchestrator a mock provider that throws `serverError` twice then succeeds; assert 3 attempts and final success. Same for `cancelled` (no retry), `notConfigured` (no retry).

If the test target doesn't exist yet, the implementation plan adds one as a small SPM `target type: .test` and at least gets these passing on `swift test` — not blocking the build, just a regression net.

Manual smoke-test before shipping:
1. Configure Anthropic key, dictate a Polish sentence, confirm enhanced Polish output pasted.
2. Configure Ollama, dictate, confirm enhanced output.
3. Configure Claude Code CLI (default args), dictate, confirm enhanced output.
4. Disable network, dictate with cloud provider — confirm raw transcript pastes with a notification "enhancement failed."
5. Hit Esc mid-enhancement — confirm raw transcript pastes immediately, log shows "enhancement cancelled."
6. Edit the Email seed prompt, restart app, confirm edit survives.
7. Switch prompts via the panel mid-session and re-trigger via the re-enhance shortcut — confirm new prompt is used.

## 15. Open questions

- **Custom OpenAI-compatible URL** as a 6th provider — not in v1, but if shipping is delayed and there's room, it's ~30 lines (extra entry in `EnhancementProviderKind`, baseURL/model fields in the panel, otherwise identical to OpenAI dispatch). Mark as v1.1 candidate.
- **Token-counting** for the system message + user message — VoiceInk doesn't gate; we don't either. If a user pastes a 50k-token clipboard context they'll hit provider limits and see the error. Acceptable v1.

## 16. Out of scope

Repeating §2 for emphasis, since these will inevitably get raised during implementation:

- Power Modes (app/site-aware prompt switching)
- Screen-capture OCR context
- Streaming responses
- Trigger-word voice shortcuts
- Multi-pass enhancement
- Per-prompt model overrides
- Custom OpenAI-compatible URL provider (deferred — see §15)
- LLM-based language detection / forcing (we let the model figure it out from the transcript, with prompt-level hints)
