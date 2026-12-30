#if DEBUG
import AppKit
import AyoCore

/// `NOVRIN_DEMO=1`: everything in a temporary folder of its own. Nothing real is shown or touched, and there is no sound.
@MainActor enum Demo {
    private(set) static var root: URL?
    static func folder() -> URL? {
        let e = ProcessInfo.processInfo.environment
        if let test = SelfTest.folder { return test.appendingPathComponent("data") }
        guard e["NOVRIN_DEMO"] != nil || e["NOVRIN_SNAPSHOT"] != nil else { return nil }
        root = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-ayo-demo-\(getpid())")
        return root
    }
    /// Only ever the folder made above.
    static func cleanUp() { if let root, root.lastPathComponent.hasPrefix("novrin-ayo-demo-") { try? FileManager.default.removeItem(at: root) } }

    /// A whole game of level 3 against level 2, always the same.
    static func whole(_ rules: Rules = .oware) -> Game {
        var g = Game(rules: rules), e = [Engine(megabytes: 1), Engine(megabytes: 1)]
        g.seed = 7
        g[.south] = .person
        g[.north] = .level(3)
        while !g.isOver, let h = Level[g.turn == .south ? 2 : 3].house(in: g, engine: e[g.turn.rawValue]) { g.play(h) }
        e = []
        return g
    }
}

/// `NOVRIN_SNAPSHOT=<folder>` draws the window into files there and quits, without showing it.
/// `NOVRIN_SCENE` is a list: `start`, `new`, `game`, `ahead`, `chosen`, `sowing`, `relay`, `hint`, `turned`, `paused`, `resign`, `clock`, `won`, `puzzles`, `puzzle`, `wrong`, `solved`, `games`, `review`, `lessons`, `lesson`, `done`, `rules`, `rules2`, `settings`.
/// After a colon a scene may name wood, seeds and light: `game:ebony:red:light`. `NOVRIN_SIZE` is `1200x740`.
@MainActor enum Snapshot {
    static func runIfAsked(_ app: AppDelegate) -> Bool {
        let e = ProcessInfo.processInfo.environment
        guard let path = e["NOVRIN_SNAPSHOT"] else { return false }
        Task {
            Controls.wake()
            let w = app.window!, m = app.model!
            hide(w, size: e["NOVRIN_SIZE"])
            m.startNumber = { 20 }
            m.shortestThought = 0
            for one in (e["NOVRIN_SCENE"] ?? "game").split(separator: ",").map(String.init) {
                await set(one, m)
                try? await Task.sleep(for: .seconds(0.6))
                w.displayIfNeeded()
                try? await Task.sleep(for: .seconds(0.6))
                write(w, to: path + "/" + one.replacingOccurrences(of: ":", with: "-") + ".png")
            }
            Demo.cleanUp()
            exit(0)
        }
        return true
    }
    static func hide(_ w: NSWindow, size: String?) {
        w.setFrameAutosaveName("")
        let s = (size ?? "1200x740").split(separator: "x").compactMap { Double($0) }
        if s.count == 2 { w.setContentSize(NSSize(width: s[0], height: s[1])) }
        w.alphaValue = 0
        w.ignoresMouseEvents = true
        w.orderFrontRegardless()
    }
    private static func set(_ text: String, _ m: AppModel) async {
        let parts = text.split(separator: ":").map(String.init), scene = parts[0]
        for p in parts.dropFirst() {
            if let w = Settings.Wood(rawValue: p) { m.settings.wood = w }
            if let s = Settings.Seed(rawValue: p) { m.settings.seed = s }
            if let l = Settings.Light(rawValue: p) { m.settings.light = l }
        }
        m.isWatched = true
        m.finishMoving()
        if m.isPaused { m.pause() }
        m.letGo(); m.letGo(); m.isChoosing = false; m.closeNotice()
        m.settings.speed = 6
        m.settings.rules = .oware
        func start(alone: Bool = false, begins: Settings.Choice = .first, clock: ClockRule? = nil) {
            m.settings.isAlone = alone
            m.settings.begins = begins
            m.settings.clock = clock
            m.settings.level = 3
            m.page = .play
            m.start = nil
            m.begin()
        }
        func play(_ n: Int = 13) { let g = whole(m.settings.rules); for s in g.steps.prefix(n) { m.press(m.game!.position.place(s.house)) } }
        func whole(_ r: Rules) -> Game { Demo.whole(r) }
        switch scene {
        case "start": break
        case "new": start(); play(); m.settings.isAlone = true; m.choose()
        case "ahead": start(); play(); if let p = best(m) { m.board.lookAt(p) }
        case "chosen": start(); play(); m.settings.asks = true; if let p = best(m) { m.press(p) }; m.settings.asks = false
        case "sowing": start(); play(); m.settings.speed = 2; if let h = m.game!.position.moves(m.game!.rules).max(by: { m.game!.position[m.game!.position.place($0)] < m.game!.position[m.game!.position.place($1)] }) { m.press(m.game!.position.place(h)) }; try? await Task.sleep(for: .seconds(0.7))
        case "relay": m.settings.rules = .relay; start(); play(6); m.settings.speed = 1; if let h = m.game?.position.moves(.relay).first { m.press(m.game!.position.place(h)) }; try? await Task.sleep(for: .seconds(2))
        case "hint": start(); play(); m.askHint(); try? await Task.sleep(for: .seconds(1.5))
        case "turned": start(alone: true, begins: .second); try? await Task.sleep(for: .seconds(1))
        case "paused": start(); play(); m.pause()
        case "resign": start(); play(); m.ask(.resign)
        case "clock": start(clock: ClockRule(5, 3)); play(9); try? await Task.sleep(for: .seconds(2))
        case "won": start(); play(900)
        case "puzzles": m.page = .puzzles; m.puzzles.close(); for p in Puzzle.all.prefix(23) { m.solved(p, day: nil, isClean: p.id % 3 > 0) }; m.solved(Puzzle.all[0], day: m.today().adding(-2), isClean: true)
        case "puzzle": m.page = .puzzles; if let p = Puzzle.all.first(where: { $0.goal == .win3 }) { m.puzzles.open(p) }
        case "wrong": m.page = .puzzles; if let p = Puzzle.all.first(where: { $0.goal == .win2 }) { m.puzzles.open(p); if let h = p.start.moves(p.rules).first(where: { !Puzzle.right(p.goal, p.start, p.rules, left: 2).contains($0) }) { m.puzzles.press(h) } }
        case "solved": m.page = .puzzles; if let p = Puzzle.all.first(where: { $0.goal == .most }) { m.puzzles.open(p); m.puzzles.press(Puzzle.right(p.goal, p.start, p.rules, left: 1)[0]) }
        case "games": for r in [Rules.oware, .relay] { m.settings.rules = r; start(); play(900); start(alone: true) }; m.read(text: AppModel.text(Demo.whole())); m.page = .games; try? await Task.sleep(for: .seconds(0.8)); m.closeNotice()
        case "review":
            m.look(at: Demo.whole())
            m.review?.start()
            while m.review?.isWorking == true { try? await Task.sleep(for: .seconds(0.05)) }
            if let t = m.review?.turning { m.review?.goTo(t.step) }
        case "lessons": m.page = .lessons; m.lessons.close(); m.learned(Lesson.all[0]); m.learned(Lesson.all[1])
        case "lesson": m.page = .lessons; m.lessons.open(Lesson.all[4])
        case "done": m.page = .lessons; m.lessons.open(Lesson.all[0]); m.lessons.press(m.lessons.one!.right[0])
        case "rules": m.page = .rules
        case "rules2": m.settings.rules = .relay; m.page = .rules
        case "settings": m.page = .settings
        default: start(); play()
        }
    }
    /// A house that takes the most.
    private static func best(_ m: AppModel) -> Int? { m.game.flatMap { g in g.position.moves(g.rules).max { g.position.taken($0, g.rules) < g.position.taken($1, g.rules) }.map(g.position.place) } }
    static func picture(_ window: NSWindow) -> NSBitmapImageRep? {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }
    static func write(_ window: NSWindow, to path: String) { try? picture(window)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)) }
}

/// `NOVRIN_MEASURE=<seconds>` with `NOVRIN_DEMO=1`: how much of one processor core the app needs while the user thinks. `NOVRIN_SCENE` is `start`, `board` or `clock`.
@MainActor enum Measure {
    static func runIfAsked(_ app: AppDelegate) -> Bool {
        let e = ProcessInfo.processInfo.environment
        guard Demo.root != nil, let seconds = e["NOVRIN_MEASURE"].flatMap(Double.init) else { return false }
        Task {
            let w = app.window!, m = app.model!, scene = e["NOVRIN_SCENE"] ?? "board"
            Snapshot.hide(w, size: nil)
            m.isWatched = true
            if scene != "start" {
                m.settings.level = 6
                m.settings.clock = scene == "clock" ? ClockRule(30, 0) : nil
                m.settings.begins = .first
                m.begin()
                for h in [2, 4] { m.press(h); while m.game?.turn == .north || m.isMoving { try? await Task.sleep(for: .seconds(0.05)) } }
            }
            try? await Task.sleep(for: .seconds(3))
            func used() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
            let before = used(), began = CACurrentMediaTime(), clock = m.clocks[.south] ?? "none"
            try? await Task.sleep(for: .seconds(seconds))
            print(String(format: "%@: %.3f %% of one core over %.0f s, clock from %@ to %@", scene, (used() - before) / (CACurrentMediaTime() - began) * 100, CACurrentMediaTime() - began, clock, m.clocks[.south] ?? "none"))
            Demo.cleanUp()
            exit(0)
        }
        return true
    }
}
#endif
