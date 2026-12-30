import Foundation

/// How a game against a level ended, for those that were deleted.
public struct Score: Codable, Equatable, Sendable {
    /// 1 won, 0 draw, -1 lost.
    public var level: Int, end: Int
    public init(level: Int, end: Int) { self.level = level; self.end = end }
    /// Nil unless one person played a level to the end here.
    public init?(_ g: Game) {
        guard !g.isImported, let r = g.result, let s = g.personSide, case .level(let n) = g[s.other] else { return nil }
        self.init(level: n, end: r.winner == nil ? 0 : r.winner == s ? 1 : -1)
    }
}
/// What was solved and learned, and which game is on the board.
public struct Record: Codable, Equatable, Sendable {
    /// Numbers of puzzles. What was solved without help and at the first try is also in `clean`.
    public var solved: Set<Int> = [], clean: Set<Int> = []
    /// Days as `2026-12-29`.
    public var days: Set<String> = []
    public var lessons: Set<String> = []
    public var table: String?
    /// Results of deleted games by the number of the game.
    public var deleted: [String: Score] = [:]
    public init() {}
    /// Whatever is missing or wrong is left out, the rest is kept.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        solved = (try? c.decode(Set<Int>.self, forKey: .solved)) ?? []
        clean = (try? c.decode(Set<Int>.self, forKey: .clean)) ?? []
        days = (try? c.decode(Set<String>.self, forKey: .days)) ?? []
        lessons = (try? c.decode(Set<String>.self, forKey: .lessons)) ?? []
        table = try? c.decodeIfPresent(String.self, forKey: .table)
        deleted = ((try? c.decode([String: Score].self, forKey: .deleted)) ?? [:]).filter { (1...8).contains($0.value.level) && (-1...1).contains($0.value.end) }
        isWhole = c.allKeys.allSatisfy { k in switch k {
        case .solved: (try? c.decode(Set<Int>.self, forKey: k)) != nil
        case .clean: (try? c.decode(Set<Int>.self, forKey: k)) != nil
        case .days: (try? c.decode(Set<String>.self, forKey: k)) != nil
        case .lessons: (try? c.decode(Set<String>.self, forKey: k)) != nil
        case .table: (try? c.decodeIfPresent(String.self, forKey: k)) != nil
        case .deleted: (try? c.decode([String: Score].self, forKey: k)) != nil
        } }
    }
    private enum CodingKeys: String, CodingKey { case solved, clean, days, lessons, table, deleted }
    /// Everything in the file could be read.
    public private(set) var isWhole = true
}

public struct Settings: Codable, Equatable, Sendable {
    public enum Wood: String, Codable, CaseIterable, Sendable { case iroko, mahogany, ebony }
    public enum Seed: String, Codable, CaseIterable, Sendable { case grey, red, cream }
    public enum Light: String, Codable, CaseIterable, Sendable { case system, light, dark }
    public enum Choice: String, Codable, CaseIterable, Sendable { case first, second, any }
    public var wood = Wood.iroko, seed = Seed.grey, light = Light.system
    /// 1 slow to 5 quick, 6 at once.
    public var speed = 3
    public var showsCount = true, looksAhead = true, asks = false
    public var hasSound = true, volume = 0.5
    /// What was chosen for the last game.
    public var level = 2, isAlone = true, begins = Choice.first
    public var clock: ClockRule?
    public var rules = Rules.oware
    /// The rules somebody put together, kept when another set is chosen.
    public var own: Rules?
    public init() {}
    /// A setting that is missing or not known takes its usual value.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), u = Settings()
        func get<T: Decodable>(_ k: CodingKeys, _ usual: T) -> T { (try? c.decode(T.self, forKey: k)) ?? usual }
        wood = get(.wood, u.wood); seed = get(.seed, u.seed); light = get(.light, u.light)
        speed = min(6, max(1, get(.speed, u.speed)))
        showsCount = get(.showsCount, true); looksAhead = get(.looksAhead, true); asks = get(.asks, false)
        hasSound = get(.hasSound, true)
        let v = get(.volume, 0.5)
        volume = v.isFinite ? min(1, max(0, v)) : 0.5
        level = min(8, max(1, get(.level, u.level))); isAlone = get(.isAlone, true); begins = get(.begins, u.begins)
        clock = (try? c.decodeIfPresent(ClockRule.self, forKey: .clock)).flatMap { $0 }.flatMap { $0.isSound ? $0 : nil }
        rules = get(.rules, u.rules)
        own = (try? c.decodeIfPresent(Rules.self, forKey: .own)).flatMap { $0 }
    }
}
