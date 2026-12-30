import Foundation

/// The computer as a player. The levels differ in how far they look.
public struct Level: Sendable, Equatable {
    public let number: Int, name: String, about: String
    /// Moves it looks ahead, its own and the other side's. Nil: as many as fit in `nodes`.
    let depth: Int?
    /// Follows takings to the end after that.
    let follows: Bool
    /// Differences up to so much, in hundredths of a seed, look the same to it.
    let doubt: Int
    let nodes: Int, seconds: Double

    public static let all = [
        Level(number: 1, name: "First Steps", about: "Sees what its own move takes, and no further.", depth: 1, follows: false, doubt: 200, nodes: 0, seconds: 0),
        Level(number: 2, name: "Newcomer", about: "Sees its own move and your answer.", depth: 2, follows: false, doubt: 150, nodes: 0, seconds: 0),
        Level(number: 3, name: "Relaxed", about: "Looks three moves ahead.", depth: 3, follows: false, doubt: 90, nodes: 0, seconds: 0),
        Level(number: 4, name: "Steady", about: "Looks four moves ahead, and follows takings.", depth: 4, follows: true, doubt: 50, nodes: 0, seconds: 0),
        Level(number: 5, name: "Keen", about: "Looks six moves ahead.", depth: 6, follows: true, doubt: 25, nodes: 0, seconds: 0),
        Level(number: 6, name: "Strong", about: "Looks nine moves ahead.", depth: 9, follows: true, doubt: 5, nodes: 0, seconds: 0),
        Level(number: 7, name: "Very Strong", about: "Looks at up to 400,000 positions for each move.", depth: nil, follows: true, doubt: 0, nodes: 400_000, seconds: 4),
        Level(number: 8, name: "Full Strength", about: "Thinks up to four seconds for each move.", depth: nil, follows: true, doubt: 0, nodes: .max, seconds: 4),
    ]
    public static subscript(_ n: Int) -> Level { all[min(max(n, 1), all.count) - 1] }

    /// The house this level plays. Nil only when there is no move or it was stopped before it knew one. `seconds`: at most so long.
    public func house(in g: Game, engine: Engine, seconds most: Double? = nil, nodes: Int? = nil, stop: Stop = Stop()) -> Int? {
        let p = g.position, all = p.moves(g.rules)
        guard all.count > 1, !g.isOver else { return g.isOver ? nil : all.first }
        guard let depth else { return engine.search(g.since(), rules: g.rules, limit: Limit(nodes: nodes ?? self.nodes, seconds: min(seconds, most ?? seconds)), stop: stop).house }
        engine.forget()
        guard let values = engine.values(g.since(), rules: g.rules, depth: depth, follows: follows, stop: stop) else { return nil }
        var dice = Dice(g.seed ^ p.key &+ UInt64(number))
        // The same position in the same game is judged the same way
        return values.map { ($0.house, $0.value + (doubt == 0 ? 0 : dice.below(doubt + 1))) }.max { $0.1 < $1.1 }?.0
    }
    /// What the clock allows for one move.
    public func seconds(left: Double, plus: Double) -> Double { max(0.02, min(seconds, left / 25 + plus * 0.7, left * 0.3)) }
}
