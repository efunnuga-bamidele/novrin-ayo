/// Tries every move against every answer, so what it says is certain.
public struct Solver {
    let rules: Rules, side: Side
    private var past: [Position]
    /// `since`: the positions since the last taking, the one to look at last.
    public init(_ since: [Position], _ rules: Rules) { self.rules = rules; past = Array(since.dropLast()); side = since.last?.turn ?? .south }

    /// Whether `side` wins with at most `n` more moves of its own, whatever the other side does.
    public mutating func wins(_ p: Position, in n: Int) -> Bool {
        if p.store(side) > 24 { return true }
        if p.store(side.other) > 24 { return false }
        let moves = p.moves(rules)
        if moves.isEmpty { return p.gathered.store(side) > 24 }
        // The rules would end the game here
        let same = past.lastIndex { $0.seeds[12] != p.seeds[12] || $0.seeds[13] != p.seeds[13] }.map { $0 + 1 } ?? 0
        if past.count - same >= Rules.mostQuiet || past[same...].count(where: { $0 == p }) >= 2 { let e = p.endless(rules); return (side == .south ? e.south : e.north) > 24 }
        if p.turn == side, n == 0 { return false }
        past.append(p)
        defer { past.removeLast() }
        if p.turn == side { return moves.contains { wins(p.sown($0, rules).after, in: n - 1) } }
        return moves.allSatisfy { wins(p.sown($0, rules).after, in: n) }
    }
    /// The fewest own moves that surely win after this move, itself counted. Nil when more than `most` are needed, or none is sure.
    public mutating func length(_ house: Int, from p: Position, most: Int) -> Int? {
        guard most > 0, let q = p.after(house, rules) else { return nil }
        past.append(p)
        defer { past.removeLast() }
        return (1...most).first { wins(q, in: $0 - 1) }
    }
    /// The answer that holds out longest against `side`, and of those the one that takes most.
    public mutating func defence(_ p: Position, most: Int) -> Int? {
        past.append(p)
        defer { past.removeLast() }
        return p.moves(rules).map { h -> (Int, Int, Int) in
            let s = p.sown(h, rules)
            return (h, (0...most).first { wins(s.after, in: $0) } ?? most + 1, s.taken)
        }.max { ($0.1, $0.2, $1.0) < ($1.1, $1.2, $0.0) }?.0
    }
}

/// Why a move is good. Only what the rules show.
public enum Reason {
    public static func words(_ since: [Position], _ house: Int, _ rules: Rules, looked depth: Int? = nil) -> String {
        guard let p = since.last, let q = p.after(house, rules) else { return "" }
        let all = p.moves(rules)
        if all.count == 1 { return p.row(p.turn.other) == 0 && rules.empty == .feed && (0..<6).count(where: { p[p.place($0)] > 0 }) > 1 ? "It is the only move that gives the other side seeds, and that is a duty." : "It is the only move." }
        var solver = Solver(since, rules)
        if let n = solver.length(house, from: p, most: rules.isRelay ? 2 : 3) { return n == 1 ? "It wins the game." : "It wins with at most \(n) moves of yours, whatever the other side does." }
        let now = p.taken(house, rules), rest = q.isOver(rules) ? 0 : q.most(rules)?.seeds ?? 0
        // What the other side could take if this side did nothing
        let threat = p.passed.isOver(rules) ? 0 : p.passed.most(rules)?.seeds ?? 0
        var parts: [String] = []
        if now > 0 { parts.append("It takes \(Words.seeds(now))") }
        if threat - rest >= 2 { parts.append((parts.isEmpty ? "It" : "it") + " guards your seeds: the other side could take \(threat), " + (rest == 0 ? "and now nothing" : "and now at most \(rest)")) }
        else if now > 0, rest == 0 { parts.append("the other side can take nothing back") }
        if parts.isEmpty, !q.isOver(rules) {
            // What could be taken with the next move if the other side did nothing
            let before = p.most(rules)?.seeds ?? 0
            if let m = q.passed.most(rules), m.seeds >= before + 2 { parts.append("It prepares to take \(Words.seeds(m.seeds)) with your \(Words.order[m.house]) house, if the other side does not answer") }
        }
        if parts.isEmpty { return depth.map { "Looking \($0) \($0 == 1 ? "move" : "moves") ahead, nothing better was found." } ?? "Looking further ahead, nothing better was found." }
        return parts.joined(separator: ", and ") + "."
    }
}
