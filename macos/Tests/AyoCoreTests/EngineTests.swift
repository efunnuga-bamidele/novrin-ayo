import Foundation
import PlainAyo
import Testing
@testable import AyoCore

/// Few seeds, with stores that make both results possible.
func small(_ dice: inout Dice, seeds: Int) -> Position {
    var h = Array(repeating: 0, count: 12)
    for _ in 0..<seeds { h[dice.below(12)] += 1 }
    let south = 24 - dice.below(min(24, seeds)), north = 48 - seeds - south
    return north > 24 ? board(h) : Position(h, south, north, dice.below(2) == 0 ? .south : .north)!
}

@Suite struct EngineTests {
    /// Against trying everything without any shortcut.
    @Test func theSearchFindsWhatFullSearchFinds() {
        var dice = Dice(21), won = 0, lost = 0
        let e = Engine(megabytes: 2)
        for r in [Rules.oware, .relay, Rules(take: .last, empty: .free, all: .takes, endless: .shared), Rules(take: .both, all: .banned)] {
            for _ in 0..<60 {
                let p = small(&dice, seeds: 3 + dice.below(5))
                guard !p.isOver(r) else { continue }
                let depth = 7, truth = Plain(p, r).outcome(depth)
                e.forget()
                let v = e.values([p], rules: r, depth: depth)!.map(\.value).max()!
                let f = e.search([p], rules: r, limit: Limit(depth: depth))
                for s in [v, f.score] {
                    if truth == 1 { #expect(s > Engine.sure, "\(p.text) \(r.text) \(s)"); won += 1 }
                    if truth == -1 { #expect(s < -Engine.sure, "\(p.text) \(r.text) \(s)"); lost += 1 }
                    // It may see further along takings, but never says something is sure that full search a little deeper contradicts
                    if truth == 0, abs(s) > Engine.sure { #expect(Plain(p, r).outcome(depth + 2) != (s > 0 ? -1 : 1)) }
                }
                // The move it plays keeps what it says
                if truth == 1 { #expect(-Plain(p.after(f.house!, r)!, r).outcome(depth, past: [Plain(p, r)]) == 1, "\(p.text) \(r.text)") }
            }
        }
        #expect(won > 60 && lost > 30, "\(won) \(lost)")
    }
    @Test func aLimitOrAStopEndsIt() {
        let e = Engine(megabytes: 2)
        #expect(e.search([.start], rules: .oware, limit: Limit(nodes: 1)).house != nil)
        #expect(e.search([.start], rules: .oware, limit: Limit(nodes: 5_000)).nodes <= 5_000)
        #expect(e.search([.start], rules: .relay, limit: Limit(seconds: 0.05)).house != nil)
        let s = Stop(); s.now()
        #expect(e.search([.start], rules: .oware, limit: Limit(), stop: s).house != nil)
        let late = Stop()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { late.now() }
        #expect(e.search([.start], rules: .oware, limit: Limit(), stop: late).depth > 3)
        #expect(e.values([.start], rules: .oware, depth: 40, stop: s) == nil)
    }
    @Test func theSameSearchGivesTheSameMove() {
        let a = Engine(), b = Engine(), l = Limit(nodes: 50_000)
        #expect(a.search([.start], rules: .oware, limit: l) == b.search([.start], rules: .oware, limit: l))
    }
    @Test func solverAgreesWithThePlainRules() {
        var dice = Dice(33), yes = 0, no = 0
        for r in [Rules.oware, .relay, Rules(empty: .free, all: .takes)] {
            for _ in 0..<150 {
                let p = small(&dice, seeds: 4 + dice.below(14))
                guard !p.isOver(r) else { continue }
                var s = Solver([p], r)
                for n in 0...2 {
                    let truth = Plain(p, r).wins(p.turn.rawValue, n), found = s.wins(p, in: n)
                    #expect(truth == found, "\(p.text) \(r.text) \(n)")
                    if truth { yes += 1 } else { no += 1 }
                }
            }
        }
        #expect(yes > 50 && no > 50, "\(yes) \(no)")
    }

    // MARK: Levels

    @Test func levelsPlayOnlyWhatIsAllowedAndRepeat() {
        let e = Engine(megabytes: 2)
        for r in [Rules.oware, .relay] { for l in Level.all {
            var g = Game(rules: r); g.seed = 99
            for _ in 0..<12 where !g.isOver {
                let h = l.house(in: g, engine: e, nodes: 3_000), again = l.house(in: g, engine: e, nodes: 3_000)
                #expect(h != nil && g.position.after(h!, r) != nil)
                if l.number < 7 { #expect(h == again) }
                g.play(h!)
            }
        } }
    }
    /// Every level takes seeds that nothing can take back, also the first one.
    @Test func noLevelMissesAGift() {
        let p = board([1, 0, 1, 3, 0, 4, 1, 2, 1, 2, 5, 0]), e = Engine(megabytes: 2)
        for l in Level.all { for seed in 0..<8 { var g = Game(start: p); g.seed = UInt64(seed); #expect(l.house(in: g, engine: e, nodes: 20_000) == 5, "\(l.name)") } }
    }
    /// Far apart, so few games are enough. The neighbours are measured with AyoLab.
    @Test func higherLevelsAreStronger() {
        for r in [Rules.oware, .relay] { for (low, high) in [(1, 3), (2, 5), (4, 7)] {
            var points = 0.0
            let a = Engine(megabytes: 2), b = Engine(megabytes: 2)
            for n in 0..<16 {
                var dice = Dice(UInt64(n / 2)), g = Game(rules: r)
                g.seed = UInt64(n / 2)
                for _ in 0..<3 where !g.isOver { let m = g.position.moves(r); g.play(m[dice.below(m.count)]) }
                let strong: Side = n % 2 == 0 ? .south : .north
                a.forget(); b.forget()
                while !g.isOver { g.play((g.turn == strong ? Level[high].house(in: g, engine: a, nodes: 20_000) : Level[low].house(in: g, engine: b))!) }
                points += g.result!.winner == nil ? 0.5 : g.result!.winner == strong ? 1 : 0
            }
            #expect(points >= 10, "level \(high) got \(points) of 16 against \(low), \(r.name)")
        } }
    }
    @Test func theClockIsRespected() {
        for l in Level.all { #expect(l.seconds(left: 0.01, plus: 0) <= 0.02 && l.seconds(left: 3, plus: 0) < 1 && l.seconds(left: 600, plus: 30) <= 4) }
        var g = Game(clock: ClockRule(1, 0)); g.seed = 1
        #expect(Level[8].house(in: g, engine: Engine(megabytes: 2), seconds: 0.05) != nil)
    }

    // MARK: Reasons

    /// Everything a reason says is checked against the plain rules.
    @Test func reasonsAreTrue() throws {
        var dice = Dice(55), kinds: [String: Int] = [:]
        for r in [Rules.oware, .relay, Rules(empty: .free, all: .takes)] { for _ in 0..<250 {
            var p = Position.start
            if dice.below(2) == 0 { p = small(&dice, seeds: 6 + dice.below(20)) } else { for _ in 0..<(4 + dice.below(24)) where !p.isOver(r) { let m = p.moves(r); p = p.after(m[dice.below(m.count)], r)! } }
            guard !p.isOver(r) else { continue }
            let plain = Plain(p, r)
            for h in p.moves(r) {
                let t = Reason.words([p], h, r, looked: 5), q = plain.sow(h).after
                func number(_ before: String) -> Int? { t.range(of: before).flatMap { Int(t[$0.upperBound...].prefix { $0.isNumber }) } }
                #expect(!t.isEmpty && !t.contains("empty"))
                if t.contains("only move") { kinds["only", default: 0] += 1; #expect(plain.moves.count == 1); continue }
                if t == "It wins the game." { kinds["wins", default: 0] += 1; #expect(q.wins(p.turn.rawValue, 0)); continue }
                if let n = number("It wins with at most ") { kinds["force", default: 0] += 1; #expect(q.wins(p.turn.rawValue, n - 1) && !q.wins(p.turn.rawValue, n - 2)); continue }
                let over = q.isWon || q.moves.isEmpty, rest = over ? 0 : q.most()
                if let n = number("It takes ") { kinds["takes", default: 0] += 1; #expect(n == plain.sow(h).taken) } else { #expect(plain.sow(h).taken == 0) }
                if let n = number("could take ") {
                    kinds["guards", default: 0] += 1
                    var other = plain; other.mover = 1 - plain.mover
                    #expect(other.most() == n)
                    #expect(t.contains("now nothing") ? rest == 0 : number("now at most ") == rest)
                }
                if t.contains("take nothing back") { kinds["safe", default: 0] += 1; #expect(rest == 0) }
                if let n = number("prepares to take ") { kinds["prepares", default: 0] += 1; var mine = q; mine.mover = plain.mover; #expect(mine.most() == n) }
            }
        } }
        for k in ["only", "wins", "force", "takes", "guards", "safe", "prepares"] { #expect(kinds[k, default: 0] > 5, "\(kinds)") }
    }

    // MARK: Review

    @Test func reviewFindsAGift() {
        // South gives nine seeds away and plays on
        var g = Game()
        var dice = Dice(6)
        let e = Engine(megabytes: 4)
        while !g.isOver { let m = g.position.moves(.oware); g.play(g.turn == .north ? e.search(g.since(), rules: .oware, limit: Limit(nodes: 4_000)).house! : m[dice.below(m.count)]) }
        var seen = 0
        let r = Review.make(for: g, engine: e, stop: Stop(), nodes: 8_000) { _ in seen += 1 }
        #expect(r.isDone(for: g) && seen == g.positions.count && r.isSound(for: g))
        #expect(g.result?.winner == .north && r.scores.last! < -Engine.sure && r.best.last == -1)
        let slips = r.slips(in: g)
        #expect(!slips.isEmpty && slips.allSatisfy { $0.better != $0.played && g.positions[$0.step].after($0.better, .oware) != nil && !$0.reason.isEmpty && $0.loss >= 0.08 })
        #expect(Review.turn(slips)?.side == .south)
        g.review = r
        #expect(try! JSONDecoder().decode(Game.self, from: JSONEncoder().encode(g)).review == r)
        g.takeBack()
        #expect(g.review == nil)
    }
    @Test func aStoppedReviewGoesOn() {
        var g = Game()
        for _ in 0..<10 { g.play(g.position.moves(.oware)[0]) }
        let s = Stop(), e = Engine(megabytes: 2)
        g.review = Review.make(for: g, engine: e, stop: s, nodes: 2_000) { if $0.scores.count == 4 { s.now() } }
        #expect(g.review!.scores.count == 4 && !g.review!.isDone(for: g))
        #expect(Review.make(for: g, engine: e, stop: Stop(), nodes: 2_000).isDone(for: g))
    }
}

@Suite struct PuzzleTests {
    /// The plain rules say the same as the app about a puzzle.
    static func check(_ z: Puzzle) {
        let p = Plain(z.start, z.rules), all = p.moves
        #expect(z.start.turn == .south && all.contains(z.house))
        switch z.goal {
        case .most:
            let t = all.map { p.sow($0).taken }.sorted(by: >)
            #expect(p.sow(z.house).taken == t[0] && t[1] <= t[0] - 2 && t[1] > 0)
        case .nothing:
            var n = p; n.mover = 1
            #expect(n.most() >= 3)
            for h in all { let q = p.sow(h).after, none = q.isWon || q.moves.isEmpty || q.most() == 0; #expect(none == (h == z.house)) }
        case .win2, .win3:
            let n = z.goal.length
            #expect(!p.wins(0, n - 1))
            for h in all { #expect(p.sow(h).after.wins(0, n - 1) == (h == z.house), "\(z.id)") }
        }
        #expect(Puzzle.right(z.goal, z.start, z.rules) == [z.house])
        #expect((1...5).contains(z.difficulty))
        for h in all where h != z.house { #expect(!Puzzle.wrong(z.goal, h, z.start, z.rules).contains("takes 0")) }
    }
    @Test func everyPuzzleOfTheListIsRight() async {
        #expect(Puzzle.all.count == 180 && Set(Puzzle.all.map(\.id)).count == 180 && Set(Puzzle.all.map(\.start)).count == 180)
        for z in Puzzle.all { Self.check(z) }
    }
    /// Against the best defence the right moves always win in time.
    @Test func forcedWinsCanBePlayedOut() {
        for z in Puzzle.all where z.goal.length > 1 {
            var p = z.start, left = z.goal.length, past = [Position]()
            while p.store(.south) < 25, left > 0 {
                let r = Puzzle.right(z.goal, p, z.rules, left: left)
                #expect(!r.isEmpty, "\(z.id)")
                guard let h = r.last else { break }
                past.append(p)
                p = p.after(h, z.rules)!
                left -= 1
                if p.isOver(z.rules) { break }
                var s = Solver([z.start], z.rules)
                p = p.after(s.defence(p, most: left)!, z.rules)!
                if p.isOver(z.rules) { break }
            }
            #expect(p.isOver(z.rules) && p.gathered.store(.south) > 24, "\(z.id)")
        }
    }
    /// A year of days, each checked. The date alone decides.
    @Test func everyDayHasAPuzzle() {
        var d = Day(2027, 1, 1)!, goals: [Puzzle.Goal: Int] = [:]
        for _ in 0..<366 {
            let z = Maker.daily(d)
            Self.check(z)
            goals[z.goal, default: 0] += 1
            d = d.adding(1)
        }
        #expect(goals.count == 4, "\(goals)")
    }
    /// These days must never change, or the same day would give different puzzles in different versions.
    @Test(arguments: [("2026-12-29", "win2 2 4 4 0 2 0 0 0 2 1 0 0 24 9 S 2"), ("2027-01-01", "nothing 0 1 1 0 7 10 6 2 2 0 1 3 3 12 S 2"), ("2028-02-29", "win2 1 4 3 10 2 5 1 1 0 0 0 0 19 2 S 3"), ("2030-07-06", "win2 1 0 2 0 1 0 0 0 0 0 1 0 21 22 S 0")]) func knownDays(_ day: String, _ known: String) {
        let z = Maker.daily(Day(day)!)
        let found = "\(z.goal.rawValue) \(z.start.text) \(z.house)"
        #expect(found == known)
    }
}
