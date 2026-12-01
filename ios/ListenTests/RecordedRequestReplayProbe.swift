import Foundation
import Testing
@testable import Listen

/// Opt-in measurement: sends recorded voice requests, with their instructions and input
/// exactly as a session sent them, to several models and records the time to the first
/// text and to completion. The requests come from a file under `runs/` and never enter the
/// repository. Replies are kept as text only: nothing is read as an operation, authorized
/// or executed, and no device is reached.
///
///     TEST_RUNNER_LISTEN_REQUEST_REPLAY=1 \
///     TEST_RUNNER_LISTEN_REQUEST_REPLAY_IN=<repo>/runs/request-replay/set.json \
///     TEST_RUNNER_LISTEN_REQUEST_REPLAY_OUT=<repo>/runs/request-replay/result.json \
///     TEST_RUNNER_LISTEN_REQUEST_REPLAY_MODELS=chatgpt/gpt-6-luna,chatgpt/gpt-6.2-sol \
///     xcodebuild test … -only-testing:ListenTests/RecordedRequestReplayProbe
///
/// The input is `{"requests": [{"id", "instructions", "input"}]}`; other fields are ignored.
/// Every request goes to every model, and the order alternates from request to request, so
/// no model always goes first. Models are asked exactly as named: a name with the web suffix
/// (`+web.quick`) may search, a name without it never does.
@MainActor @Suite struct RecordedRequestReplayProbe {
    private struct Request: Decodable {
        let id: String
        let instructions: String
        let input: String
    }

    private struct Requests: Decodable { let requests: [Request] }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_REQUEST_REPLAY"] == "1"), .timeLimit(.minutes(60)))
    func recordedRequestsAgainstSeveralModels() async throws {
        let environment = ProcessInfo.processInfo.environment
        let source = try #require(environment["LISTEN_REQUEST_REPLAY_IN"])
        let destination = try #require(environment["LISTEN_REQUEST_REPLAY_OUT"])
        try #require(source.contains("/runs/") && destination.contains("/runs/"))
        let models = (environment["LISTEN_REQUEST_REPLAY_MODELS"] ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        try #require(!models.isEmpty && Set(models).count == models.count)
        let requests = try JSONDecoder().decode(Requests.self, from: Data(contentsOf: URL(fileURLWithPath: source))).requests
        let client = AssistantDeadlineClient(base: ResponsesClient(), timeout: .seconds(60))
        var rows: [[String: Any]] = []
        func write() throws {
            try JSONSerialization.data(withJSONObject: [
                "build": Bundle.main.infoDictionary?["CFBundleVersion"] ?? "unknown", "models": models, "rows": rows,
                "measurement": "Recorded voice requests replayed as text to each model as named. No ASR, TTS, microphone, tool execution or device."],
                options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: destination), options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination)
        }
        for (index, request) in requests.enumerated() {
            let order = index.isMultiple(of: 2) ? models : Array(models.reversed())
            for (position, model) in order.enumerated() {
                let started = ProcessInfo.processInfo.systemUptime
                var first: Double?, text = "", failure = "", usage: [String: Any] = [:], searches = 0
                do {
                    for try await chunk in client.stream(model: model, system: request.instructions, user: request.input, maxTokens: 900) {
                        switch chunk {
                        case .text(let value):
                            if first == nil, value.contains(where: { !$0.isWhitespace }) { first = ProcessInfo.processInfo.systemUptime - started }
                            text += value
                        case .usage(let value): usage = value.fields
                        case .webSearch(.completed): searches += 1
                        default: break
                        }
                    }
                } catch {
                    failure = (error as? any ModelFailure)?.reason ?? String(describing: type(of: error))
                }
                rows.append(["id": request.id, "model": model, "position": position, "output": text, "failure": failure, "usage": usage, "web_searches": searches,
                             "first_text_s": first ?? NSNull(), "total_s": ProcessInfo.processInfo.systemUptime - started])
                try write()
            }
        }
        #expect(rows.count == requests.count * models.count)
    }
}
