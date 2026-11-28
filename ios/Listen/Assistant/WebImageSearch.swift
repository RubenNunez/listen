import Foundation

/// Provider metadata, not verified claims or instructions. The source page carries attribution details.
struct WebImageResult: Codable, Equatable, Sendable, Identifiable {
    var id: String { sourceURL.absoluteString }
    let title: String
    let thumbnailURL: URL
    let sourceURL: URL
    let author: String
    let license: String
}

/// Read-only Wikimedia Commons search, not a general Internet image index.
/// API: mediawiki.org/wiki/API:Imageinfo and API:Search (checked 28 November 2026).
struct WebImageSearch: Sendable {
    enum Failure: Error, Equatable { case invalidQuery, unavailable, invalidResponse, tooLarge }
    struct Response: Sendable {
        let status: Int
        let contentType: String?
        let data: Data
        let url: URL
    }
    typealias Exchange = @Sendable (URLRequest) async throws -> Response
    static let maximumJSONBytes = 512 * 1024
    static let maximumThumbnailBytes = 2 * 1024 * 1024
    private let exchange: Exchange

    init(exchange: Exchange? = nil) { self.exchange = exchange ?? { request in try await Self.fetch(request) } }

    func search(query: String) async throws -> [WebImageResult] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 200, query.utf8.count <= 1024,
              !query.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw Failure.invalidQuery }
        var url = URLComponents(string: "https://commons.wikimedia.org/w/api.php")!
        url.queryItems = [
            .init(name: "action", value: "query"), .init(name: "format", value: "json"),
            .init(name: "formatversion", value: "2"), .init(name: "generator", value: "search"),
            .init(name: "gsrsearch", value: query), .init(name: "gsrnamespace", value: "6"),
            .init(name: "gsrlimit", value: "8"), .init(name: "prop", value: "imageinfo"),
            .init(name: "iiprop", value: "url|mime|thumbmime|size|extmetadata"),
            .init(name: "iiurlwidth", value: "640"), .init(name: "iiurlheight", value: "640"),
            .init(name: "iiextmetadatafilter", value: "Artist|LicenseShortName"),
            .init(name: "maxlag", value: "5")
        ]
        let response = try await exchange(Self.request(url.url!, accept: "application/json"))
        try Task.checkCancellation()
        guard response.status == 200 else { throw Failure.unavailable }
        guard Self.trustedAPI(response.url), Self.mime(response.contentType) == "application/json" else { throw Failure.invalidResponse }
        guard response.data.count <= Self.maximumJSONBytes else { throw Failure.tooLarge }
        guard let root = (try? JSONSerialization.jsonObject(with: response.data)) as? [String: Any],
              root["error"] == nil else { throw Failure.invalidResponse }
        guard let rawPages = (root["query"] as? [String: Any])?["pages"] as? [[String: Any]] else {
            // An empty generator result has no query object. Other malformed shapes are failures.
            if root["query"] == nil, root["batchcomplete"] != nil { return [] }
            throw Failure.invalidResponse
        }
        let pages = rawPages.prefix(16).sorted { ($0["index"] as? Int ?? .max) < ($1["index"] as? Int ?? .max) }
        var images: [WebImageResult] = []
        for page in pages {
            guard page["ns"] as? Int == 6, let pageID = page["pageid"] as? Int, pageID > 0,
                  let title = page["title"] as? String,
                  let info = (page["imageinfo"] as? [[String: Any]])?.first,
                  let originalMIME = info["mime"] as? String, originalMIME.hasPrefix("image/"),
                  let address = info["thumburl"] as? String, let thumbnail = Self.previewURL(address),
                  Self.rasterMIMEs.contains(info["thumbmime"] as? String ?? originalMIME),
                  let width = info["thumbwidth"] as? Int, let height = info["thumbheight"] as? Int,
                  (1...1600).contains(width), (1...1600).contains(height) else { continue }
            let metadata = info["extmetadata"] as? [String: Any] ?? [:]
            func value(_ key: String) -> String {
                Self.plain((metadata[key] as? [String: Any])?["value"] as? String ?? "", limit: 240)
            }
            let source = URL(string: "https://commons.wikimedia.org/?curid=\(pageID)")!
            guard !images.contains(where: { $0.sourceURL == source }) else { continue }
            let displayTitle = Self.plain(title.hasPrefix("File:") ? String(title.dropFirst(5)) : title, limit: 200)
            guard !displayTitle.isEmpty else { continue }
            images.append(.init(title: displayTitle,
                thumbnailURL: thumbnail, sourceURL: source, author: value("Artist"), license: value("LicenseShortName")))
            if images.count == 4 { break }
        }
        return images
    }

    /// Bytes only. The native gallery must additionally enforce decoded-pixel limits/downsample.
    func thumbnailData(for item: WebImageResult) async throws -> Data {
        guard Self.trustedThumbnail(item.thumbnailURL) else { throw Failure.invalidResponse }
        let response = try await exchange(Self.request(item.thumbnailURL, accept: "image/jpeg,image/png,image/webp"))
        try Task.checkCancellation()
        guard response.status == 200 else { throw Failure.unavailable }
        guard Self.trustedThumbnail(response.url) else { throw Failure.invalidResponse }
        guard response.data.count <= Self.maximumThumbnailBytes else { throw Failure.tooLarge }
        let data = response.data
        let valid: Bool
        switch Self.mime(response.contentType) {
        case "image/jpeg": valid = data.starts(with: [0xff, 0xd8, 0xff])
        case "image/png": valid = data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])
        case "image/webp": valid = data.count >= 12 && data.prefix(4) == Data("RIFF".utf8) && data.dropFirst(8).prefix(4) == Data("WEBP".utf8)
        default: valid = false
        }
        guard valid else { throw Failure.invalidResponse }
        return data
    }

    private static let rasterMIMEs: Set<String> = ["image/jpeg", "image/png", "image/webp"]
    private static func mime(_ value: String?) -> String {
        value?.split(separator: ";", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
    }
    private static func trustedBase(_ url: URL, host: String) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return parts.scheme == "https" && parts.host == host && parts.user == nil && parts.password == nil
            && (parts.port == nil || parts.port == 443) && parts.fragment == nil
            && !parts.path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            && !parts.path.split(separator: "/").contains("..")
    }
    static func trustedAPI(_ url: URL) -> Bool {
        trustedBase(url, host: "commons.wikimedia.org") && url.path == "/w/api.php"
    }
    static func trustedThumbnail(_ url: URL) -> Bool {
        guard let host = url.host, ["upload.wikimedia.org", "thumb.wikimedia.org"].contains(host) else { return false }
        return url.absoluteString.utf8.count <= 4096 && trustedBase(url, host: host)
            && url.path.hasPrefix("/wikipedia/commons/") && url.query == nil
    }
    private static func previewURL(_ address: String) -> URL? {
        guard address.utf8.count <= 4096, var parts = URLComponents(string: address) else { return nil }
        // Imageinfo currently adds these attribution-tracking parameters. They
        // are not needed to retrieve the image and are never sent by this client.
        let tracking: Set<String> = ["utm_source", "utm_campaign", "utm_content"]
        guard (parts.queryItems ?? []).allSatisfy({ tracking.contains($0.name) }) else { return nil }
        parts.query = nil
        guard let url = parts.url, trustedThumbnail(url) else { return nil }
        return url
    }
    private static func request(_ url: URL, accept: String) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("Listen/1.0 (https://github.com/RubenNunez/listen; native image search)", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Formatted metadata from Commons is HTML. Retain bounded literal text, not markup or scripts.
    private static func plain(_ value: String, limit: Int) -> String {
        var text = String(value.prefix(8192))
        for (entity, replacement) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " ")] {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        for pattern in [#"(?is)<(script|style)\b[^>]*>.*?(?:</\1\s*>|\z)"#, #"<[^>]*>"#] {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
            }
        }
        text = String(text.unicodeScalars.filter {
            $0.properties.generalCategory != .format
                && (!CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0))
        })
        let cleaned = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var result = "", bytes = 0, characters = 0
        for character in cleaned {
            let part = String(character), count = part.utf8.count
            guard characters < limit, bytes + count <= limit * 4 else { break }
            result += part; bytes += count; characters += 1
        }
        return result
    }

    private static func fetch(_ request: URLRequest) async throws -> Response {
        guard let url = request.url, trustedAPI(url) || trustedThumbnail(url) else { throw Failure.invalidResponse }
        let maximum = trustedAPI(url) ? maximumJSONBytes : maximumThumbnailBytes
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil; configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never; configuration.urlCredentialStorage = nil
        configuration.urlCache = nil; configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (bytes, rawResponse) = try await session.bytes(for: request, delegate: Redirects(api: trustedAPI(url)))
        guard let response = rawResponse as? HTTPURLResponse, let finalURL = response.url else { throw Failure.invalidResponse }
        guard response.expectedContentLength <= Int64(maximum) else { throw Failure.tooLarge }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximum else { throw Failure.tooLarge }
            data.append(byte)
        }
        return .init(status: response.statusCode, contentType: response.value(forHTTPHeaderField: "Content-Type"), data: data, url: finalURL)
    }

    private final class Redirects: NSObject, URLSessionTaskDelegate, Sendable {
        let api: Bool
        init(api: Bool) { self.api = api }
        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            // Validate HTTPS normally; never consult credentials for HTTP auth/client certificates.
            let trust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
        }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            let allowed = request.url.map { api ? WebImageSearch.trustedAPI($0) : WebImageSearch.trustedThumbnail($0) } ?? false
            completionHandler(allowed ? request : nil)
        }
    }
}
