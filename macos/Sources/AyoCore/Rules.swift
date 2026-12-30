/// South sits below, North above.
public enum Side: Int, Codable, CaseIterable, Sendable {
    case south, north
    public var other: Side { self == .south ? .north : .south }
    public var name: String { self == .south ? "South" : "North" }
}

/// How a game is played. Places differ, so nearly everything is a choice.
public struct Rules: Hashable, Sendable {
    public enum Take: String, CaseIterable, Sendable {
        /// Sowing once: two or three in the last house, and in the houses directly before it.
        case row
        /// The same, but only in the last house.
        case last
        /// Relay: the last seed in an empty house of the own row takes what lies opposite. The seed itself stays.
        case opposite
        /// The same, and the last seed is taken too.
        case both
    }
    /// The other row is empty before a move.
    public enum Empty: String, CaseIterable, Sendable { case feed, free }
    /// A move would take everything the other row holds.
    public enum All: String, CaseIterable, Sendable { case nothing, banned, takes }
    /// A game without an end.
    public enum Endless: String, CaseIterable, Sendable { case own, shared }

    public var take: Take, empty: Empty, all: All, endless: Endless
    public init(take: Take = .row, empty: Empty = .feed, all: All = .nothing, endless: Endless = .own) { self.take = take; self.empty = empty; self.all = all; self.endless = endless }

    public static let oware = Rules()
    public static let relay = Rules(take: .opposite, all: .takes)
    public var isRelay: Bool { take == .opposite || take == .both }

    /// After so many rounds a relay stops where it is. A few would never end.
    public static let mostRounds = 40
    /// So many moves in a row without a taking end the game.
    public static let mostQuiet = 100

    public var name: String { self == .oware ? "Twos and Threes" : self == .relay ? "Relay" : (isRelay ? "Relay" : "Twos and Threes") + ", own choices" }
    /// As in a file: `sow=once take=row empty=feed all=nothing endless=own`.
    public var text: String { "sow=\(isRelay ? "relay" : "once") take=\(take.rawValue) empty=\(empty.rawValue) all=\(all.rawValue) endless=\(endless.rawValue)" }
    public init?(_ text: some StringProtocol) {
        var found: [String: String] = [:]
        for w in text.split(separator: " ") {
            let p = w.split(separator: "=", omittingEmptySubsequences: false)
            guard p.count == 2, found.updateValue(String(p[1]), forKey: String(p[0])) == nil else { return nil }
        }
        guard found.count == 5, let sow = found["sow"], let take = found["take"].flatMap(Take.init), let empty = found["empty"].flatMap(Empty.init),
              let all = found["all"].flatMap(All.init), let endless = found["endless"].flatMap(Endless.init) else { return nil }
        self.init(take: take, empty: empty, all: all, endless: endless)
        guard sow == (isRelay ? "relay" : "once") else { return nil }
    }
}
extension Rules: Codable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer(), t = try c.decode(String.self)
        guard let r = Rules(t) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "unknown rules") }
        self = r
    }
    public func encode(to encoder: any Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(text) }
}
