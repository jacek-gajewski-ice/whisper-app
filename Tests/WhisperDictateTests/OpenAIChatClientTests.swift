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

    @Test func omits_temperature_for_gpt6_family() async throws {
        URLProtocolStub.stub(json: okJSON("ok"))
        let client = OpenAIChatClient.openAI(apiKey: "k", session: .stubbed())
        _ = try await client.enhance(systemMessage: "s", userMessage: "u", model: "gpt-6-luna")
        let req = try #require(URLProtocolStub.requests.last)
        let body = try JSONSerialization.jsonObject(with: req.bodyStreamData()) as! [String: Any]
        #expect(body["temperature"] == nil)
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
