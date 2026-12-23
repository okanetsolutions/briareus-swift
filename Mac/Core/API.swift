// The client API (/api/v1) over HTTPS: one token, no cookies, no cache, no redirects. Only a GET that got no answer
// because the link dropped is tried again (ConnectivityLogic.swift), and identical GETs at once share one request.
import Foundation

// MARK: - Errors

struct APIError: Error, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case invalidAddress, invalidToken, redirected, nonJSON, incompatibleVersion, oversizedRequest
        case http        // status and message set
        case network     // could not reach or finish talking to the server; message says why
        case cancelled   // the screen that asked went away
    }
    var kind: Kind
    var status = 0
    var message: String?
    /// Seconds to wait; nil without a Retry-After header.
    var retryAfter: Double?
    /// The refusal's machine-readable `code` when the server gave one (`review_round_in_progress`, say); nil otherwise.
    var code: String?
    /// For a `.network` failure, the system's reason (a `URLError.Code` raw value), which says whether trying again at
    /// once may help (`readRetryDelay`); nil otherwise.
    var networkCode: Int?

    init(_ kind: Kind, status: Int = 0, message: String? = nil, retryAfter: Double? = nil, code: String? = nil) {
        self.kind = kind; self.status = status; self.message = message; self.retryAfter = retryAfter; self.code = code
    }
    static func refused(_ message: String) -> APIError { APIError(.http, status: 403, message: message) }

    var unauthorized: Bool { kind == .http && status == 401 }
    /// A 4xx is a definite refusal, as is the core's missing GitHub token (a 503 sent before anything was tried);
    /// anything else may have gone through.
    var isRefusal: Bool { kind == .http && ((status >= 400 && status < 500) || missingGithubToken != nil) }
    /// The core's 503 `no GitHub token for <repo>`: neither the project's GitHub account nor GITHUB_TOKEN is set, so
    /// waiting will not help until an admin assigns one. Only that status with exactly that message counts.
    var missingGithubToken: String? { kind == .http && status == 503 ? missingGithubTokenRepo(message) : nil }

    /// The server's own words where a screen shows them bare, except the missing GitHub token, which is explained.
    var serverMessage: String { missingGithubToken == nil ? message ?? description : description }

    /// What the user is told.
    var description: String {
        switch kind {
        case .invalidAddress: return "Enter an HTTPS server address, optionally ending in /api/v1, without credentials or query parameters."
        case .invalidToken: return "Paste the complete token the server printed when it was issued (npm run create-token)."
        case .redirected: return "The server redirected this request. Check the Cloudflare Access exception for /api/v1 and /api/v1/*."
        case .nonJSON: return "The server returned an unexpected response. Check that the client API is deployed and reachable through Cloudflare Access."
        case .incompatibleVersion: return "This server uses an unsupported client API version."
        case .oversizedRequest: return "This message exceeds the server’s 1 MiB request limit. Shorten it before sending."
        case .network: return message ?? "The server could not be reached."
        case .cancelled: return "Cancelled."
        case .http:
            if let repo = missingGithubToken { return missingGithubTokenText(repo) }
            if status == 401 { return "This token has expired or was revoked. Reconnect with a new token." }
            if status == 403 { return "Access denied: \(message ?? "")" }
            if status == 429 { return "The server is rate limiting requests. Updates will resume after a delay." }
            return "\(message ?? "Request failed") (HTTP \(status))"
        }
    }

    static func statusText(_ status: Int) -> String {
        switch status {
        case 400: return "bad request"; case 401: return "unauthorized"; case 403: return "forbidden"; case 404: return "not found"
        case 405: return "method not allowed"; case 408: return "request timeout"; case 409: return "conflict"; case 413: return "request too large"
        case 422: return "unprocessable entity"; case 429: return "too many requests"; case 500: return "internal server error"
        case 502: return "bad gateway"; case 503: return "service unavailable"; case 504: return "gateway timeout"
        default: return "request failed"
        }
    }
}

extension APIError: LocalizedError { var errorDescription: String? { description } }

// MARK: - Address

/// An HTTPS origin and the client API base beneath it.
struct ServerAddress: Equatable, Sendable {
    var baseURL: String
    var origin: String
    var host: String
    var port: Int   // 0 for the default

    init?(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8, trimmed.prefix(8).lowercased() == "https://" else { return nil }
        let rest = String(trimmed.dropFirst(8))
        if rest.contains("?") || rest.contains("#") { return nil }
        let authority: String, path: String
        if let slash = rest.firstIndex(of: "/") { authority = String(rest[..<slash]); path = String(rest[slash...]) }
        else { authority = rest; path = "" }
        if authority.isEmpty || authority.contains("@") { return nil }
        var host: String, port = 0
        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            host = String(authority[...close])
            let after = authority[authority.index(after: close)...]
            if after.hasPrefix(":") {
                guard let n = Int(after.dropFirst()), n >= 1, n <= 65535 else { return nil }
                port = n
            } else if !after.isEmpty { return nil }
        } else if let colon = authority.firstIndex(of: ":") {
            host = String(authority[..<colon])
            guard let n = Int(authority[authority.index(after: colon)...]), n >= 1, n <= 65535 else { return nil }
            port = n
        } else { host = authority }
        if host.isEmpty { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-.[]:_"))
        if host.unicodeScalars.contains(where: { !allowed.contains($0) || !$0.isASCII }) { return nil }
        host = host.lowercased()
        guard ["", "/", "/api/v1", "/api/v1/"].contains(path) else { return nil }
        if port == 443 { port = 0 }
        self.host = host; self.port = port
        origin = port != 0 ? "https://\(host):\(port)" : "https://\(host)"
        baseURL = origin + "/api/v1/"
    }
}

/// Whether a ▶ Run preview's Cloudflare Access service token (`GET /preview/access`) may go with a request to `url`: only
/// over HTTPS, to a host ending in `.` + `hostSuffix`, so the secret never reaches any other site.
func previewAccessApplies(url: String, hostSuffix: String) -> Bool {
    guard url.count > 8, url.prefix(8).lowercased() == "https://", !hostSuffix.isEmpty else { return false }
    let rest = url.dropFirst(8)
    var authority = String(rest.prefix { !"/?#".contains($0) })
    // Credentials in the address would let it name one host and reach another.
    if authority.contains("@") { return false }
    if let colon = authority.firstIndex(of: ":") { authority = String(authority[..<colon]) }
    while authority.hasSuffix(".") { authority.removeLast() }
    var suffix = hostSuffix.lowercased()
    if suffix.hasPrefix(".") { suffix.removeFirst() }
    let host = authority.lowercased()
    return !suffix.isEmpty && host.count > suffix.count + 1 && host.hasSuffix("." + suffix)
}

func apiTokenValid(_ token: String) -> Bool {
    guard token.hasPrefix("brm_"), token.utf8.count == 47 else { return false }
    return token.dropFirst(4).unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-") }
}

/// Seconds to wait from a Retry-After header, or nil when it cannot be read.
func retryAfterSeconds(_ value: String?, now: Date = Date()) -> Double? {
    guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
    if let seconds = Double(value), seconds.isFinite { return max(0, seconds) }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "GMT")
    f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    guard let when = f.date(from: value) else { return nil }
    return max(0, when.timeIntervalSince(now))
}

// MARK: - Transport

struct HTTPResponse: Sendable {
    var status: Int
    var contentType: String?
    var retryAfter: String?
    var body: Data
    var date: String? = nil
}

/// One round trip. Throws only when nothing was received, with the reason as the error's message.
protocol HTTPTransport: Sendable {
    func send(method: String, url: URL, headers: [String: String], body: Data?, timeout: TimeInterval) async throws -> HTTPResponse
    /// A GET whose body goes to a temporary file instead of memory; `body` is empty and the file is the caller's to move.
    func download(url: URL, headers: [String: String], timeout: TimeInterval) async throws -> (response: HTTPResponse, file: URL)
}

extension HTTPTransport {
    /// For a transport with no file downloads of its own (the tests'): the body read whole, then written out.
    func download(url: URL, headers: [String: String], timeout: TimeInterval) async throws -> (response: HTTPResponse, file: URL) {
        var r = try await send(method: "GET", url: url, headers: headers, body: nil, timeout: timeout)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try r.body.write(to: file)
        r.body = Data()
        return (r, file)
    }
}

/// URLSession with no cookies, no cache, no stored credentials and no redirects.
final class URLSessionTransport: NSObject, HTTPTransport, URLSessionTaskDelegate, @unchecked Sendable {
    /// The one every client shares. A URLSession holds its delegate until it is invalidated, so a transport made per
    /// client (each connect, restore or failed pairing) was never freed, along with its session and connection pool.
    static let shared = URLSessionTransport()

    /// Made in `init`, not lazily: every client's requests share it from many threads, and two first uses of a `lazy`
    /// property at once could each make (and leak) a session.
    private var session: URLSession!

    override init() {
        super.init()
        session = Self.makeSession(delegate: self)
    }

    private static func makeSession(delegate: URLSessionTaskDelegate) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCredentialStorage = nil
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.httpAdditionalHeaders = ["User-Agent": "Briareus-Mac/1.0"]
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func send(method: String, url: URL, headers: [String: String], body: Data?, timeout: TimeInterval) async throws -> HTTPResponse {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        request.httpBody = body
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError(.network, message: "The server could not be reached.") }
            return HTTPResponse(status: http.statusCode, contentType: http.value(forHTTPHeaderField: "Content-Type"),
                                retryAfter: http.value(forHTTPHeaderField: "Retry-After"), body: data,
                                date: http.value(forHTTPHeaderField: "Date"))
        } catch let error as URLError {
            if error.code == .cancelled { throw APIError(.cancelled) }
            throw URLSessionTransport.failure(error)
        }
    }

    func download(url: URL, headers: [String: String], timeout: TimeInterval) async throws -> (response: HTTPResponse, file: URL) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.httpShouldHandleCookies = false
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        do {
            let (temp, response) = try await session.download(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError(.network, message: "The server could not be reached.") }
            // URLSession deletes its file once this returns; it is moved somewhere that lasts.
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.moveItem(at: temp, to: file)
            return (HTTPResponse(status: http.statusCode, contentType: http.value(forHTTPHeaderField: "Content-Type"),
                                 retryAfter: http.value(forHTTPHeaderField: "Retry-After"), body: Data()), file)
        } catch let error as URLError {
            if error.code == .cancelled { throw APIError(.cancelled) }
            throw URLSessionTransport.failure(error)
        }
    }

    /// A request that got no answer, with the reason the user is told and the one the retry rule reads.
    static func failure(_ error: URLError) -> APIError {
        var e = APIError(.network, message: text(error))
        e.networkCode = error.code.rawValue
        return e
    }

    static func text(_ error: URLError) -> String {
        switch error.code {
        case .timedOut: return "The request timed out."
        case .cannotConnectToHost: return "Could not connect to the server."
        case .cannotFindHost, .dnsLookupFailed: return "The server address could not be found."
        case .networkConnectionLost: return "The connection with the server was interrupted."
        case .notConnectedToInternet: return "This Mac is not connected to the internet."
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot,
             .secureConnectionFailed: return "The server’s certificate could not be verified."
        case .cancelled: return "The request was cancelled."
        default: return error.localizedDescription
        }
    }
}

// MARK: - Client

final class APIClient: @unchecked Sendable {
    static let requestTimeout: TimeInterval = 30
    static let maxRequestBytes = 1_048_576
    static let uploadLimit = 500 * 1024 * 1024

    let address: ServerAddress
    private let token: String
    var transport: HTTPTransport

    private let clockLock = NSLock()
    private var clockReference: ServerTimeReference?
    /// GETs under way, shared by identical ones.
    let reads = SingleFlight<JSON>()
    /// Bumped as every write starts and ends, so a read asked for after one never joins a read that began before it
    /// ended and answers from before what the write changed.
    private var writes = 0
    private var writeEpoch: Int { clockLock.lock(); defer { clockLock.unlock() }; return writes }
    private func wrote() { clockLock.lock(); writes += 1; clockLock.unlock() }
    /// Scales the waits between a read's retries; the tests set it to 0.
    var retryScale: Double = 1

    /// Server time advanced by a continuous clock, independent of device clock skew or clock changes.
    var serverNow: Date? {
        clockLock.lock(); defer { clockLock.unlock() }
        return clockReference?.now()
    }

    private func observeServerTime(_ header: String?) {
        guard let reference = ServerTimeReference(header) else { return }
        clockLock.lock(); defer { clockLock.unlock() }
        clockReference = reference
    }

    /// The Authorization header's value, for a stream opened outside `send` (EventStream.swift).
    var authorization: String { "Bearer \(token)" }

    /// Fails with `.invalidToken` unless the token has the token shape.
    init(address: ServerAddress, token: String, transport: HTTPTransport = URLSessionTransport.shared) throws {
        guard apiTokenValid(token) else { throw APIError(.invalidToken) }
        self.address = address; self.token = token; self.transport = transport
    }

    private func send(method: String, url: String, contentType: String?, body: Data?, timeout: TimeInterval) async throws -> JSON {
        guard let u = URL(string: url) else { throw APIError(.invalidAddress) }
        var headers = ["Authorization": "Bearer \(token)", "Accept": "application/json"]
        if let contentType { headers["Content-Type"] = contentType }
        // No retries here: only `call` tries a GET again, and a write that got no answer may have gone through.
        let r = try await transport.send(method: method, url: u, headers: headers, body: body, timeout: timeout)
        observeServerTime(r.date)
        if r.status >= 300 && r.status < 400 { throw APIError(.redirected, status: r.status) }
        let type = r.contentType?.lowercased().split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) }
        let isJSON = type == "application/json"
        if r.status < 200 || r.status >= 300 {
            let payload = isJSON ? JSON.parse(r.body) : nil
            throw APIError(.http, status: r.status, message: payload?["error"].nonEmpty ?? APIError.statusText(r.status),
                           retryAfter: retryAfterSeconds(r.retryAfter), code: payload?["code"].nonEmpty)
        }
        guard isJSON, let json = JSON.parse(r.body) else { throw APIError(.nonJSON, status: r.status) }
        return json
    }

    private func request(_ path: String, method: String, body: JSON?, timeout: TimeInterval) async throws -> JSON {
        var data: Data?
        if let body {
            data = body.data
            if data!.count > APIClient.maxRequestBytes { throw APIError(.oversizedRequest) }
        }
        return try await send(method: method, url: address.baseURL + path, contentType: body != nil ? "application/json" : nil, body: data, timeout: timeout)
    }

    /// A file this server serves under its API that needs the token: its bytes, up to `limit`. Nil when `url` is not under
    /// this server's API at `prefix`.
    func serverFile(_ url: String, under prefix: String, limit: Int = 512 * 1024 * 1024) async throws -> Data? {
        guard url.hasPrefix(address.baseURL + prefix), let u = URL(string: url) else { return nil }
        let r = try await transport.send(method: "GET", url: u, headers: ["Authorization": "Bearer \(token)"], body: nil, timeout: 300)
        if r.status < 200 || r.status >= 300 { throw APIError(.http, status: r.status, message: APIError.statusText(r.status)) }
        if r.body.count > limit { throw APIError(.http, status: 413, message: "The file is too large to open here.") }
        return r.body
    }

    /// `GET /`: the token's own record and what the server can do.
    func discovery() async throws -> Discovery {
        let j = try await request("", method: "GET", body: nil, timeout: APIClient.requestTimeout)
        guard let d = Discovery(j) else { throw APIError(.nonJSON) }
        if d.version != 1 { throw APIError(.incompatibleVersion) }
        return d
    }
    /// `GET /openapi.json`, read into the routes the server has and who may call each.
    func catalog() async throws -> [Route] {
        let j = try await request("openapi.json", method: "GET", body: nil, timeout: APIClient.requestTimeout)
        guard let routes = Route.parse(j) else { throw APIError(.nonJSON) }
        return routes
    }

    /// The path and remaining arguments of a call, or a 400 before any network call.
    static func resolve(_ route: APIRoute, _ arguments: JSON) throws -> (path: String, rest: [String: JSON]) {
        var rest = arguments.object ?? [:]
        var path = ""
        var p = Substring(route.path)
        while let open = p.firstIndex(of: "{") {
            path += p[..<open]
            let close = p[open...].firstIndex(of: "}")!
            let arg = String(p[p.index(after: open)..<close])
            guard let value = urlValue(rest[arg] ?? .null, inPath: true) else {
                throw APIError(.http, status: 400, message: "Missing argument: \(arg)")
            }
            path += value
            rest.removeValue(forKey: arg)
            p = p[p.index(after: close)...]
        }
        path += p
        return (path, rest)
    }

    /// One call by name, on its route. `timeout` is for a call that answers only once its work is done; nil leaves the
    /// 30-second default. A name not in the table, or a missing path argument, is refused with a 400 before any network call.
    func call(_ name: String, _ arguments: JSON = [:], timeout: TimeInterval? = nil) async throws -> JSON {
        guard let route = APIRoute.named(name) else { throw APIError(.http, status: 400, message: "Unknown call") }
        var (path, rest) = try APIClient.resolve(route, arguments)
        var kept: String?
        if let filter = route.filter {
            kept = rest[filter]?.string
            rest.removeValue(forKey: filter)
        }
        let t = timeout ?? APIClient.requestTimeout
        var result: JSON
        if route.method == "GET" {
            path += APIClient.query(rest)
            let p = path
            result = try await reads.run("\(writeEpoch) \(t) \(p)") { [self] in try await read(p, timeout: t) }
        } else if route.method == "DELETE" {
            wrote(); defer { wrote() }
            path += APIClient.query(rest)
            result = try await request(path, method: route.method, body: nil, timeout: t)
        } else {
            wrote(); defer { wrote() }
            var sep = "?"
            for key in route.query {
                guard let arg = rest.removeValue(forKey: key), let value = APIClient.urlValue(arg, inPath: false) else { continue }
                path += "\(sep)\(APIClient.encode(key))=\(value)"
                sep = "&"
            }
            if let set = route.set { rest[set] = .bool(true) }
            result = try await request(path, method: route.method, body: route.body.map { rest[$0] ?? [:] } ?? .object(rest), timeout: t)
        }
        if let kept, let list = route.list, let filter = route.filter {
            result[list] = .array(result[list].items.filter { $0[filter].string == kept })
        }
        return result
    }

    /// A GET, tried again after a dropped or stalled link as `readRetryDelay` says.
    private func read(_ path: String, timeout: TimeInterval) async throws -> JSON {
        var attempt = 0
        while true {
            do { return try await request(path, method: "GET", body: nil, timeout: timeout) } catch let e as APIError {
                guard !Task.isCancelled, let wait = readRetryDelay(after: e, attempt: attempt) else { throw e }
                attempt += 1
                do { try await Task.sleep(nanoseconds: UInt64(max(wait * retryScale, 0) * 1_000_000_000)) } catch { throw APIError(.cancelled) }
            }
        }
    }

    /// A GET's arguments as a query string, "" when there are none. An array is a repeatable parameter: `project=a&project=b`.
    static func query(_ arguments: [String: JSON]) -> String {
        var out = "", sep = "?"
        for key in arguments.keys.sorted() {
            let arg = arguments[key]!
            for v in arg.array ?? [arg] {
                guard let value = APIClient.urlValue(v, inPath: false) else { continue }
                out += "\(sep)\(APIClient.encode(key))=\(value)"
                sep = "&"
            }
        }
        return out
    }

    /// A GET whose answer is a file (`repo_archive`), downloaded to a temporary file the caller then owns. A refusal
    /// throws as `call` does, with the server's `error` when it sent one.
    func download(_ name: String, _ arguments: JSON = [:], timeout: TimeInterval) async throws -> URL {
        guard let route = APIRoute.named(name), route.method == "GET" else { throw APIError(.http, status: 400, message: "Unknown call") }
        let (path, rest) = try APIClient.resolve(route, arguments)
        guard let u = URL(string: address.baseURL + path + APIClient.query(rest)) else { throw APIError(.invalidAddress) }
        let (r, file) = try await transport.download(url: u, headers: ["Authorization": "Bearer \(token)"], timeout: timeout)
        if r.status >= 200 && r.status < 300 { return file }
        defer { try? FileManager.default.removeItem(at: file) }
        if r.status >= 300 && r.status < 400 { throw APIError(.redirected, status: r.status) }
        let payload = (try? Data(contentsOf: file)).flatMap { JSON.parse($0) }
        throw APIError(.http, status: r.status, message: payload?["error"].nonEmpty ?? APIError.statusText(r.status),
                       retryAfter: retryAfterSeconds(r.retryAfter), code: payload?["code"].nonEmpty)
    }

    /// The text of a recorded voice note, sent with the content type it was recorded in.
    func transcribe(_ audio: Data, contentType: String = "audio/mp4") async throws -> String {
        // The server allows the transcription two minutes.
        let j = try await send(method: "POST", url: address.baseURL + "transcribe", contentType: contentType, body: audio, timeout: 150)
        guard let text = j["text"].string else { throw APIError(.nonJSON) }
        return text
    }

    /// Stores a file to attach to a message, as the Windows client's composer does: the bytes are the body and the name rides in the
    /// query. The answer is the id a message takes in `attachments`.
    func upload(name: String, bytes: Data) async throws -> String {
        let j = try await sendFile("upload", name: name, bytes: bytes, timeout: 120)
        guard let id = j["file"]["id"].nonEmpty else { throw APIError(.nonJSON) }
        return id
    }
    /// Publishes a file for a session: the answer's link downloads it without a token.
    func publish(session id: String, name: String, bytes: Data) async throws -> PublishedFile {
        let j = try await sendFile("publish_file", ["sessionId": .string(id)], name: name, bytes: bytes, timeout: 600)
        guard let file = PublishedFile(j) else { throw APIError(.nonJSON) }
        return file
    }
    private func sendFile(_ call: String, _ arguments: JSON = [:], name: String, bytes: Data, timeout: TimeInterval) async throws -> JSON {
        if bytes.count > APIClient.uploadLimit { throw APIError(.http, status: 413, message: "The file exceeds the server’s 500 MiB limit.") }
        guard let route = APIRoute.named(call) else { throw APIError(.http, status: 400, message: "Unknown call") }
        wrote(); defer { wrote() }
        let url = address.baseURL + (try APIClient.resolve(route, arguments).path) + "?name=" + APIClient.encode(name.isEmpty ? "file" : name)
        // Always octet-stream, whatever the file is: the server reads the raw body.
        return try await send(method: "POST", url: url, contentType: "application/octet-stream", body: bytes, timeout: timeout)
    }

    static func encode(_ s: String) -> String {
        var out = ""
        for b in s.utf8 {
            let c = Character(UnicodeScalar(b))
            if (b < 0x80 && (c.isLetter || c.isNumber)) || "-_.~".contains(c) { out.append(c) }
            else { out += String(format: "%%%02X", b) }
        }
        return out
    }
    /// A string or number as it goes in a URL, or nil for anything else (and for an empty string in a path).
    static func urlValue(_ v: JSON, inPath: Bool) -> String? {
        switch v {
        case .string(let s): return inPath && s.isEmpty ? nil : encode(s)
        case .number(let n):
            guard n.isFinite else { return nil }
            if n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
            return inPath ? nil : String(n)
        case .bool(let b): return inPath ? nil : (b ? "1" : "0")
        default: return nil
        }
    }
}
