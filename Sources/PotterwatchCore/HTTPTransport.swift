import Foundation

public struct HTTPResponse: Sendable {
    public var status: Int
    /// Header names are lower-case.
    public var headers: [String: String]
    public var body: Data
    /// The final address, set only when every redirect on the way was permanent (301 or 308).
    public var permanentRedirectUrl: String?

    public init(
        status: Int,
        headers: [String: String] = [:],
        body: Data = Data(),
        permanentRedirectUrl: String? = nil
    ) {
        self.status = status
        self.headers = headers
        self.body = body
        self.permanentRedirectUrl = permanentRedirectUrl
    }
}

public protocol HTTPTransport: Sendable {
    func get(_ url: String, headers: [String: String]) async throws -> HTTPResponse
}

/// A transport that answers from a closure. Tests use it instead of the network.
public struct ScriptedTransport: HTTPTransport {
    public typealias Handler = @Sendable (_ url: String, _ headers: [String: String]) throws -> HTTPResponse

    private let handler: Handler

    public init(_ handler: @escaping Handler) {
        self.handler = handler
    }

    public func get(_ url: String, headers: [String: String]) async throws -> HTTPResponse {
        try handler(url, headers)
    }
}

/// The real network.
public struct URLSessionTransport: HTTPTransport {
    public init() {}

    public func get(_ url: String, headers: [String: String]) async throws -> HTTPResponse {
        guard let target = URL(string: url) else { throw FeedFetchError.badUrl }
        var request = URLRequest(
            url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Potterwatch/1.0", forHTTPHeaderField: "User-Agent")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let tracker = RedirectTracker()
        let (data, response) = try await URLSession.shared.data(for: request, delegate: tracker)
        guard let http = response as? HTTPURLResponse else { throw FeedFetchError.http(0) }
        var lowered: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String {
                lowered[name.lowercased()] = value
            }
        }
        return HTTPResponse(
            status: http.statusCode, headers: lowered, body: data,
            permanentRedirectUrl: tracker.permanentUrl)
    }
}

private final class RedirectTracker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var allPermanent = true
    private var last: String?

    var permanentUrl: String? {
        lock.withLock { allPermanent ? last : nil }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        lock.withLock {
            if response.statusCode != 301 && response.statusCode != 308 { allPermanent = false }
            last = request.url?.absoluteString
        }
        return request
    }
}
