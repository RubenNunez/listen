import Foundation
import Observation

/// One owner-enabled, read-only presentation tool. Images are output, never model input.
@MainActor @Observable
final class AssistantImageSearch {
    enum Phase: Equatable { case idle, loading, found, empty, failed, cancelled }
    static let capability = ConversationCapabilityID("listen.web_images")
    private(set) var phase = Phase.idle
    private(set) var query = ""
    private(set) var results: [WebImageResult] = []
    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var task: Task<[WebImageResult], Error>?
    @ObservationIgnored private var owner: ConversationOperationID?
    @ObservationIgnored private let search: @Sendable (String) async throws -> [WebImageResult]

    init(search: @escaping @Sendable (String) async throws -> [WebImageResult] = {
        try await WebImageSearch().search(query: $0)
    }) { self.search = search }

    func cancel() {
        guard task != nil else { return }
        epoch = UUID(); task?.cancel(); task = nil
        phase = .cancelled
    }

    func clear() { cancel(); owner = nil; results = []; query = ""; phase = .idle }

    /// A revised ASR turn can invalidate its own presentation after dispatch.
    /// Never remove a newer unrelated search or claim an external action was undone.
    func invalidate(operation: ConversationOperationID) {
        guard owner == operation else { return }
        cancel(); results = []; phase = .cancelled
    }

    func tool(language: Language, mayPresent: @escaping @MainActor @Sendable (ConversationOperationRequest) -> Bool) -> AssistantTool {
        let descriptor = MCPTool(name: "web_images", description: "Search Wikimedia Commons for public images only when the user asks to see pictures. Pass a short public subject as query, never private notes or credentials. The app shows source-linked image cards; the result confirms found entries, not that previews loaded. Commons has limited coverage; do not claim an internet-wide search or invent image URLs. Images are not supplied to the model, so do not infer unseen visual details.", inputSchema: [
            "type": .string("object"), "properties": .object([
                "query": .object(["type": .string("string"), "title": .string("Suchbegriff"), "minLength": .integer(1), "maxLength": .integer(200)])
            ]), "required": .array([.string("query")]), "additionalProperties": .bool(false)
        ], title: "Internetbilder · Wikimedia Commons")
        return AssistantTool(capability: Self.capability, descriptor: descriptor, standing: true,
            nativeExecute: { [weak self] request in
                guard let self else { return .completed(.failed(detail: "Image search is no longer active.")) }
                return await self.run(request, language: language, mayPresent: mayPresent)
            })
    }

    private func run(_ request: ConversationOperationRequest, language: Language,
                     mayPresent: @MainActor (ConversationOperationRequest) -> Bool) async -> ConversationToolObservation {
        func wording(_ de: String, _ en: String) -> String { language == .de ? de : en }
        guard request.capability == Self.capability, request.arguments.count == 1,
              let value = request.arguments["query"], case .string(let raw) = value,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              raw.count <= 200, raw.utf8.count <= 1024,
              !raw.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              mayPresent(request) else {
            return report(wording("Die Bildersuche wurde nicht gestartet.", "The image search was not started."), language: language, success: false)
        }
        cancel()
        let current = UUID(); epoch = current
        owner = request.id
        query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        results = []; phase = .loading
        let searchQuery = query, finder = search
        let running = Task { try await finder(searchQuery) }; task = running
        do {
            let fetched = try await running.value
            let found = Array(fetched.prefix(4))
            guard epoch == current, !Task.isCancelled, mayPresent(request) else {
                if epoch == current { task = nil; phase = .cancelled }
                return report(wording("Die Bildersuche wurde abgebrochen.", "The image search was cancelled."), language: language, success: false)
            }
            task = nil; results = found; phase = found.isEmpty ? .empty : .found
            return report(found.isEmpty
                ? wording("Dazu habe ich auf Wikimedia Commons keine Bildtreffer gefunden.", "I found no image results for that on Wikimedia Commons.")
                : wording("Ich habe \(found.count) Bildtreffer auf Wikimedia Commons gefunden.", "I found \(found.count) image results on Wikimedia Commons."),
                language: language, success: true, titles: found.map { String($0.title.prefix(200)) })
        } catch {
            let cancelled = epoch != current || Task.isCancelled || error is CancellationError
            if epoch == current { task = nil; phase = cancelled ? .cancelled : .failed }
            return report(cancelled
                ? wording("Die Bildersuche wurde abgebrochen.", "The image search was cancelled.")
                : wording("Die Bildersuche ist gerade nicht erreichbar. Du kannst es erneut versuchen.", "Image search is unavailable right now. You can try again."),
                language: language, success: false)
        }
    }

    private func report(_ text: String, language: Language, success: Bool, titles: [String] = []) -> ConversationToolObservation {
        let object: [String: Any] = ["provider": "Wikimedia Commons", "count": titles.count, "titles": titles,
            "preview_delivery": "not_observed", "spoken": ["status": success ? "info" : "failed", "text": text, "language": language.rawValue]]
        let detail = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
            .map { String(decoding: $0, as: UTF8.self) } ?? "Image search unavailable."
        return .completed(success ? .succeeded(detail: detail) : .failed(detail: detail))
    }
}
