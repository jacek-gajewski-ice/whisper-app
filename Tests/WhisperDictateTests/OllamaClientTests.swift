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
        // Override Ollama's 2048-token default; truncation breaks instruction-following
        // on our seeded prompts.
        #expect(opts?["num_ctx"] as? Int == 8192)
        #expect(opts?["num_predict"] as? Int == -1)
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
