import AyoCore
import Foundation

// SwiftUI and Swift have types of the same names
typealias Game = AyoCore.Game
typealias Settings = AyoCore.Settings

extension Game {
    /// Who plays, in words.
    func name(_ s: Side) -> String {
        let n = givenName(s)
        if !n.isEmpty { return n }
        if case .level(let l) = self[s] { return "Level \(l), \(Level[l].name)" }
        return isImported ? "Unknown" : personSide != nil ? "You" : s.name
    }
    /// Short, for the stores.
    func label(_ s: Side) -> String { if case .level(let l) = self[s] { "Level \(l)" } else { givenName(s).isEmpty ? personSide != nil && !isImported ? "You" : s.name : givenName(s) } }
    /// Before a house: `Your`, `The computer’s`, `South’s`.
    func owner(_ s: Side) -> String { personSide == nil || isImported ? "\(s.name)’s" : self[s].isPerson ? "Your" : "The computer’s" }
    /// `move 59 of North`, as the list of moves counts.
    func number(_ n: Int) -> String { "move \(roundOf(n)) of \(positions[n].turn.name)" }
    func roundOf(_ n: Int) -> Int { (n + (start.turn == .north ? 1 : 0)) / 2 + 1 }
    /// `third house, 4 seeds, takes 3`
    func words(_ n: Int) -> String {
        let p = positions[n], h = steps[n].house, t = taken(n)
        return "\(personSide == nil || isImported ? p.turn.name : self[p.turn].isPerson ? "You" : "The computer"): \(Words.order[h]) house, \(Words.seeds(p[p.place(h)]))" + (t > 0 ? ", takes \(t)" : "")
    }
}

/// What the list shows of a saved game.
struct GameLine: Identifiable, Equatable, Sendable {
    let id: String, south: String, north: String, result: String, about: String
    let created: Date, changed: Date
    let isImported: Bool, isOver: Bool
    /// How it ended against a level.
    let score: Score?
    /// In small letters, for the search.
    let text: String

    init(_ g: Game) {
        id = g.id
        south = g.name(.south)
        north = g.name(.north)
        result = g.result?.score ?? "running"
        created = g.created
        changed = g.changed
        isImported = g.isImported
        isOver = g.isOver
        score = Score(g)
        let n = g.steps.count
        about = [g.result.map { r in r.winner == nil ? "Draw" : "\(r.winner!.name) won" }, g.rules.name, g.isUsualStart ? nil : "Own position", n == 1 ? "1 move" : "\(n) moves", g.isImported ? "From a text" : nil].compactMap { $0 }.joined(separator: " · ")
        text = [south, north, result, about, created.formatted(date: .long, time: .omitted)].joined(separator: " ").lowercased()
    }
}
