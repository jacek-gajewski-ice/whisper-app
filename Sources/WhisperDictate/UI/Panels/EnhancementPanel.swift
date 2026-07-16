import SwiftUI

struct EnhancementPanel: View {
    @AppStorage(Defaults.enhanceTranscriptionKey) private var enhance: Bool = false
    @AppStorage(Defaults.enhancementUseClipboardContextKey)    private var useClipboard: Bool = false
    @AppStorage(Defaults.enhancementUseSelectedTextContextKey) private var useSelected: Bool = false
    @AppStorage(Defaults.languageKey) private var language: String = Defaults.defaultLanguage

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
            autoEnhanceRow
            DSHairline()
            languageRow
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

    private var autoEnhanceRow: some View {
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
    }

    private var languageRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Language")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.dsText)
                Text("Drives both whisper transcription and the language the LLM replies in.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText3)
            }
            Spacer()
            Picker("", selection: $language) {
                Text("Polish").tag("pl")
                Text("English").tag("en")
                Text("Auto-detect").tag("auto")
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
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
                language: language,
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
