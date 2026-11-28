import Foundation
import Testing
@testable import Listen

@Suite struct CitationProvenance {
    let page = URL(string: "https://example.com/reference")!

    @Test func exactReportedLinksAreDistinctFromUnknownPrefixesAndQueries() {
        let text = "Claim ([source](https://example.com/reference?utm_source=openai)). "
            + "Again https://example.com/reference. Other https://example.com/reference-other "
            + "and https://example.net/unreported."
        #expect(AssistantCitations.reused(in: text, known: [page]) == [page])
        #expect(AssistantCitations.reused(in: "https://example.com/reference?new=claim", known: [page]).isEmpty)
        #expect(AssistantCitations.reused(in: "https://example.com/reference-other", known: [page]).isEmpty)
    }

    @Test func formattedCodeDoesNotReportACitation() {
        for text in ["`curl https://example.com/reference`", "``curl `x` https://example.com/reference``",
                     "```sh\ncurl https://example.com/reference\n```", "~~~sh\nhttps://example.com/reference\n~~~",
                     "    curl https://example.com/reference", "\tcurl https://example.com/reference",
                     "`unclosed https://example.com/reference"] {
            #expect(AssistantCitations.reused(in: text, known: [page]).isEmpty)
        }
        #expect(AssistantCitations.reused(in: "`ignored` Source: https://example.com/reference.", known: [page]) == [page])
    }

    @Test func inputsAndResultsStayBoundedAndNoNetworkIsNeeded() {
        let pages = (0..<12).map { URL(string: "https://example.com/page-\($0)")! }
        #expect(AssistantCitations.reused(in: pages.map(\.absoluteString).joined(separator: " "), known: pages) == Array(pages.prefix(8)))
        #expect(AssistantCitations.reused(in: String(repeating: "x", count: 32_769), known: [page]).isEmpty)
        #expect(AssistantCitations.reused(in: page.absoluteString, known: []).isEmpty)
    }

    @Test func providerAddressNormalizationKeepsItsExistingBoundary() {
        #expect(AssistantCitations.source("https://user:secret@example.com/private") == nil)
        #expect(AssistantCitations.source("file:///private/local.txt") == nil)
        #expect(AssistantCitations.source("https://example.com/reference?utm_source=openai") == page)
        #expect(AssistantCitations.source("https://example.com/reference?utm_source=other")?.query == "utm_source=other")
    }
}
