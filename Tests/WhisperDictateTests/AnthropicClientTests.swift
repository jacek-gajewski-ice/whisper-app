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
        // Two stubs: #expect(throws:) consumes the first by calling the closure
        // exactly once; the do/catch below consumes the second to inspect the
        // case payload (swift-testing does not expose the thrown error from
        // #expect(throws:)).
        URLProtocolStub.stub(json: #"{"error":"unauthorized"}"#, status: 401)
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

    @Test func stop_reason_max_tokens_maps_to_truncated_invalidResponse() async {
        URLProtocolStub.stub(json: #"{"content":[{"type":"text","text":"Half a sen"}],"stop_reason":"max_tokens"}"#)
        let client = AnthropicClient(apiKey: "k", session: .stubbed())
        do {
            _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "m")
            Issue.record("expected throw")
        } catch let err as EnhancementError {
            if case .invalidResponse(let msg) = err { #expect(msg.contains("truncated")) }
            else { Issue.record("unexpected: \(err)") }
        } catch { Issue.record("unexpected: \(error)") }
    }

    @Test func stop_reason_end_turn_returns_text() async throws {
        URLProtocolStub.stub(json: #"{"content":[{"type":"text","text":"Done."}],"stop_reason":"end_turn"}"#)
        let client = AnthropicClient(apiKey: "k", session: .stubbed())
        let out = try await client.enhance(systemMessage: "s", userMessage: "u", model: "m")
        #expect(out == "Done.")
    }

    @Test func verify_accepts_max_tokens_stop() async {
        // verify() asks for 1 token, so a real probe always stops on max_tokens.
        URLProtocolStub.stub(json: #"{"content":[{"type":"text","text":"p"}],"stop_reason":"max_tokens"}"#)
        let client = AnthropicClient(apiKey: "k", session: .stubbed())
        let v = await client.verify()
        #expect(v.isValid)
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
