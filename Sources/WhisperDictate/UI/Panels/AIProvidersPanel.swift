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
                    // A removed row's binding can still be read or written once after the removal.
                    TextField("arg \(idx + 1)", text: Binding(
                        get: { cliArgs.indices.contains(idx) ? cliArgs[idx] : "" },
                        set: { if cliArgs.indices.contains(idx) { cliArgs[idx] = $0 } }
                    ))
                    .textFieldStyle(.roundedBorder)
                    Button {
                        if cliArgs.indices.contains(idx) { cliArgs.remove(at: idx) }
                    } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain)
                    .help("Remove argument")
                    .accessibilityLabel("Remove argument \(idx + 1)")
                }
            }
            HStack {
                Button("+ arg") { cliArgs.append("") }.buttonStyle(.bordered)
                Button("Reset to defaults") {
                    UserDefaults.standard.removeObject(
                        forKey: Defaults.enhancementClaudeCodeCLIArgsKey)
                    cliArgs = Defaults.enhancementClaudeCodeCLIArgs
                }
                .buttonStyle(.bordered)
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
            case .anthropic, .openAI: return displayedProvider.modelChoices(including: modelText)
            case .ollama: return ollamaModels
            case .openRouter, .claudeCodeCLI: return []
            }
        }()
        if !models.isEmpty {
            HStack {
                Text("Model").dsSmallCaps()
                Picker("Model", selection: $modelText) {
                    ForEach(models, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                Spacer()
            }
        } else if displayedProvider == .openRouter {
            VStack(alignment: .leading, spacing: 6) {
                Text("Model (free-text)").dsSmallCaps()
                TextField(EnhancementProviderKind.openRouter.defaultModel, text: $modelText)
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
        let kind = displayedProvider
        let typedKey = apiKey
        do {
            let v = try await Self.verifyThenSave(
                typedKey: typedKey,
                makeProvider: { kind.makeProvider(apiKey: $0) },
                save: { try KeychainStore.saveAPIKey($0, for: kind) })
            // The user may have switched to another provider while the request ran.
            guard kind == displayedProvider else { return }
            if v.isValid && !typedKey.isEmpty {
                apiKey = ""
                apiKeyExisting = true
            }
            verifyStatus = v.isValid ? .valid : .invalid
            if v.isValid {
                verifyMessage = v.message ?? (kind == Defaults.enhancementProvider
                    ? "Connected" : "Connected · press Set as default to use it")
            } else {
                verifyMessage = v.message ?? "Verification failed"
            }
        } catch {
            guard kind == displayedProvider else { return }
            verifyStatus = .invalid
            verifyMessage = error.localizedDescription
        }
    }

    /// Verifies a typed key before saving it, so a bad key never replaces a saved one.
    /// An empty `typedKey` re-verifies the saved key (`makeProvider(nil)` reads the Keychain).
    static func verifyThenSave(
        typedKey: String,
        makeProvider: (String?) -> EnhancementProvider?,
        save: (String) throws -> Void
    ) async throws -> (isValid: Bool, message: String?) {
        guard let provider = makeProvider(typedKey.isEmpty ? nil : typedKey) else {
            return (false, "No key saved")
        }
        let v = await provider.verify()
        if v.isValid && !typedKey.isEmpty {
            try save(typedKey)
        }
        return v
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
