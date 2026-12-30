import Foundation
import Testing
@testable import AyoCore

private func folder() -> URL { let u = FileManager.default.temporaryDirectory.appendingPathComponent("ayo-test-\(UUID().uuidString)"); try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
private func played(_ n: Int, _ seed: UInt64 = 1, _ r: Rules = .oware, clock: ClockRule? = nil) -> Game {
    var g = Game(rules: r, clock: clock), dice = Dice(seed)
    for _ in 0..<n where !g.isOver { let m = g.position.moves(r); g.play(m[dice.below(m.count)]) }
    g.created = Day(2026, 12, 29)!.date
    return g
}
private func set(_ u: URL, age: Double) { try! FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: u.path) }

@Suite struct TextTests {
    @Test func thereAndBack() throws {
        for (n, r) in allRules.enumerated() {
            var g = played(n * 3, UInt64(n), r)
            if n % 5 == 0 { g.resign(.south) } else if n % 5 == 1 { g.agreeDraw() }
            let t = Notation.text(g, south: "Ade", north: "Level 3, Relaxed"), back = Notation.read(Data(t.utf8))
            #expect(back.problems.isEmpty)
            let b = try #require(back.games.first)
            #expect(b.positions == g.positions && b.result == g.result && b.rules == r && b.isImported && b.southName == "Ade" && b.northName == "Level 3, Relaxed" && Day(b.created) == Day(g.created))
            #expect(b.id != g.id && t.split(separator: "\n").allSatisfy { $0.count <= 82 })
            #expect(Score(b) == nil)
        }
    }
    @Test func timeAndOtherStarts() {
        var g = Game(start: board([1, 2, 3, 0, 0, 5, 1, 1, 1, 2, 0, 6]), clock: ClockRule(5, 0))
        g.play(1); g.runOut()
        let b = Notation.read(Data(Notation.text(g, south: "", north: "").utf8)).games.first
        #expect(b?.start == g.start && b?.result == g.result && b?.result?.ending == .time)
    }
    @Test func severalGamesAndMistakes() {
        let good = Notation.text(played(9), south: "A", north: "B")
        let head = "Novrin Ayo 1\nRules: \(Rules.oware.text)\n"
        let r = Notation.read(Data(("Hello\n" + good + "\n" + head + "Moves: 1 1 1\n" + good + head + "Moves: 1 7\n" + "Novrin Ayo 1\nMoves: 1\n" + "Novrin Ayo 2\n" + head + "Start: 1 2 3 S\n" + head + "Strange: 5\nResult: 99-0\n").utf8))
        #expect(r.games.count == 3 && r.problems.count == 5, "\(r.problems)")
        #expect(r.problems.contains { $0.contains("Move 3 is not possible") } && r.problems.contains { $0.contains("newer version") })
    }
    @Test func limits() {
        #expect(Notation.read(Data(count: Notation.mostBytes + 1)).games.isEmpty)
        #expect(Notation.read(Data([0xFF, 0xFE, 0, 1, 2])).games.isEmpty)
        let head = "Novrin Ayo 1\nRules: \(Rules.oware.text)\n"
        #expect(Notation.read(Data(String(repeating: head, count: 1_200).utf8)).games.count == Notation.mostGames)
        #expect(Notation.read(Data((head + "Moves:" + String(repeating: " 1", count: 200_000)).utf8)).games.isEmpty)
        let long = Notation.read(Data((head + "South: " + String(repeating: "x", count: 50_000) + "\u{202E}\u{0}\n").utf8)).games.first!
        #expect(long.southName.count == 80)
        // Line ends of other systems, and a mark at the beginning
        #expect(Notation.read(Data(("\u{FEFF}" + head + "Moves: 1 2\n").replacingOccurrences(of: "\n", with: "\r\n").utf8)).games.first?.steps.count == 2)
    }
    /// Text from anywhere never stops the app. What comes out follows the rules.
    @Test func anyTextIsSafe() {
        var dice = Dice(8)
        let base = Array(Notation.text(played(30), south: "Ade", north: "Bola").utf8)
        for _ in 0..<3_000 {
            var b = base
            for _ in 0..<(1 + dice.below(5)) { switch dice.below(3) {
            case 0: b[dice.below(b.count)] = UInt8(dice.below(256))
            case 1: b.remove(at: dice.below(b.count))
            default: b.insert(UInt8(32 + dice.below(95)), at: dice.below(b.count))
            } }
            for g in Notation.read(Data(b)).games { #expect(g.position.houses.reduce(g.position.store(.south) + g.position.store(.north), +) == 48) }
        }
    }
}

@Suite struct StoreTests {
    @Test func aGameComesBackWhole() throws {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        let s = GameStore(folder: f)
        for (n, r) in allRules.enumerated() {
            var g = played(n * 2, UInt64(n), r, clock: n % 2 == 0 ? ClockRule(5, 3) : nil)
            g.takeBack(2); g.north = .level(n % 8 + 1); g.spent = 1.5; g.hints = 2; g.seed = .max; g.southName = "Ọlá"; g.changed = Date()
            try s.save(g, isFlushed: false)
            #expect(GameStore(folder: f).load(g.id).game == g)
        }
        #expect(try s.list().count == allRules.count)
        let a = try FileManager.default.attributesOfItem(atPath: s.file(try s.list()[0]).path)[.posixPermissions] as? Int
        #expect(a == 0o600)
    }
    /// Only the older copy is left: it goes to the Trash as well.
    @Test func whatIsDeletedAlwaysGoesToTheTrash() throws {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        let s = GameStore(folder: f)
        var g = played(4), gone: [URL] = []
        try s.save(g); set(s.file(g.id), age: 1)
        g.play(g.position.moves(.oware)[0]); try s.save(g)
        try FileManager.default.removeItem(at: s.file(g.id))
        try s.delete(g.id) { gone.append($0); try FileManager.default.removeItem(at: $0) }
        #expect(gone == [s.copy(g.id)])
        #expect(try s.list().isEmpty)
    }
    @Test func aDamagedGameIsKeptAndTheCopyIsUsed() throws {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        let s = GameStore(folder: f)
        var g = played(4); try s.save(g); set(s.file(g.id), age: 1)
        let old = g
        g.play(g.position.moves(.oware)[0]); try s.save(g)
        #expect(FileManager.default.fileExists(atPath: s.copy(g.id).path))
        try Data("{broken".utf8).write(to: s.file(g.id))
        let r = GameStore(folder: f).load(g.id)
        #expect(r.game == old && r.trouble == .damaged(kept: "\(g.id) damaged 1.json", older: "\(g.id) older.json"))
        #expect(try Data(contentsOf: f.appendingPathComponent("\(g.id) damaged 1.json")) == Data("{broken".utf8))
        // The name of a damaged file is no game
        #expect(try s.list() == [g.id])
    }
    @Test func aMissingGameComesFromTheCopy() throws {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        let s = GameStore(folder: f), g = played(4)
        try s.save(g); try s.save(g)
        try FileManager.default.removeItem(at: s.file(g.id))
        #expect(try s.list() == [g.id])
        #expect(s.load(g.id).game == g)
    }
    @Test func aNewerGameIsNeverTouched() throws {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        let s = GameStore(folder: f), g = played(4), new = Data(#"{"version":2,"game":"other"}"#.utf8)
        try new.write(to: s.file(g.id))
        #expect(s.load(g.id).trouble == .newer)
        #expect(throws: (any Error).self) { try s.save(g) }
        #expect(try Data(contentsOf: s.file(g.id)) == new)
    }
    @Test func wrongContentIsRefused() throws {
        let good = String(decoding: try JSONEncoder().encode(played(6)), as: UTF8.self)
        func read(_ a: String, _ b: String) -> Game? { #expect(good.contains(a), "\(a)"); return try? JSONDecoder().decode(Game.self, from: Data(good.replacingOccurrences(of: a, with: b).utf8)) }
        #expect(read("\"south\":0", "\"south\":9") == nil)
        #expect(read("endless=own", "endless=never") == nil)
        #expect(read("\"moves\":\"", "\"moves\":\"0") == nil)
        #expect(read("\"moves\":\"", "\"moves\":\"" + String(repeating: "1", count: 5_000)) == nil)
        #expect(read("\"id\":\"", "\"id\":\"../") == nil)
        #expect(read("\"seed\":0", "\"seed\":0,\"spent\":1e99")?.spent == 1e7)
        #expect(read("\"seed\":0", "\"seed\":0,\"ending\":\"seeds\",\"winner\":0")?.result == nil)
    }
    @Test func deleting() throws {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        let s = GameStore(folder: f), g = played(4)
        try s.save(g); try s.save(g)
        try s.delete(g.id) { try FileManager.default.removeItem(at: $0) }
        #expect(try s.list().isEmpty && FileManager.default.contentsOfDirectory(atPath: f.path).isEmpty)
    }
}

@Suite struct ShelfTests {
    private func shelf(_ f: URL) -> Shelf<Record> { Shelf(folder: f, name: "progress", copies: 3) }
    private func record(_ n: Int) -> Record { var r = Record(); r.solved = Set(0..<n); return r }
    @Test func copiesMoveBack() throws {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        for n in 1...6 {
            // Each start keeps one copy when the last is old enough
            let s = shelf(f); _ = s.load(); try s.save(record(n))
            for u in try FileManager.default.contentsOfDirectory(at: f, includingPropertiesForKeys: nil) where !(u.lastPathComponent.contains("older") && n == 6) { set(u, age: 3_600 * Double(20 - n) + (u.lastPathComponent.contains("older") ? Double(u.lastPathComponent.dropLast(5).suffix(1))! * 60 : 0)) }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.path).sorted() == ["progress older 1.json", "progress older 2.json", "progress older 3.json", "progress.json"])
        try Data("x".utf8).write(to: f.appendingPathComponent("progress.json"))
        let r = shelf(f).load()
        #expect(r.value?.solved.count == 5 && r.troubles == [.damaged(kept: "progress damaged 1.json", older: "progress older 1.json")])
    }
    @Test func newerFilesStay() throws {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        let own = f.appendingPathComponent("progress.json"), new = Data(#"{"version":9,"content":[1]}"#.utf8)
        try new.write(to: own)
        let s = shelf(f), r = s.load()
        #expect(r.value == nil && r.troubles == [.newer])
        try s.save(record(3))
        #expect(try Data(contentsOf: own) == new)
        #expect(shelf(f).load().value?.solved.count == 3)
    }
    @Test func partOfARecordIsKept() throws {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        let own = f.appendingPathComponent("progress.json"), half = Data(#"{"version":1,"content":{"solved":[1,2],"days":7,"deleted":{"a":{"level":3,"end":1},"b":{"level":99,"end":1}}}}"#.utf8)
        try half.write(to: own)
        let s = shelf(f), r = s.load(isWhole: \.isWhole)
        #expect(r.value?.solved == [1, 2] && r.value?.deleted == ["a": Score(level: 3, end: 1)] && r.troubles == [.partly(kept: "progress damaged 1.json")])
        try s.save(r.value!)
        #expect(try Data(contentsOf: f.appendingPathComponent("progress damaged 1.json")) == half)
    }
    @Test func settingsAreForgiving() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"wood":"gold","speed":99,"volume":-3,"level":0,"clock":{"base":-1,"plus":0},"own":"no","rules":"sow=relay take=both empty=free all=banned endless=shared"}"#.utf8))
        #expect(s.wood == .iroko && s.speed == 6 && s.volume == 0 && s.level == 1 && s.clock == nil && s.own == nil && s.rules == Rules(take: .both, empty: .free, all: .banned, endless: .shared))
        var full = Settings(); full.own = s.rules; full.clock = ClockRule(3, 2)
        #expect(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(full)) == full)
    }
    @Test func oneAppForEachFolder() {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        var a: Lock? = Lock(folder: f)
        #expect(a != nil && Lock(folder: f) == nil)
        a = nil
        #expect(Lock(folder: f) != nil)
    }
    @Test func scores() {
        var g = Game(); g.north = .level(3); g.play(0)
        #expect(Score(g) == nil)
        var w = g; w.resign(.north)
        #expect(Score(w) == Score(level: 3, end: 1))
        g.resign(.south)
        #expect(Score(g) == Score(level: 3, end: -1))
        w = Game(); w.resign(.north)
        #expect(Score(w) == nil)
    }
}

@Suite struct LessonTests {
    @Test func everyStepCanBeDone() {
        #expect(Set(Lesson.all.map(\.id)).count == Lesson.all.count)
        for l in Lesson.all { for (n, s) in l.steps.enumerated() {
            let all = s.start.moves(s.rules)
            #expect(!s.right.isEmpty && !s.done.isEmpty && !s.start.isOver(s.rules) && all.contains(s.right), "\(l.id) \(n)")
            // Something to find, unless any move will do
            if s.goal != .any { #expect(s.right.count < all.count, "\(l.id) \(n)") }
            for h in all where !s.right.contains(h) { #expect(!s.wrong(h).isEmpty && !s.wrong(h).contains("takes 0"), "\(l.id) \(n)") }
        } }
    }
    /// What the texts say about their boards.
    @Test func theTextsAreTrue() {
        func step(_ id: String, _ n: Int) -> Lesson.Step { Lesson.all.first { $0.id == id }!.steps[n - 1] }
        let four = step("taking", 3); #expect(four.start.trace(5, .oware).last == .sow(7) && four.start.after(5, .oware)![7] == 4)
        let all = step("several", 4); #expect(all.start.sown(5, .oware).isAll && all.right == [3])
        let most = step("several", 3); #expect((0..<6).count(where: { most.start.taken($0, .oware) > 0 }) == 3 && most.right.count == 1)
        for n in 1...2 { #expect(step("giving", n).start.row(.north) == 0) }
        #expect(step("giving", 2).start.moves(.oware) == [3])
        for (n, from, house) in [(1, 5, 1), (2, 3, 2), (3, 5, 0)] {
            let t = step("defending", n).start.passed.trace(from, .oware)
            #expect(t.last == .take(house, 3))
        }
        #expect(step("defending", 2).start.after(step("defending", 2).right[0], .oware)![2] == 3)
        #expect(step("defending", 3).start.taken(5, .oware) == 2 && step("defending", 3).right == [5])
        #expect(step("large", 1).start[4] == 11 && step("large", 2).start[4] == 14 && step("end", 1).start.store(.south) == 22 && step("end", 2).start.store(.south) == 23)
        #expect(step("relay", 1).start.trace(0, .relay).count(where: { if case .lift = $0 { true } else { false } }) > 1)
    }
}

@Suite struct OtherTests {
    @Test func days() {
        #expect(Day("2028-02-29") != nil && Day("2027-02-29") == nil && Day("2027-2-01") == nil && Day("x") == nil)
        #expect(Day(2026, 12, 29)!.weekday == 2 && Day(2026, 12, 31)!.adding(1) == Day(2027, 1, 1))
    }
    @Test func sounds() {
        for s in Sound.allCases {
            let w = s.wave
            #expect(w.count > 500 && w.count < 200_000 && w.allSatisfy { $0.isFinite && abs($0) <= 1 } && abs(w.last!) < 0.02 && w.contains { abs($0) > 0.05 }, "\(s)")
            #expect(s.file.count == 44 + w.count * 2)
        }
    }
}
