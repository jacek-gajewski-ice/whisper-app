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
