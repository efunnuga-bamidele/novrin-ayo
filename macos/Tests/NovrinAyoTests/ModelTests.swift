import AppKit
import AyoCore
@testable import NovrinAyo
import Testing

@MainActor private func model(_ change: (URL) -> Void = { _ in }, _ work: (AppModel, URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ayo-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    change(folder)
    let m = AppModel(folder: folder, isReal: false)
    m.startNumber = { 5 }
    m.shortestThought = 0
    m.settings.speed = 6
    m.settings.isAlone = false
    m.isWatched = true
    try await work(m, folder)
}
@MainActor private func until(_ check: () -> Bool) async { for _ in 0..<4_000 where !check() { try? await Task.sleep(for: .milliseconds(5)) } }
@MainActor private func file(_ g: Game?, _ folder: URL) -> Game? { g.flatMap { GameStore(folder: folder.appendingPathComponent("games")).load($0.id).game } }

@MainActor @Suite struct ModelTests {
    @Test func everyMoveIsInTheFile() async throws {
        try await model { m, folder in
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: .borderless, backing: .buffered, defer: true)
            w.contentView = m.board
            m.board.layoutSubtreeIfNeeded()
            m.begin()
            for _ in 0..<12 { m.press(m.game!.position.place(m.game!.position.moves(m.game!.rules)[0])); #expect(file(m.game, folder)?.steps == m.game?.steps) }
            #expect(m.board.heaps.map(\.count) == (0..<14).map { m.game!.position[$0] })
            #expect(m.lines.count == 1)
        }
    }
    @Test func theOtherSideAndEmptyHousesAreRefused() async throws {
        try await model { m, _ in
            m.begin()
            m.press(7)
            #expect(m.game!.steps.isEmpty && m.notice != nil)
            m.press(2)
            m.press(7)
            m.press(2)
            #expect(m.game!.steps.count == 2 && m.notice?.text == "This house is empty.")
        }
    }
    @Test func theComputerPlaysOnlyWhenItIsSeen() async throws {
        try await model { m, _ in
            m.settings.isAlone = true
            m.settings.begins = .first
            m.settings.level = 2
            m.isWatched = false
            m.begin()
            #expect(!m.canPlay || m.game?.steps.isEmpty == true)
            m.isWatched = true
            m.press(3)
            await until { m.game!.steps.count == 2 }
            #expect(m.game!.steps.count == 2 && m.game!.turn == .south)
            m.takeBack()
            #expect(m.game!.steps.isEmpty && m.canBringBack)
            m.bringBack()
            #expect(m.game!.steps.count == 2)
        }
    }
    /// The computer began: its first move cannot be taken back.
    @Test func takingBackStopsAtTheFirstOwnMove() async throws {
        try await model { m, _ in
            m.settings.isAlone = true
            m.settings.begins = .second
            m.settings.level = 1
            m.begin()
            await until { m.game!.steps.count == 1 }
            #expect(m.game!.personSide == .north && m.isTurned && !m.canTakeBack)
        }
    }
    @Test func aFinishedGameStaysWhenAMoveIsTakenBack() async throws {
        try await model { m, folder in
            m.begin()
            for _ in 0..<500 where !m.game!.isOver { m.press(m.game!.position.place(m.game!.position.moves(m.game!.rules)[0])) }
            let over = m.game!
            #expect(over.isOver)
            m.takeBack()
            #expect(m.game!.id != over.id && !m.game!.isOver)
            #expect(file(over, folder)?.result == over.result && m.lines.count == 2)
        }
    }
    @Test func theClockEndsTheGame() async throws {
        try await model { m, folder in
            m.settings.clock = ClockRule(1, 0)
            m.begin()
            m.press(0)
            #expect(!m.isTicking)
            m.press(6)
            #expect(m.isTicking)
            m.passTime(20)
            #expect(m.game!.steps.count == 2 && !m.game!.isOver)
            m.pause()
            #expect(!m.isTicking)
            m.pause()
            m.passTime(50)
            #expect(m.game!.result?.winner == .north && file(m.game, folder)?.result == m.game!.result)
        }
    }
    /// Moving seeds rest the clock; a second click only finishes them.
    @Test func seedsOnTheirWayRestTheClock() async throws {
        try await model { m, _ in
            m.settings.clock = ClockRule(5, 0)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: .borderless, backing: .buffered, defer: true)
            w.contentView = m.board
            m.board.layoutSubtreeIfNeeded()
            m.begin()
            m.press(0); m.press(6)
            m.settings.speed = 1
            m.press(1)
            #expect(m.isMoving && !m.isTicking && m.game!.steps.count == 3)
            m.press(8)
            #expect(m.game!.steps.count == 3)
            m.finishMoving()
            #expect(!m.isMoving && m.isTicking && m.board.heaps.map(\.count) == (0..<14).map { m.game!.position[$0] })
        }
    }
    /// Stopping in the middle of any move leaves every seed where it belongs.
    @Test func aMoveCanBeCutShortAtAnyMoment() async throws {
        try await model { m, _ in
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: .borderless, backing: .buffered, defer: true)
            w.contentView = m.board
            m.board.layoutSubtreeIfNeeded()
            m.settings.rules = .relay
            m.begin()
            m.settings.speed = 5
            var dice = Dice(3)
            for n in 0..<40 where !m.game!.isOver {
                let all = m.game!.position.moves(.relay)
                m.press(m.game!.position.place(all[dice.below(all.count)]))
                try await Task.sleep(for: .milliseconds(n % 7 * 25))
                if n % 3 == 0 { m.settings.wood = n % 2 == 0 ? .ebony : .iroko }
                m.finishMoving()
                #expect(m.board.heaps.map(\.count) == (0..<14).map { m.game!.position[$0] })
            }
        }
    }
    @Test func deletingKeepsTheResult() async throws {
        try await model { m, folder in
            m.settings.isAlone = true
            m.settings.begins = .first
            m.settings.level = 1
            m.begin()
            m.press(2)
            await until { m.game!.steps.count == 2 }
            m.ask(.resign)
            m.answer(true)
            #expect(m.scores[1]?.lost == 1)
            let id = m.game!.id
            m.page = .games
            m.ask(.delete([id]))
            m.answer(true)
            #expect(m.lines.isEmpty && m.game == nil && m.scores[1]?.lost == 1)
            #expect(AppModel(folder: folder, isReal: false).scores[1]?.lost == 1)
        }
    }
    @Test func aHintIsAMoveThatCanBePlayed() async throws {
        try await model { m, _ in
            m.begin()
            for h in [2, 9, 0] { m.press(h) }
            m.askHint()
            await until { m.hint != nil }
            #expect(m.hint.map { m.game!.position.refusal($0 % 6, .oware) == nil && Position.side(of: $0) == .north } == true && m.game!.hints == 1)
        }
    }
    @Test func aNewerGameIsNotTouched() async throws {
        let id = UUID().uuidString.lowercased(), text = Data(#"{"version":99,"what":"later"}"#.utf8)
        try await model { folder in
            let games = folder.appendingPathComponent("games")
            try? FileManager.default.createDirectory(at: games, withIntermediateDirectories: true)
            try? text.write(to: games.appendingPathComponent(id + ".json"))
        } _: { m, folder in
            await until { !m.isLoading }
            #expect(m.troubles.count == 1 && m.lines.isEmpty)
            let now = try Data(contentsOf: folder.appendingPathComponent("games/\(id).json"))
            #expect(now == text)
        }
    }
    @Test func whatCannotBeSavedIsTriedAgain() async throws {
        try await model { m, folder in
            m.begin()
            m.press(0)
            let games = folder.appendingPathComponent("games").path
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: games)
            m.press(6)
            #expect(m.isUnsaved && !m.troubles.isEmpty)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: games)
            #expect(!m.isUnsaved && file(m.game, folder)?.steps.count == 2)
        }
    }
    /// Pressing Move Now at once never leaves the computer without a move.
    @Test(arguments: [1, 6, 7, 8]) func hurryingNeverStopsTheComputer(level: Int) async throws {
        try await model { m, _ in
            m.settings.isAlone = true
            m.settings.begins = .first
            m.settings.level = level
            m.begin()
            m.press(2)
            m.thinker.job?.hurry()
            await until { m.game!.steps.count == 2 }
            #expect(m.game!.steps.count == 2 && !m.isThinking)
        }
    }
    @Test func theComputerPlaysWhileThePersonLooksBack() async throws {
        try await model { m, _ in
            m.settings.isAlone = true
            m.settings.begins = .first
            m.settings.level = 2
            m.settings.clock = ClockRule(5, 0)
            m.begin()
            m.press(2)
            m.step(-1)
            m.page = .rules
            m.page = .play
            #expect(m.isThinking)
            await until { m.game!.steps.count == 2 }
            #expect(m.game!.steps.count == 2)
        }
    }
    @Test func aDeletedGameNeedsNoSaving() async throws {
        try await model { m, folder in
            m.begin()
            m.press(0)
            let games = folder.appendingPathComponent("games").path, id = m.game!.id
            // An older file in its place, which cannot be written over
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: games)
            m.press(6)
            #expect(m.isUnsaved && m.troubles.count == 1)
            #expect(m.isUnsaved && m.troubles.count == 1)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: games)
            m.ask(.delete([id]))
            m.answer(true)
            #expect(!m.isUnsaved && m.game == nil)
        }
    }
    @Test func ownRulesAreKept() async throws {
        try await model { m, folder in
            var r = Rules.oware
            r.all = .takes
            m.settings.rules = r
            m.settings.own = r
            m.begin()
            m.press(0)
            #expect(m.game!.rules == r)
            let n = AppModel(folder: folder, isReal: false)
            #expect(n.settings.own == r && n.game?.rules == r)
        }
    }
    @Test func aPuzzleTakesOnlyTheRightMove() async throws {
        try await model { m, _ in
            for goal in [Puzzle.Goal.most, .nothing, .win2, .win3] {
                let p = Puzzle.all.first { $0.goal == goal }!, z = m.puzzles!
                z.open(p)
                z.press(p.start.moves(p.rules).first { !Puzzle.right(goal, p.start, p.rules, left: goal.length).contains($0) }!)
                #expect(z.position == p.start && !z.isClean)
                for _ in 0..<goal.length where !z.isSolved { z.press(Puzzle.right(goal, z.position, p.rules, left: z.left)[0]) }
                #expect(z.isSolved && m.record.solved.contains(p.id))
            }
        }
    }
    @Test func everyLessonCanBeDone() async throws {
        try await model { m, _ in
            for l in Lesson.all {
                m.lessons.open(l)
                for n in l.steps.indices { m.lessons.go(to: n); m.lessons.press(m.lessons.one!.right[0]); #expect(m.lessons.isDone) }
                #expect(m.record.lessons.contains(l.id))
            }
        }
    }
    @Test func aReviewIsSavedWithTheGame() async throws {
        try await model { m, folder in
            m.begin()
            for _ in 0..<10 { m.press(m.game!.position.place(m.game!.position.moves(m.game!.rules)[0])) }
            m.ask(.draw)
            m.answer(true)
            m.look(at: m.game!)
            m.review?.start()
            await until { m.review?.isWorking == false }
            #expect(m.review?.isDone == true && file(m.game, folder)?.review == m.review?.game.review)
        }
    }
}
