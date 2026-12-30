/// The board: places 0 to 5 are South's houses from their left, 6 to 11 North's from their left, so sowing always goes one place up.
/// 12 and 13 are the stores of South and North. A move is a house of the side to move, 0 to 5.
public struct Position: Hashable, Sendable {
    public private(set) var seeds: SIMD16<UInt8>
    public private(set) var turn: Side

    public static let start = Position(Array(repeating: 4, count: 12), 0, 0, .south)!
    /// Nil unless there are 48 seeds in all.
    public init?(_ houses: [Int], _ south: Int, _ north: Int, _ turn: Side) {
        let all = houses + [south, north]
        guard houses.count == 12, all.allSatisfy({ (0...48).contains($0) }), all.reduce(0, +) == 48 else { return nil }
        seeds = SIMD16(all.map(UInt8.init) + [0, 0])
        self.turn = turn
    }
    /// As in a file: `4 4 4 4 4 4 4 4 4 4 4 4 0 0 S`.
    public init?(_ text: some StringProtocol) {
        let w = text.split(separator: " ")
        guard w.count == 15, w[14] == "S" || w[14] == "N" else { return nil }
        let n = w.prefix(14).compactMap { $0.utf8.count <= 2 ? Int($0) : nil }
        guard n.count == 14 else { return nil }
        self.init(Array(n[0..<12]), n[12], n[13], w[14] == "S" ? .south : .north)
    }
    public var text: String { (0..<14).map { "\(seeds[$0])" }.joined(separator: " ") + (turn == .south ? " S" : " N") }

    public subscript(_ place: Int) -> Int { Int(seeds[place]) }
    public var houses: [Int] { (0..<12).map { Int(seeds[$0]) } }
    public func store(_ s: Side) -> Int { Int(seeds[12 + s.rawValue]) }
    public func row(_ s: Side) -> Int { let b = s.rawValue * 6; return Int(seeds[b] &+ seeds[b + 1] &+ seeds[b + 2] &+ seeds[b + 3] &+ seeds[b + 4] &+ seeds[b + 5]) }
    /// The place of a house of the side to move.
    public func place(_ house: Int) -> Int { turn.rawValue * 6 + house }
    public static func side(of place: Int) -> Side { place < 6 ? .south : .north }
    public static func house(of place: Int) -> Int { place % 6 }
    /// One number for the whole position.
    var key: UInt64 {
        let w = unsafeBitCast(seeds, to: SIMD2<UInt64>.self)
        var z = (w[0] ^ (w[1] &* 0x9E37_79B9_7F4A_7C15)) &+ UInt64(turn.rawValue) &* 0xD6E8_FEB8_6659_FD93
        z = (z ^ (z >> 32)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 29)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 32)
    }

    // MARK: Playing

    /// What came of sowing a house.
    struct Sown { var after: Position, taken: Int, isAll: Bool }

    /// Sows and takes. The house must not be empty.
    func sown(_ house: Int, _ rules: Rules) -> Sown {
        var p = self, taken = 0, isAll = false
        let me = turn.rawValue, own = me * 6, their = 6 - own
        p.turn = turn.other
        withUnsafeMutableBytes(of: &p.seeds) { raw in
            let b = raw.bindMemory(to: UInt8.self)
            func total() -> Int { var n = 0; for i in their..<(their + 6) { n += Int(b[i]) }; return n }
            var h = own + house, i = h
            if !rules.isRelay {
                var n = b[h]
                b[h] = 0
                while n > 0 { i = i == 11 ? 0 : i + 1; if i == h { continue }; b[i] += 1; n -= 1 }
                guard i >= their, i < their + 6 else { return }
                var first = i
                while first >= their, b[first] == 2 || b[first] == 3 { taken += Int(b[first]); first -= 1; if rules.take == .last { break } }
                guard taken > 0 else { return }
                isAll = taken == total()
                if isAll, rules.all != .takes { taken = 0; return }
                for k in (first + 1)...i { b[k] = 0 }
                b[12 + me] += UInt8(taken)
            } else {
                var rounds = 0
                while true {
                    var n = b[h]
                    b[h] = 0
                    i = h
                    rounds += 1
                    while n > 0 { i = i == 11 ? 0 : i + 1; if i == h { continue }; b[i] += 1; n -= 1 }
                    if b[i] == 1 { break }
                    if rounds == Rules.mostRounds { return }
                    h = i
                }
                guard i >= own, i < own + 6, b[11 - i] > 0 else { return }
                isAll = Int(b[11 - i]) == total()
                if isAll, rules.all != .takes { return }
                taken = Int(b[11 - i])
                b[11 - i] = 0
                if rules.take == .both { taken += 1; b[i] = 0 }
                b[12 + me] += UInt8(taken)
            }
        }
        return Sown(after: p, taken: taken, isAll: isAll)
    }

    /// Bit 0 to 5 for each house that may be played.
    func mask(_ rules: Rules) -> UInt8 {
        var all: UInt8 = 0
        let own = turn.rawValue * 6
        for h in 0..<6 where seeds[own + h] > 0 { all |= 1 << UInt8(h) }
        guard all != 0 else { return 0 }
        if rules.empty == .feed, row(turn.other) == 0 {
            for h in 0..<6 where all & 1 << UInt8(h) != 0 && sown(h, rules).after.row(turn.other) == 0 { all &= ~(1 << UInt8(h)) }
        }
        if rules.all == .banned {
            var rest = all
            for h in 0..<6 where all & 1 << UInt8(h) != 0 && sown(h, rules).isAll { rest &= ~(1 << UInt8(h)) }
            if rest != 0 { return rest }
        }
        return all
    }
    public func moves(_ rules: Rules) -> [Int] { let m = mask(rules); return (0..<6).filter { m & 1 << UInt8($0) != 0 } }
    /// Nil when the house may not be played.
    public func after(_ house: Int, _ rules: Rules) -> Position? { (0..<6).contains(house) && mask(rules) & 1 << UInt8(house) != 0 ? sown(house, rules).after : nil }
    /// How many seeds a move takes.
    public func taken(_ house: Int, _ rules: Rules) -> Int { seeds[place(house)] == 0 ? 0 : sown(house, rules).taken }
    /// Why a house may not be played.
    public enum Refusal: Sendable { case empty, mustFeed, takesAll }
    public func refusal(_ house: Int, _ rules: Rules) -> Refusal? {
        guard mask(rules) & 1 << UInt8(house) == 0 else { return nil }
        if seeds[place(house)] == 0 { return .empty }
        return rules.empty == .feed && row(turn.other) == 0 && sown(house, rules).after.row(turn.other) == 0 ? .mustFeed : .takesAll
    }
    /// The most seeds the side to move can take now, and with which house.
    public func most(_ rules: Rules) -> (house: Int, seeds: Int)? {
        moves(rules).map { ($0, sown($0, rules).taken) }.filter { $0.1 > 0 }.max { ($0.1, $1.0) < ($1.1, $0.0) }
    }
    /// The same board as if the other side were to move.
    public var passed: Position { var p = self; p.turn = turn.other; return p }

    // MARK: The end

    /// More than half is taken, or there is no move.
    public func isOver(_ rules: Rules) -> Bool { seeds[12] > 24 || seeds[13] > 24 || mask(rules) == 0 }
    /// Each keeps the seeds of the own row.
    public var gathered: Position {
        var p = self
        for s in Side.allCases { p.seeds[12 + s.rawValue] += UInt8(row(s)) }
        for i in 0..<12 { p.seeds[i] = 0 }
        return p
    }
    /// Both get the same. An odd seed stays out.
    var shared: (south: Int, north: Int) { let half = (row(.south) + row(.north)) / 2; return (store(.south) + half, store(.north) + half) }
    /// How a game that has no end is counted.
    public func endless(_ rules: Rules) -> (south: Int, north: Int) { rules.endless == .shared ? shared : (store(.south) + row(.south), store(.north) + row(.north)) }

    // MARK: Step by step

    public enum Step: Hashable, Sendable {
        /// All seeds of this place are taken into the hand.
        case lift(Int)
        case sow(Int)
        /// So many seeds go from this place to the store of the side that moves.
        case take(Int, Int)
        /// These would have been taken, but that would be everything.
        case spare([Int])
        /// The relay is stopped after the most rounds.
        case stop
    }
    /// The same move as `after`, one seed at a time.
    public func trace(_ house: Int, _ rules: Rules) -> [Step] {
        var b = houses, out: [Step] = [], h = place(house), i = h, rounds = 0
        let own = turn.rawValue * 6, theirs = (6 - own)..<(12 - own)
        guard b[h] > 0 else { return [] }
        while true {
            let n = b[h]
            b[h] = 0
            out.append(.lift(h))
            i = h
            rounds += 1
            for _ in 0..<n { repeat { i = (i + 1) % 12 } while i == h; b[i] += 1; out.append(.sow(i)) }
            guard rules.isRelay, b[i] > 1 else { break }
            if rounds == Rules.mostRounds { return out + [.stop] }
            h = i
        }
        var from: [Int] = []
        if rules.isRelay {
            if !theirs.contains(i), b[11 - i] > 0 { from = [11 - i] }
        } else {
            while theirs.contains(i), (2...3).contains(b[i]) { from.append(i); i -= 1; if rules.take == .last { break } }
        }
        if from.isEmpty { return out }
        if rules.all != .takes, from.reduce(0, { $0 + b[$1] }) == theirs.reduce(0, { $0 + b[$1] }) { return out + [.spare(from)] }
        if rules.take == .both { from.append(i) }
        return out + from.map { .take($0, b[$0]) }
    }
}
