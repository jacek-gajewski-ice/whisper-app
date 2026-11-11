import Testing
import Foundation
@testable import WhisperDictate

// Every cloud-kind test passes an explicit key so the login Keychain is never read.
struct ProviderFactoryTests {
    @Test func anthropic_with_key_builds_anthropic_client() throws {
        let client = try #require(EnhancementProviderKind.anthropic.makeProvider(apiKey: "sk-test") as? AnthropicClient)
        #expect(client.apiKey == "sk-test")
        #expect(client.timeoutSeconds == Defaults.enhancementTimeout(for: .anthropic))
    }

    @Test func openAI_with_key_builds_openai_endpoint_client() throws {
        let client = try #require(EnhancementProviderKind.openAI.makeProvider(apiKey: "sk-test") as? OpenAIChatClient)
        #expect(client.apiKey == "sk-test")
        #expect(client.baseURL == URL(string: "https://api.openai.com/v1"))
        #expect(client.timeoutSeconds == Defaults.enhancementTimeout(for: .openAI))
    }

    @Test func openRouter_with_key_builds_openrouter_endpoint_client() throws {
        let client = try #require(EnhancementProviderKind.openRouter.makeProvider(apiKey: "sk-test") as? OpenAIChatClient)
        #expect(client.apiKey == "sk-test")
        #expect(client.baseURL == URL(string: "https://openrouter.ai/api/v1"))
        #expect(client.timeoutSeconds == Defaults.enhancementTimeout(for: .openRouter))
    }

    @Test(arguments: [EnhancementProviderKind.anthropic, .openAI, .openRouter])
    func cloud_kind_with_empty_key_yields_nil(kind: EnhancementProviderKind) {
        #expect(kind.makeProvider(apiKey: "") == nil)
    }

    @Test func ollama_builds_without_key() throws {
        let client = try #require(EnhancementProviderKind.ollama.makeProvider() as? OllamaClient)
        #expect(client.baseURL == URL(string: Defaults.enhancementOllamaBaseURL))
        #expect(client.timeoutSeconds == Defaults.enhancementTimeout(for: .ollama))
    }

    @Test func claudeCodeCLI_builds_without_key() throws {
        let client = try #require(EnhancementProviderKind.claudeCodeCLI.makeProvider() as? ClaudeCodeCLIClient)
        #expect(client.args == Defaults.enhancementClaudeCodeCLIArgs)
        #expect(client.timeoutSeconds == Defaults.enhancementTimeout(for: .claudeCodeCLI))
    }
}

@Suite struct ProviderModelListTests {
    @Test func each_listed_provider_offers_its_default_without_duplicates_or_blanks() {
        for kind in EnhancementProviderKind.allCases where !kind.hardcodedModels.isEmpty {
            let models = kind.hardcodedModels
            #expect(models.contains(kind.defaultModel), "\(kind) default not in its list")
            #expect(Set(models).count == models.count, "\(kind) list has duplicates")
            #expect(!models.contains(""), "\(kind) list has an empty id")
        }
    }

    @Test func an_unlisted_stored_model_is_appended_so_the_picker_shows_it() {
        let kind = EnhancementProviderKind.openAI
        #expect(kind.modelChoices(including: kind.defaultModel) == kind.hardcodedModels)
        #expect(kind.modelChoices(including: "") == kind.hardcodedModels)
        #expect(kind.modelChoices(including: "gpt-4.1-mini") == kind.hardcodedModels + ["gpt-4.1-mini"])
    }
}
