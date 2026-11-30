import Foundation

/// Final recognition of a frozen, already captured audio window. Ordinary muted
/// callbacks are never input. A seal is not a grant or a synthesized transcript.
struct MicrophoneInputSeal: Sendable {
    enum Outcome: String, Sendable { case finalized, timedOut, failed, cancelled, unsupported }
    var outcome: Outcome
    var throughMs: UInt64 = 0
    var analyzerThroughMs: UInt64 = 0
    var elapsedMs: Double = 0
    var segments: [TranscriptSegment] = []

    /// Every unfinished part must have its own provider-final revision. Keeping
    /// only a final prefix could silently remove a negation or target constraint.
    func completing(_ original: [TranscriptSegment], borrowedPrefix: Bool) -> [TranscriptSegment]? {
        guard outcome == .finalized, !borrowedPrefix, throughMs > 0,
              !original.isEmpty, original.count <= 64, segments.count <= 64,
              Set(original.map(\.segmentID)).count == original.count,
              Set(segments.map(\.segmentID)).count == segments.count else { return nil }
        let ids = Set(original.map(\.segmentID))
        guard segments.allSatisfy({ ids.contains($0.segmentID) && $0.isFinal }) else { return nil }
        let updates = Dictionary(uniqueKeysWithValues: segments.map { ($0.segmentID, $0) })
        var complete: [TranscriptSegment] = []
        for previous in original {
            guard previous.endMs > previous.startMs, previous.endMs <= throughMs else { return nil }
            guard let next = updates[previous.segmentID] ?? (previous.isFinal ? previous : nil),
                  next.isFinal, next.revision >= previous.revision,
                  previous.isFinal || next.revision > previous.revision,
                  next.startMs <= previous.startMs, next.endMs >= previous.endMs,
                  next.endMs > next.startMs, next.endMs <= throughMs,
                  !next.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  next.text.utf8.count <= 65_536 else { return nil }
            complete.append(next)
        }
        return complete
    }
}
