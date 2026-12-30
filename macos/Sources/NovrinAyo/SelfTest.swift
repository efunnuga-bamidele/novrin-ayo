#if DEBUG
import AppKit
import AyoCore
import OSLog

/// The app's own buttons, found and pressed the way VoiceOver does it. Only this app is touched.
@MainActor enum Controls {
    static func wake() { _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface") }
    private static func all(_ e: AnyObject, _ depth: Int = 0) -> [AnyObject] { depth > 60 ? [] : [e] + (e.accessibilityChildren?() ?? []).flatMap { all($0 as AnyObject, depth + 1) } }
    static func find(_ name: String, isStart: Bool = false) -> AnyObject? {
        for w in NSApp.windows { if let v = w.contentView, let f = all(v).first(where: { e in
            guard let l = e.accessibilityLabel?() ?? nil, isStart ? l.hasPrefix(name) : l == name else { return false }
            return (e.accessibilityRole?() ?? nil) == .button && e.isAccessibilityEnabled?() != false
        }) { return f } }
        return nil
    }
    @discardableResult static func press(_ name: String, isStart: Bool = false) async -> Bool {
        for _ in 0..<100 {
            if let e = find(name, isStart: isStart) { let ok = e.accessibilityPerformPress?() ?? false; try? await Task.sleep(for: .milliseconds(60)); return ok }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }
    /// A house, as VoiceOver presses it.
    static func press(_ s: Int, on b: BoardView) -> Bool { (b.accessibilityChildren() ?? []).compactMap { $0 as? HouseElement }.first { $0.place == s }?.accessibilityPerformPress() ?? false }
}

/// `NOVRIN_SELFTEST=<empty folder>` plays through the app's own buttons, keys, menu and houses, with its data in that folder. The window
/// stays invisible, and there is no sound. Exit code 0 when everything was right. `NOVRIN_PART` is 1 for playing, 2 for all other pages;
/// both can run at the same time with folders of their own.
@MainActor enum SelfTest {
    static let folder = ProcessInfo.processInfo.environment["NOVRIN_SELFTEST"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    private static var awake: NSObjectProtocol?
    private static var bad = 0, checks = 0, last = CACurrentMediaTime()

    static func runIfAsked(_ app: AppDelegate) -> Bool {
        guard let folder else { return false }
        // macOS slows down an app that nobody sees; this one is being measured
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Self-test")
        Task { try? await Task.sleep(for: .seconds(150)); say("done in time", false); exit(1) }
        Task {
            await run(app, folder, part: ProcessInfo.processInfo.environment["NOVRIN_PART"].flatMap(Int.init))
            print(bad == 0 ? "ok   all \(checks) checks" : "BAD  \(bad) of \(checks) wrong")
            exit(bad == 0 ? 0 : 1)
        }
        return true
    }
    private static func say(_ what: String, _ ok: Bool) { checks += 1; if !ok { bad += 1 }; let t = CACurrentMediaTime(); print(ok ? "ok  " : "BAD ", what + (t - last > 1.5 ? String(format: "  (%.1f s)", t - last) : "")); last = t; fflush(stdout); if bad == 3 { print("BAD  stopped after three"); exit(1) } }
    private static func expect(_ what: String, within seconds: Double = 5, _ check: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !check(), Date() < end { try? await Task.sleep(for: .milliseconds(15)) }
        say(what, check())
    }
    private static func rest(_ s: Double = 0.05) async { try? await Task.sleep(for: .seconds(s)) }
    /// As the keyboard: the menu first, then the window.
    private static func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = [], in w: NSWindow) {
        var e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                 characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
        // The menu wants an event with everything a keyboard gives. It is only handed to this app's menu, never sent to the system
        if flags.contains(.command), let c = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true) {
            c.flags = flags.contains(.shift) ? [.maskCommand, .maskShift] : .maskCommand
            e = NSEvent(cgEvent: c) ?? e
        }
        // Without ⌘ to the window, the way the app hands on every real key
        if !flags.contains(.command) { w.sendEvent(e) } else if NSApp.mainMenu?.performKeyEquivalent(with: e) != true { w.firstResponder?.keyDown(with: e) }
    }
    private static func mouse(_ b: BoardView, _ i: Int, in w: NSWindow) {
        func event(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: b.convert(b.middle(i), to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        b.mouseMoved(with: event(.mouseMoved))
        b.mouseDown(with: event(.leftMouseDown))
        b.mouseUp(with: event(.leftMouseUp))
    }

    private static func run(_ app: AppDelegate, _ root: URL, part: Int?) async {
        let w = app.window!, m = app.model!, data = root.appendingPathComponent("data")
        Controls.wake()
        Snapshot.hide(w, size: "1200x740")
        say("nothing real is touched and nothing is heard", !m.player.isReal && root.path.count > 1)
        say("the window cannot get too small", w.contentMinSize.width >= 900 && w.contentMinSize.height >= 600)
        m.startNumber = { 5 }
        m.shortestThought = 0.1
        if part != 2 { await playing(app, data) }
        if part != 1 { await pages(app, data) }
    }
    private static func file(_ g: Game?, _ data: URL) -> Game? { g.flatMap { GameStore(folder: data.appendingPathComponent("games")).load($0.id).game } }
    /// What the seeds on the screen say.
    private static func seen(_ b: BoardView) -> [Int] { b.heaps.map(\.count) }
    private static func all(_ p: Position) -> [Int] { (0..<14).map { p[$0] } }

    private static func playing(_ app: AppDelegate, _ data: URL) async {
        let w = app.window!, m = app.model!, b = m.board
        func file(_ g: Game?) -> Game? { Self.file(g, data) }
        // Against the computer, with the mouse
        say("Start asks what to play", await Controls.press("Start") && m.isChoosing)
        say("a level is chosen", await Controls.press("Level 1, ", isStart: true) && m.settings.level == 1)
        m.settings.begins = .first
        m.settings.speed = 5
        say("the game starts", await Controls.press("Start the game") && !m.isChoosing && m.game?.personSide == .south)
        await expect("the board lies on the page") { b.window === w && b.place != nil }
        m.isWatched = true
        await rest(0.3)
        say("48 seeds are seen", seen(b) == all(.start))
        mouse(b, 8, in: w)
        say("a house of the other side is refused, with a word", m.game!.steps.isEmpty && m.notice != nil && m.player.asked.last == .no)
        mouse(b, 2, in: w)
        say("a click plays, and the seeds move one by one", m.game!.steps.count == 1 && m.isMoving && b.isMoving && !m.isThinking)
        say("the game is in its file before they lie still", file(m.game)?.steps == m.game!.steps)
        await expect("then they lie where the move leaves them") { !m.isMoving && seen(b) == all(m.game!.positions[1]) }
        await expect("the computer answers") { m.game!.steps.count == 2 && !m.isThinking && !m.isMoving }
        say("what is seen is the position, and still 48 seeds", seen(b) == all(m.game!.position) && seen(b).reduce(0, +) == 48)
        m.settings.speed = 1
        let next = m.game!.position.moves(m.game!.rules)[0]
        mouse(b, next, in: w)
        await rest(0.4)
        mouse(b, next, in: w)
        say("a click while seeds move only finishes the move", m.game!.steps.count == 3 && !b.isMoving && seen(b) == all(m.game!.positions[3]))
        m.settings.speed = 6
        await expect("the computer answers again") { m.game!.steps.count == 4 }
        w.makeFirstResponder(b)
        key(34, "i", .command, in: w)
        await expect("⌘I shows a house that can be played, with a reason") { m.hint.map { m.game!.position.refusal($0 % 6, m.game!.rules) == nil } == true && b.scene?.marks.count == 1 && (m.notice?.text.count ?? 0) > 30 }
        key(53, "\u{1b}", in: w)
        say("Esc takes it away", m.hint == nil)
        key(6, "z", .command, in: w)
        say("⌘Z goes back to the own last move", m.game!.steps.count == 2 && !m.isThinking && seen(b) == all(m.game!.position))
        key(6, "Z", [.command, .shift], in: w)
        say("⇧⌘Z brings both moves back", m.game!.steps.count == 4)
        m.settings.asks = true
        let h = m.game!.position.moves(m.game!.rules)[0]
        mouse(b, h, in: w)
        say("asked to, the first click only looks", m.chosen == h && m.game!.steps.count == 4 && b.looked == h)
        mouse(b, h, in: w)
        say("and the second plays", m.game!.steps.count == 5)
        m.settings.asks = false
        await expect("the computer goes on") { m.game!.steps.count == 6 }
        key(35, "p", .command, in: w)
        await rest()
        let still = m.game!.steps
        m.press(0); m.press(1); m.takeBack()
        say("⌘P covers the seeds, and nothing can be played", m.isPaused && b.accessibilityChildren()?.isEmpty == true && m.game!.steps == still)
        say("Go on shows them again", await Controls.press("Go on") && !m.isPaused)
        // The computer never moves while nobody looks
        m.press(m.game!.position.moves(m.game!.rules)[0])
        m.isWatched = false
        await rest(0.5)
        say("the computer rests when nobody can see it", m.game!.steps.count == 7 && !m.isThinking)
        m.isWatched = true
        await expect("and goes on afterwards") { m.game!.steps.count == 8 }
        say("giving up asks first", await Controls.press("Give up") && m.question == .resign && m.game?.isOver == false)
        say("Keep playing keeps the game", await Controls.press("Keep playing") && m.question == nil && m.game?.isOver == false)
        let first = m.game!

        // Two people, with keys only, the relay way
        key(45, "n", .command, in: w)
        await rest(0.1)
        say("⌘N asks, and the running game is not lost", m.isChoosing && m.game?.id == first.id)
        m.settings.isAlone = false
        m.settings.rules = .relay
        m.settings.clock = ClockRule(5, 3)
        await rest(0.1)
        await Controls.press("Start the game")
        say("the other game is kept", file(first)?.steps == first.steps && m.game?.id != first.id && m.game?.personSide == nil && m.game?.rules == .relay)
        w.makeFirstResponder(b)
        key(20, "3", in: w)
        say("a number plays that house", m.game!.steps.map(\.house) == [2])
        say("the clock waits for both first moves", !m.isTicking)
        key(123, "\u{F702}", in: w)
        say("an arrow key finds the first house of North, on the right", b.cursor == 6)
        key(123, "\u{F702}", in: w)
        say("and goes to the next", b.cursor == 7)
        while m.game!.position.refusal(b.cursor! - 6, .relay) != nil, checks < 1_000 { key(123, "\u{F702}", in: w); if b.cursor == 11 { break } }
        let c = b.cursor! - 6
        key(49, " ", in: w)
        say("space plays it", m.game!.steps.count == 2 && m.game!.steps[1].house == c)
        say("then the clock runs", m.isTicking && m.clocks[.south]?.hasPrefix("5:0") == true)
        m.isWatched = false
        say("and rests when nobody can see it", !m.isTicking)
        m.isWatched = true
        let v = m.game!.position.moves(.relay)[0]
        say("VoiceOver names a house, its seeds and where it ends", b.words(for: v).hasPrefix("South’s \(Words.order[v]) house, \(Words.seeds(m.game!.position[v]))") && b.words(for: v).contains("Ends in"))
        say("and plays it", Controls.press(v, on: b) && m.game!.steps.count == 3)
        for _ in 0..<400 where !m.game!.isOver { m.press(m.game!.position.place(m.game!.position.moves(.relay)[0])) }
        if !m.game!.isOver { m.ask(.draw); await Controls.press("Draw") }
        let over = m.game!
        say("the game ends", over.isOver && file(over)?.result == over.result)
        await expect("and says so") { Controls.find("Look back") != nil }
        key(6, "z", .command, in: w)
        say("taking back keeps the finished game", m.game?.id != over.id && file(over)?.result == over.result && m.game?.isOver == false)

        // The next start
        m.goOn(file(first)!)
        await expect("a running game goes on from the list") { m.game?.id == first.id && m.page == .play }
        m.isWatched = false
        app.model.leave()
        let again = AppModel(folder: data, isReal: false)
        say("it is on the board at the next start", again.game?.steps == m.game?.steps && again.troubles.isEmpty && again.record == m.record && again.settings == m.settings)
        let url = data.appendingPathComponent("games/\(first.id).json")
        try? Data("nonsense".utf8).write(to: url)
        let after = AppModel(folder: data, isReal: false)
        await expect("a damaged game is told, and its older copy is used") { !after.isLoading && after.troubles.count == 1 && after.game?.id == first.id && after.lines.count == m.lines.count }
        say("and the damaged file is kept", (try? FileManager.default.contentsOfDirectory(atPath: data.appendingPathComponent("games").path))?.contains { $0.contains("damaged") } == true)
    }

    private static func pages(_ app: AppDelegate, _ data: URL) async {
        let w = app.window!, m = app.model!, root = data.deletingLastPathComponent()
        func file(_ g: Game?) -> Game? { Self.file(g, data) }
        m.isWatched = true
        m.settings.isAlone = false
        m.settings.rules = .oware
        m.settings.clock = nil
        m.settings.speed = 6
        m.page = .play
        let whole = Demo.whole()
        var made: [Game] = []
        for n in [5, whole.steps.count] { m.begin(); for s in whole.steps.prefix(n) { m.press(m.game!.position.place(s.house)) }; made.append(m.game!) }
        let first = made[0], over = made[1]
        say("a whole game is played to its end", over.isOver && !first.isOver)
        // Games: the list, looking back, files
        key(20, "3", .command, in: w)
        await expect("⌘3 leads to the games") { m.page == .games && m.lines.count >= 2 }
        let text = root.appendingPathComponent("game.txt")
        await m.write([over.id, first.id], to: text)
        let before = m.lines.count
        m.read([text])
        await expect("a text file comes back in") { !m.isImporting && m.lines.count == before + 2 }
        say("with the same moves", m.lines.filter(\.isImported).compactMap { m.saved($0.id)?.steps.map(\.house) }.contains(over.steps.map(\.house)))
        try? Data([0xff, 0x00, 0x13]).write(to: root.appendingPathComponent("bad.txt"))
        m.read([root.appendingPathComponent("bad.txt")])
        await expect("a file that is none is named, and nothing else happens") { !m.isImporting && m.lines.count == before + 2 && m.notice?.text.hasPrefix("No game") == true }
        m.look(at: over)
        await expect("a finished game is looked at") { m.review?.board.window === w }
        say("the review starts", await Controls.press("Review this game") && m.review?.isWorking == true)
        await expect("and ends with a curve", within: 40) { m.review?.isDone == true && m.review?.game.review?.curve.count == over.positions.count }
        say("and with the turning point", m.review?.turning != nil)
        await expect("it is saved") { file(m.review?.game)?.review == m.review?.game.review }
        key(123, "\u{F702}", .command, in: w)
        say("⌘← goes one move back", m.review?.at == over.steps.count - 1)
        say("the beginning is one button away", await Controls.press("To the start") && m.review?.at == 0)
        m.settings.speed = 4
        await Controls.press("One move on")
        await expect("one move on is shown seed by seed") { m.review!.at == 1 && seen(m.review!.board) == all(over.positions[1]) }
        m.settings.speed = 6
        await Controls.press("All games")

        // Puzzles and lessons, by their houses
        key(19, "2", .command, in: w)
        await rest(0.1)
        let z = m.puzzles!
        for p in [Puzzle.Goal.most, .nothing, .win2, .win3].compactMap({ g in Puzzle.all.first { $0.goal == g } }) {
            z.open(p)
            await expect("puzzle \(p.id), \(p.goal.title), lies on its board") { z.board.window === w && z.board.place != nil }
            let right = Puzzle.right(p.goal, p.start, p.rules, left: p.goal.length), other = p.start.moves(p.rules).first { !right.contains($0) }!
            _ = Controls.press(other, on: z.board)
            say("another move is not taken, with a word", z.position == p.start && z.word != nil && !z.isClean)
            for _ in 0..<p.goal.length where !z.isSolved { _ = Controls.press(Puzzle.right(p.goal, z.position, p.rules, left: z.left)[0], on: z.board) }
            say("it is solved and remembered", z.isSolved && m.record.solved.contains(p.id) && !m.record.clean.contains(p.id))
        }
        z.close()
        say("today’s puzzle opens", await Controls.press("Play today’s puzzle") && z.day == m.today())
        _ = Controls.press(Puzzle.right(z.now!.goal, z.position, z.now!.rules, left: z.left)[0], on: z.board)
        while !z.isSolved, z.position.turn == .south, let h = Puzzle.right(z.now!.goal, z.position, z.now!.rules, left: z.left).first { _ = Controls.press(h, on: z.board) }
        say("and is remembered by its day", m.record.days.contains(m.today().text))
        key(21, "4", .command, in: w)
        let l = m.lessons!
        for x in Lesson.all {
            say("the lesson “\(x.title)” opens from its card", await Controls.press(x.title + ",", isStart: true) && l.now?.id == x.id)
            for n in x.steps.indices {
                await expect("step \(n + 1) lies on its board") { l.step == n && l.board.window === w && l.board.place != nil }
                _ = Controls.press(l.one!.right[0], on: l.board)
                await expect("it can be done") { l.isDone }
                if n < x.steps.count - 1 { await Controls.press("Next") }
            }
            say("it is remembered", m.record.lessons.contains(x.id))
            await Controls.press("All lessons")
        }

        // Every page in many window sizes. A page that never comes to rest makes macOS throw in its own drawing code, where nobody sees it,
        // and the app may crash much later
        let sizes = ProcessInfo.processInfo.systemUptime
        for page in [AppModel.Page.puzzles, .games, .lessons, .rules, .settings, .play] {
            m.page = page
            if page == .puzzles { z.close() }
            let t = CACurrentMediaTime()
            for step in 0..<60 { w.setContentSize(NSSize(width: 960 + step * 37 % 800, height: 640 + step * 53 % 700)); await rest(0.012) }
            print("     60 sizes of \(page.rawValue): \(String(format: "%.1f s", CACurrentMediaTime() - t))"); fflush(stdout)
        }
        m.choose()
        for step in 0..<20 { w.setContentSize(NSSize(width: 960 + step * 37 % 400, height: 640 + step * 53 % 300)); await rest(0.012) }
        m.isChoosing = false
        print("     reading the log"); fflush(stdout)
        let start = Date().addingTimeInterval(-ProcessInfo.processInfo.systemUptime + sizes)
        let thrown = (try? OSLogStore(scope: .currentProcessIdentifier)).flatMap { store in try? store.getEntries(at: store.position(date: start), matching: NSPredicate(format: "composedMessage CONTAINS %@", "passes than there are views")).reduce(0) { n, _ in n + 1 } }
        say("every page comes to rest in every size (\(thrown.map(String.init) ?? "?") did not)", thrown == 0)

        // Quick enough on a large window
        m.begin()
        w.setContentSize(NSSize(width: 2200, height: 1300))
        await rest(0.5)
        // How much this thread really worked, not the time that went by: other programs may keep the Mac busy.
        // Even so a busy Mac gives a slower core, so the limits are three times what is usual
        var worked = 0.0
        func time(_ work: () -> Void) -> Double { let c = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); defer { worked = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - c) / 1e6 }; let t = CACurrentMediaTime(); work(); w.contentView?.layoutSubtreeIfNeeded(); CATransaction.flush(); return (CACurrentMediaTime() - t) * 1_000 }
        var own: [Double] = []
        for s in whole.steps.prefix(22) { _ = time { m.press(m.game!.position.place(s.house)) }; own.append(worked); await rest(0.01) }
        own.sort()
        print("     a move needs \(String(format: "%.1f ms of computing, the slowest %.1f ms", own[own.count / 2], own.last!))")
        say("a move is quick", m.game!.steps.count == 22 && own[own.count / 2] < 50)
        _ = time { m.settings.wood = .ebony; m.settings.seed = .red }
        print("     board and seeds drawn anew: \(String(format: "%.0f ms", worked))")
        say("a new wood is there at once", worked < 1_500)
    }
}
#endif
