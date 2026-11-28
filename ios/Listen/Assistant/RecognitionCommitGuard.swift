import Foundation

/// Distinguishes a provider revision of committed audio from genuinely later audio.
/// Ranges are bookkeeping, never speaker identity, consent or authorization.
struct RecognitionCommitGuard {
    enum Observation: Equatable {
        case untracked
        case replay
        case changed(turns: [String])
    }
    private struct Commit {
        let segment: UInt64
        let start: UInt64
        let end: UInt64
        var revision: Int
        let words: [String]
        let turn: String
        var changed = false
    }
    private var commits: [Commit] = []
    private let maximumCommits = 64

    mutating func committed(segment: UInt64, start: UInt64, end: UInt64,
                            revision: Int, text: String, turn: String) {
        guard end > start, revision >= 0, text.utf8.count <= 32_768, turn.utf8.count <= 256 else {
            // An unknown range cannot inherit an older range's classification.
            commits.removeAll { $0.segment == segment }
            return
        }
        commits.removeAll { $0.segment == segment && $0.turn == turn }
        commits.append(.init(segment: segment, start: start, end: end, revision: revision,
                             words: Self.words(text), turn: turn))
        if commits.count > maximumCommits { commits.removeFirst(commits.count - maximumCommits) }
    }

    mutating func observe(segment: UInt64, start: UInt64, end: UInt64,
                          revision: Int, text: String) -> Observation {
        guard end > start, revision >= 0, text.utf8.count <= 32_768,
              let index = commits.lastIndex(where: { $0.segment == segment }),
              start >= commits[index].start, end <= commits[index].end else { return .untracked }
        // Reordered callbacks and repeated finalization are not a new request.
        guard revision > commits[index].revision else { return .replay }
        commits[index].revision = revision
        guard Self.words(text) != commits[index].words, !commits[index].changed else { return .replay }
        commits[index].changed = true
        var turns: [String] = []
        for commit in commits where commit.segment == segment && !turns.contains(commit.turn) {
            turns.append(commit.turn)
        }
        return .changed(turns: turns)
    }

    private static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map {
            $0.lowercased().trimmingCharacters(in: .punctuationCharacters)
        }
    }
}
