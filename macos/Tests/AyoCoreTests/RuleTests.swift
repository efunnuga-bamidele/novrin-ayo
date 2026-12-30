import Foundation
import PlainAyo
import Testing
@testable import AyoCore

/// All sets of rules there are.
let allRules: [Rules] = Rules.Take.allCases.flatMap { t in Rules.Empty.allCases.flatMap { e in Rules.All.allCases.flatMap { a in Rules.Endless.allCases.map { Rules(take: t, empty: e, all: a, endless: $0) } } } }

extension Plain {
    init(_ p: Position, _ r: Rules) { self.init(rows: [Array(p.houses[0..<6]), Array(p.houses[6..<12])], stores: [p.store(.south), p.store(.north)], mover: p.turn.rawValue, law: r.text) }
}
/// Twelve houses; the stores get the rest, as equal as can be.
func board(_ h: [Int], _ turn: Side = .south) -> Position { let rest = 48 - h.reduce(0, +); return Position(h, rest / 2, rest - rest / 2, turn)! }
func ways(_ p: Position, _ r: Rules, _ d: Int) -> Int { d == 0 || p.isOver(r) ? 1 : p.moves(r).reduce(0) { $0 + ways(p.after($1, r)!, r, d - 1) } }

@Suite struct RuleTests {
    @Test func aMoveSowsOneByOneToTheRight() {
        let p = Position.start.after(2, .oware)!
        #expect(p.houses == [4, 4, 0, 5, 5, 5, 5, 4, 4, 4, 4, 4] && p.turn == .north)
        #expect(p.after(5, .oware)!.houses == [5, 5, 1, 6, 5, 5, 5, 4, 4, 4, 4, 0])
    }
    @Test func theEmptiedHouseIsPassedOver() {
        #expect(board([12, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1]).sown(0, .oware).after.houses[0] == 0)
        // 12 seeds: every other house gets one, the next one two. 11 seeds end just before the house
        let p = board([0, 0, 12, 0, 0, 0, 5, 5, 5, 5, 5, 5]).after(2, .oware)!
        #expect(p.houses == [1, 1, 0, 2, 1, 1, 6, 6, 6, 6, 6, 6])
        // 23 seeds: twice round, never into it
        #expect(board([0, 23, 0, 0, 0, 0, 4, 4, 4, 4, 4, 4]).after(1, .oware)!.houses == [2, 0, 3, 2, 2, 2, 6, 6, 6, 6, 6, 6])
    }
    @Test func twosAndThreesAreTaken() {
        // The last seed makes 3; before it 2, 3, then 4: three houses are taken
        let p = board([0, 0, 0, 0, 0, 5, 3, 1, 2, 1, 2, 6]), q = p.after(5, .oware)!
        #expect(q.houses == [0, 0, 0, 0, 0, 0, 4, 0, 0, 0, 0, 6] && q.store(.south) == p.store(.south) + 10)
        let last = p.after(5, Rules(take: .last))!
        #expect(last.houses == [0, 0, 0, 0, 0, 0, 4, 2, 3, 2, 0, 6])
        // A gap ends it: what lies before a house of another number stays
        #expect(board([0, 0, 0, 0, 0, 4, 1, 1, 4, 1, 0, 9]).after(5, .oware)!.houses == [0, 0, 0, 0, 0, 0, 2, 2, 5, 0, 0, 9])
        // Not in the own row, also when the row before it would fit
        #expect(board([0, 1, 0, 1, 0, 0, 5, 5, 5, 5, 5, 5]).after(1, .oware)!.houses == [0, 0, 1, 1, 0, 0, 5, 5, 5, 5, 5, 5])
        #expect(board([1, 1, 0, 0, 0, 8, 1, 1, 1, 1, 1, 1]).after(5, .oware)!.houses == [2, 2, 0, 0, 0, 0, 2, 2, 2, 2, 2, 2])
        // Going back it stops at the end of the other row
        #expect(board([1, 1, 1, 1, 2, 1, 1, 9, 0, 0, 0, 0]).after(5, .oware)!.houses == [1, 1, 1, 1, 2, 0, 0, 9, 0, 0, 0, 0])
    }
    @Test func northTakesToo() {
        let p = board([1, 2, 7, 0, 0, 0, 0, 0, 0, 0, 0, 2], .north), q = p.after(5, .oware)!
        #expect(q.houses == [0, 0, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0] && q.store(.north) == p.store(.north) + 5)
    }
    @Test func takingEverything() {
        let p = board([4, 0, 0, 0, 0, 2, 1, 1, 0, 0, 0, 0])
        #expect(p.after(5, .oware)!.houses == [4, 0, 0, 0, 0, 0, 2, 2, 0, 0, 0, 0] && p.taken(5, .oware) == 0)
        #expect(p.trace(5, .oware).last == .spare([7, 6]))
        #expect(p.moves(Rules(all: .banned)) == [0] && p.refusal(5, Rules(all: .banned)) == .takesAll)
        let all = p.after(5, Rules(all: .takes))!
        #expect(all.row(.north) == 0 && all.store(.south) == p.store(.south) + 4)
        // Only such a move is left: it is allowed and takes nothing
        let only = board([0, 0, 0, 0, 0, 2, 1, 1, 0, 0, 0, 0])
        #expect(only.moves(Rules(all: .banned)) == [5] && only.after(5, Rules(all: .banned))!.row(.north) == 4)
        // One seed that is not reached: nothing special
        #expect(board([4, 0, 0, 0, 0, 2, 1, 1, 0, 1, 0, 0]).after(5, .oware)!.houses == [4, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0])
    }
    @Test func givingSeeds() {
        let p = board([1, 0, 3, 0, 0, 1, 0, 0, 0, 0, 0, 0])
        #expect(p.moves(.oware) == [5] && p.refusal(0, .oware) == .mustFeed && p.refusal(1, .oware) == .empty && p.refusal(5, .oware) == nil)
        #expect(p.moves(Rules(empty: .free)) == [0, 2, 5])
        // Nothing reaches the other row: the end, and each keeps the own row
        let g = Game(start: Position([1, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0], 22, 23, .south)!)
        #expect(g.result?.ending == .noMove && g.result?.south == 25 && g.result?.north == 23 && g.result?.winner == .south)
        // The side to move has nothing, whatever the choice
        for r in allRules { let g = Game(rules: r, start: Position([0, 0, 0, 0, 0, 0, 1, 0, 2, 0, 0, 0], 23, 22, .south)!); #expect(g.result?.north == 25 && g.result?.ending == .noMove) }
    }
    @Test func relay() {
        // 1 into an empty own house takes what lies opposite: house 2 of South faces house 5 of North
        let p = board([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 1]), q = p.after(0, .relay)!
        #expect(q.houses == [0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1] && q.store(.south) == p.store(.south) + 5)
        let both = p.after(0, Rules(take: .both, all: .takes))!
        #expect(both.houses == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1] && both.store(.south) == p.store(.south) + 6)
        // Nothing opposite: nothing is taken, not even the last seed
        #expect(board([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]).after(0, Rules(take: .both))!.houses[1] == 1)
        // It goes on from a house with seeds, also from the other row, and ends in an empty one there without a taking
        #expect(board([0, 0, 0, 0, 0, 1, 1, 0, 0, 3, 0, 0]).after(5, .relay)!.houses == [0, 0, 0, 0, 0, 0, 0, 1, 1, 3, 0, 0])
        #expect(board([0, 0, 0, 0, 0, 1, 1, 0, 0, 3, 0, 0]).trace(5, .relay) == [.lift(5), .sow(6), .lift(6), .sow(7), .sow(8)])
        // The first house can get seeds again in a later round
        #expect(board([2, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 9]).trace(0, .relay) == [.lift(0), .sow(1), .sow(2), .lift(2), .sow(3), .sow(4)])
        // Everything
        let all = board([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0])
        #expect(all.after(0, .relay)!.row(.north) == 0 && all.after(0, Rules(take: .opposite, all: .nothing))!.row(.north) == 5)
    }
    @Test func aRelayWithoutEndIsStopped() {
        let p = board([6, 2, 1, 2, 1, 0, 1, 0, 1, 0, 2, 1]), t = p.trace(0, .relay)
        #expect(t.last == .stop && t.count(where: { if case .lift = $0 { true } else { false } }) == Rules.mostRounds)
        #expect(p.after(0, .relay)!.houses.reduce(0, +) == 17)
    }
    /// Both sets of rules, every choice, thousands of positions: the plain rules agree, steps and result agree, and no seed is lost.
    @Test func theSecondRulesAgree() {
        var dice = Dice(4), seen = 0, everything = 0, fed = 0
        for r in allRules {
            for _ in 0..<60 {
                // From the start, or with few seeds, where the special cases are
                var p = Position.start
                if dice.below(3) > 0 { var h = Array(repeating: 0, count: 12); for _ in 0..<(2 + dice.below(14)) { h[dice.below(12)] += 1 }; p = board(h) }
                for _ in 0..<60 {
                    let plain = Plain(p, r), moves = p.moves(r)
                    #expect(plain.moves == moves, "\(p.text) \(r.text)")
                    #expect(p.isOver(r) == (plain.isWon || moves.isEmpty))
                    #expect([p.gathered.store(.south), p.gathered.store(.north)] == plain.kept && [p.shared.south, p.shared.north] == plain.shared)
                    if p.row(p.turn.other) == 0 { fed += 1 }
                    for h in 0..<6 where p[p.place(h)] > 0 {
                        let s = p.sown(h, r), q = plain.sow(h)
                        #expect(Plain(s.after, r) == q.after && s.taken == q.taken && s.isAll == q.everything, "\(p.text) \(h) \(r.text)")
                        #expect(follow(p, p.trace(h, r)) == s.after.houses + [s.after.store(.south), s.after.store(.north)])
                        if s.isAll { everything += 1 }
                    }
                    #expect(p.houses.reduce(p.store(.south) + p.store(.north), +) == 48)
                    guard !p.isOver(r) else { break }
                    p = p.after(moves[dice.below(moves.count)], r)!
                    seen += 1
                }
            }
        }
        #expect(seen > 20_000 && everything > 300 && fed > 300, "\(seen) \(everything) \(fed)")
    }
    private func follow(_ p: Position, _ steps: [Position.Step]) -> [Int] {
        var b = p.houses + [p.store(.south), p.store(.north)], hand = 0
        for s in steps { switch s {
        case .lift(let i): #expect(hand == 0); hand = b[i]; b[i] = 0
        case .sow(let i): hand -= 1; b[i] += 1
        case .take(let i, let n): #expect(b[i] == n); b[i] -= n; b[12 + p.turn.rawValue] += n
        case .spare, .stop: break
        } }
        #expect(hand == 0)
        return b
    }
    @Test func theNumberOfWaysAgrees() {
        for r in [Rules.oware, .relay, Rules(take: .last, empty: .free, all: .takes), Rules(take: .both, all: .banned)] {
            #expect(ways(.start, r, 6) == Plain(law: r.text).ways(6))
            let few = board([0, 1, 0, 2, 0, 1, 1, 0, 0, 1, 1, 0])
            #expect(ways(few, r, 8) == Plain(few, r).ways(8))
        }
    }
    @Test func textOfRules() {
        for r in allRules { #expect(Rules(r.text) == r) }
        for bad in ["", "sow=once", "sow=relay take=row empty=feed all=nothing endless=own", "sow=once take=row empty=feed all=nothing endless=own x=1", "sow=once take=row take=row all=nothing endless=own"] { #expect(Rules(bad) == nil) }
    }
    @Test func positionsAreChecked() {
        #expect(Position(Position.start.text) == .start)
        for bad in ["", "4 4 4 4 4 4 4 4 4 4 4 4 0 1 S", "4 4 4 4 4 4 4 4 4 4 4 4 0 0 X", "49 -1 0 0 0 0 0 0 0 0 0 0 0 0 S", "99999999999999999999 0 0 0 0 0 0 0 0 0 0 0 0 0 S"] { #expect(Position(bad) == nil) }
    }
}

@Suite struct GameTests {
    /// Every game ends, whatever is played and whatever the rules.
    @Test func everyGameEnds() {
        var dice = Dice(9), endings: [Ending: Int] = [:], longest = 0
        for r in allRules { for n in 0..<40 {
            var g = Game(rules: r)
            while !g.isOver {
                let m = g.position.moves(r)
                // Half of them avoid taking, which makes them long
                let calm = n % 2 == 0 ? m.filter { g.position.taken($0, r) == 0 } : m
                let list = calm.isEmpty ? m : calm, played = g.play(list[dice.below(list.count)])
                #expect(played)
                if g.steps.count > Game.longest { Issue.record("without end"); return }
            }
            longest = max(longest, g.steps.count)
            endings[g.result!.ending, default: 0] += 1
            #expect(g.result!.south + g.result!.north <= 48 && g.result!.south + g.result!.north >= 47 || g.result!.ending == .seeds)
        } }
        #expect(endings[.seeds] != nil && endings[.noMove] != nil && endings[.endless] != nil, "\(endings) \(longest)")
    }
    /// One seed each that go round and never meet.
    private func circle(_ r: Rules) -> Game { Game(rules: r, start: Position([1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0], 23, 23, .south)!) }
    @Test func theThirdTimeEndsIt() {
        var g = circle(.oware)
        while !g.isOver { g.play(g.position.moves(.oware)[0]) }
        #expect(g.result?.ending == .endless && g.steps.count == 24 && g.positions.count(where: { $0 == g.position }) == 3)
        #expect(g.result?.south == 24 && g.result?.winner == nil)
    }
    @Test func seedsAreShared() {
        let p = Position([3, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0], 20, 23, .south)!
        #expect(p.endless(Rules(endless: .shared)) == (22, 25) && p.endless(.oware) == (23, 25))
    }
    @Test func aHundredMovesWithoutATakingEndIt() {
        // As many different positions as can be found without a taking and without a third time
        var dice = Dice(3), found = false
        for _ in 0..<3_000 where !found {
            var g = Game(rules: Rules(take: .last, empty: .free))
            while !g.isOver {
                let m = g.position.moves(g.rules), calm = m.filter { h in g.position.taken(h, g.rules) == 0 && !g.positions.contains(g.position.after(h, g.rules)!) }
                g.play((calm.isEmpty ? m : calm)[dice.below(calm.isEmpty ? m.count : calm.count)])
            }
            if g.result?.ending == .endless, g.positions.count(where: { $0 == g.position }) < 3 { found = true; #expect(g.since().count == 101) }
        }
        #expect(found)
    }
    @Test func backAndForth() {
        var g = Game(clock: ClockRule(5, 3))
        for h in [2, 3, 0] { let played = g.play(h); #expect(played) }
        var a = Game(); for h in [2, 3, 0] { a.play(h) }
        let whole = a
        a.takeBack(2)
        #expect(a.steps.count == 1 && a.undone.count == 2)
        a.bringBack(2)
        #expect(a.positions == whole.positions && a.undone.isEmpty)
        a.takeBack(); a.play(1)
        #expect(a.undone.isEmpty)
    }
    @Test func wrongHousesAreRefused() {
        var g = Game()
        for bad in [-1, 6, 12, 99] { let played = g.play(bad); #expect(!played) }
        g.play(0); g.play(0)
        let empty = g.play(0)
        #expect(!empty && g.steps.count == 2)
    }
    @Test func endsByPeople() {
        var g = Game(clock: ClockRule(1, 0)); g.play(1)
        var h = g, k = g
        g.resign(.south); h.agreeDraw(); k.runOut()
        #expect(g.result?.winner == .north && h.result?.winner == nil && h.result?.ending == .agreed && k.result?.winner == .south)
        let late = g.play(1)
        #expect(!late)
        for x in [g, h, k] { #expect(try! JSONDecoder().decode(Game.self, from: JSONEncoder().encode(x)) == x) }
    }
}
