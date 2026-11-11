import Testing
@testable import WhisperDictate

// Exercises the verify-then-save order with stubs only: no Keychain, no network.
@MainActor
@Suite struct AIProvidersPanelVerifyTests {

    final class Log { var events: [String] = [] }

    struct StubProvider: EnhancementProvider {
        let valid: Bool
        let log: Log
        func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String { "" }
        func verify() async -> (isValid: Bool, message: String?) {
            log.events.append("verify")
            return (valid, valid ? nil : "bad key")
        }
    }

    @Test func valid_typed_key_is_saved_once_after_verify() async throws {
        let log = Log()
        var requestedKey: String??
        let v = try await AIProvidersPanel.verifyThenSave(
            typedKey: "sk-new",
            makeProvider: { requestedKey = $0; return StubProvider(valid: true, log: log) },
            save: { log.events.append("save:\($0)") })
        #expect(v.isValid)
        #expect(requestedKey == .some("sk-new"))
        #expect(log.events == ["verify", "save:sk-new"])
    }

    @Test func invalid_typed_key_is_never_saved() async throws {
        let log = Log()
        let v = try await AIProvidersPanel.verifyThenSave(
            typedKey: "sk-typo",
            makeProvider: { _ in StubProvider(valid: false, log: log) },
            save: { log.events.append("save:\($0)") })
        #expect(!v.isValid)
        #expect(v.message == "bad key")
        #expect(log.events == ["verify"])
    }

    @Test func empty_field_verifies_saved_key_and_saves_nothing() async throws {
        let log = Log()
        var requestedKey: String?? = .none
        let v = try await AIProvidersPanel.verifyThenSave(
            typedKey: "",
            makeProvider: { requestedKey = $0; return StubProvider(valid: true, log: log) },
            save: { log.events.append("save:\($0)") })
        #expect(v.isValid)
        #expect(requestedKey == .some(nil))
        #expect(log.events == ["verify"])
    }

    @Test func no_provider_reports_no_key_saved() async throws {
        var saved = false
        let v = try await AIProvidersPanel.verifyThenSave(
            typedKey: "",
            makeProvider: { _ in nil },
            save: { _ in saved = true })
        #expect(!v.isValid)
        #expect(v.message == "No key saved")
        #expect(!saved)
    }
}
