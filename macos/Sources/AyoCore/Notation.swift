import Foundation

/// Why something was not taken, in words for the user.
public struct Refusal: Error, Equatable, Sendable { public let text: String; public init(_ t: String) { text = t } }

/// Games as text, to send and to keep.
public enum Notation {
    public static let head = "Novrin Ayo", mostBytes = 1 << 20, mostGames = 1_000

    public static func text(_ g: Game, south: String, north: String) -> String {
        var out = ["\(head) 1", "Rules: \(g.rules.text)", "South: \(Game.name(south))", "North: \(Game.name(north))", "Date: \(Day(g.created).text)"]
        if !g.isUsualStart { out.append("Start: \(g.start.text)") }
        var line = "Moves:"
        for s in g.steps {
            if line.utf8.count > 76 { out.append(line); line = "Moves:" }
            line += " \(s.house + 1)"
        }
        if !g.steps.isEmpty { out.append(line) }
        if let r = g.result {
            if r.ending == .agreed { out.append("End: agreed") }
            if [.time, .resigned].contains(r.ending), let w = r.winner { out.append("End: \(r.ending == .time ? "time" : "gave up") \(w.other.name)") }
            out.append("Result: \(r.south)-\(r.north)")
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// All games in a text, each with its problem or not. Every game gets a number of its own.
    public static func read(_ data: Data) -> (games: [Game], problems: [String]) {
        guard data.count <= mostBytes else { return ([], ["The text is larger than 1 MB."]) }
        let text = (String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var parts: [[Substring]] = []
        for l in text.split(separator: "\n", omittingEmptySubsequences: true) {
            // A mark some programs put at the beginning of a file
            let line = l.drop { $0 == " " || $0 == "\t" || $0 == "\u{FEFF}" }
            if line.hasPrefix(head + " ") { parts.append([line]) } else if !parts.isEmpty { parts[parts.count - 1].append(line) }
        }
        guard !parts.isEmpty else { return ([], ["No game was found. A game begins with the line “\(head) 1”."]) }
        var games: [Game] = [], problems: [String] = []
        for (n, p) in parts.enumerated() {
            if games.count == mostGames { problems.append("Only the first \(mostGames) games were read."); break }
            do { games.append(try one(p)) } catch { problems.append("Game \(n + 1): \((error as? Refusal)?.text ?? "It cannot be read.")") }
        }
        return (games, problems)
    }
    private static func one(_ lines: [Substring]) throws -> Game {
        guard Int(lines[0].dropFirst(head.count + 1).trimmingCharacters(in: .whitespaces)) == 1 else { throw Refusal("It was written by a newer version.") }
        var rules: Rules?, start = Position.start, names = ["", ""], houses: [Int] = [], day: Day?, end: (Ending, Side?)?
        for l in lines.dropFirst() {
            guard let colon = l.firstIndex(of: ":") else { continue }
            let value = l[l.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch l[..<colon].lowercased() {
            case "rules": guard let r = Rules(value) else { throw Refusal("Its rules are not known here.") }; rules = r
            case "start": guard let p = Position(value) else { throw Refusal("Its first position is not possible.") }; start = p
            case "south": names[0] = Game.name(value)
            case "north": names[1] = Game.name(value)
            case "date": day = Day(value)
            case "end":
                switch value.lowercased() {
                case "agreed": end = (.agreed, nil)
                case "time south": end = (.time, .north)
                case "time north": end = (.time, .south)
                case "gave up south": end = (.resigned, .north)
                case "gave up north": end = (.resigned, .south)
                default: break
                }
            case "moves":
                for w in value.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
                    guard w.utf8.count == 1, let h = Int(w), (1...6).contains(h) else { throw Refusal("Move \(houses.count + 1) is not a house from 1 to 6.") }
                    houses.append(h - 1)
                    guard houses.count <= Game.longest else { throw Refusal("It is longer than any game can be.") }
                }
            default: break
            }
        }
        guard let rules else { throw Refusal("The line with its rules is missing.") }
        var g = Game(rules: rules, start: start)
        g.isImported = true
        for (n, h) in houses.enumerated() {
            guard !g.isOver else { throw Refusal("It goes on after its end, at move \(n + 1).") }
            guard g.play(h) else { throw Refusal("Move \(n + 1) is not possible.") }
        }
        if let end { g.end(end.0, winner: end.1) }
        g.southName = names[0]
        g.northName = names[1]
        if let d = day { g.created = d.date }
        return g
    }
}

/// Houses and moves in words.
public enum Words {
    public static let order = ["first", "second", "third", "fourth", "fifth", "sixth"]
    public static func seeds(_ n: Int) -> String { n == 0 ? "empty" : n == 1 ? "1 seed" : "\(n) seeds" }
    /// `your third house`, `the computer's third house`, `North's third house`
    public static func house(_ place: Int, _ whose: (Side) -> String) -> String { "\(whose(Position.side(of: place))) \(order[place % 6]) house" }
}
