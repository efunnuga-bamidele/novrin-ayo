@testable import AyoCore
import Foundation
import PlainAyo

// AyoLab match <level> <level> <games> [relay]
// AyoLab weights <row> <move> <weak> <big> [relay]
// AyoLab puzzles
// AyoLab speed
let args = CommandLine.arguments, isRelay = args.contains("relay"), rules = isRelay ? Rules.relay : .oware

/// Games from all openings of a few moves by chance, each with both sides. Two at a time, since others use this Mac too.
func match(_ games: Int, _ play: @escaping @Sendable (Bool, Game, Engine) -> Int?) -> (Double, Int, Int, Int, Double) {
    let lock = NSLock()
    nonisolated(unsafe) var points = 0.0, win = 0, draw = 0, loss = 0, next = 0, length = 0
    let rules = rules
    DispatchQueue.concurrentPerform(iterations: 2) { _ in
        let a = Engine(), b = Engine()
        while true {
            let n = lock.withLock { () -> Int in next += 1; return next - 1 }
            if n >= games { return }
            var dice = Dice(UInt64(n / 2) &+ 77), g = Game(rules: rules)
            for _ in 0..<(2 + n / 2 % 3) { let m = g.position.moves(rules); if g.isOver { break }; g.play(m[dice.below(m.count)]) }
            g.seed = dice.next() >> 12
            let first: Side = n % 2 == 0 ? .south : .north
            a.forget(); b.forget()
            while !g.isOver { guard let h = play(g.turn == first, g, g.turn == first ? a : b), g.play(h) else { fatalError("no move") } }
            lock.withLock { length += g.steps.count; if let w = g.result!.winner { if w == first { points += 1; win += 1 } else { loss += 1 } } else { points += 0.5; draw += 1 } }
        }
    }
    return (points / Double(games), win, draw, loss, Double(length) / Double(games))
}

switch args.dropFirst().first {
case "match":
    let a = Level[Int(args[2])!], b = Level[Int(args[3])!], n = Int(args[4])!, limit = args.firstIndex(of: "nodes").map { Int(args[$0 + 1])! }
    let r = match(n) { isA, g, e in (isA ? a : b).house(in: g, engine: e, nodes: isA ? limit : nil) }
    print("level \(a.number) against \(b.number)\(isRelay ? ", relay" : ""): \(String(format: "%.0f %%", r.0 * 100)), won \(r.1), draw \(r.2), lost \(r.3), \(Int(r.4)) moves a game")
case "weights":
    let w = Weights(row: Int(args[2])!, move: Int(args[3])!, weak: Int(args[4])!, big: Int(args[5])!)
    let r = match(400) { isA, g, e in e.trial = isA ? w : nil; return e.search(g.since(), rules: g.rules, limit: Limit(nodes: 8_000)).house }
    print(args.dropFirst(2).joined(separator: " "), String(format: "%.1f %%", r.0 * 100), r.1, r.2, r.3)
case "speed":
    for r in [Rules.oware, .relay] {
        let e = Engine(), t = Date(), f = e.search([.start], rules: r, limit: Limit(seconds: 3))
        print(r.name, "depth", f.depth, "nodes", f.nodes, "house", f.house! + 1, "score", f.score, Int(Double(f.nodes) / Date().timeIntervalSince(t)), "a second")
    }
case "puzzles":
    // Each is checked by the plain rules before it is written
    var out: [(Int, String)] = [], seen = Set<Position>()
    for (goal, rules, count) in [(Puzzle.Goal.most, Rules.oware, 36), (.nothing, .oware, 36), (.win2, .oware, 36), (.win3, .oware, 42), (.most, .relay, 20), (.win2, .relay, 10)] {
        var dice = Dice(UInt64(2_026 + count) &* 977 &+ UInt64(rules.isRelay ? 1 : 0)), n = 0
        while n < count {
            guard let (p, h) = Maker.find(goal, rules, &dice), seen.insert(p).inserted else { continue }
            n += 1
            out.append((Puzzle(id: 0, goal: goal, rules: rules, start: p, house: h).difficulty + (rules.isRelay ? 10 : 0), "        (.\(goal.rawValue), .\(rules.isRelay ? "relay" : "oware"), \"\(p.text)\", \(h)),"))
        }
    }
    print("extension Puzzle {\n    /// Made by `AyoLab puzzles`, checked by the tests.\n    private static let list: [(Goal, Rules, String, Int)] = [")
    print(out.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1).joined(separator: "\n"))
    print("""
        ]
        /// The easy ones first; the relay ones last.
        public static let all: [Puzzle] = list.enumerated().map { n, l in Puzzle(id: n + 1, goal: l.0, rules: l.1, start: Position(l.2)!, house: l.3) }
    }
    """)
case "lessons":
    for l in Lesson.all { for (n, s) in l.steps.enumerated() {
        print(l.id, n + 1, s.start.text, "right:", s.right.map { $0 + 1 }, "| takes:", (0..<6).map { h in s.start.refusal(h, s.rules) != nil ? "-" : "\(s.start.taken(h, s.rules))\(s.start.sown(h, s.rules).isAll ? "all" : "")/\(s.start.after(h, s.rules)!.most(s.rules)?.seeds ?? 0)" }.joined(separator: " "))
    } }
case "guards":
    // Positions for the lesson on defending: exactly one move leaves nothing. a: the house in danger goes, b: it gets a seed, c: the attacker is taken
    var dice = Dice(5), left = ["a": 5, "b": 5, "c": 5]
    while left.values.contains(where: { $0 > 0 }) {
        guard let (p, h) = Maker.find(.nothing, .oware, &dice), let m = p.passed.most(.oware) else { continue }
        let q = p.after(h, .oware)!, attacker = 6 + m.house, end = p.passed.trace(m.house, .oware).compactMap { if case .take(let i, _) = $0 { i } else { nil } }
        guard end.count == 1, p.taken(h, .oware) == 0 || q[attacker] == 0 else { continue }
        guard p.houses.max()! < 8, p.houses.reduce(0, +) < 27 else { continue }
        let kind = q[attacker] == 0 ? "c" : end[0] == h ? "a" : q[end[0]] > p[end[0]] ? "b" : "-"
        if let n = left[kind], n > 0 { left[kind] = n - 1; print(kind, p.text, "house", h + 1, "danger", end[0] + 1, m.seeds, "from", m.house + 1, "takes", p.taken(h, .oware)) }
    }
case "compare":
    var dice = Dice(8), n = 0
    while n < 8 {
        guard let (p, h) = Maker.find(.most, .oware, &dice), p.houses.max()! < 10, p.houses.reduce(0, +) < 30 else { continue }
        let t = (0..<6).map { p.refusal($0, .oware) == nil ? p.taken($0, .oware) : 0 }
        if t.count(where: { $0 > 0 }) >= 3 { n += 1; print(p.text, "house", h + 1, t) }
    }
default: print("match, weights, speed, puzzles")
}
