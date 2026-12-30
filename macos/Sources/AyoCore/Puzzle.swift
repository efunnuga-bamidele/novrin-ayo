/// A position with one thing to find. South is always the one who looks for it.
public struct Puzzle: Sendable, Identifiable, Equatable {
    public enum Goal: String, CaseIterable, Sendable {
        case most, nothing, win2, win3
        public var title: String { ["Take the most", "Leave nothing", "Win in two", "Win in three"][Self.allCases.firstIndex(of: self)!] }
        public var words: String {
            switch self {
            case .most: "One move takes more seeds than any other. Find it."
            case .nothing: "North could take seeds now. Find the move after which North can take nothing."
            case .win2: "Win with two moves of yours, whatever North does."
            case .win3: "Win with three moves of yours, whatever North does."
            }
        }
        /// Own moves it takes.
        public var length: Int { self == .win2 ? 2 : self == .win3 ? 3 : 1 }
    }
    public let id: Int, goal: Goal, rules: Rules, start: Position
    /// The only right first house.
    public let house: Int
    public var difficulty: Int {
        let isHidden = start.most(rules)?.house != house
        return switch goal { case .most: start[house] > 7 || rules.isRelay ? 2 : 1; case .nothing: 2; case .win2: isHidden ? 4 : 3; case .win3: isHidden ? 5 : 4 }
    }

    /// Every house that does what is asked. `left`: own moves that remain.
    public static func right(_ goal: Goal, _ p: Position, _ rules: Rules, left: Int? = nil) -> [Int] {
        let all = p.moves(rules)
        switch goal {
        case .most:
            let best = all.map { p.taken($0, rules) }.max() ?? 0
            return best == 0 ? [] : all.filter { p.taken($0, rules) == best }
        case .nothing: return all.filter { h in let q = p.after(h, rules)!; return q.isOver(rules) || q.most(rules) == nil }
        case .win2, .win3:
            var s = Solver([p], rules)
            return all.filter { s.length($0, from: p, most: left ?? goal.length) != nil }
        }
    }
    /// The first house when the position is a good puzzle of this kind.
    public static func only(_ goal: Goal, _ p: Position, _ rules: Rules) -> Int? {
        let all = p.moves(rules)
        guard all.count >= 3, !p.isOver(rules) else { return nil }
        switch goal {
        case .most:
            let t = all.map { p.taken($0, rules) }.sorted(by: >)
            guard t[0] >= 3, t[1] > 0, t[1] <= t[0] - 2 else { return nil }
        case .nothing:
            guard all.count >= 4, !p.passed.isOver(rules), let m = p.passed.most(rules), m.seeds >= 3 else { return nil }
        case .win2, .win3:
            guard p.store(.south) < 25 else { return nil }
            var s = Solver([p], rules)
            if s.wins(p, in: goal.length - 1) { return nil }
        }
        let r = right(goal, p, rules)
        return r.count == 1 ? r[0] : nil
    }
    /// What a wrong move did.
    public static func wrong(_ goal: Goal, _ house: Int, _ p: Position, _ rules: Rules) -> String {
        switch goal {
        case .most: let n = p.taken(house, rules); return n == 0 ? "That takes nothing." : "That takes \(n). Another move takes more."
        case .nothing: let q = p.after(house, rules)!; return "Then North takes \(q.most(rules)?.seeds ?? 0)."
        case .win2, .win3: return "North can hold out against that."
        }
    }
}

/// Looks for puzzles in games it plays itself. The daily puzzle needs it to stay exactly as it is, and tests hold known days.
public enum Maker {
    /// One position of a game by simple players: mostly the move that takes most, sometimes any.
    static func positions(_ rules: Rules, _ dice: inout Dice, _ look: (Position) -> Bool) {
        var p = Position.start
        for _ in 0..<80 {
            let all = p.moves(rules)
            if all.isEmpty || p.isOver(rules) { return }
            let any = all[dice.below(all.count)]
            p = p.after(dice.below(3) > 0 ? p.most(rules)?.house ?? any : any, rules)!
            if p.turn == .south, look(p) { return }
        }
    }
    /// Nil when so many games gave none.
    public static func find(_ goal: Puzzle.Goal, _ rules: Rules, _ dice: inout Dice, games: Int = 400) -> (Position, Int)? {
        for _ in 0..<games {
            var found: (Position, Int)?
            // Not the first moves: they are always the same
            var n = 0
            positions(rules, &dice) { p in
                n += 1
                if n < 4 { return false }
                found = Puzzle.only(goal, p, rules).map { (p, $0) }
                return found != nil
            }
            if let found { return found }
        }
        return nil
    }
    /// From the date alone, the same on every Mac.
    public static func daily(_ day: Day) -> Puzzle {
        let number = day.year * 10_000 + day.month * 100 + day.day
        var dice = Dice(UInt64(number) &* 0xD6E8_FEB8_6659_FD93)
        let goal = [Puzzle.Goal.most, .win2, .nothing, .win3, .nothing, .win2, .win3][day.weekday - 1]
        for g in [goal, .nothing, .most] { if let (p, h) = find(g, .oware, &dice) { return Puzzle(id: number, goal: g, rules: .oware, start: p, house: h) } }
        return Puzzle.all[number % Puzzle.all.count]
    }
}
