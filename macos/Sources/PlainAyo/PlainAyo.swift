/// The rules a second time, written from docs/design.md with lists of numbers and no code of the app. Slow and simple.
public struct Plain: Hashable {
    /// Two rows. Each player counts from the own left.
    public var rows: [[Int]], stores: [Int], mover: Int
    /// Words as in the file: `take`, `empty`, `all`, `endless`.
    public var law: [String: String]

    public init(rows: [[Int]] = [[4, 4, 4, 4, 4, 4], [4, 4, 4, 4, 4, 4]], stores: [Int] = [0, 0], mover: Int = 0, law text: String) {
        self.rows = rows
        self.stores = stores
        self.mover = mover
        law = [:]
        for w in text.split(separator: " ") { let p = w.split(separator: "=").map(String.init); law[p[0]] = p[1] }
    }
    private struct Spot: Equatable { var row: Int, house: Int
        var next: Spot { house < 5 ? Spot(row: row, house: house + 1) : Spot(row: 1 - row, house: 0) }
        var before: Spot { house > 0 ? Spot(row: row, house: house - 1) : Spot(row: 1 - row, house: 5) }
        /// Across the board: the first house of one lies opposite the last of the other.
        var across: Spot { Spot(row: 1 - row, house: 5 - house) }
    }
    private subscript(_ s: Spot) -> Int { get { rows[s.row][s.house] } set { rows[s.row][s.house] = newValue } }

    /// One round: the last spot a seed fell into.
    private mutating func round(_ from: Spot) -> Spot {
        var hand = self[from], at = from
        self[from] = 0
        while hand > 0 {
            at = at.next
            if at != from { self[at] += 1; hand -= 1 }
        }
        return at
    }
    /// After sowing a house, whether it is allowed or not. `everything`: it would take all of the other row.
    public func sow(_ house: Int) -> (after: Plain, taken: Int, everything: Bool) {
        var b = self
        let other = 1 - mover
        b.mover = other
        var loot: [Spot] = []
        var last = b.round(Spot(row: mover, house: house))
        if law["sow"] == "once" {
            while last.row == other, b[last] == 2 || b[last] == 3 {
                loot.append(last)
                if law["take"] == "last" || last.house == 0 { break }
                last = last.before
            }
        } else {
            var rounds = 1
            while b[last] > 1 {
                if rounds == 40 { return (b, 0, false) }
                last = b.round(last)
                rounds += 1
            }
            if last.row == mover, b[last.across] > 0 { loot.append(last.across) }
        }
        let worth = loot.reduce(0) { $0 + b[$1] }
        if loot.isEmpty { return (b, 0, false) }
        let everything = worth == b.rows[other].reduce(0, +)
        if everything, law["all"] != "takes" { return (b, 0, true) }
        if law["take"] == "both" { loot.append(last) }
        var taken = 0
        for s in loot { taken += b[s]; b[s] = 0 }
        b.stores[mover] += taken
        return (b, taken, everything)
    }
    public var moves: [Int] {
        var list = (0..<6).filter { rows[mover][$0] > 0 }
        if law["empty"] == "feed", rows[1 - mover].allSatisfy({ $0 == 0 }) { list = list.filter { sow($0).after.rows[1 - mover].contains { $0 > 0 } } }
        if law["all"] == "banned" { let fair = list.filter { !sow($0).everything }; if !fair.isEmpty { list = fair } }
        return list
    }
    public var isWon: Bool { stores[0] >= 25 || stores[1] >= 25 }
    /// Seeds for both when each keeps the own row.
    public var kept: [Int] { [stores[0] + rows[0].reduce(0, +), stores[1] + rows[1].reduce(0, +)] }
    public var shared: [Int] { let half = (rows[0].reduce(0, +) + rows[1].reduce(0, +)) / 2; return [stores[0] + half, stores[1] + half] }

    /// How many different ways the game can go for so many moves. A game that is over counts as one way.
    public func ways(_ depth: Int) -> Int {
        if depth == 0 || isWon { return 1 }
        let m = moves
        return m.isEmpty ? 1 : m.reduce(0) { $0 + sow($1).after.ways(depth - 1) }
    }
    public func most() -> Int { moves.map { sow($0).taken }.max() ?? 0 }
    /// Whether `player` has 25 seeds after at most `n` more own moves against every defence.
    public func wins(_ player: Int, _ n: Int) -> Bool {
        if stores[player] >= 25 { return true }
        if stores[1 - player] >= 25 { return false }
        let m = moves
        if m.isEmpty { return kept[player] >= 25 }
        if mover == player { return n > 0 && m.contains { sow($0).after.wins(player, n - 1) } }
        return !m.contains { !sow($0).after.wins(player, n) }
    }
    /// The best the mover can surely get out of the next `depth` moves: 1 win, 0 open or draw, -1 loss. Without any shortcut; the past counts.
    public func outcome(_ depth: Int, past: [Plain] = []) -> Int {
        func sign(_ s: [Int]) -> Int { (s[mover] - s[1 - mover]).signum() }
        if isWon { return sign(stores) }
        let m = moves
        if m.isEmpty { return sign(kept) }
        // As the search sees it: the second time counts like the third
        if past.contains(self) { return sign(law["endless"] == "own" ? kept : shared) }
        if depth == 0 { return 0 }
        return m.map { -sow($0).after.outcome(depth - 1, past: past + [self]) }.max()!
    }
}
