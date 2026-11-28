import Foundation

/// Citation metadata, not page contents, verified claims, permissions or a new lookup.
enum AssistantCitations {
    /// The same normalization used for provider-reported source addresses.
    static func source(_ address: String) -> URL? {
        guard address.utf8.count <= 2048, var parts = URLComponents(string: address),
              ["https", "http"].contains(parts.scheme?.lowercased() ?? ""), parts.user == nil, parts.password == nil,
              parts.host?.isEmpty == false else { return nil }
        parts.queryItems = parts.queryItems?.filter { $0.name != "utm_source" || $0.value != "openai" }
        if parts.queryItems?.isEmpty == true { parts.queryItems = nil }
        return parts.url
    }

    /// Call only with format-validated speech, never serialized decisions or arguments.
    /// Only exact, previously reported pages can be carried forward. A URL prefix,
    /// unknown address or code example cannot supply citation provenance.
    static func reused(in speech: String, known: [URL]) -> [URL] {
        guard speech.utf8.count <= 32_768,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        var prose = speech
        for pattern in [#"(?s)```.*?(?:```|\z)"#, #"(?s)~~~.*?(?:~~~|\z)"#,
                        #"(?s)(`+).*?(?:\1|\z)"#, #"(?m)^(?: {4}|\t).*$"#] {
            guard let code = try? NSRegularExpression(pattern: pattern) else { return [] }
            prose = code.stringByReplacingMatches(in: prose, range: NSRange(prose.startIndex..., in: prose), withTemplate: " ")
        }
        let supplied = Set(known.prefix(128).compactMap { source($0.absoluteString) })
        var result: [URL] = []
        for match in detector.matches(in: prose, range: NSRange(prose.startIndex..., in: prose)) {
            guard let address = match.url?.absoluteString, let page = source(address),
                  supplied.contains(page), !result.contains(page) else { continue }
            result.append(page)
            if result.count == 8 { break }
        }
        return result
    }
}
