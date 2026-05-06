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
