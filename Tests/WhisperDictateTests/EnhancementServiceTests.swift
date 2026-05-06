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
        #expect(mock.calls.count == 2)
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

    @Test func cancellation_during_retry_sleep_maps_to_cancelled() async {
        let mock = MockProvider()
        // Trigger one retry, then cancel mid-sleep.
        mock.outcomes = [.failure(.serverError(503, "")), .success("Hi.")]
        // Use a long enough retry delay that we can cancel during the sleep.
        let service = EnhancementService(retryInitialDelay: 0.5)

        let task = Task {
            try await service.enhance(
                rawText: "raw", prompt: CustomPrompt(title: "t", systemText: "s", icon: "x"),
                provider: mock, kind: .anthropic, model: "m",
                selectedText: nil, clipboardText: nil, dictionaryRules: []
            )
        }

        // Give the first provider call time to fail and start the retry sleep,
        // then cancel.
        try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
        task.cancel()

        do {
            _ = try await task.value
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            #expect(err == .cancelled)
        } catch { Issue.record("unexpected: \(error)") }
    }
}
