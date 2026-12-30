import Foundation

/// What the computer thought of every position of a game.
public struct Review: Codable, Equatable, Sendable {
    /// Seen from South, one for each position looked at so far.
    public private(set) var scores: [Int] = []
    /// The best house there; -1 where the game was over.
    public private(set) var best: [Int] = []
    public static let nodes = 150_000

    init() {}
    public func isDone(for g: Game) -> Bool { scores.count == g.positions.count }
    func isSound(for g: Game) -> Bool {
        guard scores.count == best.count, scores.count <= g.positions.count, scores.allSatisfy({ abs($0) <= Engine.win }) else { return false }
        return best.enumerated().allSatisfy { $1 == -1 || g.positions[$0].after($1, g.rules) != nil }
    }

    /// Looks at all positions that were not looked at yet, the last one first in time so that what it learned helps. Ends early when it is stopped.
    public static func make(for g: Game, engine: Engine, stop: Stop, nodes: Int = nodes, progress: (Review) -> Void = { _ in }) -> Review {
        var r = g.review ?? Review()
        if r.scores.count > g.positions.count { r = Review() }
        engine.forget()
        while r.scores.count < g.positions.count, !stop.isSet {
            let n = r.scores.count, p = g.positions[n]
            var f = Finding()
            if n == g.positions.count - 1, let e = g.result, ![.time, .resigned, .agreed].contains(e.ending) {
                // The board may not show the end, so the result counts
                f.score = e.winner == nil ? 0 : e.winner == p.turn ? Engine.win : -Engine.win
            } else { f = engine.search(g.since(n), rules: g.rules, limit: Limit(nodes: nodes), stop: stop) }
            if stop.isSet { break }
            r.scores.append(p.turn == .south ? f.score : -f.score)
            r.best.append(f.house ?? -1)
            progress(r)
        }
        return r
    }

    /// Chance to win, 0 to 1, from hundredths of a seed.
    public static func chance(_ score: Int) -> Double { abs(score) > Engine.sure ? (score > 0 ? 1 : 0) : 1 / (1 + exp(-Double(score) / 300)) }
    /// For South, before the first move and after each.
    public var curve: [Double] { scores.map(Self.chance) }
    public static func words(_ score: Int) -> String {
        if abs(score) > Engine.sure { return "\(score > 0 ? "South" : "North") is winning" }
        let s = Double(abs(score)) / 100
        return s < 0.25 ? "Even" : "\(score > 0 ? "South" : "North") is about \(String(format: s < 10 ? "%.1f" : "%.0f", s)) seeds better"
    }

    public struct Slip: Sendable, Equatable, Identifiable {
        /// Which move, from 0.
        public let step: Int, side: Side, played: Int, better: Int
        /// How much of the chance to win it cost.
        public let loss: Double
        public let reason: String
        public var id: Int { step }
        public var name: String { loss >= 0.3 ? "Big mistake" : loss >= 0.15 ? "Mistake" : "Small mistake" }
    }
    /// Moves that cost at least 8 points of a hundred, in the order of the game.
    public func slips(in g: Game) -> [Slip] {
        (0..<max(0, min(scores.count - 1, g.steps.count))).compactMap { n in
            let p = g.positions[n], sign = p.turn == .south ? 1 : -1, played = g.steps[n].house, better = best[n]
            guard better >= 0, better != played else { return nil }
            let loss = Self.chance(sign * scores[n]) - Self.chance(sign * scores[n + 1])
            guard loss >= 0.08 else { return nil }
            return Slip(step: n, side: p.turn, played: played, better: better, loss: loss, reason: Reason.words(g.since(n), better, g.rules))
        }
    }
    /// The move after which the game was not the same any more.
    public static func turn(_ slips: [Slip]) -> Slip? { slips.max { $0.loss < $1.loss } }
}
