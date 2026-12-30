import Foundation

public enum Player: Hashable, Sendable {
    case person
    /// 1 to 8.
    case level(Int)
    public var isPerson: Bool { self == .person }
}

/// Time for each side and what each move adds, in seconds.
public struct ClockRule: Hashable, Codable, Sendable {
    public let base: Int, plus: Int
    public init(_ minutes: Int, _ plus: Int) { base = minutes * 60; self.plus = plus }
    public static let common = [ClockRule(2, 0), .init(3, 2), .init(5, 0), .init(5, 5), .init(10, 0), .init(15, 0), .init(30, 0)]
    public var isSound: Bool { (1...86_400).contains(base) && (0...3_600).contains(plus) }
    public var name: String { "\(base / 60) min" + (plus == 0 ? "" : " + \(plus) s") }
}
public struct Times: Hashable, Codable, Sendable {
    public var south: Double, north: Double
    public init(_ s: Double, _ n: Double) { south = s; north = n }
    public subscript(_ s: Side) -> Double {
        get { s == .south ? south : north }
        set { if s == .south { south = newValue } else { north = newValue } }
    }
}

public enum Ending: String, Codable, Sendable { case seeds, noMove, endless, time, resigned, agreed }
/// The seeds each side has at the end, and who won.
public struct Result: Hashable, Codable, Sendable {
    public let south: Int, north: Int, winner: Side?, ending: Ending
    public init(_ count: (south: Int, north: Int), _ e: Ending, winner: Side? = nil) {
        south = count.south; north = count.north; ending = e
        self.winner = [.time, .resigned].contains(e) ? winner : e == .agreed ? nil : count.south == count.north ? nil : count.south > count.north ? .south : .north
    }
    public subscript(_ s: Side) -> Int { s == .south ? south : north }
    /// `27–19`
    public var score: String { "\(south)–\(north)" }
    public func words(_ rules: Rules) -> String {
        let w = winner?.name ?? "", l = winner?.other.name ?? "", end = winner == nil ? "It is a draw, \(south) each." : "\(w) wins, \(max(south, north)) to \(min(south, north))."
        switch ending {
        case .seeds: return "\(w) has more than half of all seeds and wins, \(max(south, north)) to \(min(south, north))."
        case .noMove: return "No move is left, so each keeps the seeds in their own row. \(end)"
        case .endless: return "The game would go on without an end, so " + (rules.endless == .own ? "each keeps the seeds in their own row. " : "the seeds on the board are shared. ") + end
        case .time: return "\(l) has no time left. \(w) wins."
        case .resigned: return "\(l) gave up. \(w) wins."
        case .agreed: return "Both agreed on a draw."
        }
    }
}

/// One game: its rules, where it began, what was played, how it ended.
public struct Game: Sendable, Equatable, Identifiable {
    public struct Move: Hashable, Sendable {
        /// 0 to 5, a house of the side that moves.
        public let house: Int
        /// Time left for both after the move, with a clock.
        public var times: Times?
    }
    /// No game can be longer: at most 47 takings, and at most 100 moves up to each and to the end.
    public static let longest = 48 * Rules.mostQuiet

    public private(set) var id: String
    public let rules: Rules, start: Position
    public private(set) var steps: [Move] = []
    /// One more than steps.
    public private(set) var positions: [Position]
    /// Taken back; the last one comes back first.
    public private(set) var undone: [Move] = []
    public var south = Player.person, north = Player.person
    /// Names that were given. Empty: what the player is.
    public var southName = "" { didSet { southName = Self.name(southName) } }
    public var northName = "" { didSet { northName = Self.name(northName) } }
    public let clock: ClockRule?
    /// Seconds the side to move has used for the move it is thinking about, or was when the game ended.
    public var spent = 0.0
    public private(set) var result: Result?
    /// From a text of others: nobody plays it here.
    public var isImported = false
    public var hints = 0, takenBack = 0
    /// Decides what a level is unsure about.
    public var seed: UInt64 = 0
    /// Whole seconds, as in the file.
    public var created = Date(timeIntervalSince1970: 0) { didSet { created = Self.whole(created) } }
    public var changed = Date(timeIntervalSince1970: 0) { didSet { changed = Self.whole(changed) } }
    public var review: Review?
    private static func whole(_ d: Date) -> Date { let t = d.timeIntervalSince1970; return Date(timeIntervalSince1970: t.isFinite ? min(max(t, -1e10), 1e11).rounded() : 0) }
    /// One line, no control characters, at most 80 characters.
    static func name(_ s: String) -> String { String(String(String.UnicodeScalarView(s.unicodeScalars.prefix(400).map { CharacterSet.controlCharacters.union(.newlines).contains($0) ? " " : $0 })).prefix(80)).trimmingCharacters(in: .whitespaces) }

    public init(id: String = Game.newID(), rules: Rules = .oware, start: Position = .start, clock: ClockRule? = nil) {
        self.id = id
        self.rules = rules
        self.start = start
        self.clock = clock
        positions = [start]
        settle()
    }
    public static func newID() -> String { UUID().uuidString.lowercased() }
    static func isID(_ s: String) -> Bool { (1...64).contains(s.utf8.count) && s.utf8.allSatisfy { (48...57).contains($0) || (97...122).contains($0) || $0 == 45 } }

    // MARK: Looking

    public var position: Position { positions[positions.count - 1] }
    public var turn: Side { position.turn }
    public var isOver: Bool { result != nil }
    public var isUsualStart: Bool { start == .start }
    public subscript(_ s: Side) -> Player { get { s == .south ? south : north } set { if s == .south { south = newValue } else { north = newValue } } }
    public func givenName(_ s: Side) -> String { s == .south ? southName : northName }
    public func left(_ s: Side) -> Double? {
        guard let clock else { return nil }
        let t = steps.last(where: { $0.times != nil })?.times ?? Times(Double(clock.base), Double(clock.base))
        return max(0, t[s] - (s == turn ? spent : 0))
    }
    public func taken(_ n: Int) -> Int { let s = positions[n].turn; return positions[n + 1].store(s) - positions[n].store(s) }
    /// The positions since the last taking, up to the one after `n` moves, itself included.
    public func since(_ n: Int? = nil) -> [Position] {
        let n = n ?? positions.count - 1
        var first = n
        while first > 0, positions[first - 1].seeds[12] == positions[n].seeds[12], positions[first - 1].seeds[13] == positions[n].seeds[13] { first -= 1 }
        return Array(positions[first...n])
    }
    /// The one person who plays against the computer.
    public var personSide: Side? { south.isPerson && !north.isPerson ? .south : north.isPerson && !south.isPerson ? .north : nil }

    // MARK: Playing

    /// False when the house may not be played, or the game is over.
    @discardableResult public mutating func play(_ house: Int) -> Bool {
        guard result == nil, let next = position.after(house, rules) else { return false }
        var times: Times?
        if let clock, !isImported {
            var t = Times(left(.south)!, left(.north)!)
            t[turn] += Double(clock.plus)
            times = t
        }
        steps.append(Move(house: house, times: times))
        positions.append(next)
        undone = []
        spent = 0
        review = nil
        settle()
        return true
    }
    /// Ends the game when the rules say so.
    private mutating func settle() {
        let p = position
        if p.store(.south) > 24 || p.store(.north) > 24 { result = Result((p.store(.south), p.store(.north)), .seeds) }
        else if p.isOver(rules) { let g = p.gathered; result = Result((g.store(.south), g.store(.north)), .noMove) }
        else {
            let past = since()
            if past.count > Rules.mostQuiet || past.count(where: { $0 == p }) >= 3 { result = Result(p.endless(rules), .endless) }
        }
    }
    public mutating func takeBack(_ n: Int = 1) {
        for _ in 0..<min(n, steps.count) { undone.append(steps.removeLast()); positions.removeLast() }
        result = nil
        spent = 0
        review = nil
        takenBack += 1
    }
    /// Plays again what was taken back.
    public mutating func bringBack(_ n: Int = 1) {
        for _ in 0..<min(n, undone.count) where result == nil {
            let s = undone.removeLast()
            guard let next = position.after(s.house, rules) else { undone = []; return }
            steps.append(s)
            positions.append(next)
            spent = 0
            settle()
        }
    }
    private var count: (south: Int, north: Int) { (position.store(.south), position.store(.north)) }
    public mutating func resign(_ s: Side) { if result == nil { result = Result(count, .resigned, winner: s.other) } }
    public mutating func agreeDraw() { if result == nil { result = Result(count, .agreed) } }
    public mutating func runOut() { if result == nil, clock != nil { result = Result(count, .time, winner: turn.other) } }
    /// What a file says about an end the board does not show. Only these three can be.
    mutating func end(_ e: Ending, winner: Side?) {
        guard result == nil else { return }
        switch e {
        case .agreed: result = Result(count, .agreed)
        case .resigned, .time: if let winner { result = Result(count, e, winner: winner) }
        default: break
        }
    }
    public mutating func renew(id: String = Game.newID()) { self.id = id }
    /// Another game with the same past. What was taken back stays in the finished one, so nothing is won twice.
    public mutating func branch() { renew(); undone = [] }
}

// MARK: - In a file

/// Reading plays the game through, so what comes out follows the rules.
extension Game: Codable {
    private enum Key: String, CodingKey { case id, rules, start, moves, times, undone, undoneTimes, south, north, southName, northName, clock, spent, ending, winner, isImported, hints, takenBack, seed, created, changed, review }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func bad(_ k: Key, _ text: String) -> DecodingError { .dataCorruptedError(forKey: k, in: c, debugDescription: text) }
        let id = try c.decode(String.self, forKey: .id)
        guard Self.isID(id) else { throw bad(.id, "not a number of a game") }
        let clock = try c.decodeIfPresent(ClockRule.self, forKey: .clock)
        guard clock?.isSound != false else { throw bad(.clock, "impossible clock") }
        var first = Position.start
        if let t = try c.decodeIfPresent(String.self, forKey: .start) { guard let p = Position(t) else { throw bad(.start, "impossible start") }; first = p }
        self.init(id: id, rules: try c.decode(Rules.self, forKey: .rules), start: first, clock: clock)
        isImported = try c.decodeIfPresent(Bool.self, forKey: .isImported) ?? false
        func read(_ k: Key, _ t: Key) throws -> [Move] {
            let text = try c.decodeIfPresent(String.self, forKey: k) ?? ""
            let times = try c.decodeIfPresent([Times].self, forKey: t)
            guard text.utf8.count <= Self.longest, times == nil || times!.count == text.utf8.count, times?.allSatisfy({ (0...1e7).contains($0.south) && (0...1e7).contains($0.north) }) != false else { throw bad(k, "wrong moves") }
            return try text.utf8.enumerated().map { n, u in
                guard (49...54).contains(u) else { throw bad(k, "not a move") }
                return Move(house: Int(u) - 49, times: times?[n])
            }
        }
        for m in try read(.moves, .times) {
            guard play(m.house) else { throw bad(.moves, "a move that is not possible") }
            steps[steps.count - 1].times = m.times
        }
        // Checked when they come back; a wrong one does no harm
        undone = try read(.undone, .undoneTimes)
        func player(_ k: Key) throws -> Player {
            let n = try c.decodeIfPresent(Int.self, forKey: k) ?? 0
            guard (0...8).contains(n) else { throw bad(k, "unknown player") }
            return n == 0 ? .person : .level(n)
        }
        south = try player(.south)
        north = try player(.north)
        southName = Self.name(try c.decodeIfPresent(String.self, forKey: .southName) ?? "")
        northName = Self.name(try c.decodeIfPresent(String.self, forKey: .northName) ?? "")
        let s = try c.decodeIfPresent(Double.self, forKey: .spent) ?? 0
        spent = s.isFinite ? min(1e7, max(0, s)) : 0
        hints = min(100_000, max(0, try c.decodeIfPresent(Int.self, forKey: .hints) ?? 0))
        takenBack = min(100_000, max(0, try c.decodeIfPresent(Int.self, forKey: .takenBack) ?? 0))
        seed = try c.decodeIfPresent(UInt64.self, forKey: .seed) ?? 0
        created = Self.whole(Date(timeIntervalSince1970: try c.decodeIfPresent(Double.self, forKey: .created) ?? 0))
        changed = Self.whole(Date(timeIntervalSince1970: try c.decodeIfPresent(Double.self, forKey: .changed) ?? 0))
        if let e = try c.decodeIfPresent(Ending.self, forKey: .ending) { end(e, winner: try c.decodeIfPresent(Side.self, forKey: .winner)) }
        // A review can be made again, so a wrong one is only left out
        if let r = try? c.decodeIfPresent(Review.self, forKey: .review), r.isSound(for: self) { review = r }
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(id, forKey: .id)
        try c.encode(rules, forKey: .rules)
        if !isUsualStart { try c.encode(start.text, forKey: .start) }
        func write(_ s: [Move], _ k: Key, _ t: Key) throws {
            if s.isEmpty { return }
            try c.encode(s.map { "\($0.house + 1)" }.joined(), forKey: k)
            let times = s.compactMap(\.times)
            if times.count == s.count { try c.encode(times, forKey: t) }
        }
        try write(steps, .moves, .times)
        try write(undone, .undone, .undoneTimes)
        func number(_ p: Player) -> Int { if case .level(let n) = p { n } else { 0 } }
        try c.encode(number(south), forKey: .south)
        try c.encode(number(north), forKey: .north)
        if !southName.isEmpty { try c.encode(southName, forKey: .southName) }
        if !northName.isEmpty { try c.encode(northName, forKey: .northName) }
        try c.encodeIfPresent(clock, forKey: .clock)
        if spent > 0 { try c.encode(spent, forKey: .spent) }
        if let r = result { try c.encode(r.ending, forKey: .ending); try c.encodeIfPresent(r.winner, forKey: .winner) }
        if isImported { try c.encode(true, forKey: .isImported) }
        if hints > 0 { try c.encode(hints, forKey: .hints) }
        if takenBack > 0 { try c.encode(takenBack, forKey: .takenBack) }
        try c.encode(seed, forKey: .seed)
        try c.encode(created.timeIntervalSince1970, forKey: .created)
        try c.encode(changed.timeIntervalSince1970, forKey: .changed)
        try c.encodeIfPresent(review, forKey: .review)
    }
}
