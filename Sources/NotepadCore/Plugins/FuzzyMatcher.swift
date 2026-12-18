/// Fuzzy matching for Quick Open and command palettes: the query's characters must appear in order, case ignored.
/// Matches that are consecutive or start a word (after `/ _ - . space`, or a lower-to-upper camel hump) score higher.
public enum FuzzyMatcher {
    public static let maxQueryLength = 64
    public static let maxCandidateLength = 512

    private static let separators: Set<Character> = ["/", "_", "-", ".", " ", "\\", ":"]

    /// nil when the query does not match; larger is better. An empty query matches everything with score 0.
    public static func score(query: String, candidate: String) -> Int? { match(query: query, candidate: candidate)?.score }

    /// Every matching candidate, best first (ties keep their original order), with the matched character offsets for highlighting.
    public static func rank(query: String, candidates: [String]) -> [(index: Int, score: Int, positions: [Int])] {
        var out: [(index: Int, score: Int, positions: [Int])] = []
        for (i, candidate) in candidates.enumerated() {
            if let m = match(query: query, candidate: candidate) { out.append((i, m.score, m.positions)) }
        }
        return out.enumerated().sorted { a, b in
            a.element.score != b.element.score ? a.element.score > b.element.score : a.offset < b.offset
        }.map(\.element)
    }

    private static func match(query: String, candidate: String) -> (score: Int, positions: [Int])? {
        let q = Array(query.lowercased())
        if q.isEmpty { return (0, []) }
        guard q.count <= maxQueryLength else { return nil }
        let original = Array(candidate.prefix(maxCandidateLength))
        let c = original.map { Character($0.lowercased()) }
        guard q.count <= c.count else { return nil }

        func bonus(_ j: Int) -> Int {
            var b = 1
            if j == 0 || separators.contains(original[j - 1]) { b += 8 }
            else if original[j].isUppercase, original[j - 1].isLowercase { b += 6 }
            return b
        }

        // best[i][j]: best score with query[i] matched at candidate[j]; from[i][j]: where query[i-1] was matched.
        let n = c.count, m = q.count
        let none = Int.min
        var best = [[Int]](repeating: [Int](repeating: none, count: n), count: m)
        var from = [[Int]](repeating: [Int](repeating: -1, count: n), count: m)
        for j in 0..<n where c[j] == q[0] { best[0][j] = bonus(j) - min(j, 3) }
        guard m > 1 else { return finish(best, from, m, n) }
        for i in 1..<m {
            var runningBest = none, runningFrom = -1   // best of best[i-1][k] over k < j - 1, with the gap penalty applied lazily
            for j in i..<n {
                // Candidate k = j - 1 (consecutive) and the best earlier k (gap).
                if j - 2 >= 0, best[i - 1][j - 2] != none {
                    let value = best[i - 1][j - 2]
                    if runningBest == none || value > runningBest { runningBest = value; runningFrom = j - 2 }
                }
                guard c[j] == q[i] else { continue }
                var top = none, topFrom = -1
                if best[i - 1][j - 1] != none { top = best[i - 1][j - 1] + 5; topFrom = j - 1 }
                if runningBest != none {
                    // Penalise the gap by distance from the chosen earlier match (at most 3).
                    let gapped = runningBest - min(j - runningFrom - 1, 3)
                    if gapped > top { top = gapped; topFrom = runningFrom }
                }
                if top != none { best[i][j] = top + bonus(j); from[i][j] = topFrom }
            }
        }
        return finish(best, from, m, n)
    }

    private static func finish(_ best: [[Int]], _ from: [[Int]], _ m: Int, _ n: Int) -> (score: Int, positions: [Int])? {
        var end = -1, top = Int.min
        for j in 0..<n where best[m - 1][j] != Int.min && best[m - 1][j] > top { top = best[m - 1][j]; end = j }
        guard end >= 0 else { return nil }
        var positions = [Int](repeating: 0, count: m)
        var j = end
        for i in stride(from: m - 1, through: 0, by: -1) { positions[i] = j; j = from[i][j] }
        return (top, positions)
    }
}
