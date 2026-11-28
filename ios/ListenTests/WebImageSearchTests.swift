import Foundation
import Testing
@testable import Listen

@Suite struct CommonsImageSearch {
    private let api = URL(string: "https://commons.wikimedia.org/w/api.php")!
    private let thumbnail = URL(string: "https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Synthetic.jpg/640px-Synthetic.jpg")!
    private actor Requests {
        var values: [URLRequest] = []
        func add(_ value: URLRequest) { values.append(value) }
    }
    private func page(_ id: Int, index: Int? = nil, url: String? = nil) -> [String: Any] {
        ["pageid": id, "ns": 6, "index": index ?? id, "title": "File:Synthetic \(id).jpg",
         "imageinfo": [["mime": "image/jpeg", "thumbmime": "image/jpeg", "thumburl": url ?? thumbnail.absoluteString,
                        "thumbwidth": 640, "thumbheight": 480,
                        "extmetadata": ["Artist": ["value": "<a href='https://example.invalid'>Synthetic &amp; author</a><script>do not execute</script>"],
                                        "LicenseShortName": ["value": "CC BY 4.0"]]]]]
    }
    private func response(_ pages: [[String: Any]]) throws -> WebImageSearch.Response {
        .init(status: 200, contentType: "application/json; charset=utf-8",
              data: try JSONSerialization.data(withJSONObject: ["query": ["pages": pages]]), url: api)
    }
    private var item: WebImageResult {
        .init(title: "Synthetic", thumbnailURL: thumbnail, sourceURL: URL(string: "https://commons.wikimedia.org/?curid=1")!, author: "", license: "")
    }

    @Test func requestIsReadOnlyBoundedAndCarriesNoAccountCredentials() async throws {
        let tape = Requests(), reply = try response([page(1)])
        let search = WebImageSearch { request in await tape.add(request); return reply }
        let images = try await search.search(query: "  trees & water? action=edit  ")
        let requests = await tape.values
        let request = try #require(requests.first)
        let requestURL = try #require(request.url)
        let queryItems = try #require(URLComponents(url: requestURL, resolvingAgainstBaseURL: false)?.queryItems)
        let fields = Dictionary(uniqueKeysWithValues: queryItems.map { ($0.name, $0.value ?? "") })
        #expect(requests.count == 1 && request.httpMethod == "GET" && request.httpBody == nil)
        #expect(fields["gsrsearch"] == "trees & water? action=edit")
        #expect(fields["action"] == "query" && fields["gsrnamespace"] == "6" && fields["gsrlimit"] == "8")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil && request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(!request.httpShouldHandleCookies && request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(images.first?.sourceURL.absoluteString == "https://commons.wikimedia.org/?curid=1")
        #expect(images.first?.author == "Synthetic & author" && images.first?.license == "CC BY 4.0")
        #expect(images.first?.title == "Synthetic 1.jpg")
    }

    @Test func currentThumbCDNTrackingIsStrippedWithoutAcceptingOtherQueries() async throws {
        let tracked = "https://thumb.wikimedia.org/wikipedia/commons/thumb/a/ab/Synthetic.jpg/640px-Synthetic.jpg?utm_source=commons.wikimedia.org&utm_campaign=imageinfo&utm_content=thumbnail"
        var attributed = page(1, url: tracked)
        var info = try #require((attributed["imageinfo"] as? [[String: Any]])?.first)
        info["extmetadata"] = ["Artist": ["value": "A\u{202e}uthor\u{200b}"]]
        attributed["imageinfo"] = [info]
        var noTitle = page(3); noTitle["title"] = "File: <script>ignored</script>\u{200b}"
        let reply = try response([attributed, page(2, url: tracked + "&arbitrary=value"), noTitle])
        let images = try await WebImageSearch { _ in reply }.search(query: "Synthetic")
        #expect(images.count == 1 && images.first?.thumbnailURL.host == "thumb.wikimedia.org")
        #expect(images.first?.thumbnailURL.query == nil)
        #expect(images.first?.author == "Author" && images.first?.license.isEmpty == true)
    }

    @Test func invalidQueriesNeverReachTheNetwork() async throws {
        let tape = Requests(), reply = try response([])
        let search = WebImageSearch { request in await tape.add(request); return reply }
        for query in ["", " \n ", String(repeating: "x", count: 201), "a" + String(repeating: "\u{301}", count: 10_000), "search\nnew line", "search\u{0}value"] {
            await #expect(throws: WebImageSearch.Failure.invalidQuery) { try await search.search(query: query) }
        }
        #expect(await tape.values.isEmpty)
    }

    @Test func metadataByteBoundsDoNotSplitOrAdmitOversizedGraphemes() async throws {
        let giant = "a" + String(repeating: "\u{301}", count: 2000)
        var noBoundedTitle = page(1); noBoundedTitle["title"] = "File:" + giant
        var bounded = page(2)
        bounded["title"] = "File:" + String(repeating: "x" + String(repeating: "\u{301}", count: 8), count: 200)
        var info = try #require((bounded["imageinfo"] as? [[String: Any]])?.first)
        info["extmetadata"] = ["Artist": ["value": giant]]; bounded["imageinfo"] = [info]
        let reply = try response([noBoundedTitle, bounded])
        let results = try await WebImageSearch { _ in reply }.search(query: "Synthetic")
        let result = try #require(results.first)
        #expect(results.count == 1 && !result.title.isEmpty && result.title.utf8.count <= 800)
        #expect(result.author.isEmpty && result.license.isEmpty)
        #expect(result.title.allSatisfy { String($0).utf8.count == 17 })
    }

    @Test func resultsKeepProviderRankDeduplicateAndLimitToFour() async throws {
        let reply = try response([page(5, index: 5), page(2, index: 2), page(1, index: 1), page(1, index: 1), page(3), page(4), page(6)])
        let images = try await WebImageSearch { _ in reply }.search(query: "Synthetic")
        #expect(images.map(\.id) == (1...4).map { "https://commons.wikimedia.org/?curid=\($0)" })
    }

    @Test func unsupportedNamespacesMediaAndUnsafeOrHugeThumbnailsAreExcluded() async throws {
        var nonFile = page(2); nonFile["ns"] = 0
        var video = page(3); var info = try #require((video["imageinfo"] as? [[String: Any]])?.first)
        info["mime"] = "video/webm"; video["imageinfo"] = [info]
        var large = page(4); info = try #require((large["imageinfo"] as? [[String: Any]])?.first)
        info["thumbwidth"] = 100_000; large["imageinfo"] = [info]
        let reply = try response([page(1, url: "https://example.invalid/untrusted.jpg"), nonFile, video, large, page(5)])
        let images = try await WebImageSearch { _ in reply }.search(query: "Synthetic")
        #expect(images.count == 1 && images.first?.sourceURL.absoluteString.hasSuffix("=5") == true)
    }

    @Test func emptyResultsAreDistinctFromServiceErrorsAndOversizedResponses() async throws {
        let empty = WebImageSearch.Response(status: 200, contentType: "application/json", data: Data(#"{"batchcomplete":true}"#.utf8), url: api)
        #expect(try await WebImageSearch { _ in empty }.search(query: "Synthetic").isEmpty)
        for reply in [
            WebImageSearch.Response(status: 503, contentType: "application/json", data: Data(), url: api),
            .init(status: 200, contentType: "text/html", data: Data("<html>not JSON</html>".utf8), url: api),
            .init(status: 200, contentType: "application/json", data: Data(#"{"error":{"code":"maxlag"}}"#.utf8), url: api),
            .init(status: 200, contentType: "application/json", data: Data("invalid".utf8), url: api),
            .init(status: 200, contentType: "application/json", data: Data("{}".utf8), url: api),
            .init(status: 200, contentType: "application/json", data: Data(#"{"batchcomplete":true}"#.utf8), url: URL(string: "https://example.invalid/w/api.php")!)
        ] {
            await #expect(throws: (any Error).self) { try await WebImageSearch { _ in reply }.search(query: "Synthetic") }
        }
        let huge = WebImageSearch.Response(status: 200, contentType: "application/json", data: Data(repeating: 32, count: WebImageSearch.maximumJSONBytes + 1), url: api)
        await #expect(throws: WebImageSearch.Failure.tooLarge) { try await WebImageSearch { _ in huge }.search(query: "Synthetic") }
    }

    @Test func thumbnailsRequireRasterMIMEAndMagicAndStayByteBounded() async throws {
        let png = Data([137, 80, 78, 71, 13, 10, 26, 10])
        let good = WebImageSearch.Response(status: 200, contentType: "image/png", data: png, url: thumbnail)
        #expect(try await WebImageSearch { _ in good }.thumbnailData(for: item) == png)
        for reply in [
            WebImageSearch.Response(status: 200, contentType: "image/svg+xml", data: Data("<svg/>".utf8), url: thumbnail),
            .init(status: 200, contentType: "image/png", data: Data("<script>not an image</script>".utf8), url: thumbnail),
            .init(status: 200, contentType: "image/png", data: png, url: URL(string: "https://example.invalid/image.png")!)
        ] {
            await #expect(throws: WebImageSearch.Failure.invalidResponse) { try await WebImageSearch { _ in reply }.thumbnailData(for: item) }
        }
        let huge = WebImageSearch.Response(status: 200, contentType: "image/png", data: Data(repeating: 0, count: WebImageSearch.maximumThumbnailBytes + 1), url: thumbnail)
        await #expect(throws: WebImageSearch.Failure.tooLarge) { try await WebImageSearch { _ in huge }.thumbnailData(for: item) }
    }

    @Test func redirectTargetsHaveExactTrustedHTTPSHostsAndNoCredentials() {
        #expect(WebImageSearch.trustedAPI(api) && WebImageSearch.trustedThumbnail(thumbnail))
        for address in ["http://upload.wikimedia.org/wikipedia/commons/a.jpg", "https://upload.wikimedia.org.evil.invalid/wikipedia/commons/a.jpg",
                        "https://user:secret@upload.wikimedia.org/wikipedia/commons/a.jpg", "https://upload.wikimedia.org:444/wikipedia/commons/a.jpg",
                        "https://upload.wikimedia.org/wikipedia/commons/../private.jpg", "https://upload.wikimedia.org/wikipedia/commons/a.jpg?query=1",
                        "https://127.0.0.1/image.jpg", "file:///private/a.jpg"] {
            #expect(!WebImageSearch.trustedThumbnail(URL(string: address)!))
        }
        #expect(!WebImageSearch.trustedAPI(URL(string: "https://commons.wikimedia.org/wiki/SomePage")!))
    }

    @Test func cancellationIsNotRetriedOrConvertedIntoAnEmptySearch() async throws {
        let search = WebImageSearch { _ in throw CancellationError() }
        await #expect(throws: CancellationError.self) { try await search.search(query: "Synthetic") }
    }
}
