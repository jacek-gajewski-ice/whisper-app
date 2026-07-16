# Enhancement (LLM post-processing) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Wire the existing Enhancement panel + `enhanceTranscriptionKey` toggle to a real LLM post-processing pipeline (Anthropic, OpenAI, OpenRouter, Ollama, Claude Code CLI) so that, when enabled, every raw transcript is rewritten by an LLM in the user's chosen style before paste.

**Architecture:** New `Enhancement/` module with a stateless `EnhancementProvider` protocol + 4 client implementations (3 of them HTTP, 1 subprocess), an `EnhancementService` orchestrator that owns prompt-building, retry/backoff, rate-limit, and cancellation, and a `PromptStore` for CRUD over `CustomPrompt`s persisted to UserDefaults. The pipeline is inserted between `Transcriber.transcribe(...)` and `recordHistory + handleResult` in `DictationController`. UI splits into two panels: `Enhancement` (creative — prompt management + master toggle + test/debug) and `AIProviders` (wiring — keys, models, test connection).

**Tech Stack:** Swift 6 toolchain (executable target on Swift 5 language mode), SwiftUI, SwiftPM, AppKit, AVFoundation, ApplicationServices (AX), Security (Keychain SecItem), Foundation `URLSession` async APIs, `Process` for the CLI provider, **swift-testing** for tests (CLT-only setup — see Testing framework section below).

---

## Conventions used in this plan

- **Always run from the repo root** unless otherwise stated. Repo root = `/Users/gajewskij/Projects/whisper-app`.
- **Build verification command** (used after most code changes): `swift build 2>&1 | tail -50`. Expect zero errors. Warnings about deprecated symbols are pre-existing — ignore unless you introduced new ones.
- **Test verification command:** `./scripts/test.sh 2>&1 | tail -80`. **Always use the wrapper** — plain `swift test` silently no-ops on this CLT-only setup (see Testing framework below). Initially zero tests; later N passing. Expected counts are noted per task.
- **Commit cadence:** every task ends with a commit. Commit messages stay short, in present tense, no Claude attribution (per project CLAUDE.md).
- **DRY/YAGNI:** if the spec didn't ask for it, don't build it. The §16 "Out of scope" list is binding.
- **Testing scope:** §14 of the spec is the contract. Pure-logic units are TDD'd (OutputFilter, PromptStore, buildSystemMessage, retry behaviour, provider clients via `URLProtocol` stub). UI, AppKit glue, and `DictationController` integration are tested by manual smoke (§5 of this plan).
- **File reads:** before editing any existing file, `Read` the current contents — line numbers in this plan are approximate at the time of writing and may have drifted.

### Testing framework

The dev machine has Command Line Tools 26 but **no full Xcode**. CLT does not ship `XCTest.framework` for macOS, but it does ship Apple's modern **swift-testing** framework (`Testing.framework`). All tests in this plan use swift-testing:

```swift
import Testing
@testable import WhisperDictate

@Test func name_in_snake_case() {
    #expect(value == expected)
}

// For tests that share mutable static state (e.g. URLProtocolStub), wrap them
// in a serialized suite so they don't run in parallel and clobber each other:
@Suite(.serialized) struct FooTests {
    init() { URLProtocolStub.reset() }   // runs before each @Test in the suite

    @Test func happy_path() async throws {
        // ...
    }
}
```

**Translation cheatsheet** (if you encounter XCTest patterns in unrelated code):

| XCTest | swift-testing |
|---|---|
| `final class T: XCTestCase` | `@Suite struct T` (or just top-level `@Test` funcs) |
| `func test_x()` | `@Test func x()` |
| `setUp()` / `tearDown()` | suite struct's `init()` / `deinit` |
| `XCTAssertEqual(a, b)` | `#expect(a == b)` |
| `XCTAssertTrue(x)` | `#expect(x)` |
| `XCTAssertFalse(x)` | `#expect(!x)` |
| `XCTAssertNil(x)` | `#expect(x == nil)` |
| `XCTFail("msg")` | `Issue.record("msg")` |
| `do { try x; XCTFail(...) } catch ... { }` | `await #expect(throws: ErrorType.self) { try await x }` |

The `scripts/test.sh` wrapper passes the framework search paths swift-testing needs at link time + dyld time. Plain `swift test` builds the test bundle but silently never executes it on this setup, so always invoke tests via the wrapper.

`Package.swift` is on `swift-tools-version: 6.0`. The executable target is pinned to `.swiftLanguageMode(.v5)` to avoid bringing the existing app code under Swift 6 strict concurrency (orthogonal to this plan). Test target uses Swift 6 mode for swift-testing.

---

## File map

### New files

| Path | Responsibility |
|---|---|
| `Sources/WhisperDictate/Enhancement/CustomPrompt.swift` | `struct CustomPrompt` (Codable, Identifiable). Plus `enum PredefinedPromptIds` with stable UUIDs. |
| `Sources/WhisperDictate/Enhancement/EnhancementProvider.swift` | `protocol EnhancementProvider`, `enum EnhancementProviderKind`, `enum EnhancementError`, `struct EnhancementResult`. |
| `Sources/WhisperDictate/Enhancement/OutputFilter.swift` | Pure regex strip of `<thinking>`/`<think>`/`<reasoning>` tags. |
| `Sources/WhisperDictate/Enhancement/KeychainStore.swift` | SecItem wrapper keyed by `EnhancementProviderKind.rawValue`. |
| `Sources/WhisperDictate/Enhancement/PromptStore.swift` | First-launch seeding + CRUD for `[CustomPrompt]`, persisted to UserDefaults JSON. `@MainActor ObservableObject`. |
| `Sources/WhisperDictate/Enhancement/SelectedTextService.swift` | AX-based fetch of focused-element selected text. Pure helper. |
| `Sources/WhisperDictate/Enhancement/EnhancementService.swift` | Orchestrator: build messages, dispatch, retry/backoff, rate-limit, cancellation. |
| `Sources/WhisperDictate/Enhancement/Providers/AnthropicClient.swift` | `POST /v1/messages` wire, model list, verify. |
| `Sources/WhisperDictate/Enhancement/Providers/OpenAIChatClient.swift` | `POST {baseURL}/chat/completions` — serves OpenAI and OpenRouter. |
| `Sources/WhisperDictate/Enhancement/Providers/OllamaClient.swift` | `POST /api/chat`, `GET /api/tags`, `GET /api/version`. No auth. |
| `Sources/WhisperDictate/Enhancement/Providers/ClaudeCodeCLIClient.swift` | Subprocess via `Process`; configurable arg template with `{{user}}`/`{{system}}` substitution. |
| `Sources/WhisperDictate/UI/Panels/AIProvidersPanel.swift` | Provider config surface. New sidebar entry. |
| `Tests/WhisperDictateTests/OutputFilterTests.swift` | Tests for §8. |
| `Tests/WhisperDictateTests/PromptStoreTests.swift` | First-launch seeding, edited-seed survives, JSON round-trip. |
| `Tests/WhisperDictateTests/EnhancementMessageTests.swift` | `buildSystemMessage` snapshot-style. |
| `Tests/WhisperDictateTests/EnhancementServiceTests.swift` | Retry/backoff/cancel using a `MockEnhancementProvider`. |
| `Tests/WhisperDictateTests/AnthropicClientTests.swift` | Happy path + 401/429/5xx mapping via URLProtocol stub. |
| `Tests/WhisperDictateTests/OpenAIChatClientTests.swift` | Same shape, plus OpenAI-vs-OpenRouter header behaviour. |
| `Tests/WhisperDictateTests/OllamaClientTests.swift` | Same shape, plus `/api/tags` parsing. |
| `Tests/WhisperDictateTests/ClaudeCodeCLIClientTests.swift` | Subprocess happy path using `/bin/cat`; non-zero exit mapping. |
| `Tests/WhisperDictateTests/Helpers/URLProtocolStub.swift` | Shared `URLProtocol` stub class. |

### Modified files

| Path | Change |
|---|---|
| `Package.swift` | Add `.testTarget` + path. |
| `Info.plist` | Add `NSAllowsLocalNetworking = YES` (for Ollama localhost). |
| `Sources/WhisperDictate/Helpers.swift` | Add new `Defaults` keys + accessors per §6.5. |
| `Sources/WhisperDictate/Input/ShortcutBinding.swift` | Add `.reEnhance` ShortcutKind + binding default. |
| `Sources/WhisperDictate/Input/ShortcutManager.swift` | Dispatch `.reEnhance`. |
| `Sources/WhisperDictate/History/HistoryRecord.swift` | Add 5 optional fields + `displayText`. |
| `Sources/WhisperDictate/History/HistoryStore.swift` | Add `replaceLast(_:)`. |
| `Sources/WhisperDictate/DictationController.swift` | Enhancement stage; `lastRawTranscript`; `reEnhanceLast()`; cancel extension. |
| `Sources/WhisperDictate/UI/Panels/EnhancementPanel.swift` | Full rewrite per §11.1. |
| `Sources/WhisperDictate/UI/Panels/SettingsPanel.swift` | Add Re-enhance shortcut row. |
| `Sources/WhisperDictate/UI/Sidebar.swift` | Add `Route.aiProviders` to nav list. |
| `Sources/WhisperDictate/UI/Router.swift` | Add `Route.aiProviders` enum case + title/symbol. |
| `Sources/WhisperDictate/WhisperDictateApp.swift` | Instantiate `PromptStore` + `EnhancementService`; inject into `DictationController`. |

---

## Tasks

---

### Task 0: Scaffold the test target — ✅ COMPLETE (commit `9f0b811`)

Shipped during plan setup before subagent dispatch began. Recorded here for completeness:

- `Package.swift` bumped to `swift-tools-version: 6.0`. Executable target pinned to `.swiftLanguageMode(.v5)` to keep existing code on Swift 5 strict-concurrency rules. Test target uses `.unsafeFlags(["-F", "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"])` so `import Testing` resolves at compile time.
- `Tests/WhisperDictateTests/SmokeTest.swift` proves the test bundle links + executes via swift-testing.
- `scripts/test.sh` wraps `swift test` with the runtime rpath flags swift-testing needs on a CLT-only setup. **All subsequent tasks invoke `./scripts/test.sh`, never `swift test` directly** — plain `swift test` silently no-ops on this machine because SwiftPM's test launcher ignores Package.swift's linker settings during the helper-invocation phase.

If you're an implementer and you need to verify the wrapper still works:

```bash
./scripts/test.sh 2>&1 | tail -8
```

Expected: `✔ Test run with 1 test in 0 suites passed`.

---

### Task 1: `OutputFilter` (TDD)

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/OutputFilter.swift`
- Create: `Tests/WhisperDictateTests/OutputFilterTests.swift`

Pure regex function. Verbatim from VoiceInk's `AIEnhancementOutputFilter`. Strips `<thinking>`, `<think>`, `<reasoning>` blocks (case-sensitive, multi-line) plus surrounding whitespace.

- [ ] **Step 1: Write failing tests**

```swift
// Tests/WhisperDictateTests/OutputFilterTests.swift
import Testing
@testable import WhisperDictate

@Suite struct OutputFilterTests {
    @Test func passes_through_text_without_tags() {
        #expect(OutputFilter.filter("Hello world.") == "Hello world.")
    }

    @Test func strips_thinking_block() {
        #expect(OutputFilter.filter("<thinking>scratch</thinking>Hello.") == "Hello.")
    }

    @Test func strips_think_block() {
        #expect(OutputFilter.filter("<think>x</think>ok") == "ok")
    }

    @Test func strips_reasoning_block() {
        #expect(OutputFilter.filter("<reasoning>r</reasoning>ok") == "ok")
    }

    @Test func strips_multiline_block() {
        let input = """
        <thinking>
        line 1
        line 2
        </thinking>
        Final answer.
        """
        #expect(OutputFilter.filter(input) == "Final answer.")
    }

    @Test func strips_multiple_blocks() {
        #expect(OutputFilter.filter("<thinking>a</thinking>X<think>b</think>Y") == "XY")
    }

    @Test func trims_outer_whitespace() {
        #expect(OutputFilter.filter("\n\n  Hello.  \n") == "Hello.")
    }
}
```

- [ ] **Step 2: Run tests — expect failures**

Run: `./scripts/test.sh --filter OutputFilterTests 2>&1 | tail -30`
Expected: compile error ("`OutputFilter` not found") or all tests fail.

- [ ] **Step 3: Implement `OutputFilter`**

```swift
// Sources/WhisperDictate/Enhancement/OutputFilter.swift
import Foundation

/// Strips reasoning-model artefacts (`<thinking>`, `<think>`, `<reasoning>`)
/// from LLM output so they aren't pasted into the user's text field.
/// Verbatim port of VoiceInk's `AIEnhancementOutputFilter`.
enum OutputFilter {
    static func filter(_ text: String) -> String {
        let patterns = [
            #"(?s)<thinking>(.*?)</thinking>"#,
            #"(?s)<think>(.*?)</think>"#,
            #"(?s)<reasoning>(.*?)</reasoning>"#,
        ]
        var out = text
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            out = regex.stringByReplacingMatches(
                in: out,
                options: [],
                range: NSRange(out.startIndex..., in: out),
                withTemplate: ""
            )
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
```

- [ ] **Step 4: Run tests — expect pass**

Run: `./scripts/test.sh --filter OutputFilterTests 2>&1 | tail -20`
Expected: 7 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/OutputFilter.swift Tests/WhisperDictateTests/OutputFilterTests.swift
git commit -m "Add OutputFilter for stripping reasoning tags from LLM output"
```

---

### Task 2: Provider kind, error, and result types

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/EnhancementProvider.swift`

Pure type definitions — no logic worth a unit test by itself. They'll be exercised by later TDD'd tasks.

- [ ] **Step 1: Create the file with all type definitions**

```swift
// Sources/WhisperDictate/Enhancement/EnhancementProvider.swift
import Foundation

enum EnhancementProviderKind: String, Codable, CaseIterable, Identifiable {
    case anthropic
    case openAI
    case openRouter
    case ollama
    case claudeCodeCLI

    var id: String { rawValue }

    var requiresAPIKey: Bool {
        switch self {
        case .ollama, .claudeCodeCLI: return false
        default: return true
        }
    }

    var displayName: String {
        switch self {
        case .anthropic:     return "Anthropic"
        case .openAI:        return "OpenAI"
        case .openRouter:    return "OpenRouter"
        case .ollama:        return "Ollama"
        case .claudeCodeCLI: return "Claude Code CLI"
        }
    }

    var defaultModel: String {
        switch self {
        case .anthropic:     return "claude-haiku-4-5"
        case .openAI:        return "gpt-5-mini"
        case .openRouter:    return "openai/gpt-oss-120b"
        case .ollama:        return ""           // user picks from local install
        case .claudeCodeCLI: return ""           // n/a — CLI picks its own model
        }
    }

    /// Hardcoded model lists for v1. Ollama populates dynamically; OpenRouter
    /// is free-text; CLI ignores.
    var hardcodedModels: [String] {
        switch self {
        case .anthropic:  return ["claude-opus-4-7", "claude-sonnet-4-6", "claude-haiku-4-5"]
        case .openAI:     return ["gpt-5", "gpt-5-mini", "gpt-5-nano", "gpt-4.1", "gpt-4.1-mini"]
        default:          return []
        }
    }

    /// 15s for cloud, 60s for local. Spec §10.
    var defaultTimeoutSeconds: Int {
        switch self {
        case .ollama, .claudeCodeCLI: return 60
        default: return 15
        }
    }
}

struct EnhancementResult: Equatable {
    let enhancedText: String
    let provider: EnhancementProviderKind
    let modelName: String
    let promptName: String
    let durationSec: Double
}

enum EnhancementError: LocalizedError, Equatable {
    case notConfigured(String)
    case invalidResponse(String)
    case rateLimitExceeded
    case serverError(Int, String)
    case clientError(Int, String)
    case timeout
    case networkError(String)
    case cancelled
    case providerError(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured(let m):  return "Provider not configured: \(m)"
        case .invalidResponse(let m): return "Invalid response from provider: \(m)"
        case .rateLimitExceeded:     return "Rate limit exceeded — try again in a moment."
        case .serverError(let s, let m):  return "Provider server error (\(s)): \(m)"
        case .clientError(let s, let m):  return "Provider client error (\(s)): \(m)"
        case .timeout:               return "Provider request timed out."
        case .networkError(let m):   return "Network error: \(m)"
        case .cancelled:             return "Enhancement cancelled."
        case .providerError(let m):  return m
        }
    }
}

protocol EnhancementProvider {
    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String
    /// Cheap probe used by "Verify" / "Test connection" buttons.
    /// `isValid == true` ⇒ provider is reachable and authenticated.
    func verify() async -> (isValid: Bool, message: String?)
}
```

- [ ] **Step 2: Build to verify**

Run: `swift build 2>&1 | tail -10`
Expected: build succeeds.

- [ ] **Step 3: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/EnhancementProvider.swift
git commit -m "Add EnhancementProvider protocol and supporting types"
```

---

### Task 3: `CustomPrompt` model

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/CustomPrompt.swift`

`CustomPrompt` plus stable predefined UUIDs for the 5 seeded prompts.

- [ ] **Step 1: Create the file**

```swift
// Sources/WhisperDictate/Enhancement/CustomPrompt.swift
import Foundation

/// User-editable prompt the LLM sees as its system message.
/// `isPredefined` + `isCustomized` together implement "ship better defaults
/// without losing user edits": predefined seeds get re-seeded from code on
/// every launch unless the user has touched them (`isCustomized == true`).
struct CustomPrompt: Codable, Identifiable, Equatable, Hashable {
    let id: UUID
    var title: String
    var systemText: String
    var icon: String              // SF Symbol name
    var isPredefined: Bool
    var isCustomized: Bool

    init(
        id: UUID = UUID(),
        title: String,
        systemText: String,
        icon: String,
        isPredefined: Bool = false,
        isCustomized: Bool = false
    ) {
        self.id = id
        self.title = title
        self.systemText = systemText
        self.icon = icon
        self.isPredefined = isPredefined
        self.isCustomized = isCustomized
    }
}

/// Stable UUIDs so re-seeding finds existing entries across launches.
enum PredefinedPromptIds {
    static let `default`  = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static let email      = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    static let slack      = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    static let codeComment = UUID(uuidString: "00000000-0000-0000-0000-000000000004")!
    static let verbatim   = UUID(uuidString: "00000000-0000-0000-0000-000000000005")!
}

/// Verbatim copies of §3.3. Edit here to ship updated defaults to users.
enum SeededPrompts {
    static let all: [CustomPrompt] = [
        CustomPrompt(
            id: PredefinedPromptIds.default,
            title: "Default",
            systemText:
                "Clean up the transcript: fix capitalization, punctuation, and obvious speech errors. " +
                "Preserve the speaker's voice and meaning. Respond in the same language as the transcript. " +
                "Output only the cleaned text — no commentary, no preamble.",
            icon: "sparkles",
            isPredefined: true
        ),
        CustomPrompt(
            id: PredefinedPromptIds.email,
            title: "Email",
            systemText:
                "Rewrite the transcript as a polished email body. Correct grammar, structure with clear " +
                "paragraphs, and use a professional tone. Respond in the same language as the transcript. " +
                "Output only the email body — no salutation, no signature, no commentary, unless they appear " +
                "in the transcript.",
            icon: "envelope",
            isPredefined: true
        ),
        CustomPrompt(
            id: PredefinedPromptIds.slack,
            title: "Slack / Chat",
            systemText:
                "Rewrite the transcript as a casual chat message. Correct grammar but keep it brief and " +
                "conversational. Respond in the same language as the transcript. Output only the message " +
                "text — no commentary.",
            icon: "bubble.left",
            isPredefined: true
        ),
        CustomPrompt(
            id: PredefinedPromptIds.codeComment,
            title: "Code comment",
            systemText:
                "Rewrite the transcript as a concise code comment in imperative mood. Respond in English. " +
                "Output only the comment text without comment delimiters (no `//`, no `/* */`).",
            icon: "chevron.left.forwardslash.chevron.right",
            isPredefined: true
        ),
        CustomPrompt(
            id: PredefinedPromptIds.verbatim,
            title: "Verbatim",
            systemText:
                "Clean up the transcript with minimal changes. Fix only obvious word-level transcription " +
                "errors and add basic punctuation. Preserve all phrasing. Respond in the same language as " +
                "the transcript. Output only the cleaned text — no commentary.",
            icon: "text.alignleft",
            isPredefined: true
        ),
    ]
}
```

- [ ] **Step 2: Build to verify**

Run: `swift build 2>&1 | tail -10`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/CustomPrompt.swift
git commit -m "Add CustomPrompt model and seeded predefined prompts"
```

---

### Task 4: `Defaults` keys for enhancement

**Files:**
- Modify: `Sources/WhisperDictate/Helpers.swift`

Adds the keys + per-provider helper accessors per §6.5. Keep accessors close to the existing pattern.

- [ ] **Step 1: Read the file to know where to insert**

Read `Sources/WhisperDictate/Helpers.swift`. Locate the end of the `Defaults` enum body (just before the closing `}` of `enum Defaults`).

- [ ] **Step 2: Add new keys + accessors**

Insert these declarations inside the `Defaults` enum, right after the existing `cancelBindingKey` line:

```swift
    // MARK: - Enhancement (LLM post-processing)

    static let reEnhanceBindingKey                          = "shortcut.reEnhance"
    static let enhancementProviderKey                       = "enhancement.provider"
    static let enhancementSelectedPromptIdKey               = "enhancement.selectedPromptId"
    static let enhancementCustomPromptsKey                  = "enhancement.customPrompts"
    static let enhancementUseClipboardContextKey            = "enhancement.useClipboardContext"
    static let enhancementUseSelectedTextContextKey         = "enhancement.useSelectedTextContext"
    static let enhancementOllamaBaseURLKey                  = "enhancement.ollamaBaseURL"
    static let enhancementClaudeCodeCLIArgsKey              = "enhancement.claudeCodeCLIArgs"
    static let enhancementRetryOnTimeoutKey                 = "enhancement.retryOnTimeout"

    private static func providerScopedKey(_ base: String, _ provider: EnhancementProviderKind) -> String {
        "\(base).\(provider.rawValue)"
    }

    static func enhancementModelKey(for provider: EnhancementProviderKind) -> String {
        providerScopedKey("enhancement.model", provider)
    }

    static func enhancementTimeoutKey(for provider: EnhancementProviderKind) -> String {
        providerScopedKey("enhancement.timeoutSeconds", provider)
    }

    // MARK: - Enhancement accessors

    static var enhancementProvider: EnhancementProviderKind {
        guard let raw = UserDefaults.standard.string(forKey: enhancementProviderKey),
              let kind = EnhancementProviderKind(rawValue: raw) else {
            return .anthropic
        }
        return kind
    }

    static func setEnhancementProvider(_ kind: EnhancementProviderKind) {
        UserDefaults.standard.set(kind.rawValue, forKey: enhancementProviderKey)
    }

    static func enhancementModel(for provider: EnhancementProviderKind) -> String {
        UserDefaults.standard.string(forKey: enhancementModelKey(for: provider))
            ?? provider.defaultModel
    }

    static func setEnhancementModel(_ model: String, for provider: EnhancementProviderKind) {
        UserDefaults.standard.set(model, forKey: enhancementModelKey(for: provider))
    }

    static func enhancementTimeout(for provider: EnhancementProviderKind) -> Int {
        let v = UserDefaults.standard.object(forKey: enhancementTimeoutKey(for: provider)) as? Int
        return v ?? provider.defaultTimeoutSeconds
    }

    static func setEnhancementTimeout(_ seconds: Int, for provider: EnhancementProviderKind) {
        UserDefaults.standard.set(seconds, forKey: enhancementTimeoutKey(for: provider))
    }

    static var enhancementSelectedPromptId: UUID? {
        guard let s = UserDefaults.standard.string(forKey: enhancementSelectedPromptIdKey) else { return nil }
        return UUID(uuidString: s)
    }

    static func setEnhancementSelectedPromptId(_ id: UUID) {
        UserDefaults.standard.set(id.uuidString, forKey: enhancementSelectedPromptIdKey)
    }

    static var enhancementUseClipboardContext: Bool {
        UserDefaults.standard.bool(forKey: enhancementUseClipboardContextKey)
    }

    static var enhancementUseSelectedTextContext: Bool {
        UserDefaults.standard.bool(forKey: enhancementUseSelectedTextContextKey)
    }

    static var enhancementOllamaBaseURL: String {
        let v = UserDefaults.standard.string(forKey: enhancementOllamaBaseURLKey)
        return (v?.isEmpty == false ? v! : "http://localhost:11434")
    }

    static func setEnhancementOllamaBaseURL(_ url: String) {
        UserDefaults.standard.set(url, forKey: enhancementOllamaBaseURLKey)
    }

    static var enhancementClaudeCodeCLIArgs: [String] {
        if let data = UserDefaults.standard.data(forKey: enhancementClaudeCodeCLIArgsKey),
           let decoded = try? JSONDecoder().decode([String].self, from: data),
           !decoded.isEmpty {
            return decoded
        }
        return ["claude", "-p", "{{user}}", "--append-system-prompt", "{{system}}"]
    }

    static func setEnhancementClaudeCodeCLIArgs(_ args: [String]) {
        guard let data = try? JSONEncoder().encode(args) else { return }
        UserDefaults.standard.set(data, forKey: enhancementClaudeCodeCLIArgsKey)
    }

    static var enhancementRetryOnTimeout: Bool {
        UserDefaults.standard.bool(forKey: enhancementRetryOnTimeoutKey)
    }
```

- [ ] **Step 3: Build**

Run: `swift build 2>&1 | tail -10`
Expected: success.

- [ ] **Step 4: Commit**

```bash
git add Sources/WhisperDictate/Helpers.swift
git commit -m "Add Defaults keys and accessors for enhancement subsystem"
```

---

### Task 5: `KeychainStore`

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/KeychainStore.swift`

Thin SecItem wrapper. The interface is the contract; the implementation is small and well-trodden.

- [ ] **Step 1: Create the file**

```swift
// Sources/WhisperDictate/Enhancement/KeychainStore.swift
import Foundation
import Security

/// Stores per-provider API keys in the user's login keychain. One generic-
/// password entry per provider that needs a key. Account = provider.rawValue.
///
/// ACL is bound to the app's signing identity (the `setup-cert.sh` cert), so
/// items remain readable across rebuilds — same persistence mechanism TCC uses.
enum KeychainStore {
    private static let service = "com.gajewskij.WhisperDictate.enhancement"

    enum KeychainError: Error, LocalizedError {
        case unhandled(OSStatus)

        var errorDescription: String? {
            switch self {
            case .unhandled(let s): return "Keychain error \(s)"
            }
        }
    }

    static func saveAPIKey(_ key: String, for provider: EnhancementProviderKind) throws {
        let account = provider.rawValue
        guard let data = key.data(using: .utf8) else {
            throw KeychainError.unhandled(errSecParam)
        }

        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attrs: [String: Any] = [kSecValueData as String: data]

        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess { throw KeychainError.unhandled(addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError.unhandled(status)
        }
    }

    static func loadAPIKey(for provider: EnhancementProviderKind) -> String? {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String:  true,
            kSecMatchLimit as String:  kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else {
            return nil
        }
        return key
    }

    static func deleteAPIKey(for provider: EnhancementProviderKind) throws {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw KeychainError.unhandled(status)
        }
    }

    static func hasAPIKey(for provider: EnhancementProviderKind) -> Bool {
        loadAPIKey(for: provider) != nil
    }
}
```

- [ ] **Step 2: Build**

Run: `swift build 2>&1 | tail -10`
Expected: success.

We don't unit-test Keychain because it touches the user's login keychain on the test host. The "Verify & save" button in Task 21 is the manual smoke for this.

- [ ] **Step 3: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/KeychainStore.swift
git commit -m "Add KeychainStore wrapper for per-provider API keys"
```

---

### Task 6: `PromptStore` (TDD)

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/PromptStore.swift`
- Create: `Tests/WhisperDictateTests/PromptStoreTests.swift`

CRUD over `[CustomPrompt]`, persisted to UserDefaults JSON. First-launch seeding + edited-seed re-seeding logic per §12. Tests use an injectable `UserDefaults` so they don't pollute the user's prefs.

- [ ] **Step 1: Write failing tests**

```swift
// Tests/WhisperDictateTests/PromptStoreTests.swift
import Testing
import Foundation
@testable import WhisperDictate

/// PromptStore is `@MainActor`-isolated; mark the suite the same and serialize
/// since each test mutates a UserDefaults suite that all tests share.
@MainActor
@Suite(.serialized) struct PromptStoreTests {
    let defaults: UserDefaults
    static let suiteName = "WhisperDictate.PromptStoreTests"

    init() {
        let d = UserDefaults(suiteName: Self.suiteName)!
        d.removePersistentDomain(forName: Self.suiteName)
        self.defaults = d
    }

    @Test func first_launch_seeds_all_predefined_prompts() {
        let store = PromptStore(defaults: defaults)
        #expect(store.prompts.count == SeededPrompts.all.count)
        #expect(store.prompts.allSatisfy { $0.isPredefined })
    }

    @Test func first_launch_selects_default_prompt() {
        let store = PromptStore(defaults: defaults)
        #expect(store.selectedPromptId == PredefinedPromptIds.default)
    }

    @Test func round_trip_persists_custom_prompts() {
        let store1 = PromptStore(defaults: defaults)
        let custom = CustomPrompt(title: "Pirate", systemText: "Yarr.", icon: "flag")
        store1.add(custom)
        let store2 = PromptStore(defaults: defaults)
        #expect(store2.prompts.contains { $0.title == "Pirate" })
    }

    @Test func edited_seed_marks_customized_and_survives_reseed() {
        let store1 = PromptStore(defaults: defaults)
        var email = store1.prompts.first { $0.id == PredefinedPromptIds.email }!
        email.systemText = "MY EDIT"
        store1.update(email)
        let store2 = PromptStore(defaults: defaults)  // simulates relaunch
        let reloaded = store2.prompts.first { $0.id == PredefinedPromptIds.email }!
        #expect(reloaded.systemText == "MY EDIT")
        #expect(reloaded.isCustomized)
    }

    @Test func unedited_seed_picks_up_latest_definition_on_reseed() throws {
        // Save an old version of a seed (different title/systemText, NOT customized).
        let stale = CustomPrompt(
            id: PredefinedPromptIds.default,
            title: "OldName",
            systemText: "OldText",
            icon: "x.circle",
            isPredefined: true,
            isCustomized: false
        )
        let data = try JSONEncoder().encode([stale])
        defaults.set(data, forKey: Defaults.enhancementCustomPromptsKey)

        let store = PromptStore(defaults: defaults)
        let reloaded = store.prompts.first { $0.id == PredefinedPromptIds.default }!
        let seed = SeededPrompts.all.first { $0.id == PredefinedPromptIds.default }!
        #expect(reloaded.title == seed.title)
        #expect(reloaded.systemText == seed.systemText)
    }

    @Test func reset_to_default_reverts_seed_and_clears_customized_flag() {
        let store = PromptStore(defaults: defaults)
        var email = store.prompts.first { $0.id == PredefinedPromptIds.email }!
        email.systemText = "edited"
        store.update(email)
        store.resetToDefault(id: PredefinedPromptIds.email)
        let reset = store.prompts.first { $0.id == PredefinedPromptIds.email }!
        let seed = SeededPrompts.all.first { $0.id == PredefinedPromptIds.email }!
        #expect(reset.systemText == seed.systemText)
        #expect(!reset.isCustomized)
    }

    @Test func delete_removes_custom_prompt() {
        let store = PromptStore(defaults: defaults)
        let custom = CustomPrompt(title: "Pirate", systemText: "Yarr.", icon: "flag")
        store.add(custom)
        store.delete(id: custom.id)
        #expect(!store.prompts.contains { $0.id == custom.id })
    }

    @Test func setActive_persists() {
        let store1 = PromptStore(defaults: defaults)
        store1.setActive(id: PredefinedPromptIds.slack)
        let store2 = PromptStore(defaults: defaults)
        #expect(store2.selectedPromptId == PredefinedPromptIds.slack)
    }

    @Test func setActive_to_missing_id_falls_back_to_default_seed() {
        let store = PromptStore(defaults: defaults)
        store.setActive(id: UUID())
        #expect(store.selectedPromptId == PredefinedPromptIds.default)
    }
}
```

- [ ] **Step 2: Run tests — expect all to fail (compile error: PromptStore not defined)**

Run: `./scripts/test.sh --filter PromptStoreTests 2>&1 | tail -20`

- [ ] **Step 3: Implement `PromptStore`**

```swift
// Sources/WhisperDictate/Enhancement/PromptStore.swift
import Foundation
import SwiftUI

@MainActor
final class PromptStore: ObservableObject {
    @Published private(set) var prompts: [CustomPrompt] = []
    @Published private(set) var selectedPromptId: UUID?

    private let defaults: UserDefaults
    private let log = Log.category("PromptStore")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loadAndReseed()
        loadOrPickSelection()
    }

    var activePrompt: CustomPrompt? {
        guard let id = selectedPromptId else { return nil }
        return prompts.first(where: { $0.id == id })
    }

    func add(_ prompt: CustomPrompt) {
        prompts.append(prompt)
        save()
    }

    func update(_ prompt: CustomPrompt) {
        guard let idx = prompts.firstIndex(where: { $0.id == prompt.id }) else { return }
        var updated = prompt
        if updated.isPredefined { updated.isCustomized = true }
        prompts[idx] = updated
        save()
    }

    func delete(id: UUID) {
        prompts.removeAll { $0.id == id && !$0.isPredefined }
        if selectedPromptId == id { setActive(id: PredefinedPromptIds.default) }
        save()
    }

    func resetToDefault(id: UUID) {
        guard let seed = SeededPrompts.all.first(where: { $0.id == id }),
              let idx = prompts.firstIndex(where: { $0.id == id }) else { return }
        prompts[idx] = seed
        save()
    }

    func setActive(id: UUID) {
        if prompts.contains(where: { $0.id == id }) {
            selectedPromptId = id
        } else {
            selectedPromptId = PredefinedPromptIds.default
        }
        if let active = selectedPromptId {
            Defaults.setEnhancementSelectedPromptId(active)
            // Mirror to the injected defaults instance for tests.
            defaults.set(active.uuidString, forKey: Defaults.enhancementSelectedPromptIdKey)
        }
    }

    // MARK: - Persistence

    private func loadAndReseed() {
        var loaded: [CustomPrompt] = []
        if let data = defaults.data(forKey: Defaults.enhancementCustomPromptsKey),
           let decoded = try? JSONDecoder().decode([CustomPrompt].self, from: data) {
            loaded = decoded
        }

        // Reseed: for each predefined seed, ensure presence and refresh
        // title/systemText/icon if user hasn't customized.
        for seed in SeededPrompts.all {
            if let idx = loaded.firstIndex(where: { $0.id == seed.id }) {
                if !loaded[idx].isCustomized {
                    loaded[idx].title = seed.title
                    loaded[idx].systemText = seed.systemText
                    loaded[idx].icon = seed.icon
                    loaded[idx].isPredefined = true
                }
            } else {
                loaded.append(seed)
            }
        }
        prompts = loaded
        save()
    }

    private func loadOrPickSelection() {
        let stored = defaults.string(forKey: Defaults.enhancementSelectedPromptIdKey)
            .flatMap(UUID.init(uuidString:))
        if let id = stored, prompts.contains(where: { $0.id == id }) {
            selectedPromptId = id
        } else {
            selectedPromptId = PredefinedPromptIds.default
            defaults.set(PredefinedPromptIds.default.uuidString, forKey: Defaults.enhancementSelectedPromptIdKey)
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(prompts) else { return }
        defaults.set(data, forKey: Defaults.enhancementCustomPromptsKey)
    }
}
```

- [ ] **Step 4: Run tests — expect pass**

Run: `./scripts/test.sh --filter PromptStoreTests 2>&1 | tail -20`
Expected: 9 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/PromptStore.swift Tests/WhisperDictateTests/PromptStoreTests.swift
git commit -m "Add PromptStore with first-launch seeding and edit-aware re-seed"
```

---

### Task 7: URLProtocol stub helper for HTTP tests

**Files:**
- Create: `Tests/WhisperDictateTests/Helpers/URLProtocolStub.swift`

Reusable test helper. Lets us swap out network responses per test without hitting the network.

- [ ] **Step 1: Create the helper**

```swift
// Tests/WhisperDictateTests/Helpers/URLProtocolStub.swift
import Foundation

/// Intercepts URL requests and returns canned `(Data, HTTPURLResponse)` /
/// errors set by the test. Register via:
///     let cfg = URLSessionConfiguration.ephemeral
///     cfg.protocolClasses = [URLProtocolStub.self]
///     let session = URLSession(configuration: cfg)
final class URLProtocolStub: URLProtocol, @unchecked Sendable {
    struct Stub {
        let data: Data?
        let response: HTTPURLResponse?
        let error: Error?
    }

    nonisolated(unsafe) static var stubs: [(URLRequest) -> Stub?] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []

    static func reset() {
        stubs.removeAll()
        requests.removeAll()
    }

    static func stub(json: String, status: Int = 200, headers: [String: String] = [:]) {
        stubs.append { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: status,
                                       httpVersion: "HTTP/1.1", headerFields: headers)!
            return Stub(data: json.data(using: .utf8)!, response: resp, error: nil)
        }
    }

    static func stubError(_ error: Error) {
        stubs.append { _ in Stub(data: nil, response: nil, error: error) }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        let stub = Self.stubs.first?(request)
        if let stub = stub {
            Self.stubs.removeFirst()
            if let error = stub.error {
                client?.urlProtocol(self, didFailWithError: error)
            } else {
                if let resp = stub.response {
                    client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                }
                if let data = stub.data { client?.urlProtocol(self, didLoad: data) }
                client?.urlProtocolDidFinishLoading(self)
            }
        } else {
            let err = NSError(domain: "URLProtocolStub", code: -1,
                              userInfo: [NSLocalizedDescriptionKey: "No stub registered"])
            client?.urlProtocol(self, didFailWithError: err)
        }
    }

    override func stopLoading() {}
}

extension URLSession {
    static func stubbed() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [URLProtocolStub.self]
        return URLSession(configuration: cfg)
    }
}
```

- [ ] **Step 2: Build to verify**

Run: `swift build --build-tests 2>&1 | tail -10`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Tests/WhisperDictateTests/Helpers/URLProtocolStub.swift
git commit -m "Add URLProtocolStub helper for HTTP client tests"
```

---

### Task 8: `AnthropicClient` (TDD)

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/Providers/AnthropicClient.swift`
- Create: `Tests/WhisperDictateTests/AnthropicClientTests.swift`

The HTTP shape follows §9.1.

- [ ] **Step 1: Write failing tests**

```swift
// Tests/WhisperDictateTests/AnthropicClientTests.swift
import Testing
import Foundation
@testable import WhisperDictate

@Suite(.serialized) struct AnthropicClientTests {
    init() { URLProtocolStub.reset() }

    @Test func happy_path_returns_concatenated_text_blocks() async throws {
        URLProtocolStub.stub(json: """
        {"id":"msg_1","content":[
            {"type":"text","text":"Hello, "},
            {"type":"text","text":"world."}
        ]}
        """)
        let client = AnthropicClient(apiKey: "k", session: .stubbed())
        let out = try await client.enhance(systemMessage: "sys", userMessage: "u", model: "claude-haiku-4-5")
        #expect(out == "Hello, world.")
    }

    @Test func includes_required_headers_and_body() async throws {
        URLProtocolStub.stub(json: #"{"content":[{"type":"text","text":"ok"}]}"#)
        let client = AnthropicClient(apiKey: "secret-key", session: .stubbed())
        _ = try await client.enhance(systemMessage: "S", userMessage: "U", model: "claude-haiku-4-5")
        let req = try #require(URLProtocolStub.requests.last)
        #expect(req.value(forHTTPHeaderField: "x-api-key") == "secret-key")
        #expect(req.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        #expect(req.value(forHTTPHeaderField: "content-type") == "application/json")
        let body = try JSONSerialization.jsonObject(with: req.bodyStreamData()) as! [String: Any]
        #expect(body["model"] as? String == "claude-haiku-4-5")
        #expect(body["system"] as? String == "S")
        let messages = body["messages"] as! [[String: Any]]
        #expect(messages.first?["content"] as? String == "U")
    }

    @Test func status_401_maps_to_clientError() async throws {
        URLProtocolStub.stub(json: #"{"error":"unauthorized"}"#, status: 401)
        let client = AnthropicClient(apiKey: "k", session: .stubbed())
        await #expect(throws: EnhancementError.self) {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "m")
        }
        // Re-run to inspect the case payload (assertions inside the closure aren't exposed).
        do {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "m")
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .clientError(let code, _) = err {
                #expect(code == 401)
            } else {
                Issue.record("unexpected: \(err)")
            }
        } catch {
            Issue.record("unexpected: \(error)")
        }
    }

    @Test func status_429_maps_to_rateLimit() async {
        URLProtocolStub.stub(json: #"{"error":"rate"}"#, status: 429)
        let client = AnthropicClient(apiKey: "k", session: .stubbed())
        do {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "m")
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            #expect(err == .rateLimitExceeded)
        } catch { Issue.record("unexpected: \(error)") }
    }

    @Test func status_500_maps_to_serverError() async {
        URLProtocolStub.stub(json: #"{"error":"boom"}"#, status: 500)
        let client = AnthropicClient(apiKey: "k", session: .stubbed())
        do {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "m")
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .serverError(let code, _) = err { #expect(code == 500) }
            else { Issue.record("unexpected: \(err)") }
        } catch { Issue.record("unexpected: \(error)") }
    }

    @Test func empty_content_maps_to_invalidResponse() async {
        URLProtocolStub.stub(json: #"{"content":[]}"#)
        let client = AnthropicClient(apiKey: "k", session: .stubbed())
        do {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "m")
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .invalidResponse = err {} else { Issue.record("unexpected: \(err)") }
        } catch { Issue.record("unexpected: \(error)") }
    }

    @Test func verify_returns_valid_on_200() async {
        URLProtocolStub.stub(json: #"{"content":[{"type":"text","text":"ok"}]}"#)
        let client = AnthropicClient(apiKey: "k", session: .stubbed())
        let v = await client.verify()
        #expect(v.isValid)
    }

    @Test func verify_returns_invalid_on_401() async {
        URLProtocolStub.stub(json: #"{"error":"u"}"#, status: 401)
        let client = AnthropicClient(apiKey: "k", session: .stubbed())
        let v = await client.verify()
        #expect(!v.isValid)
    }
}

// Helper for reading a request's bodyStream (URLProtocol delivers via stream).
private extension URLRequest {
    func bodyStreamData() -> Data {
        guard let stream = httpBodyStream else { return httpBody ?? Data() }
        stream.open(); defer { stream.close() }
        var data = Data()
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        defer { buf.deallocate() }
        while stream.hasBytesAvailable {
            let n = stream.read(buf, maxLength: 4096)
            if n <= 0 { break }
            data.append(buf, count: n)
        }
        return data
    }
}
```

> **Note on `status_401` test:** the test runs the request twice — once via `#expect(throws:)` to assert the error type, then again in a manual do/catch to inspect the associated value (`code == 401`). swift-testing's `#expect(throws:)` only confirms type, not payload. The manual do/catch + `Issue.record` pattern is how we check the case's associated values. The same pattern applies in OpenAI/Ollama tests below.

- [ ] **Step 2: Run tests — expect failures**

Run: `./scripts/test.sh --filter AnthropicClientTests 2>&1 | tail -10`

- [ ] **Step 3: Implement `AnthropicClient`**

```swift
// Sources/WhisperDictate/Enhancement/Providers/AnthropicClient.swift
import Foundation

struct AnthropicClient: EnhancementProvider {
    let apiKey: String
    let session: URLSession
    let timeoutSeconds: Int

    init(apiKey: String, session: URLSession = .shared, timeoutSeconds: Int = 15) {
        self.apiKey = apiKey
        self.session = session
        self.timeoutSeconds = timeoutSeconds
    }

    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String {
        guard !apiKey.isEmpty else {
            throw EnhancementError.notConfigured("Anthropic API key missing")
        }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.timeoutInterval = TimeInterval(timeoutSeconds)

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "system": systemMessage,
            "messages": [
                ["role": "user", "content": userMessage]
            ]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await ProviderHTTP.send(req, session: session)
        try ProviderHTTP.mapStatus(response, data: data)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]] else {
            throw EnhancementError.invalidResponse("malformed JSON")
        }
        let text = content
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        guard !text.isEmpty else {
            throw EnhancementError.invalidResponse("no text blocks in response")
        }
        return text
    }

    func verify() async -> (isValid: Bool, message: String?) {
        do {
            _ = try await enhance(systemMessage: "ping", userMessage: "ping",
                                  model: EnhancementProviderKind.anthropic.defaultModel)
            return (true, nil)
        } catch {
            return (false, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }
}

/// Shared HTTP helpers used by AnthropicClient, OpenAIChatClient, OllamaClient.
enum ProviderHTTP {
    static func send(_ req: URLRequest, session: URLSession) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: req)
        } catch let urlError as URLError {
            switch urlError.code {
            case .cancelled:        throw EnhancementError.cancelled
            case .timedOut:         throw EnhancementError.timeout
            case .notConnectedToInternet, .networkConnectionLost,
                 .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                throw EnhancementError.networkError(urlError.localizedDescription)
            default:
                throw EnhancementError.networkError(urlError.localizedDescription)
            }
        }
    }

    static func mapStatus(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw EnhancementError.invalidResponse("non-HTTP response")
        }
        let body = String(data: data, encoding: .utf8) ?? ""
        switch http.statusCode {
        case 200..<300: return
        case 429:       throw EnhancementError.rateLimitExceeded
        case 400..<500: throw EnhancementError.clientError(http.statusCode, body)
        case 500..<600: throw EnhancementError.serverError(http.statusCode, body)
        default:        throw EnhancementError.invalidResponse("unexpected status \(http.statusCode)")
        }
    }
}
```

- [ ] **Step 4: Run tests — expect pass**

Run: `./scripts/test.sh --filter AnthropicClientTests 2>&1 | tail -20`
Expected: 8 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/Providers/AnthropicClient.swift Tests/WhisperDictateTests/AnthropicClientTests.swift
git commit -m "Add AnthropicClient with /v1/messages wire and error mapping"
```

---

### Task 9: `OpenAIChatClient` (TDD)

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/Providers/OpenAIChatClient.swift`
- Create: `Tests/WhisperDictateTests/OpenAIChatClientTests.swift`

Serves both OpenAI and OpenRouter (different `baseURL` and one extra header set). gpt-5* family forces `temperature: 1.0`.

- [ ] **Step 1: Write failing tests**

```swift
// Tests/WhisperDictateTests/OpenAIChatClientTests.swift
import Testing
import Foundation
@testable import WhisperDictate

@Suite(.serialized) struct OpenAIChatClientTests {
    init() { URLProtocolStub.reset() }

    private func okJSON(_ text: String) -> String {
        #"{"choices":[{"message":{"role":"assistant","content":"\#(text)"}}]}"#
    }

    @Test func happy_path_returns_assistant_content() async throws {
        URLProtocolStub.stub(json: okJSON("Hello."))
        let client = OpenAIChatClient.openAI(apiKey: "k", session: .stubbed())
        let out = try await client.enhance(systemMessage: "s", userMessage: "u", model: "gpt-4.1-mini")
        #expect(out == "Hello.")
    }

    @Test func uses_temperature_03_for_non_gpt5() async throws {
        URLProtocolStub.stub(json: okJSON("ok"))
        let client = OpenAIChatClient.openAI(apiKey: "k", session: .stubbed())
        _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "gpt-4.1")
        let req = try #require(URLProtocolStub.requests.last)
        let body = try JSONSerialization.jsonObject(with: req.bodyStreamData()) as! [String: Any]
        #expect(body["temperature"] as? Double == 0.3)
    }

    @Test func uses_temperature_1_for_gpt5_family() async throws {
        URLProtocolStub.stub(json: okJSON("ok"))
        let client = OpenAIChatClient.openAI(apiKey: "k", session: .stubbed())
        _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "gpt-5-mini")
        let req = try #require(URLProtocolStub.requests.last)
        let body = try JSONSerialization.jsonObject(with: req.bodyStreamData()) as! [String: Any]
        #expect(body["temperature"] as? Double == 1.0)
    }

    @Test func openai_uses_bearer_auth_no_referer() async throws {
        URLProtocolStub.stub(json: okJSON("ok"))
        let client = OpenAIChatClient.openAI(apiKey: "secret", session: .stubbed())
        _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "gpt-4.1")
        let req = try #require(URLProtocolStub.requests.last)
        #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(req.value(forHTTPHeaderField: "HTTP-Referer") == nil)
        #expect(req.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
    }

    @Test func openrouter_sets_attribution_headers() async throws {
        URLProtocolStub.stub(json: okJSON("ok"))
        let client = OpenAIChatClient.openRouter(apiKey: "k", session: .stubbed())
        _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "openai/gpt-oss-120b")
        let req = try #require(URLProtocolStub.requests.last)
        #expect(req.value(forHTTPHeaderField: "HTTP-Referer") == "https://github.com/jacek-gajewski-ice/whisper-app")
        #expect(req.value(forHTTPHeaderField: "X-Title") == "WhisperDictate")
        #expect(req.url?.absoluteString == "https://openrouter.ai/api/v1/chat/completions")
    }

    @Test func status_429_maps_to_rateLimit() async {
        URLProtocolStub.stub(json: #"{"error":"rate"}"#, status: 429)
        let client = OpenAIChatClient.openAI(apiKey: "k", session: .stubbed())
        do {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "gpt-4.1")
            Issue.record("expected throw")
        } catch let err as EnhancementError { #expect(err == .rateLimitExceeded) }
        catch { Issue.record("unexpected: \(error)") }
    }

    @Test func empty_choices_maps_to_invalidResponse() async {
        URLProtocolStub.stub(json: #"{"choices":[]}"#)
        let client = OpenAIChatClient.openAI(apiKey: "k", session: .stubbed())
        do {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "gpt-4.1")
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .invalidResponse = err {} else { Issue.record("unexpected: \(err)") }
        } catch { Issue.record("unexpected: \(error)") }
    }
}

private extension URLRequest {
    func bodyStreamData() -> Data {
        guard let stream = httpBodyStream else { return httpBody ?? Data() }
        stream.open(); defer { stream.close() }
        var data = Data()
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        defer { buf.deallocate() }
        while stream.hasBytesAvailable {
            let n = stream.read(buf, maxLength: 4096)
            if n <= 0 { break }
            data.append(buf, count: n)
        }
        return data
    }
}
```

- [ ] **Step 2: Run tests — expect failures**

Run: `./scripts/test.sh --filter OpenAIChatClientTests 2>&1 | tail -10`

- [ ] **Step 3: Implement `OpenAIChatClient`**

```swift
// Sources/WhisperDictate/Enhancement/Providers/OpenAIChatClient.swift
import Foundation

struct OpenAIChatClient: EnhancementProvider {
    let apiKey: String
    let baseURL: URL
    let extraHeaders: [String: String]
    let session: URLSession
    let timeoutSeconds: Int

    static func openAI(apiKey: String, session: URLSession = .shared, timeoutSeconds: Int = 15) -> OpenAIChatClient {
        OpenAIChatClient(
            apiKey: apiKey,
            baseURL: URL(string: "https://api.openai.com/v1")!,
            extraHeaders: [:],
            session: session,
            timeoutSeconds: timeoutSeconds
        )
    }

    static func openRouter(apiKey: String, session: URLSession = .shared, timeoutSeconds: Int = 15) -> OpenAIChatClient {
        OpenAIChatClient(
            apiKey: apiKey,
            baseURL: URL(string: "https://openrouter.ai/api/v1")!,
            extraHeaders: [
                "HTTP-Referer": "https://github.com/jacek-gajewski-ice/whisper-app",
                "X-Title":      "WhisperDictate",
            ],
            session: session,
            timeoutSeconds: timeoutSeconds
        )
    }

    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String {
        guard !apiKey.isEmpty else {
            throw EnhancementError.notConfigured("API key missing")
        }
        var req = URLRequest(url: baseURL.appendingPathComponent("chat/completions"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        req.timeoutInterval = TimeInterval(timeoutSeconds)

        let temperature: Double = model.lowercased().hasPrefix("gpt-5") ? 1.0 : 0.3
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemMessage],
                ["role": "user",   "content": userMessage],
            ],
            "temperature": temperature
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await ProviderHTTP.send(req, session: session)
        try ProviderHTTP.mapStatus(response, data: data)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String,
              !content.isEmpty else {
            throw EnhancementError.invalidResponse("missing choices[0].message.content")
        }
        return content
    }

    func verify() async -> (isValid: Bool, message: String?) {
        do {
            _ = try await enhance(
                systemMessage: "ping", userMessage: "ping",
                model: baseURL.host == "api.openai.com" ? "gpt-4.1-mini" : "openai/gpt-oss-120b"
            )
            return (true, nil)
        } catch {
            return (false, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }
}
```

- [ ] **Step 4: Run tests — expect pass**

Run: `./scripts/test.sh --filter OpenAIChatClientTests 2>&1 | tail -20`
Expected: 7 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/Providers/OpenAIChatClient.swift Tests/WhisperDictateTests/OpenAIChatClientTests.swift
git commit -m "Add OpenAIChatClient serving OpenAI and OpenRouter"
```

---

### Task 10: `OllamaClient` (TDD)

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/Providers/OllamaClient.swift`
- Create: `Tests/WhisperDictateTests/OllamaClientTests.swift`

`POST /api/chat` for enhance, `GET /api/tags` for model listing, `GET /api/version` for verify.

- [ ] **Step 1: Write failing tests**

```swift
// Tests/WhisperDictateTests/OllamaClientTests.swift
import Testing
import Foundation
@testable import WhisperDictate

@Suite(.serialized) struct OllamaClientTests {
    init() { URLProtocolStub.reset() }

    @Test func chat_happy_path() async throws {
        URLProtocolStub.stub(json: #"{"message":{"content":"Hi."}}"#)
        let client = OllamaClient(baseURL: URL(string: "http://localhost:11434")!, session: .stubbed())
        let out = try await client.enhance(systemMessage: "s", userMessage: "u", model: "llama3")
        #expect(out == "Hi.")
    }

    @Test func chat_sends_stream_false_and_temperature() async throws {
        URLProtocolStub.stub(json: #"{"message":{"content":"x"}}"#)
        let client = OllamaClient(baseURL: URL(string: "http://localhost:11434")!, session: .stubbed())
        _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "llama3")
        let req = try #require(URLProtocolStub.requests.last)
        let body = try JSONSerialization.jsonObject(with: req.bodyStreamData()) as! [String: Any]
        #expect(body["stream"] as? Bool == false)
        #expect(body["model"] as? String == "llama3")
        let opts = body["options"] as? [String: Any]
        #expect(opts?["temperature"] as? Double == 0.3)
    }

    @Test func listModels_parses_tags() async throws {
        URLProtocolStub.stub(json: #"""
        {"models":[{"name":"llama3:latest"},{"name":"mistral:7b"}]}
        """#)
        let client = OllamaClient(baseURL: URL(string: "http://localhost:11434")!, session: .stubbed())
        let names = try await client.listModels()
        #expect(names == ["llama3:latest", "mistral:7b"])
    }

    @Test func verify_returns_valid_on_200_version() async {
        URLProtocolStub.stub(json: #"{"version":"0.1.0"}"#)
        let client = OllamaClient(baseURL: URL(string: "http://localhost:11434")!, session: .stubbed())
        let v = await client.verify()
        #expect(v.isValid)
    }

    @Test func verify_returns_invalid_when_unreachable() async {
        URLProtocolStub.stubError(URLError(.cannotConnectToHost))
        let client = OllamaClient(baseURL: URL(string: "http://localhost:11434")!, session: .stubbed())
        let v = await client.verify()
        #expect(!v.isValid)
    }
}

private extension URLRequest {
    func bodyStreamData() -> Data {
        guard let stream = httpBodyStream else { return httpBody ?? Data() }
        stream.open(); defer { stream.close() }
        var data = Data()
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        defer { buf.deallocate() }
        while stream.hasBytesAvailable {
            let n = stream.read(buf, maxLength: 4096)
            if n <= 0 { break }
            data.append(buf, count: n)
        }
        return data
    }
}
```

- [ ] **Step 2: Run tests — expect failures**

Run: `./scripts/test.sh --filter OllamaClientTests 2>&1 | tail -10`

- [ ] **Step 3: Implement `OllamaClient`**

```swift
// Sources/WhisperDictate/Enhancement/Providers/OllamaClient.swift
import Foundation

struct OllamaClient: EnhancementProvider {
    let baseURL: URL
    let session: URLSession
    let timeoutSeconds: Int

    init(baseURL: URL, session: URLSession = .shared, timeoutSeconds: Int = 60) {
        self.baseURL = baseURL
        self.session = session
        self.timeoutSeconds = timeoutSeconds
    }

    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String {
        guard !model.isEmpty else { throw EnhancementError.notConfigured("Ollama model not selected") }
        var req = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.timeoutInterval = TimeInterval(timeoutSeconds)
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemMessage],
                ["role": "user",   "content": userMessage],
            ],
            "stream": false,
            "options": ["temperature": 0.3]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await ProviderHTTP.send(req, session: session)
        try ProviderHTTP.mapStatus(response, data: data)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let content = message["content"] as? String,
              !content.isEmpty else {
            throw EnhancementError.invalidResponse("missing message.content")
        }
        return content
    }

    func listModels() async throws -> [String] {
        var req = URLRequest(url: baseURL.appendingPathComponent("api/tags"))
        req.httpMethod = "GET"
        req.timeoutInterval = TimeInterval(timeoutSeconds)
        let (data, response) = try await ProviderHTTP.send(req, session: session)
        try ProviderHTTP.mapStatus(response, data: data)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            throw EnhancementError.invalidResponse("malformed /api/tags response")
        }
        return models.compactMap { $0["name"] as? String }
    }

    func verify() async -> (isValid: Bool, message: String?) {
        var req = URLRequest(url: baseURL.appendingPathComponent("api/version"))
        req.httpMethod = "GET"
        req.timeoutInterval = TimeInterval(timeoutSeconds)
        do {
            let (_, response) = try await ProviderHTTP.send(req, session: session)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return (false, "Ollama not running")
            }
            return (true, nil)
        } catch {
            return (false, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }
}
```

- [ ] **Step 4: Run tests — expect pass**

Run: `./scripts/test.sh --filter OllamaClientTests 2>&1 | tail -20`
Expected: 5 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/Providers/OllamaClient.swift Tests/WhisperDictateTests/OllamaClientTests.swift
git commit -m "Add OllamaClient with chat, model listing, and verify"
```

---

### Task 11: `ClaudeCodeCLIClient` (TDD)

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/Providers/ClaudeCodeCLIClient.swift`
- Create: `Tests/WhisperDictateTests/ClaudeCodeCLIClientTests.swift`

`/bin/cat` is the test stand-in for `claude` — it reads stdin and writes it to stdout. We'll inject the args template via the constructor so the test can substitute.

- [ ] **Step 1: Write failing tests**

```swift
// Tests/WhisperDictateTests/ClaudeCodeCLIClientTests.swift
import Testing
@testable import WhisperDictate

@Suite struct ClaudeCodeCLIClientTests {
    /// `/bin/echo "{{user}}"` echoes the user message verbatim. Tests we
    /// substitute placeholders into argv slots rather than concatenating.
    @Test func echo_substitutes_user_placeholder() async throws {
        let client = ClaudeCodeCLIClient(args: ["/bin/echo", "{{user}}"])
        let out = try await client.enhance(systemMessage: "S", userMessage: "Hello, world.", model: "")
        #expect(out == "Hello, world.")
    }

    @Test func substitutes_system_placeholder() async throws {
        let client = ClaudeCodeCLIClient(args: ["/bin/echo", "{{system}}"])
        let out = try await client.enhance(systemMessage: "SYS", userMessage: "u", model: "")
        #expect(out == "SYS")
    }

    @Test func non_zero_exit_maps_to_provider_error() async {
        let client = ClaudeCodeCLIClient(args: ["/usr/bin/false"])
        do {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "")
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .providerError = err {} else { Issue.record("unexpected: \(err)") }
        } catch { Issue.record("unexpected: \(error)") }
    }

    @Test func missing_binary_maps_to_notConfigured() async {
        let client = ClaudeCodeCLIClient(args: ["/nonexistent/binary-xyz"])
        do {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "")
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .notConfigured = err {} else { Issue.record("unexpected: \(err)") }
        } catch { Issue.record("unexpected: \(error)") }
    }

    @Test func empty_args_maps_to_notConfigured() async {
        let client = ClaudeCodeCLIClient(args: [])
        do {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "")
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .notConfigured = err {} else { Issue.record("unexpected: \(err)") }
        } catch { Issue.record("unexpected: \(error)") }
    }
}
```

- [ ] **Step 2: Run tests — expect failures**

Run: `./scripts/test.sh --filter ClaudeCodeCLIClientTests 2>&1 | tail -10`

- [ ] **Step 3: Implement `ClaudeCodeCLIClient`**

```swift
// Sources/WhisperDictate/Enhancement/Providers/ClaudeCodeCLIClient.swift
import Foundation

/// Subprocess-based provider. Args template is `[String]` with `{{user}}` /
/// `{{system}}` placeholders that get substituted into argv slots **without**
/// shell parsing — `Process` dispatches argv directly so we sidestep all
/// quoting/injection concerns.
struct ClaudeCodeCLIClient: EnhancementProvider {
    let args: [String]
    let timeoutSeconds: Int

    init(args: [String], timeoutSeconds: Int = 60) {
        self.args = args
        self.timeoutSeconds = timeoutSeconds
    }

    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String {
        guard let first = args.first, !first.isEmpty else {
            throw EnhancementError.notConfigured("CLI command not configured")
        }
        let resolved = try resolveBinary(first)
        let substituted = args.dropFirst().map { arg -> String in
            arg.replacingOccurrences(of: "{{user}}", with: userMessage)
               .replacingOccurrences(of: "{{system}}", with: systemMessage)
        }

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: resolved)
            proc.arguments = Array(substituted)

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            proc.terminationHandler = { p in
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let stdout = String(data: outData, encoding: .utf8) ?? ""
                let stderr = String(data: errData, encoding: .utf8) ?? ""
                if p.terminationStatus == 0 {
                    cont.resume(returning: stdout.trimmingCharacters(in: .newlines))
                } else {
                    let msg = stderr.isEmpty ? "exit code \(p.terminationStatus)" : stderr
                    cont.resume(throwing: EnhancementError.providerError(msg))
                }
            }

            do {
                try proc.run()
            } catch {
                cont.resume(throwing: EnhancementError.notConfigured(
                    "Failed to spawn \(resolved): \(error.localizedDescription)"))
            }
        }
    }

    func verify() async -> (isValid: Bool, message: String?) {
        guard let first = args.first, !first.isEmpty else { return (false, "Command not configured") }
        do {
            let resolved = try resolveBinary(first)
            return (true, "Found at \(resolved)")
        } catch {
            return (false, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    /// Absolute paths are used directly. Bare names go through PATH lookup
    /// using `/usr/bin/which`. Tilde expansion is applied first.
    private func resolveBinary(_ name: String) throws -> String {
        let expanded = (name as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            guard FileManager.default.isExecutableFile(atPath: expanded) else {
                throw EnhancementError.notConfigured("Binary not found at \(expanded)")
            }
            return expanded
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        proc.arguments = [expanded]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do { try proc.run() } catch {
            throw EnhancementError.notConfigured("Could not run /usr/bin/which: \(error.localizedDescription)")
        }
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw EnhancementError.notConfigured("\(expanded) not found in PATH")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let path = (String(data: data, encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, FileManager.default.isExecutableFile(atPath: path) else {
            throw EnhancementError.notConfigured("\(expanded) resolved to empty path")
        }
        return path
    }
}
```

- [ ] **Step 4: Run tests — expect pass**

Run: `./scripts/test.sh --filter ClaudeCodeCLIClientTests 2>&1 | tail -20`
Expected: 5 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/Providers/ClaudeCodeCLIClient.swift Tests/WhisperDictateTests/ClaudeCodeCLIClientTests.swift
git commit -m "Add ClaudeCodeCLIClient subprocess provider"
```

---

### Task 12: `SelectedTextService`

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/SelectedTextService.swift`

Pure AX helper: returns the focused element's selected text, or nil if none / not trusted. No tests — trying to test AX without a focused window is brittle; manual smoke test #6 (§5 of this plan) covers it.

- [ ] **Step 1: Create the file**

```swift
// Sources/WhisperDictate/Enhancement/SelectedTextService.swift
import Foundation
import ApplicationServices

/// Reads the selected text from the system focused element via the AX API.
/// Returns nil when AX isn't trusted, when there's no focused element, or
/// when the focused element has no selected text. We never auto-prompt here;
/// `Paster.pasteText` already triggers the AX prompt on first use.
enum SelectedTextService {
    static func currentSelectedText() -> String? {
        guard AXIsProcessTrusted() else { return nil }

        let system = AXUIElementCreateSystemWide()
        var focused: AnyObject?
        let focusErr = AXUIElementCopyAttributeValue(
            system, kAXFocusedUIElementAttribute as CFString, &focused)
        guard focusErr == .success, let element = focused else { return nil }

        var selected: AnyObject?
        let textErr = AXUIElementCopyAttributeValue(
            element as! AXUIElement, kAXSelectedTextAttribute as CFString, &selected)
        guard textErr == .success, let str = selected as? String, !str.isEmpty else {
            return nil
        }
        return str
    }
}
```

- [ ] **Step 2: Build**

Run: `swift build 2>&1 | tail -10`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/SelectedTextService.swift
git commit -m "Add SelectedTextService AX helper"
```

---

### Task 13: `EnhancementService.buildSystemMessage` (TDD)

**Files:**
- Create: `Sources/WhisperDictate/Enhancement/EnhancementService.swift` (partial — only the message-building logic)
- Create: `Tests/WhisperDictateTests/EnhancementMessageTests.swift`

We split the orchestrator across two tasks: this one TDDs the pure message-building. The next task adds the dispatch/retry/cancel logic.

- [ ] **Step 1: Write failing tests**

```swift
// Tests/WhisperDictateTests/EnhancementMessageTests.swift
import Testing
@testable import WhisperDictate

@Suite struct EnhancementMessageTests {
    let prompt = CustomPrompt(title: "T", systemText: "Be concise.", icon: "x")

    @Test func user_message_wraps_transcript_in_TRANSCRIPT_tag_with_leading_newline() {
        let user = EnhancementService.buildUserMessage(rawText: "Hello world.")
        #expect(user == "\n<TRANSCRIPT>\nHello world.\n</TRANSCRIPT>")
    }

    @Test func system_message_with_no_context_is_just_prompt_text() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: [])
        #expect(sys == "Be concise.")
    }

    @Test func appends_clipboard_block_when_present() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: "copied text", dictionaryRules: [])
        #expect(sys.contains("Be concise."))
        #expect(sys.contains("<CLIPBOARD_CONTEXT>"))
        #expect(sys.contains("copied text"))
        #expect(sys.contains("</CLIPBOARD_CONTEXT>"))
    }

    @Test func omits_clipboard_block_when_empty_string() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: "", dictionaryRules: [])
        #expect(!sys.contains("<CLIPBOARD_CONTEXT>"))
    }

    @Test func appends_selected_text_block_when_present() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: "highlight", clipboardText: nil, dictionaryRules: [])
        #expect(sys.contains("<CURRENTLY_SELECTED_TEXT>"))
        #expect(sys.contains("highlight"))
        #expect(sys.contains("</CURRENTLY_SELECTED_TEXT>"))
    }

    @Test func appends_vocabulary_block_when_rules_present() {
        let rules = [
            MockDictRule(trigger: "claude code", replacement: "Claude Code"),
            MockDictRule(trigger: "i c e", replacement: "ICE"),
        ]
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: rules)
        #expect(sys.contains("<CUSTOM_VOCABULARY>"))
        #expect(sys.contains("claude code -> Claude Code"))
        #expect(sys.contains("i c e -> ICE"))
        #expect(sys.contains("</CUSTOM_VOCABULARY>"))
    }

    @Test func truncates_vocabulary_at_100_rules() {
        let rules = (0..<150).map { MockDictRule(trigger: "t\($0)", replacement: "r\($0)") }
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: rules)
        #expect(sys.contains("t99 -> r99"))
        #expect(!sys.contains("t100 -> r100"))
        #expect(sys.contains("(truncated)"))
    }

    @Test func orders_blocks_selected_then_clipboard_then_vocab() throws {
        let rules = [MockDictRule(trigger: "a", replacement: "A")]
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: "S", clipboardText: "C", dictionaryRules: rules)
        let selIdx = try #require(sys.range(of: "<CURRENTLY_SELECTED_TEXT>")).lowerBound
        let clipIdx = try #require(sys.range(of: "<CLIPBOARD_CONTEXT>")).lowerBound
        let vocabIdx = try #require(sys.range(of: "<CUSTOM_VOCABULARY>")).lowerBound
        #expect(selIdx < clipIdx)
        #expect(clipIdx < vocabIdx)
    }
}
```

- [ ] **Step 2: Run tests — expect failures**

Run: `./scripts/test.sh --filter EnhancementMessageTests 2>&1 | tail -10`

- [ ] **Step 3: Implement message-building (file scaffold; dispatch comes in Task 14)**

```swift
// Sources/WhisperDictate/Enhancement/EnhancementService.swift
import Foundation
import AppKit

/// Orchestrator for enhancement: builds the system+user messages, dispatches
/// to a concrete `EnhancementProvider`, and applies `OutputFilter` to the
/// result. Stateless from the caller's perspective; per-process state for
/// rate-limiting lives inside.
@MainActor
final class EnhancementService: ObservableObject {

    // Dispatch state added in Task 14.
    private var lastRequestAt: Date?
    private let log = Log.category("Enhancement")

    /// Last system+user pair sent, exposed for the Enhancement panel's
    /// "debug" disclosure (see §11.1).
    @Published private(set) var lastSystemMessageSent: String = ""
    @Published private(set) var lastUserMessageSent: String = ""

    static func buildUserMessage(rawText: String) -> String {
        "\n<TRANSCRIPT>\n\(rawText)\n</TRANSCRIPT>"
    }

    static func buildSystemMessage(
        prompt: CustomPrompt,
        selectedText: String?,
        clipboardText: String?,
        dictionaryRules: [MockDictRule]
    ) -> String {
        var parts: [String] = [prompt.systemText]

        if let s = selectedText, !s.isEmpty {
            parts.append("\n<CURRENTLY_SELECTED_TEXT>\n\(s)\n</CURRENTLY_SELECTED_TEXT>")
        }
        if let c = clipboardText, !c.isEmpty {
            parts.append("\n<CLIPBOARD_CONTEXT>\n\(c)\n</CLIPBOARD_CONTEXT>")
        }
        if !dictionaryRules.isEmpty {
            parts.append(buildVocabularyBlock(dictionaryRules))
        }
        return parts.joined()
    }

    private static func buildVocabularyBlock(_ rules: [MockDictRule]) -> String {
        let limit = 100
        let kept = rules.prefix(limit)
        let truncated = rules.count > limit
        var lines = ["\n<CUSTOM_VOCABULARY>"]
        for rule in kept {
            lines.append("\(rule.trigger) -> \(rule.replacement)")
        }
        if truncated { lines.append("... (truncated)") }
        lines.append("</CUSTOM_VOCABULARY>")
        return lines.joined(separator: "\n")
    }
}
```

- [ ] **Step 4: Run tests — expect pass**

Run: `./scripts/test.sh --filter EnhancementMessageTests 2>&1 | tail -20`
Expected: 8 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/EnhancementService.swift Tests/WhisperDictateTests/EnhancementMessageTests.swift
git commit -m "Add EnhancementService.buildSystemMessage with context blocks"
```

---

### Task 14: `EnhancementService.enhance` orchestrator (TDD)

**Files:**
- Modify: `Sources/WhisperDictate/Enhancement/EnhancementService.swift`
- Create: `Tests/WhisperDictateTests/EnhancementServiceTests.swift`

Adds the dispatch flow, retry-with-backoff, rate-limit gate, cancellation, and `OutputFilter` application. Provider is injected so we can drive deterministic tests with a mock.

- [ ] **Step 1: Write failing tests**

```swift
// Tests/WhisperDictateTests/EnhancementServiceTests.swift
import Testing
@testable import WhisperDictate

@MainActor
@Suite struct EnhancementServiceTests {

    /// Test double — driven by an array of preset outcomes returned in order.
    final class MockProvider: EnhancementProvider, @unchecked Sendable {
        enum Outcome { case success(String), failure(EnhancementError) }
        var outcomes: [Outcome] = []
        var calls: [(system: String, user: String, model: String)] = []

        func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String {
            calls.append((systemMessage, userMessage, model))
            guard !outcomes.isEmpty else { throw EnhancementError.providerError("no outcome") }
            switch outcomes.removeFirst() {
            case .success(let s): return s
            case .failure(let e): throw e
            }
        }
        func verify() async -> (isValid: Bool, message: String?) { (true, nil) }
    }

    @Test func happy_path_runs_output_filter() async throws {
        let mock = MockProvider()
        mock.outcomes = [.success("<thinking>x</thinking>Hello.")]
        let service = EnhancementService(retryInitialDelay: 0.001)
        let result = try await service.enhance(
            rawText: "raw", prompt: CustomPrompt(title: "t", systemText: "s", icon: "x"),
            provider: mock, kind: .anthropic, model: "m",
            selectedText: nil, clipboardText: nil, dictionaryRules: []
        )
        #expect(result.enhancedText == "Hello.")
        #expect(result.modelName == "m")
        #expect(result.provider == .anthropic)
        #expect(result.promptName == "t")
    }

    @Test func records_last_system_and_user_messages() async throws {
        let mock = MockProvider()
        mock.outcomes = [.success("Hi.")]
        let service = EnhancementService(retryInitialDelay: 0.001)
        _ = try await service.enhance(
            rawText: "raw", prompt: CustomPrompt(title: "t", systemText: "Be concise.", icon: "x"),
            provider: mock, kind: .anthropic, model: "m",
            selectedText: nil, clipboardText: nil, dictionaryRules: []
        )
        #expect(service.lastSystemMessageSent.contains("Be concise."))
        #expect(service.lastUserMessageSent.contains("<TRANSCRIPT>"))
        #expect(service.lastUserMessageSent.contains("raw"))
    }

    @Test func retries_on_serverError_and_succeeds() async throws {
        let mock = MockProvider()
        mock.outcomes = [
            .failure(.serverError(503, "down")),
            .failure(.serverError(503, "down")),
            .success("Hi.")
        ]
        let service = EnhancementService(retryInitialDelay: 0.001)
        let result = try await service.enhance(
            rawText: "raw", prompt: CustomPrompt(title: "t", systemText: "s", icon: "x"),
            provider: mock, kind: .anthropic, model: "m",
            selectedText: nil, clipboardText: nil, dictionaryRules: []
        )
        #expect(result.enhancedText == "Hi.")
        #expect(mock.calls.count == 3)
    }

    @Test func retries_on_rateLimitExceeded() async throws {
        let mock = MockProvider()
        mock.outcomes = [.failure(.rateLimitExceeded), .success("Hi.")]
        let service = EnhancementService(retryInitialDelay: 0.001)
        let result = try await service.enhance(
            rawText: "raw", prompt: CustomPrompt(title: "t", systemText: "s", icon: "x"),
            provider: mock, kind: .anthropic, model: "m",
            selectedText: nil, clipboardText: nil, dictionaryRules: []
        )
        #expect(result.enhancedText == "Hi.")
    }

    @Test func does_not_retry_clientError_4xx() async {
        let mock = MockProvider()
        mock.outcomes = [.failure(.clientError(400, "bad"))]
        let service = EnhancementService(retryInitialDelay: 0.001)
        do {
            _ = try await service.enhance(
                rawText: "raw", prompt: CustomPrompt(title: "t", systemText: "s", icon: "x"),
                provider: mock, kind: .anthropic, model: "m",
                selectedText: nil, clipboardText: nil, dictionaryRules: []
            )
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .clientError = err {} else { Issue.record("unexpected: \(err)") }
            #expect(mock.calls.count == 1)
        } catch { Issue.record("unexpected: \(error)") }
    }

    @Test func does_not_retry_notConfigured() async {
        let mock = MockProvider()
        mock.outcomes = [.failure(.notConfigured("missing key"))]
        let service = EnhancementService(retryInitialDelay: 0.001)
        do {
            _ = try await service.enhance(
                rawText: "raw", prompt: CustomPrompt(title: "t", systemText: "s", icon: "x"),
                provider: mock, kind: .anthropic, model: "m",
                selectedText: nil, clipboardText: nil, dictionaryRules: []
            )
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .notConfigured = err {} else { Issue.record("unexpected: \(err)") }
            #expect(mock.calls.count == 1)
        } catch { Issue.record("unexpected: \(error)") }
    }

    @Test func gives_up_after_max_attempts() async {
        let mock = MockProvider()
        mock.outcomes = [
            .failure(.serverError(503, "")),
            .failure(.serverError(503, "")),
            .failure(.serverError(503, "")),
        ]
        let service = EnhancementService(retryInitialDelay: 0.001)
        do {
            _ = try await service.enhance(
                rawText: "raw", prompt: CustomPrompt(title: "t", systemText: "s", icon: "x"),
                provider: mock, kind: .anthropic, model: "m",
                selectedText: nil, clipboardText: nil, dictionaryRules: []
            )
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .serverError = err {} else { Issue.record("unexpected: \(err)") }
            #expect(mock.calls.count == 3)
        } catch { Issue.record("unexpected: \(error)") }
    }
}
```

- [ ] **Step 2: Run tests — expect failures (compile error)**

Run: `./scripts/test.sh --filter EnhancementServiceTests 2>&1 | tail -10`

- [ ] **Step 3: Implement the orchestrator**

Replace `EnhancementService.swift` with the extended version:

```swift
// Sources/WhisperDictate/Enhancement/EnhancementService.swift
import Foundation
import AppKit

@MainActor
final class EnhancementService: ObservableObject {

    private var lastRequestAt: Date?
    private let log = Log.category("Enhancement")
    private let maxAttempts: Int
    private let retryInitialDelay: TimeInterval
    private let rateLimitInterval: TimeInterval

    @Published private(set) var lastSystemMessageSent: String = ""
    @Published private(set) var lastUserMessageSent: String = ""

    init(
        maxAttempts: Int = 3,
        retryInitialDelay: TimeInterval = 1.0,
        rateLimitInterval: TimeInterval = 1.0
    ) {
        self.maxAttempts = maxAttempts
        self.retryInitialDelay = retryInitialDelay
        self.rateLimitInterval = rateLimitInterval
    }

    /// Build the user message — VoiceInk-style `<TRANSCRIPT>` wrapping.
    static func buildUserMessage(rawText: String) -> String {
        "\n<TRANSCRIPT>\n\(rawText)\n</TRANSCRIPT>"
    }

    /// Concatenate the prompt's system text with optional context blocks.
    static func buildSystemMessage(
        prompt: CustomPrompt,
        selectedText: String?,
        clipboardText: String?,
        dictionaryRules: [MockDictRule]
    ) -> String {
        var parts: [String] = [prompt.systemText]

        if let s = selectedText, !s.isEmpty {
            parts.append("\n<CURRENTLY_SELECTED_TEXT>\n\(s)\n</CURRENTLY_SELECTED_TEXT>")
        }
        if let c = clipboardText, !c.isEmpty {
            parts.append("\n<CLIPBOARD_CONTEXT>\n\(c)\n</CLIPBOARD_CONTEXT>")
        }
        if !dictionaryRules.isEmpty {
            parts.append(buildVocabularyBlock(dictionaryRules))
        }
        return parts.joined()
    }

    private static func buildVocabularyBlock(_ rules: [MockDictRule]) -> String {
        let limit = 100
        let kept = rules.prefix(limit)
        let truncated = rules.count > limit
        var lines = ["\n<CUSTOM_VOCABULARY>"]
        for rule in kept {
            lines.append("\(rule.trigger) -> \(rule.replacement)")
        }
        if truncated { lines.append("... (truncated)") }
        lines.append("</CUSTOM_VOCABULARY>")
        return lines.joined(separator: "\n")
    }

    /// Enhance `rawText` using the given prompt + provider. Retries on
    /// transient failures; runs `OutputFilter` on the result.
    /// Honors `Task.isCancelled` between attempts.
    func enhance(
        rawText: String,
        prompt: CustomPrompt,
        provider: EnhancementProvider,
        kind: EnhancementProviderKind,
        model: String,
        selectedText: String?,
        clipboardText: String?,
        dictionaryRules: [MockDictRule],
        retryOnTimeout: Bool = false
    ) async throws -> EnhancementResult {
        try await rateLimit()
        try Task.checkCancellation()

        let system = Self.buildSystemMessage(
            prompt: prompt,
            selectedText: selectedText,
            clipboardText: clipboardText,
            dictionaryRules: dictionaryRules
        )
        let user = Self.buildUserMessage(rawText: rawText)
        lastSystemMessageSent = system
        lastUserMessageSent = user

        let started = Date()
        var attempt = 0
        var delay = retryInitialDelay
        var lastError: Error = EnhancementError.providerError("no attempts ran")

        while attempt < maxAttempts {
            attempt += 1
            do {
                try Task.checkCancellation()
                let raw = try await provider.enhance(
                    systemMessage: system, userMessage: user, model: model)
                let filtered = OutputFilter.filter(raw)
                let elapsed = Date().timeIntervalSince(started)
                return EnhancementResult(
                    enhancedText: filtered,
                    provider: kind,
                    modelName: model,
                    promptName: prompt.title,
                    durationSec: elapsed
                )
            } catch let err as EnhancementError {
                lastError = err
                if !shouldRetry(err, retryOnTimeout: retryOnTimeout) || attempt >= maxAttempts {
                    throw err
                }
                log.info("enhancement attempt \(attempt) failed (\(err.localizedDescription, privacy: .public)); retrying in \(delay)s")
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                delay *= 2
            } catch is CancellationError {
                throw EnhancementError.cancelled
            } catch {
                throw EnhancementError.providerError(error.localizedDescription)
            }
        }
        throw lastError
    }

    private func shouldRetry(_ err: EnhancementError, retryOnTimeout: Bool) -> Bool {
        switch err {
        case .serverError, .rateLimitExceeded, .networkError: return true
        case .timeout: return retryOnTimeout
        default: return false
        }
    }

    /// Single shared 1-req/sec throttle across all providers and shortcuts.
    private func rateLimit() async throws {
        if let last = lastRequestAt {
            let waited = Date().timeIntervalSince(last)
            if waited < rateLimitInterval {
                let remaining = rateLimitInterval - waited
                try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            }
        }
        lastRequestAt = Date()
    }
}
```

- [ ] **Step 4: Run tests — expect pass**

Run: `./scripts/test.sh --filter EnhancementServiceTests 2>&1 | tail -30`
Expected: 7 tests pass.

- [ ] **Step 5: Run the full suite — confirm nothing regressed**

Run: `./scripts/test.sh 2>&1 | tail -10`
Expected: all tests pass (≈49 total at this point).

- [ ] **Step 6: Commit**

```bash
git add Sources/WhisperDictate/Enhancement/EnhancementService.swift Tests/WhisperDictateTests/EnhancementServiceTests.swift
git commit -m "Add EnhancementService.enhance with retry/backoff and rate-limit"
```

---

### Task 15: `HistoryRecord` additive fields + `displayText`

**Files:**
- Modify: `Sources/WhisperDictate/History/HistoryRecord.swift`

Five new optional fields per §6.7. Old records stay decodable (Codable with optional fields).

- [ ] **Step 1: Replace the file body**

```swift
// Sources/WhisperDictate/History/HistoryRecord.swift
import Foundation

/// A single completed transcription. Persisted to JSON-on-disk by `HistoryStore`.
/// Kept Codable + value-typed so the on-disk format is human-readable.
///
/// Enhancement fields are all optional and additive — older saved records
/// without them decode fine.
struct HistoryRecord: Identifiable, Hashable, Codable {
    let id: UUID
    let timestamp: Date
    let text: String                        // raw transcript (post-dictionary, pre-enhancement)
    let words: Int
    let durationSec: TimeInterval
    let modelName: String
    let language: String

    var enhancedText: String?
    var promptName: String?
    var provider: String?                   // displayName of EnhancementProviderKind
    var enhancementModel: String?
    var enhancementDurationSec: Double?

    init(
        id: UUID = UUID(),
        timestamp: Date,
        text: String,
        words: Int,
        durationSec: TimeInterval,
        modelName: String,
        language: String,
        enhancedText: String? = nil,
        promptName: String? = nil,
        provider: String? = nil,
        enhancementModel: String? = nil,
        enhancementDurationSec: Double? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.text = text
        self.words = words
        self.durationSec = durationSec
        self.modelName = modelName
        self.language = language
        self.enhancedText = enhancedText
        self.promptName = promptName
        self.provider = provider
        self.enhancementModel = enhancementModel
        self.enhancementDurationSec = enhancementDurationSec
    }
}

extension HistoryRecord {
    /// Prefers the enhanced output, falls back to raw. UI uses this.
    var displayText: String { enhancedText ?? text }

    var hhmm: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: timestamp)
    }

    var mmss: String {
        let total = max(0, Int(durationSec.rounded()))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}
```

- [ ] **Step 2: Build to verify**

Run: `swift build 2>&1 | tail -10`
Expected: success. (Existing call sites pass only the original args — Swift uses defaults for the new ones.)

- [ ] **Step 3: Commit**

```bash
git add Sources/WhisperDictate/History/HistoryRecord.swift
git commit -m "Add optional enhancement fields and displayText to HistoryRecord"
```

---

### Task 16: `HistoryStore.replaceLast`

**Files:**
- Modify: `Sources/WhisperDictate/History/HistoryStore.swift`

Re-enhance updates the most recent row in place rather than appending (§5.2).

- [ ] **Step 1: Add the method**

After the `delete(_:)` method in `HistoryStore`, insert:

```swift
    /// Replaces the most recent record (records are stored newest-first).
    /// Used by `DictationController.reEnhanceLast` so re-running enhancement
    /// on the same transcript doesn't add a duplicate row.
    func replaceLast(_ record: HistoryRecord) {
        guard !records.isEmpty else { return }
        records[0] = record
        save()
    }
```

- [ ] **Step 2: Build**

Run: `swift build 2>&1 | tail -10`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/WhisperDictate/History/HistoryStore.swift
git commit -m "Add HistoryStore.replaceLast for re-enhance flow"
```

---

### Task 17: `.reEnhance` shortcut

**Files:**
- Modify: `Sources/WhisperDictate/Input/ShortcutBinding.swift`
- Modify: `Sources/WhisperDictate/Input/ShortcutManager.swift`

5th shortcut. Default unbound — represented by an empty/zero binding that `displayKeys` renders as "—" naturally.

- [ ] **Step 1: Add `reEnhance` to `ShortcutKind` and the unbound default**

In `Sources/WhisperDictate/Input/ShortcutBinding.swift`:

After the `cancelDefault` static let, add:

```swift
    /// Default unbound — keyCode 0 with no modifiers means "no shortcut",
    /// rendered as "—" by `displayKeys`.
    static let reEnhanceDefault = ShortcutBinding(
        keyCode: 0,
        modifierFlags: 0,
        keyLabel: nil)
```

Update `enum ShortcutKind` to:

```swift
enum ShortcutKind: String, CaseIterable, Identifiable {
    case pushToTalk
    case toggle
    case repaste
    case cancel
    case reEnhance

    var id: String { rawValue }

    var defaultsKey: String {
        switch self {
        case .pushToTalk: return Defaults.pushToTalkBindingKey
        case .toggle:     return Defaults.toggleBindingKey
        case .repaste:    return Defaults.repasteBindingKey
        case .cancel:     return Defaults.cancelBindingKey
        case .reEnhance:  return Defaults.reEnhanceBindingKey
        }
    }

    var defaultBinding: ShortcutBinding {
        switch self {
        case .pushToTalk: return .pushToTalkDefault
        case .toggle:     return .toggleDefault
        case .repaste:    return .repasteDefault
        case .cancel:     return .cancelDefault
        case .reEnhance:  return .reEnhanceDefault
        }
    }

    var allowsBareModifier: Bool { self == .pushToTalk }

    var requiresModifier: Bool {
        switch self {
        case .pushToTalk, .cancel: return false
        case .toggle, .repaste, .reEnhance: return true
        }
    }
}
```

Update `ShortcutBindings` to add the new property + cases. Replace the body of the class with:

```swift
@MainActor
final class ShortcutBindings: ObservableObject {
    @Published private(set) var pushToTalk: ShortcutBinding
    @Published private(set) var toggle: ShortcutBinding
    @Published private(set) var repaste: ShortcutBinding
    @Published private(set) var cancel: ShortcutBinding
    @Published private(set) var reEnhance: ShortcutBinding
    @Published private(set) var recording: ShortcutKind?

    init() {
        pushToTalk = Defaults.binding(for: .pushToTalk)
        toggle     = Defaults.binding(for: .toggle)
        repaste    = Defaults.binding(for: .repaste)
        cancel     = Defaults.binding(for: .cancel)
        reEnhance  = Defaults.binding(for: .reEnhance)
    }

    func binding(for kind: ShortcutKind) -> ShortcutBinding {
        switch kind {
        case .pushToTalk: return pushToTalk
        case .toggle:     return toggle
        case .repaste:    return repaste
        case .cancel:     return cancel
        case .reEnhance:  return reEnhance
        }
    }

    func update(_ kind: ShortcutKind, to binding: ShortcutBinding) {
        Defaults.saveBinding(binding, for: kind)
        switch kind {
        case .pushToTalk: pushToTalk = binding
        case .toggle:     toggle = binding
        case .repaste:    repaste = binding
        case .cancel:     cancel = binding
        case .reEnhance:  reEnhance = binding
        }
        NotificationCenter.default.post(name: .shortcutBindingsChanged, object: nil)
    }

    func reset(_ kind: ShortcutKind) {
        update(kind, to: kind.defaultBinding)
    }

    func beginRecording(_ kind: ShortcutKind) {
        recording = kind
        NotificationCenter.default.post(
            name: .shortcutsRecordingChanged, object: nil,
            userInfo: ["active": true])
    }

    func endRecording() {
        guard recording != nil else { return }
        recording = nil
        NotificationCenter.default.post(
            name: .shortcutsRecordingChanged, object: nil,
            userInfo: ["active": false])
    }
}
```

- [ ] **Step 2: Wire `.reEnhance` into `ShortcutManager.handle`**

In `Sources/WhisperDictate/Input/ShortcutManager.swift`, replace `handle(_:)`:

```swift
    private func handle(_ event: NSEvent) {
        guard !paused else { return }
        let raw = event.modifierFlags.rawValue
        let kc = event.keyCode

        if matches(.toggle, keyCode: kc, eventFlags: raw) {
            DispatchQueue.main.async { [weak self] in self?.controller?.toggle() }
        } else if matches(.repaste, keyCode: kc, eventFlags: raw) {
            DispatchQueue.main.async { [weak self] in self?.controller?.repasteLast() }
        } else if matches(.cancel, keyCode: kc, eventFlags: raw) {
            DispatchQueue.main.async { [weak self] in self?.controller?.cancel() }
        } else if matches(.reEnhance, keyCode: kc, eventFlags: raw) {
            DispatchQueue.main.async { [weak self] in self?.controller?.reEnhanceLast() }
        }
    }
```

Also update `matches(_:keyCode:eventFlags:)` so it ignores unbound entries (keyCode 0):

```swift
    private func matches(_ kind: ShortcutKind, keyCode: UInt16, eventFlags: UInt) -> Bool {
        let b = Defaults.binding(for: kind)
        guard !b.isBareModifier else { return false }
        guard b.keyCode != 0 else { return false }   // unbound
        return keyCode == b.keyCode && b.matches(eventFlags: eventFlags)
    }
```

- [ ] **Step 3: Build**

Run: `swift build 2>&1 | tail -10`
Expected: build fails — `controller?.reEnhanceLast()` does not exist yet. That's fine; we'll add it in Task 18. **However**, if the failure is only about that one symbol, leave it — the fix is the next task. Otherwise, fix the unrelated error before continuing.

- [ ] **Step 4: Commit (with the controller call temporarily commented out so the tree builds)**

To keep main green, temporarily replace:
```swift
DispatchQueue.main.async { [weak self] in self?.controller?.reEnhanceLast() }
```
with:
```swift
// TODO Task 18: wire reEnhanceLast()
DispatchQueue.main.async { _ = self }
```

Then build and commit:

```bash
swift build 2>&1 | tail -5
git add Sources/WhisperDictate/Input/ShortcutBinding.swift Sources/WhisperDictate/Input/ShortcutManager.swift
git commit -m "Add reEnhance shortcut kind, default unbound"
```

(The placeholder is removed in Task 18 Step 5.)

---

### Task 18: `DictationController` enhancement integration

**Files:**
- Modify: `Sources/WhisperDictate/DictationController.swift`

Inserts the enhancement stage between transcription and history+paste, adds `lastRawTranscript`, `reEnhanceLast()`, and extends `cancel()`.

- [ ] **Step 1: Read the file (line numbers may have drifted)**

Run: read `Sources/WhisperDictate/DictationController.swift`. Confirm the method signatures match what's referenced below.

- [ ] **Step 2: Add new stored properties + injection point**

Replace the property block at the top of the class with:

```swift
    @Published private(set) var state: State = .idle
    @Published private(set) var lastTranscript: String = ""
    @Published private(set) var lastRawTranscript: String = ""

    private let recorder = AudioRecorder()
    private let transcriber = Transcriber()
    private let paster = Paster()
    private let pttMonitor = PushToTalkMonitor()
    private var shortcuts: ShortcutManager?
    private let log = Log.category("Controller")
    let history = HistoryStore()
    private var recordingStart: Date?

    /// Owned externally and injected by `WhisperDictateApp`. Optional so
    /// existing call sites that construct a controller without enhancement
    /// (none today, but defensive) keep compiling.
    var enhancementService: EnhancementService?
    var promptStore: PromptStore?

    private var enhancementTask: Task<Void, Never>?
```

- [ ] **Step 3: Replace `stopAndTranscribe()` so it stages enhancement**

```swift
    private func stopAndTranscribe() {
        recorder.stop()
        state = .transcribing
        playSound(named: "Pop")
        performHaptic()
        let url = recordingURL
        let started = recordingStart
        recordingStart = nil
        let stopped = Date()
        Task { [weak self] in
            guard let self else { return }
            do {
                let raw = try await self.transcriber.transcribe(wav: url, settings: .fromDefaults())
                await MainActor.run {
                    self.lastRawTranscript = raw
                    self.log.info("transcribed (\(raw.count) chars)")
                    self.runEnhancementOrPaste(raw: raw, start: started, stop: stopped)
                }
            } catch {
                await MainActor.run {
                    self.log.error("transcribe failed: \(error.localizedDescription, privacy: .public)")
                    self.state = .error(error.localizedDescription)
                    self.notify(title: "Transcription failed", body: error.localizedDescription)
                }
            }
        }
    }

    /// Decides whether to run enhancement before paste, then either way
    /// writes a history row and pastes the final text.
    private func runEnhancementOrPaste(raw: String, start: Date?, stop: Date) {
        guard !raw.isEmpty else {
            self.lastTranscript = ""
            self.state = .idle
            self.handleResult("")
            return
        }
        guard
            UserDefaults.standard.bool(forKey: Defaults.enhanceTranscriptionKey),
            let service = enhancementService,
            let prompt = promptStore?.activePrompt
        else {
            finishWithRaw(raw: raw, start: start, stop: stop)
            return
        }

        let kind = Defaults.enhancementProvider
        guard let provider = makeProvider(for: kind) else {
            self.notify(title: "Enhancement skipped",
                        body: "\(kind.displayName) is not configured. Pasting raw transcript.")
            finishWithRaw(raw: raw, start: start, stop: stop)
            return
        }

        let model = Defaults.enhancementModel(for: kind)
        let useClipboard = Defaults.enhancementUseClipboardContext
        let useSelected  = Defaults.enhancementUseSelectedTextContext
        let clipboard = useClipboard ? NSPasteboard.general.string(forType: .string) : nil
        let selected  = useSelected ? SelectedTextService.currentSelectedText() : nil
        let rules = Defaults.loadDictionaryRules() ?? []

        enhancementTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await service.enhance(
                    rawText: raw,
                    prompt: prompt,
                    provider: provider,
                    kind: kind,
                    model: model,
                    selectedText: selected,
                    clipboardText: clipboard,
                    dictionaryRules: rules,
                    retryOnTimeout: Defaults.enhancementRetryOnTimeout
                )
                self.finishWithEnhanced(raw: raw, result: result, start: start, stop: stop)
            } catch let err as EnhancementError where err == .cancelled {
                self.log.info("enhancement cancelled — pasting raw")
                self.finishWithRaw(raw: raw, start: start, stop: stop)
            } catch {
                self.log.error("enhancement failed: \(error.localizedDescription, privacy: .public)")
                self.notify(title: "Enhancement failed", body: error.localizedDescription)
                self.finishWithRaw(raw: raw, start: start, stop: stop)
            }
            self.enhancementTask = nil
        }
    }

    private func finishWithEnhanced(
        raw: String, result: EnhancementResult, start: Date?, stop: Date
    ) {
        self.lastTranscript = result.enhancedText
        self.state = .idle
        let words = result.enhancedText.split(whereSeparator: { $0.isWhitespace }).count
        let durationSec = start.map { stop.timeIntervalSince($0) } ?? 0
        let modelName = URL(fileURLWithPath: Defaults.modelPath).lastPathComponent
        let record = HistoryRecord(
            timestamp: start ?? stop,
            text: raw,
            words: words,
            durationSec: max(0, durationSec),
            modelName: modelName,
            language: Defaults.language,
            enhancedText: result.enhancedText,
            promptName: result.promptName,
            provider: result.provider.displayName,
            enhancementModel: result.modelName,
            enhancementDurationSec: result.durationSec
        )
        history.append(record)
        handleResult(result.enhancedText)
    }

    private func finishWithRaw(raw: String, start: Date?, stop: Date) {
        self.lastTranscript = raw
        self.state = .idle
        recordHistory(text: raw, start: start, stop: stop)
        handleResult(raw)
    }
```

- [ ] **Step 4: Add `reEnhanceLast()` and provider factory**

After `repasteLast()`, insert:

```swift
    /// Re-runs enhancement on `lastRawTranscript` using the currently active
    /// prompt — not the prompt that was active during the original
    /// transcription. Updates the most recent history row in place.
    func reEnhanceLast() {
        guard !lastRawTranscript.isEmpty else {
            log.info("re-enhance: nothing to re-enhance")
            return
        }
        guard let service = enhancementService, let prompt = promptStore?.activePrompt else {
            log.info("re-enhance: no service/prompt configured")
            return
        }
        let kind = Defaults.enhancementProvider
        guard let provider = makeProvider(for: kind) else {
            notify(title: "Enhancement skipped",
                   body: "\(kind.displayName) is not configured.")
            return
        }
        let model = Defaults.enhancementModel(for: kind)
        let raw = lastRawTranscript
        state = .transcribing
        enhancementTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await service.enhance(
                    rawText: raw,
                    prompt: prompt,
                    provider: provider,
                    kind: kind,
                    model: model,
                    selectedText: nil,
                    clipboardText: nil,
                    dictionaryRules: Defaults.loadDictionaryRules() ?? [],
                    retryOnTimeout: Defaults.enhancementRetryOnTimeout
                )
                self.lastTranscript = result.enhancedText
                self.state = .idle
                if let last = self.history.records.first {
                    var updated = last
                    updated.enhancedText = result.enhancedText
                    updated.promptName = result.promptName
                    updated.provider = result.provider.displayName
                    updated.enhancementModel = result.modelName
                    updated.enhancementDurationSec = result.durationSec
                    self.history.replaceLast(updated)
                }
                self.handleResult(result.enhancedText)
            } catch {
                self.state = .idle
                self.log.error("re-enhance failed: \(error.localizedDescription, privacy: .public)")
                self.notify(title: "Re-enhance failed", body: error.localizedDescription)
            }
            self.enhancementTask = nil
        }
    }

    private func makeProvider(for kind: EnhancementProviderKind) -> EnhancementProvider? {
        let timeout = Defaults.enhancementTimeout(for: kind)
        switch kind {
        case .anthropic:
            guard let key = KeychainStore.loadAPIKey(for: .anthropic), !key.isEmpty else { return nil }
            return AnthropicClient(apiKey: key, timeoutSeconds: timeout)
        case .openAI:
            guard let key = KeychainStore.loadAPIKey(for: .openAI), !key.isEmpty else { return nil }
            return OpenAIChatClient.openAI(apiKey: key, timeoutSeconds: timeout)
        case .openRouter:
            guard let key = KeychainStore.loadAPIKey(for: .openRouter), !key.isEmpty else { return nil }
            return OpenAIChatClient.openRouter(apiKey: key, timeoutSeconds: timeout)
        case .ollama:
            guard let url = URL(string: Defaults.enhancementOllamaBaseURL) else { return nil }
            return OllamaClient(baseURL: url, timeoutSeconds: timeout)
        case .claudeCodeCLI:
            return ClaudeCodeCLIClient(args: Defaults.enhancementClaudeCodeCLIArgs, timeoutSeconds: timeout)
        }
    }
```

- [ ] **Step 5: Extend `cancel()` to abort enhancement, and remove the placeholder from Task 17**

Replace `cancel()`:

```swift
    /// Hard-cancel an in-flight recording or enhancement.
    /// - Recording: stops the recorder and discards the wav (existing behaviour).
    /// - Enhancement: cancels the task; whatever raw transcript is in hand
    ///   gets pasted via the failure path.
    func cancel() {
        if case .recording = state {
            recorder.stop()
            try? FileManager.default.removeItem(at: recordingURL)
            recordingStart = nil
            state = .idle
            log.info("recording cancelled")
            playSound(named: "Funk")
            return
        }
        if case .transcribing = state, let task = enhancementTask {
            task.cancel()
            log.info("enhancement cancellation requested")
            return
        }
    }
```

Then in `ShortcutManager.handle(_:)`, restore the call:

```swift
        } else if matches(.reEnhance, keyCode: kc, eventFlags: raw) {
            DispatchQueue.main.async { [weak self] in self?.controller?.reEnhanceLast() }
        }
```
(Replacing the `// TODO Task 18` placeholder line.)

- [ ] **Step 6: Build**

Run: `swift build 2>&1 | tail -15`
Expected: success.

- [ ] **Step 7: Run the test suite — confirm nothing regressed**

Run: `./scripts/test.sh 2>&1 | tail -10`
Expected: all tests pass.

- [ ] **Step 8: Commit**

```bash
git add Sources/WhisperDictate/DictationController.swift Sources/WhisperDictate/Input/ShortcutManager.swift
git commit -m "Wire enhancement pipeline into DictationController"
```

---

### Task 19: `Route.aiProviders` + Sidebar/Router updates

**Files:**
- Modify: `Sources/WhisperDictate/UI/Router.swift`
- Modify: `Sources/WhisperDictate/UI/Sidebar.swift`

New sidebar entry between "Models" and "Permissions" (per §11.3). The existing "Enhancement" route stays.

- [ ] **Step 1: Update `Router.swift`**

Replace contents:

```swift
// Sources/WhisperDictate/UI/Router.swift
import SwiftUI

enum Route: String, CaseIterable, Identifiable {
    case dashboard, transcribe, history, models, enhancement, aiProviders
    case permissions, audio, dictionary, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard:   return "Dashboard"
        case .transcribe:  return "Transcribe"
        case .history:     return "History"
        case .models:      return "AI Models"
        case .enhancement: return "Enhancement"
        case .aiProviders: return "AI Providers"
        case .permissions: return "Permissions"
        case .audio:       return "Audio Input"
        case .dictionary:  return "Dictionary"
        case .settings:    return "Settings"
        }
    }

    var sidebarLabel: String { title }

    var symbol: String {
        switch self {
        case .dashboard:   return "square.grid.2x2"
        case .transcribe:  return "mic"
        case .history:     return "clock"
        case .models:      return "cpu"
        case .enhancement: return "sparkles"
        case .aiProviders: return "bolt.horizontal.circle"
        case .permissions: return "shield"
        case .audio:       return "headphones"
        case .dictionary:  return "book.closed"
        case .settings:    return "gearshape"
        }
    }
}

@MainActor
final class Router: ObservableObject {
    @Published var current: Route = .dashboard
}
```

- [ ] **Step 2: Update `Sidebar.swift` nav list**

In `Sources/WhisperDictate/UI/Sidebar.swift`, replace the `navList` body with:

```swift
    private var navList: some View {
        VStack(alignment: .leading, spacing: 1) {
            sectionLabel("Workspace")
            ForEach([Route.dashboard, .transcribe, .history, .models, .enhancement, .aiProviders]) { r in
                NavRow(route: r)
            }

            sectionLabel("Configuration")
            ForEach([Route.permissions, .audio, .dictionary, .settings]) { r in
                NavRow(route: r)
            }
        }
    }
```

- [ ] **Step 3: Build**

Run: `swift build 2>&1 | tail -10`
Expected: build error in `DashboardWindow.swift` (or wherever `Route` is exhaustively switched). The error message will name the file. Open it and add a `case .aiProviders: AIProvidersPanel()` arm — but `AIProvidersPanel` doesn't exist yet, so for now use a placeholder:

If `DashboardWindow.swift` (or similar router-switch file) needs the case, add:

```swift
            case .aiProviders:
                AIProvidersPanel()
```

If `AIProvidersPanel` is undefined and the build still fails, that's expected — the next task creates it. To make the tree green for this commit, temporarily add a trivial stub in this same file (above or below the switch) — but a cleaner approach: do this Step's commit AFTER finishing Task 20's Step 1.

**Actually, do this**: skip this build/commit; merge with Task 20.

- [ ] **Step 4: Defer commit until Task 20 ships**

No commit yet. Move on to Task 20, which creates `AIProvidersPanel`. After Task 20 builds, commit Task 19+20 together.

---

### Task 20: `AIProvidersPanel`

**Files:**
- Create: `Sources/WhisperDictate/UI/Panels/AIProvidersPanel.swift`
- Modify: whichever file routes `Route` → panel (likely `DashboardWindow.swift`)

The panel from §11.2. Renders a provider picker, per-provider config, model picker, "Verify & save", and the active-provider footer. Substantial UI — written as one big view file.

- [ ] **Step 1: Create the panel**

```swift
// Sources/WhisperDictate/UI/Panels/AIProvidersPanel.swift
import SwiftUI

struct AIProvidersPanel: View {
    @AppStorage(Defaults.enhancementProviderKey) private var providerRaw: String = EnhancementProviderKind.anthropic.rawValue

    @State private var displayedProvider: EnhancementProviderKind = Defaults.enhancementProvider
    @State private var apiKey: String = ""
    @State private var apiKeyExisting: Bool = false
    @State private var verifyStatus: VerifyStatus = .unknown
    @State private var verifyMessage: String?

    @State private var modelText: String = ""
    @State private var ollamaBase: String = Defaults.enhancementOllamaBaseURL
    @State private var ollamaModels: [String] = []
    @State private var cliArgs: [String] = Defaults.enhancementClaudeCodeCLIArgs
    @State private var cliResolveMessage: String?

    @State private var timeoutSeconds: Int = 15
    @State private var retryOnTimeout: Bool = Defaults.enhancementRetryOnTimeout

    private enum VerifyStatus { case unknown, verifying, valid, invalid }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            providerPicker

            providerConfig

            advancedSection

            footer
        }
        .onAppear { loadFor(displayedProvider) }
        .onChange(of: displayedProvider) { _, new in loadFor(new) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("AI Providers")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.dsText)
            Text("Configure the LLM that rewrites your transcripts.")
                .font(.system(size: 12))
                .foregroundStyle(Color.dsText2)
        }
    }

    private var providerPicker: some View {
        HStack(spacing: 8) {
            ForEach(EnhancementProviderKind.allCases) { kind in
                DSChip(label: kind.displayName, active: displayedProvider == kind) {
                    displayedProvider = kind
                }
            }
        }
    }

    @ViewBuilder
    private var providerConfig: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch displayedProvider {
            case .anthropic, .openAI, .openRouter:
                cloudConfig
            case .ollama:
                ollamaConfig
            case .claudeCodeCLI:
                cliConfig
            }
        }
        .padding(16)
        .panelStyle()
    }

    private var cloudConfig: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("API key").dsSmallCaps()
            SecureField(apiKeyExisting ? "•••••••• (saved)" : "Paste API key", text: $apiKey)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 8) {
                Button("Verify & save") { Task { await verifyAndSaveCloud() } }
                    .buttonStyle(.bordered)
                    .disabled(apiKey.isEmpty && !apiKeyExisting)
                if apiKeyExisting {
                    Button("Forget") {
                        try? KeychainStore.deleteAPIKey(for: displayedProvider)
                        apiKey = ""; apiKeyExisting = false; verifyStatus = .unknown
                    }
                    .buttonStyle(.bordered)
                }
                statusPill
                Spacer()
            }

            modelPicker
        }
    }

    private var ollamaConfig: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Base URL").dsSmallCaps()
            TextField("http://localhost:11434", text: $ollamaBase)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: 8) {
                Button("Test connection") { Task { await testOllama() } }
                    .buttonStyle(.bordered)
                statusPill
                Spacer()
            }
            modelPicker
        }
    }

    private var cliConfig: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Command template").dsSmallCaps()
            ForEach(cliArgs.indices, id: \.self) { idx in
                HStack {
                    TextField("arg \(idx + 1)", text: Binding(
                        get: { cliArgs[idx] },
                        set: { cliArgs[idx] = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    Button {
                        cliArgs.remove(at: idx)
                    } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Button("+ arg") { cliArgs.append("") }.buttonStyle(.bordered)
                Spacer()
            }
            Text("`{{user}}` and `{{system}}` are substituted at runtime. No shell parsing.")
                .font(.system(size: 11))
                .foregroundStyle(Color.dsText3)
            HStack(spacing: 8) {
                Button("Resolve binary") { Task { await resolveCLIBinary() } }
                    .buttonStyle(.bordered)
                if let msg = cliResolveMessage {
                    Text(msg).font(.system(size: 11)).foregroundStyle(Color.dsText2)
                }
                Spacer()
            }
        }
    }

    @ViewBuilder
    private var modelPicker: some View {
        let models: [String] = {
            switch displayedProvider {
            case .anthropic, .openAI: return displayedProvider.hardcodedModels
            case .ollama: return ollamaModels
            case .openRouter, .claudeCodeCLI: return []
            }
        }()
        if !models.isEmpty {
            HStack {
                Text("Model").dsSmallCaps()
                Picker("", selection: $modelText) {
                    ForEach(models, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                Spacer()
            }
        } else if displayedProvider == .openRouter {
            VStack(alignment: .leading, spacing: 6) {
                Text("Model (free-text)").dsSmallCaps()
                TextField("openai/gpt-oss-120b", text: $modelText)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private var advancedSection: some View {
        DisclosureGroup("Advanced") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Timeout (sec)")
                    Stepper(value: $timeoutSeconds, in: 5...300) {
                        Text("\(timeoutSeconds)").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                    Spacer()
                }
                Toggle("Retry once on timeout", isOn: $retryOnTimeout)
            }
            .padding(.vertical, 8)
        }
        .padding(16)
        .panelStyle()
        .onChange(of: timeoutSeconds) { _, new in
            Defaults.setEnhancementTimeout(new, for: displayedProvider)
        }
        .onChange(of: retryOnTimeout) { _, new in
            UserDefaults.standard.set(new, forKey: Defaults.enhancementRetryOnTimeoutKey)
        }
        .onChange(of: modelText) { _, new in
            Defaults.setEnhancementModel(new, for: displayedProvider)
        }
        .onChange(of: ollamaBase) { _, new in
            Defaults.setEnhancementOllamaBaseURL(new)
        }
        .onChange(of: cliArgs) { _, new in
            Defaults.setEnhancementClaudeCodeCLIArgs(new)
        }
    }

    private var footer: some View {
        HStack {
            Text("Active: \(Defaults.enhancementProvider.displayName) · \(Defaults.enhancementModel(for: Defaults.enhancementProvider))")
                .font(.system(size: 11))
                .foregroundStyle(Color.dsText3)
            Spacer()
            Button("Set as default") {
                Defaults.setEnhancementProvider(displayedProvider)
                providerRaw = displayedProvider.rawValue
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        switch verifyStatus {
        case .unknown:   EmptyView()
        case .verifying: Text("Checking…").font(.system(size: 11)).foregroundStyle(Color.dsText2)
        case .valid:
            Text(verifyMessage ?? "Connected")
                .font(.system(size: 11)).foregroundStyle(Color.dsEmerald)
        case .invalid:
            Text(verifyMessage ?? "Not connected")
                .font(.system(size: 11)).foregroundStyle(.red)
        }
    }

    // MARK: - actions

    private func loadFor(_ kind: EnhancementProviderKind) {
        verifyStatus = .unknown
        verifyMessage = nil
        modelText = Defaults.enhancementModel(for: kind)
        timeoutSeconds = Defaults.enhancementTimeout(for: kind)
        apiKey = ""
        apiKeyExisting = KeychainStore.hasAPIKey(for: kind)
        if kind == .ollama {
            Task { await refreshOllamaModels() }
        }
    }

    private func verifyAndSaveCloud() async {
        verifyStatus = .verifying
        do {
            if !apiKey.isEmpty {
                try KeychainStore.saveAPIKey(apiKey, for: displayedProvider)
                apiKey = ""
                apiKeyExisting = true
            }
            guard let key = KeychainStore.loadAPIKey(for: displayedProvider), !key.isEmpty else {
                verifyStatus = .invalid
                verifyMessage = "No key saved"
                return
            }
            let provider: EnhancementProvider = {
                switch displayedProvider {
                case .anthropic:  return AnthropicClient(apiKey: key)
                case .openAI:     return OpenAIChatClient.openAI(apiKey: key)
                case .openRouter: return OpenAIChatClient.openRouter(apiKey: key)
                default:          return AnthropicClient(apiKey: key) // unreachable
                }
            }()
            let v = await provider.verify()
            verifyStatus = v.isValid ? .valid : .invalid
            verifyMessage = v.message ?? (v.isValid ? "Connected" : "Verification failed")
            if v.isValid {
                Defaults.setEnhancementProvider(displayedProvider)
                providerRaw = displayedProvider.rawValue
            }
        } catch {
            verifyStatus = .invalid
            verifyMessage = error.localizedDescription
        }
    }

    private func testOllama() async {
        verifyStatus = .verifying
        guard let url = URL(string: ollamaBase) else {
            verifyStatus = .invalid; verifyMessage = "Invalid URL"; return
        }
        let client = OllamaClient(baseURL: url)
        let v = await client.verify()
        verifyStatus = v.isValid ? .valid : .invalid
        verifyMessage = v.message
        if v.isValid {
            await refreshOllamaModels()
        }
    }

    private func refreshOllamaModels() async {
        guard let url = URL(string: ollamaBase) else { return }
        let client = OllamaClient(baseURL: url)
        if let names = try? await client.listModels() {
            ollamaModels = names
            if !names.isEmpty, modelText.isEmpty || !names.contains(modelText) {
                modelText = names.first!
                Defaults.setEnhancementModel(modelText, for: .ollama)
            }
        }
    }

    private func resolveCLIBinary() async {
        let client = ClaudeCodeCLIClient(args: cliArgs)
        let v = await client.verify()
        cliResolveMessage = v.message
    }
}
```

- [ ] **Step 2: Wire `Route.aiProviders` into the router switch**

Find the file that switches on `Route` to render panels (likely `Sources/WhisperDictate/UI/DashboardWindow.swift` or `Sources/WhisperDictate/UI/MainWindow.swift`). Read it. Locate the `switch router.current` and add:

```swift
            case .aiProviders:
                AIProvidersPanel()
```

(If the existing switch wraps panels in shared chrome — e.g., a `ScrollView` or `Topbar` — match the surrounding pattern.)

- [ ] **Step 3: Build**

Run: `swift build 2>&1 | tail -15`
Expected: success.

- [ ] **Step 4: Run tests**

Run: `./scripts/test.sh 2>&1 | tail -10`
Expected: all tests still pass.

- [ ] **Step 5: Commit (covers Task 19 + 20)**

```bash
git add Sources/WhisperDictate/UI/Router.swift Sources/WhisperDictate/UI/Sidebar.swift Sources/WhisperDictate/UI/Panels/AIProvidersPanel.swift Sources/WhisperDictate/UI/DashboardWindow.swift
git commit -m "Add AI Providers route and configuration panel"
```

(Adjust the file list if the router switch lives elsewhere.)

---

### Task 21: Rewrite `EnhancementPanel`

**Files:**
- Modify: `Sources/WhisperDictate/UI/Panels/EnhancementPanel.swift`

Full replacement per §11.1. Master toggle + active prompt list with CRUD + context toggles + test box + debug pane.

- [ ] **Step 1: Replace the file**

```swift
// Sources/WhisperDictate/UI/Panels/EnhancementPanel.swift
import SwiftUI

struct EnhancementPanel: View {
    @AppStorage(Defaults.enhanceTranscriptionKey) private var enhance: Bool = false
    @AppStorage(Defaults.enhancementUseClipboardContextKey)    private var useClipboard: Bool = false
    @AppStorage(Defaults.enhancementUseSelectedTextContextKey) private var useSelected: Bool = false

    @EnvironmentObject private var promptStore: PromptStore
    @EnvironmentObject private var enhancementService: EnhancementService
    @EnvironmentObject private var router: Router

    @State private var editing: CustomPrompt?
    @State private var testInput: String =
        "Let's push the release window to next Tuesday so QA has time to verify the playback fixes umm and run the regression suite end to end."
    @State private var testOutput: String = ""
    @State private var testRunning: Bool = false
    @State private var testError: String?

    @State private var showDebug: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            masterToggleCard
            promptList
            contextSection
            testSection
            debugSection
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Enhancement")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.dsText)
            Text("AI post-processing rewrites raw transcripts in the tone you choose.")
                .font(.system(size: 12))
                .foregroundStyle(Color.dsText2)
        }
    }

    private var masterToggleCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto-enhance every transcription")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.dsText)
                    Text("Runs the active prompt after each dictation.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.dsText3)
                }
                Spacer()
                DSToggle(isOn: $enhance)
            }
            if enhance, let warning = configurationWarning {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    Text(warning)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.dsText2)
                    Spacer()
                    Button("Configure provider →") {
                        router.current = .aiProviders
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .panelStyle()
    }

    private var promptList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Active prompt").dsSmallCaps()
            VStack(spacing: 1) {
                ForEach(promptStore.prompts) { p in
                    PromptRow(
                        prompt: p,
                        isActive: promptStore.selectedPromptId == p.id,
                        onActivate: { promptStore.setActive(id: p.id) },
                        onEdit: { editing = p },
                        onDelete: p.isPredefined ? nil : { promptStore.delete(id: p.id) },
                        onReset: (p.isPredefined && p.isCustomized) ? { promptStore.resetToDefault(id: p.id) } : nil
                    )
                }
            }
            .background(Color.dsHairline)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.dsHairline, lineWidth: 1)
            )
            HStack {
                Button {
                    let new = CustomPrompt(
                        title: "New prompt",
                        systemText: "Describe what the model should do.",
                        icon: "sparkles"
                    )
                    promptStore.add(new)
                    editing = new
                } label: { Label("Add custom prompt", systemImage: "plus") }
                .buttonStyle(.bordered)
                Spacer()
            }
        }
        .sheet(item: $editing) { prompt in
            PromptEditor(prompt: prompt) { updated in
                promptStore.update(updated)
                editing = nil
            } onCancel: { editing = nil }
        }
    }

    private var contextSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Context").dsSmallCaps()
            VStack(spacing: 0) {
                contextRow(
                    title: "Include current selection",
                    sub: "Sends the highlighted text in the foreground app along with your transcript. Requires Accessibility.",
                    isOn: $useSelected
                )
                DSHairline()
                contextRow(
                    title: "Include clipboard contents",
                    sub: "Sends your last clipboard text along with your transcript.",
                    isOn: $useClipboard
                )
            }
            .panelStyle()
        }
    }

    private func contextRow(title: String, sub: String, isOn: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.dsText)
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText3)
            }
            Spacer()
            DSToggle(isOn: isOn)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var testSection: some View {
        DisclosureGroup("Test on sample text") {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $testInput)
                    .frame(minHeight: 80)
                    .font(.system(size: 12))
                    .border(Color.dsHairline)
                HStack {
                    Button("Test enhancement") { Task { await runTest() } }
                        .buttonStyle(.bordered)
                        .disabled(testRunning || promptStore.activePrompt == nil)
                    if testRunning { ProgressView().controlSize(.small) }
                    if let err = testError {
                        Text(err).font(.system(size: 11)).foregroundStyle(.red)
                    }
                    Spacer()
                }
                if !testOutput.isEmpty {
                    Text("Output").dsSmallCaps()
                    Text(testOutput)
                        .font(.system(size: 12))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(Color.dsPanel)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .textSelection(.enabled)
                }
            }
            .padding(.vertical, 6)
        }
        .padding(16)
        .panelStyle()
    }

    private var debugSection: some View {
        DisclosureGroup("Debug · last messages sent") {
            VStack(alignment: .leading, spacing: 8) {
                Text("System message").dsSmallCaps()
                Text(enhancementService.lastSystemMessageSent.isEmpty ? "—" : enhancementService.lastSystemMessageSent)
                    .font(.system(size: 11))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.dsPanel)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .textSelection(.enabled)
                Text("User message").dsSmallCaps()
                Text(enhancementService.lastUserMessageSent.isEmpty ? "—" : enhancementService.lastUserMessageSent)
                    .font(.system(size: 11))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.dsPanel)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .textSelection(.enabled)
            }
            .padding(.vertical, 6)
        }
        .padding(16)
        .panelStyle()
    }

    private var configurationWarning: String? {
        guard promptStore.activePrompt != nil else {
            return "Select a prompt above to use enhancement."
        }
        let kind = Defaults.enhancementProvider
        switch kind {
        case .anthropic, .openAI, .openRouter:
            return KeychainStore.hasAPIKey(for: kind) ? nil : "\(kind.displayName) is not configured."
        case .ollama, .claudeCodeCLI:
            return nil   // verified inline by their own panels
        }
    }

    private func runTest() async {
        guard let prompt = promptStore.activePrompt else { return }
        testRunning = true
        testOutput = ""
        testError = nil
        defer { testRunning = false }

        let kind = Defaults.enhancementProvider
        guard let provider = providerForTest(kind: kind) else {
            testError = "\(kind.displayName) is not configured."
            return
        }
        let model = Defaults.enhancementModel(for: kind)
        do {
            let result = try await enhancementService.enhance(
                rawText: testInput,
                prompt: prompt,
                provider: provider,
                kind: kind,
                model: model,
                selectedText: useSelected ? SelectedTextService.currentSelectedText() : nil,
                clipboardText: useClipboard ? NSPasteboard.general.string(forType: .string) : nil,
                dictionaryRules: Defaults.loadDictionaryRules() ?? [],
                retryOnTimeout: Defaults.enhancementRetryOnTimeout
            )
            testOutput = result.enhancedText
        } catch {
            testError = error.localizedDescription
        }
    }

    private func providerForTest(kind: EnhancementProviderKind) -> EnhancementProvider? {
        let timeout = Defaults.enhancementTimeout(for: kind)
        switch kind {
        case .anthropic:
            guard let key = KeychainStore.loadAPIKey(for: .anthropic), !key.isEmpty else { return nil }
            return AnthropicClient(apiKey: key, timeoutSeconds: timeout)
        case .openAI:
            guard let key = KeychainStore.loadAPIKey(for: .openAI), !key.isEmpty else { return nil }
            return OpenAIChatClient.openAI(apiKey: key, timeoutSeconds: timeout)
        case .openRouter:
            guard let key = KeychainStore.loadAPIKey(for: .openRouter), !key.isEmpty else { return nil }
            return OpenAIChatClient.openRouter(apiKey: key, timeoutSeconds: timeout)
        case .ollama:
            guard let url = URL(string: Defaults.enhancementOllamaBaseURL) else { return nil }
            return OllamaClient(baseURL: url, timeoutSeconds: timeout)
        case .claudeCodeCLI:
            return ClaudeCodeCLIClient(args: Defaults.enhancementClaudeCodeCLIArgs, timeoutSeconds: timeout)
        }
    }
}

private struct PromptRow: View {
    let prompt: CustomPrompt
    let isActive: Bool
    let onActivate: () -> Void
    let onEdit: () -> Void
    let onDelete: (() -> Void)?
    let onReset: (() -> Void)?
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: prompt.icon)
                .frame(width: 18)
                .foregroundStyle(isActive ? Color.dsAccentLilac : Color.dsText2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(prompt.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.dsText)
                    if prompt.isPredefined {
                        badge(prompt.isCustomized ? "modified" : "predefined", muted: !prompt.isCustomized)
                    } else {
                        badge("custom", muted: true)
                    }
                }
                Text(prompt.systemText)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText3)
                    .lineLimit(1)
            }
            Spacer()
            if isActive {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.dsAccentLilac)
            }
            if hover || isActive {
                Button { onEdit() } label: { Image(systemName: "pencil") }.buttonStyle(.plain)
                if let r = onReset {
                    Button { r() } label: { Image(systemName: "arrow.counterclockwise") }.buttonStyle(.plain)
                }
                if let d = onDelete {
                    Button { d() } label: { Image(systemName: "trash") }.buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(isActive ? Color.dsViolet.opacity(0.06) : (hover ? Color.white.opacity(0.02) : Color.dsPanel))
        .contentShape(Rectangle())
        .onTapGesture { onActivate() }
        .onHover { hover = $0 }
    }

    private func badge(_ text: String, muted: Bool) -> some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.8)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(muted ? Color.white.opacity(0.05) : Color.dsViolet.opacity(0.18))
            .clipShape(Capsule())
            .foregroundStyle(muted ? Color.dsText3 : Color.dsAccentLilac)
    }
}

private struct PromptEditor: View {
    @State var prompt: CustomPrompt
    let onSave: (CustomPrompt) -> Void
    let onCancel: () -> Void

    init(prompt: CustomPrompt,
         onSave: @escaping (CustomPrompt) -> Void,
         onCancel: @escaping () -> Void) {
        _prompt = State(initialValue: prompt)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit prompt").font(.headline)
            TextField("Title", text: $prompt.title).textFieldStyle(.roundedBorder)
            TextField("SF Symbol", text: $prompt.icon).textFieldStyle(.roundedBorder)
            TextEditor(text: $prompt.systemText)
                .font(.system(size: 12))
                .frame(minHeight: 160)
                .border(Color.dsHairline)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Save") { onSave(prompt) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
```

- [ ] **Step 2: Build**

Run: `swift build 2>&1 | tail -20`
Expected: build error — `EnhancementPanel` references `@EnvironmentObject promptStore`, `enhancementService`, `router`. The injection happens in Task 24. Build error is fine right now if it's only from the Environment not being supplied — that's runtime, not compile. The compile should succeed unless `dsSmallCaps()` isn't defined. Check `DesignSystem` for `dsSmallCaps` — if missing, add to `Typography.swift`:

```swift
extension Text {
    func dsSmallCaps() -> some View {
        self.font(.system(size: 10, weight: .semibold))
            .tracking(1.2)
            .textCase(.uppercase)
            .foregroundStyle(Color.dsText3)
    }
}
```

(Verify whether it already exists by grepping `grep -rn "dsSmallCaps" Sources/`. The HistoryDetail references it, so it exists already — no change needed.)

- [ ] **Step 3: Verify build success**

Run: `swift build 2>&1 | tail -10`
Expected: success.

- [ ] **Step 4: Commit**

```bash
git add Sources/WhisperDictate/UI/Panels/EnhancementPanel.swift
git commit -m "Rewrite EnhancementPanel with prompt CRUD, context toggles, test box"
```

---

### Task 22: Settings panel — Re-enhance shortcut row

**Files:**
- Modify: `Sources/WhisperDictate/UI/Panels/SettingsPanel.swift`

Add a row for the new `.reEnhance` shortcut in the "Additional Shortcuts" section.

- [ ] **Step 1: Insert the row**

Locate `section("Additional Shortcuts")` in `SettingsPanel.swift`. Replace its body with:

```swift
            section("Additional Shortcuts") {
                ShortcutRecorderRow(
                    kind: .repaste,
                    title: "Re-paste last transcription",
                    sub: "Useful for quick edits across windows."
                )
                DSHairline()
                ShortcutRecorderRow(
                    kind: .cancel,
                    title: "Cancel current recording",
                    sub: "Discards in-progress audio without pasting."
                )
                DSHairline()
                ShortcutRecorderRow(
                    kind: .reEnhance,
                    title: "Re-enhance last transcription",
                    sub: "Re-runs the active prompt against your last raw transcript."
                )
            }
```

- [ ] **Step 2: Build**

Run: `swift build 2>&1 | tail -10`
Expected: success.

- [ ] **Step 3: Commit**

```bash
git add Sources/WhisperDictate/UI/Panels/SettingsPanel.swift
git commit -m "Add Re-enhance shortcut row to Settings"
```

---

### Task 23: App-level wiring (`PromptStore`, `EnhancementService` injection)

**Files:**
- Modify: `Sources/WhisperDictate/WhisperDictateApp.swift`

Instantiate `PromptStore` and `EnhancementService` as `@StateObject`s; inject them as environment objects; assign them to the controller's `enhancementService`/`promptStore` properties.

- [ ] **Step 1: Read the file**

Read `Sources/WhisperDictate/WhisperDictateApp.swift`.

- [ ] **Step 2: Replace the body**

```swift
// Sources/WhisperDictate/WhisperDictateApp.swift
import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async {
            for window in NSApp.windows where window.canBecomeMain {
                window.close()
            }
        }
    }
}

@main
struct WhisperDictateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller = DictationController()
    @StateObject private var deviceCatalog = AudioDeviceCatalog()
    @StateObject private var shortcutBindings = ShortcutBindings()
    @StateObject private var promptStore = PromptStore()
    @StateObject private var enhancementService = EnhancementService()
    @StateObject private var router = Router()

    @State private var enhancementWired = false

    var body: some Scene {
        WindowGroup("WhisperDictate", id: "WhisperDictate") {
            DashboardWindow()
                .environmentObject(controller)
                .environmentObject(controller.history)
                .environmentObject(deviceCatalog)
                .environmentObject(shortcutBindings)
                .environmentObject(promptStore)
                .environmentObject(enhancementService)
                .environmentObject(router)
                .frame(minWidth: 960, minHeight: 640)
                .onAppear {
                    if !enhancementWired {
                        controller.enhancementService = enhancementService
                        controller.promptStore = promptStore
                        enhancementWired = true
                    }
                }
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra {
            MenuBarView(controller: controller)
                .environmentObject(shortcutBindings)
        } label: {
            Image(systemName: controller.state.menuBarSymbol)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
                .environmentObject(shortcutBindings)
        }
    }
}
```

- [ ] **Step 3: Check whether `Router` was previously injected elsewhere**

Run: `grep -rn "EnvironmentObject.*Router\|@EnvironmentObject var router" Sources/WhisperDictate/`. If `DashboardWindow.swift` already creates a `Router` `@StateObject` and passes it as `environmentObject`, we have two — pick one home. The new line above should be the only one. **Read `DashboardWindow.swift`** and remove its local `@StateObject private var router = Router()` if present. If not present, no change needed.

- [ ] **Step 4: Build**

Run: `swift build 2>&1 | tail -10`
Expected: success. If it errors about `controller.enhancementService` not being assignable, double-check Task 18 Step 2 added `var enhancementService: EnhancementService?`.

- [ ] **Step 5: Run tests**

Run: `./scripts/test.sh 2>&1 | tail -10`
Expected: all tests still pass.

- [ ] **Step 6: Commit**

```bash
git add Sources/WhisperDictate/WhisperDictateApp.swift
# include DashboardWindow.swift if you also touched it in Step 3
git commit -m "Inject PromptStore and EnhancementService into app environment"
```

---

### Task 24: Info.plist — `NSAllowsLocalNetworking`

**Files:**
- Modify: `Info.plist`

Allow plain HTTP to `localhost` for the Ollama provider.

- [ ] **Step 1: Add ATS exception**

Replace the `</dict></plist>` close with:

```xml
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
</dict>
</plist>
```

(Insert before the final `</dict></plist>`.)

- [ ] **Step 2: Build the bundle**

Run: `./build.sh 2>&1 | tail -20`
Expected: bundle assembles. Skip if you don't have whisper-cpp installed locally — `swift build` is enough for code-level verification.

- [ ] **Step 3: Commit**

```bash
git add Info.plist
git commit -m "Allow local networking for Ollama provider"
```

---

### Task 25: Final smoke + manual verification

**Files:** none

Per §14 of the spec, manual smoke-test before declaring v1 done. This task has no code edits — it's the verification gate.

- [ ] **Step 1: Full build + test pass**

Run: `./scripts/test.sh 2>&1 | tail -15`
Expected: all tests pass (≈49 expected).

Run: `./build.sh 2>&1 | tail -5`
Expected: bundle assembles, signed.

Run: `open WhisperDictate.app`

- [ ] **Step 2: Configure Anthropic, dictate Polish, confirm enhanced Polish output**

In the app: AI Providers → Anthropic → paste key → Verify & save → Set as default. Enhancement → toggle on, ensure "Default" prompt selected. Trigger push-to-talk (default ⌥), say a Polish sentence, release. Confirm enhanced Polish is pasted into a text editor.

- [ ] **Step 3: Configure Ollama, dictate, confirm**

Start Ollama locally (`ollama serve` and `ollama pull llama3` or whatever's installed). AI Providers → Ollama → Test connection (should show models) → pick model → Set as default. Dictate, confirm output.

- [ ] **Step 4: Configure Claude Code CLI, dictate, confirm**

AI Providers → Claude Code CLI → Resolve binary (should show "/usr/local/bin/claude" or similar) → Set as default. Dictate, confirm output.

- [ ] **Step 5: Disable network with cloud provider — confirm raw paste with "enhancement failed" notification**

Switch to Anthropic, turn off Wi-Fi, dictate. Confirm raw transcript is pasted (the failure path); confirm log line + Basso beep fired. Re-enable Wi-Fi.

- [ ] **Step 6: Cancel mid-enhancement**

Set enhancement timeout high enough to let you press Esc during the enhancement window. Dictate; while "Transcribing…" is shown (after whisper finishes, during enhance), press Esc. Confirm raw transcript pastes; log shows "enhancement cancellation requested".

- [ ] **Step 7: Edit Email seed, restart app, confirm edit survives**

Enhancement → click Email row's pencil → change `systemText` → Save → Cmd-Q the app → relaunch. Open Enhancement; Email row shows "modified" badge; the edited text is preserved.

- [ ] **Step 8: Switch prompts, re-trigger via re-enhance shortcut**

Bind `.reEnhance` (Settings → Additional Shortcuts → Re-enhance) to e.g. `⌃⌥E`. Dictate something with the Default prompt. Switch active prompt to Slack/Chat. Press `⌃⌥E`. Confirm new output appears using the Slack prompt and the most-recent History row's `enhancedText` updates in place.

- [ ] **Step 9: Commit a brief release note**

If smoke passes, write a paragraph in `CLAUDE.md` under "What's been added since the original plan" describing the Enhancement subsystem (provider list, panels, shortcut, history changes). Remove the bullet from "What's still open" that flagged the panel as UI-only.

```bash
git add CLAUDE.md
git commit -m "Document Enhancement subsystem in CLAUDE.md"
```

---

## Self-review checklist (already run; recorded for the executor)

- **Spec coverage:** All 16 sections of the spec map to a task — providers (§9 → Tasks 8–11), service (§10 → Task 14), data model (§6 → Tasks 2–5, 15), UI (§11 → Tasks 19–22), pipeline (§5 → Task 18), shortcut (§3.4 → Tasks 17–18), defaults/first-launch (§12 → Tasks 4, 6, 23), permissions (§13 → Task 24, plus existing AX), tests (§14 → Tasks 0, 1, 6, 7–11, 13, 14), open-question §15 noted as out of scope.
- **Placeholder scan:** No "TBD", "implement later", "add appropriate error handling" etc. The temporary `// TODO Task 18` placeholder in Task 17 Step 4 is removed in Task 18 Step 5.
- **Type consistency:** `EnhancementError`, `EnhancementResult`, `EnhancementProviderKind`, `CustomPrompt`, `PredefinedPromptIds`, `OutputFilter.filter`, `EnhancementService.enhance` signatures match across tasks. `PromptStore.activePrompt`, `selectedPromptId`, `setActive(id:)` are consistently named. `HistoryRecord` new fields match between Tasks 15, 18 (controller writes), and 21 (panel reads). `KeychainStore.{saveAPIKey,loadAPIKey,deleteAPIKey,hasAPIKey}(for:)` consistent across panel and controller.
