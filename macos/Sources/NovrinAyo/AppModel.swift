import AppKit
import AyoCore
import Observation

/// Everything the window shows and every step that can be taken in it.
@MainActor @Observable final class AppModel {
    enum Page: String { case play, puzzles, games, lessons, rules, settings }
    /// A short word that goes away by itself, or stays when something must be known.
    struct Notice: Equatable { var text: String; var isLasting = false }
    enum Question: Equatable { case resign, draw, delete([String]) }

    var page = Page.play { didSet { if page != oldValue { pageChanged() } } }
    /// The game on the board.
    private(set) var game: Game?
    /// An earlier position is shown: after so many moves. Nil: now.
    private(set) var look: Int?
    /// A house that waits for the second click.
    private(set) var chosen: Int?
    private(set) var hint: Int?
    private(set) var question: Question?
    private(set) var isPaused = false
    private(set) var isThinking = false
    private(set) var isHinting = false
    /// Seeds are on their way.
    private(set) var isMoving = false
    private(set) var notice: Notice?
    /// The panel for a new game is open.
    var isChoosing = false { didSet { if isChoosing != oldValue { settled() } } }
    /// Where the next game starts. Nil: as usual.
    var start: Position?
    /// The clocks, as they are shown.
    private(set) var clocks: [Side: String] = [:]
    private(set) var isShort = false

    var settings = Settings() { didSet { if settings != oldValue { save(Self.settingName) { try settingShelf.save(settings) }; refresh() } } }
    private(set) var record = Record() { didSet { if record != oldValue { save(Self.recordName) { try recordShelf.save(record) } } } }
    /// All saved games, the last changed first.
    private(set) var lines: [GameLine] = []
    private(set) var isLoading = true
    private(set) var isImporting = false
    /// About saved files. Shown until it is closed.
    private(set) var troubles: [String] = []
    var isSystemLight = false { didSet { if isSystemLight != oldValue { refresh() } } }

    /// A saved game that is looked at under Games.
    private(set) var review: ReviewModel?
    @ObservationIgnored private(set) var puzzles: PuzzleModel!
    @ObservationIgnored private(set) var lessons: LessonModel!

    @ObservationIgnored let board = BoardView(frame: .zero)
    @ObservationIgnored let player: SoundPlayer
    @ObservationIgnored let thinker = Thinker()
    @ObservationIgnored let store: GameStore
    @ObservationIgnored private let recordShelf: Shelf<Record>
    @ObservationIgnored private let settingShelf: Shelf<Settings>
    @ObservationIgnored private var timer: Timer?
    /// When the time was last added up. Nil while the clock rests.
    @ObservationIgnored private var since: Double?
    @ObservationIgnored private var spent = 0.0
    @ObservationIgnored private var noticeEnd: Task<Void, Never>?
    @ObservationIgnored private var cannotSave: Set<String> = []
    /// Games that could not be saved. Tried again with every save.
    @ObservationIgnored private var unsaved: [String: Game] = [:]
    @ObservationIgnored private var deleted: Set<String> = []
    /// The window can be seen.
    @ObservationIgnored var isWatched = false { didSet { if isWatched != oldValue { if !isWatched { finishMoving() }; settled() } } }
    @ObservationIgnored var startNumber: () -> UInt64 = { UInt64.random(in: 0 ... UInt64.max >> 12) }
    /// The day of the puzzle.
    @ObservationIgnored var today: () -> Day = { Day(Date()) }
    /// The computer waits at least so long, so its move can be followed.
    @ObservationIgnored var shortestThought = 0.6
    private static let recordName = "progress", settingName = "settings", gameName = "games"

    init(folder: URL, isReal: Bool) {
        player = SoundPlayer(isReal: isReal)
        store = GameStore(folder: folder.appendingPathComponent("games"))
        recordShelf = Shelf(folder: folder, name: Self.recordName, copies: 3)
        settingShelf = Shelf(folder: folder, name: Self.settingName, copies: 3)
        let r = recordShelf.load(isWhole: \.isWhole), s = settingShelf.load()
        record = r.value ?? Record()
        settings = s.value ?? Settings()
        for (name, t) in [("puzzles and lessons", r.troubles), ("settings", s.troubles)].flatMap({ n, all in all.map { (n, $0) } }) { troubles.append(Self.words(t, "The file with your \(name)")) }
        if let id = record.table {
            let (g, t) = store.load(id)
            if let t { troubles.append(Self.words(t, "The game that was on the board")) }
            if let g { put(g) }
        }
        puzzles = PuzzleModel(self)
        lessons = LessonModel(self)
        board.onPress = { [weak self] in self?.press($0) }
        board.onEscape = { [weak self] in self?.letGo() }
        board.onSound = { [weak self] in self?.sound($0) }
        board.onMoving = { [weak self] in self?.moving($0) }
        loadLines()
        refresh()
    }
    private nonisolated static func words(_ t: Trouble, _ what: String) -> String {
        switch t {
        case .damaged(let kept, let older):
            if kept.isEmpty { "\(what) is missing. The app uses the older copy “\(older ?? "")”." }
            else if let older { "\(what) is damaged. It is kept as “\(kept)”, and the app uses the older copy “\(older)”." }
            else { "\(what) is damaged. It is kept as “\(kept)”, and the app goes on without it." }
        case .partly(let kept): "\(what) is damaged in part. What could be read is used, and the file as it was is kept as “\(kept)”."
        case .newer: "\(what) was saved by a newer version of this app. It stays untouched."
        case .unreadable(let why): "\(what) cannot be read, and was not touched. \(why)"
        case .older(let name): "\(what) cannot be used now. The app uses the older copy “\(name)”."
        }
    }

    // MARK: Looking

    var isLight: Bool { settings.light == .system ? isSystemLight : settings.light == .light }
    private var isTable: Bool { page == .play && !isPaused && !isChoosing && question == nil }
    /// The clock runs and the computer may think.
    var isRunning: Bool { game?.isOver == false && isTable && isWatched && !isMoving }
    /// A person is on the move and may do something.
    var canPlay: Bool { game.map { !$0.isOver && $0[$0.turn].isPerson } == true && isTable && look == nil && !isMoving }
    /// The table can be used, whoever is on the move.
    var isFree: Bool { game != nil && isTable }
    /// North sits below when a person plays North against the computer.
    var isTurned: Bool { game?.personSide == .north }
    /// Won, drawn and lost games for each level.
    var scores: [Int: (won: Int, drawn: Int, lost: Int)] {
        var out: [Int: (won: Int, drawn: Int, lost: Int)] = [:]
        // By the number of the game: one that is in both places counts once
        for s in record.deleted.merging(lines.compactMap { l in l.score.map { (l.id, $0) } }, uniquingKeysWith: { $1 }).values {
            var o = out[s.level] ?? (0, 0, 0)
            if s.end > 0 { o.won += 1 } else if s.end == 0 { o.drawn += 1 } else { o.lost += 1 }
            out[s.level] = o
        }
        return out
    }
    /// How many seeds each side shows, also while they move.
    func scene(_ id: String, _ p: Position, _ rules: Rules, isTurned: Bool = false) -> BoardScene { BoardScene(id: id, p, rules: rules, settings: settings, isLight: isLight, isTurned: isTurned) }
    func scene(_ g: Game, at n: Int, isTurned: Bool) -> BoardScene {
        var s = scene(g.id, g.positions[n], g.rules, isTurned: isTurned)
        if n > 0 { let w = Sowing(before: g.positions[n - 1], house: g.steps[n - 1].house, rules: g.rules); s.last = .init(from: w.from, to: w.end) }
        for x in Side.allCases { s.labels[x] = g.label(x); s.owners[x] = g.owner(x) }
        return s
    }
    /// Every change of what is seen comes through here.
    func refresh(sowing: Sowing? = nil) {
        puzzles?.refresh()
        lessons?.refresh()
        review?.refresh()
        guard let g = game else { return }
        var s = scene(g, at: look ?? g.steps.count, isTurned: isTurned)
        // While seeds move the houses can be played soon; the view asks only at rest
        if look == nil, !g.isOver, g[g.turn].isPerson, isTable { s.playable = Set(g.position.moves(g.rules).map(g.position.place)); s.chosen = chosen; if let hint { s.marks = [hint: .hint] } }
        s.isHidden = isPaused
        s.name = "Board, \(g.name(.south)) against \(g.name(.north)). " + (g.result?.words(g.rules) ?? "\(g.name(g.turn)) to move")
        board.show(s, sowing: sowing)
    }
    private func moving(_ isOn: Bool) {
        isMoving = isOn
        if !isOn, let r = game?.result, page == .play, saidEnd != game?.id { saidEnd = game?.id; sound(.end); announce(r.words(game!.rules)) }
        settled()
    }
    @ObservationIgnored private var saidEnd: String?
    /// Seeds that are on their way lie down at once.
    func finishMoving() { board.finish(); puzzles?.board.finish(); lessons?.board.finish(); review?.board.finish() }

    // MARK: Moves of a person

    func press(_ place: Int) {
        if look != nil { goTo(nil); return }
        guard canPlay, let g = game else { return }
        let p = g.position, h = place % 6
        guard Position.side(of: place) == p.turn, p.refusal(h, g.rules) == nil else {
            sound(.no)
            board.refuse(place)
            say(Self.whyNot(p, place, g.rules, owner: g.owner))
            if chosen != nil { chosen = nil; refresh() }
            return
        }
        if settings.asks, chosen != place { chosen = place; notice = nil; refresh(); announce(board.words(for: place)); return }
        play(h)
    }
    /// Why a house cannot be played, for those who learn.
    static func whyNot(_ p: Position, _ place: Int, _ rules: Rules, owner: (Side) -> String = { "\($0.name)’s" }) -> String {
        guard Position.side(of: place) == p.turn else { return "That is \(owner(p.turn.other).lowercasedFirst) house. Play one of \(owner(p.turn).lowercasedFirst) own." }
        switch p.refusal(place % 6, rules) {
        case .empty: return "This house is empty."
        case .mustFeed: return "The other row is empty, so you must play a move that brings seeds there."
        case .takesAll: return "This would take everything the other row holds. With these rules that is not allowed."
        case nil: return ""
        }
    }

    // MARK: The game goes on

    private func play(_ h: Int) {
        // First the time: it may end the game
        keepTime()
        guard var g = game, !g.isOver else { return }
        let before = g.position
        g.spent = spent
        guard g.play(h) else { settled(); return }
        spent = 0
        game = g
        announce(g.words(g.steps.count - 1))
        changed(sowing: Sowing(before: before, house: h, rules: g.rules))
    }
    /// The game changed: it is saved, and what belonged to the last position goes away.
    private func changed(sowing: Sowing? = nil) {
        look = nil
        chosen = nil
        hint = nil
        notice = nil
        game?.changed = Date()
        saveGame()
        thinker.cancel()
        isThinking = false
        isHinting = false
        settled(sowing: sowing)
        // Nothing moved, so nothing will say that it is over
        if sowing != nil, !isMoving, game?.isOver == true { moving(false) }
    }
    /// After every change: clock and computer run when they should, and rest otherwise.
    private func settled(sowing: Sowing? = nil) {
        if let sowing { refresh(sowing: sowing) }
        runClock()
        if isThinking, !isRunning { thinker.cancel(); isThinking = false }
        if isHinting, !canPlay { thinker.cancel(); isHinting = false }
        think()
        if sowing == nil { refresh() }
    }
    private func think() {
        guard isRunning, !isThinking, let g = game, case .level(let n) = g[g.turn] else { return }
        isThinking = true
        isHinting = false
        let level = Level[n], began = CACurrentMediaTime()
        let most = g.clock.map { level.seconds(left: max(0, g.left(g.turn)! + g.spent - spent), plus: Double($0.plus)) }
        thinker.start { e, stop in
            // What a hint found would make a weaker level stronger
            if n < 8 { e.forget() }
            return level.house(in: g, engine: e, seconds: most, stop: stop)
        } done: { [weak self] h in
            Task { @MainActor in
                guard let self else { return }
                // With little time on its clock it does not dawdle
                let wait = min(self.shortestThought, most.map { $0 / 2 } ?? .infinity) - (CACurrentMediaTime() - began)
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard self.isThinking, self.isRunning, !self.thinker.isBusy, self.game?.id == g.id, self.game?.steps == g.steps else { return }
                self.isThinking = false
                // There is always a move while the game goes on, even when it was stopped before it knew one
                if let h = h ?? g.position.moves(g.rules).first { self.play(h) }
            }
        }
    }
    /// Only the last levels think long enough, and only they know a best move at any moment.
    var canHurry: Bool { if isThinking, let g = game, case .level(let n) = g[g.turn] { n >= 7 } else { false } }
    /// The computer plays the best it has found so far.
    func hurry() { if canHurry { thinker.job?.hurry() } }

    nonisolated static let hintSeconds = 1.0
    func askHint() {
        guard canPlay, !isHinting, hint == nil, let g = game else { return }
        isHinting = true
        thinker.start { e, stop in
            let f = e.search(g.since(), rules: g.rules, limit: Limit(seconds: Self.hintSeconds), stop: stop)
            return (f.house, f.house.map { Reason.words(g.since(), $0, g.rules, looked: f.depth) } ?? "")
        } done: { [weak self] house, why in
            guard let self, isHinting else { return }
            isHinting = false
            guard canPlay, game?.id == g.id, game?.steps == g.steps, let h = house else { return }
            hint = g.position.place(h)
            chosen = nil
            game?.hints += 1
            saveGame()
            say("Hint: your \(Words.order[h]) house. \(why)", lasting: true)
            refresh()
        }
    }
    var canTakeBack: Bool {
        guard isFree, let g = game, !g.isImported else { return false }
        return stepsBack(g) > 0
    }
    /// Back to where the person moved last.
    private func stepsBack(_ g: Game) -> Int {
        guard let s = g.personSide else { return min(1, g.steps.count) }
        // Not over the first move when the computer made it
        return (0..<g.steps.count).reversed().first { g.positions[$0].turn == s }.map { g.steps.count - $0 } ?? 0
    }
    func takeBack() {
        board.finish()
        keepTime()
        guard canTakeBack, var g = game else { return }
        let n = stepsBack(g), wasOver = g.isOver
        g.takeBack(n)
        // The finished game stays as it is; this is another one
        if wasOver { g.branch(); g.created = Date() }
        spent = 0
        game = g
        changed()
        if wasOver { say("The finished game stays under Games. This is a new one from here.") }
    }
    var canBringBack: Bool { isFree && game.map { !$0.undone.isEmpty && !$0.isOver } == true }
    func bringBack() {
        board.finish()
        keepTime()
        guard canBringBack, var g = game else { return }
        g.bringBack()
        while let s = g.personSide, g.turn != s, !g.undone.isEmpty, !g.isOver { g.bringBack() }
        spent = 0
        game = g
        changed()
    }
    func pause() {
        board.finish()
        keepTime()
        guard let g = game, !g.isOver, question == nil, !isChoosing else { return }
        isPaused.toggle()
        look = nil
        chosen = nil
        if isPaused { saveGame() }
        settled()
    }
    /// What Esc does: the nearest thing goes away.
    func letGo() {
        if question != nil { question = nil; settled() } else if look != nil { goTo(nil) } else { chosen = nil; hint = nil; notice = nil; refresh() }
    }
    func ask(_ q: Question) {
        board.finish()
        switch q {
        case .resign: guard isFree, game?.isOver == false, game?.steps.isEmpty == false else { return }
        case .draw: guard isFree, let g = game, !g.isOver, g.personSide == nil, !g.steps.isEmpty else { return }
        case .delete(let ids): guard !ids.isEmpty else { return }
        }
        question = q
        settled()
    }
    func answer(_ isYes: Bool) {
        guard let q = question else { return }
        question = nil
        guard isYes else { settled(); return }
        switch q {
        case .resign, .draw:
            keepTime()
            game?.spent = spent
            if q == .draw { game?.agreeDraw() } else if let g = game { game?.resign(g.personSide ?? g.turn) }
            changed()
            moving(false)
        case .delete(let ids): delete(ids); settled()
        }
    }
    /// Shows an earlier position, or the present one.
    func goTo(_ n: Int?) {
        board.finish()
        guard let g = game, !isPaused else { return }
        look = n.flatMap { $0 >= g.steps.count || $0 < 0 ? nil : $0 }
        chosen = nil
        settled()
    }
    func step(_ by: Int) {
        if page == .games { review?.step(by) } else if page == .play, let g = game { goTo(max(0, (look ?? g.steps.count) + by)) }
    }

    // MARK: Starting

    /// Opens the panel for a new game, perhaps with a position.
    func choose(from p: Position? = nil, rules: Rules? = nil) {
        board.finish()
        start = p == .start ? nil : p
        if let rules { settings.rules = rules }
        question = nil
        page = .play
        isChoosing = true
        settled()
    }
    func begin() {
        board.finish()
        keepTime()
        saveGame()
        var g = Game(rules: settings.rules, start: start ?? .start, clock: settings.clock), dice = Dice(startNumber())
        g.seed = dice.next() >> 12
        if settings.isAlone {
            let isFirst = settings.begins == .any ? dice.below(2) == 0 : settings.begins == .first, first = g.turn
            g[isFirst ? first.other : first] = .level(settings.level)
        }
        g.created = Date()
        g.changed = g.created
        // Nothing to play there
        guard !g.isOver else { say("This position is already decided. \(g.result!.words(g.rules))"); return }
        start = nil
        isChoosing = false
        put(g)
        changed()
    }
    /// Puts a game on the board. The one before is saved.
    private func put(_ g: Game) {
        look = nil; chosen = nil; hint = nil; notice = nil
        isPaused = false
        thinker.cancel()
        isThinking = false
        isHinting = false
        since = nil
        spent = g.spent
        game = g
        saidEnd = g.isOver ? g.id : nil
        showClocks()
    }
    /// Goes on with a saved game that is not over.
    func goOn(_ g: Game) {
        guard !g.isOver, !g.isImported else { return }
        if game?.id != g.id { board.finish(); keepTime(); saveGame(); put(g); record.table = g.id }
        question = nil
        isChoosing = false
        page = .play
        settled()
    }
    /// Another game with the same players and rules. Against the computer the other one begins, unless that is left to chance.
    func again() {
        if let g = game {
            settings.isAlone = g.personSide != nil
            settings.clock = g.clock
            settings.rules = g.rules
            if let s = g.personSide, case .level(let n) = g[s.other] { settings.level = n; if settings.begins != .any { settings.begins = g.start.turn == s ? .second : .first } }
        }
        start = nil
        begin()
    }

    private func pageChanged() {
        finishMoving()
        keepTime()
        saveGame()
        question = nil
        notice = nil
        if page != .games { review?.close(); review = nil }
        if page != .play { chosen = nil; hint = nil }
        settled()
    }

    // MARK: Time

    /// The clock of a side starts after its first move, and rests while seeds move.
    private var isClockRunning: Bool { isRunning && game?.clock != nil && (game?.steps.count ?? 0) >= 2 }
    var isTicking: Bool { since != nil }
    private func runClock() {
        if isClockRunning {
            if since == nil { since = CACurrentMediaTime() }
            keepTime()
            setTimer()
        } else {
            keepTime()
            since = nil
            timer?.invalidate()
            timer = nil
        }
        showClocks()
    }
    private func setTimer() {
        guard since != nil, let g = game, let left = g.left(g.turn) else { return }
        // Tenths near the end
        let pace = left + g.spent - spent < 21 ? 0.1 : 1.0
        if let t = timer, t.isValid, t.timeInterval == pace { return }
        timer?.invalidate()
        let t = Timer(timeInterval: pace, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = pace / 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func tick() {
        keepTime()
        guard since != nil else { return }
        setTimer()
        showClocks()
    }
    private func keepTime() {
        guard let s = since else { return }
        let t = CACurrentMediaTime()
        since = t
        spent += max(0, t - s)
        if let g = game, !g.isOver, let left = g.left(g.turn), left + g.spent - spent <= 0 {
            since = nil
            game?.spent = spent
            game?.runOut()
            changed()
            moving(false)
        }
    }
    #if DEBUG
    /// For tests: as if so many seconds had gone by.
    func passTime(_ s: Double) { since = since.map { $0 - s }; tick() }
    #endif
    private func showClocks() {
        guard let g = game, g.clock != nil else { if !clocks.isEmpty { clocks = [:] }; return }
        var new: [Side: String] = [:]
        for s in Side.allCases {
            let left = max(0, g.left(s)! + (s == g.turn ? g.spent - spent : 0))
            new[s] = Self.time(left)
            if s == g.turn, isShort != (left < 21) { isShort = left < 21 }
        }
        if new != clocks { clocks = new }
    }
    static func time(_ s: Double) -> String {
        if s < 20 { return String(format: "0:%04.1f", (s * 10).rounded(.down) / 10) }
        let n = Int(min(s, 1e7).rounded(.up))
        return n < 3600 ? String(format: "%d:%02d", n / 60, n % 60) : String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60)
    }

    // MARK: Saved games

    /// Saves the game on the board. A game without a move is not one yet.
    private func saveGame() {
        guard var g = game else { return }
        g.spent = spent
        game?.spent = g.spent
        guard !g.steps.isEmpty || !g.undone.isEmpty else { retry(); return }
        keep(g)
        if record.table != g.id { record.table = g.id }
    }
    /// Writes a game and shows it in the list. Tries again what could not be saved before.
    private func keep(_ g: Game) {
        unsaved[g.id] = g
        retry()
        add([GameLine(g)])
    }
    private func retry() {
        // All of them are one matter: said once, and good again only when none is left
        save(Self.gameName) {
            var why: Error?
            for (id, g) in unsaved { do { try store.save(g); unsaved[id] = nil } catch { why = error } }
            if let why { throw why }
        }
        if cannotSave.contains(Self.recordName) { save(Self.recordName) { try recordShelf.save(record) } }
        if cannotSave.contains(Self.settingName) { save(Self.settingName) { try settingShelf.save(settings) } }
    }
    private func add(_ new: [GameLine]) {
        let ids = Set(new.map(\.id))
        // One game that is already in front, as after nearly every move
        if new.count == 1, lines.first?.id == new[0].id { if lines[0] != new[0] { lines[0] = new[0] }; return }
        lines = (new + lines.filter { !ids.contains($0.id) }).sorted { ($0.changed, $0.id) > ($1.changed, $1.id) }
    }
    private func loadLines() {
        let store = store, open = game?.id
        Task {
            let found = await Task.detached(priority: .utility) { () -> ([GameLine], [String], String?) in
                var out: [GameLine] = [], bad: [String] = []
                do {
                    // The game on the board was read already
                    for id in try store.list() where id != open {
                        let (g, t) = store.load(id)
                        if let g { out.append(GameLine(g)) }
                        if let t { bad.append(Self.words(t, "A saved game")) }
                    }
                } catch { return ([], [], error.localizedDescription) }
                return (out, bad, nil)
            }.value
            // What was changed or deleted meanwhile counts more
            let known = Set(lines.map(\.id)).union(deleted)
            add(found.0.filter { !known.contains($0.id) })
            isLoading = false
            troubles += found.1.prefix(3)
            if found.1.count > 3 { troubles.append("\(found.1.count - 3) more saved games could not be read. None was changed or deleted.") }
            if let why = found.2 { troubles.append("Your saved games cannot be read, and were not touched. \(why)") }
        }
        if let g = game, !g.steps.isEmpty || !g.undone.isEmpty { add([GameLine(g)]) }
    }
    /// The game with everything that is known of it, from memory or its file.
    func saved(_ id: String) -> Game? {
        if let g = game, g.id == id { return g }
        if let g = unsaved[id] { return g }
        let (g, t) = store.load(id)
        if let t { troubles.append(Self.words(t, "This game")) } else if g == nil { troubles.append("The file of this game is not there any more.") }
        if g == nil { lines.removeAll { $0.id == id } }
        return g
    }
    /// From the list: a running game goes on, another one is looked at.
    func open(_ id: String) {
        guard let g = saved(id) else { return }
        if !g.isOver, !g.isImported { goOn(g) } else { look(at: g) }
    }
    func look(at g: Game) {
        finishMoving()
        keepTime()
        saveGame()
        page = .games
        review?.close()
        review = ReviewModel(self, g)
        settled()
    }
    func closeReview() { review?.close(); review = nil }
    /// What a review found is saved with the game, also when it lies on the board.
    func reviewed(_ g: Game) {
        guard !deleted.contains(g.id) else { return }
        if game?.id == g.id { guard game?.steps == g.steps else { return }; game?.review = g.review }
        unsaved[g.id] = g
        retry()
    }
    private func delete(_ ids: [String]) {
        if let r = review, ids.contains(r.game.id) { closeReview() }
        var gone: Set<String> = [], why: String?
        for id in ids {
            // First the result goes into the record, under the number of the game: so it is never lost and never counted twice
            let score = lines.first { $0.id == id }?.score
            if let score {
                record.deleted[id] = score
                if cannotSave.contains(Self.recordName) { record.deleted[id] = nil; why = "The result could not be kept."; continue }
            }
            do {
                try store.delete(id) { url in if player.isReal { try FileManager.default.trashItem(at: url, resultingItemURL: nil) } else { try FileManager.default.removeItem(at: url) } }
                gone.insert(id)
                unsaved[id] = nil
            } catch { why = error.localizedDescription; if score != nil { record.deleted[id] = nil } }
        }
        deleted.formUnion(gone)
        lines.removeAll { gone.contains($0.id) }
        if let g = game, gone.contains(g.id) { board.finish(); thinker.cancel(); isThinking = false; since = nil; game = nil; clocks = [:]; record.table = nil }
        // A game that is gone needs no saving any more
        retry()
        if let why { troubles.append("Not all games could be deleted. \(why)") }
    }
    /// Before the app ends or goes behind others.
    func leave() { keepTime(); saveGame(); review?.save() }
    /// Something could still not be written.
    var isUnsaved: Bool { retry(); return !unsaved.isEmpty || !cannotSave.isEmpty }
    private func save(_ what: String, _ work: () throws -> Void) {
        do { try work(); cannotSave.remove(what) } catch {
            // Said once, until it works again
            if cannotSave.insert(what).inserted { troubles.append("Your \(what) cannot be saved. You can go on playing. \(error.localizedDescription)") }
        }
    }
    func closeTrouble() { if !troubles.isEmpty { troubles.removeFirst() } }
    func solved(_ p: Puzzle, day: Day?, isClean: Bool) {
        if let day { record.days.insert(day.text) } else { record.solved.insert(p.id); if isClean { record.clean.insert(p.id) } }
    }
    func learned(_ l: Lesson) { record.lessons.insert(l.id) }

    // MARK: Text of others

    func read(_ files: [URL]) {
        guard !files.isEmpty, !isImporting else { return }
        read { files.prefix(50).map { u in
            // A look at the size first: it may be anything
            guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true, let size = v.fileSize else { return .failure(Refusal("“\(u.lastPathComponent)” cannot be read.")) }
            guard size <= Notation.mostBytes else { return .failure(Refusal("“\(u.lastPathComponent)” is larger than 1 MB.")) }
            guard let d = try? Data(contentsOf: u) else { return .failure(Refusal("“\(u.lastPathComponent)” cannot be read.")) }
            return .success(d)
        } }
    }
    func read(text: String) { if !isImporting { read { [.success(Data(text.utf8))] } } }
    private func read(_ source: @escaping @Sendable () -> [Swift.Result<Data, Refusal>]) {
        isImporting = true
        page = .games
        closeReview()
        let store = store
        Task {
            let (lines, problems) = await Task.detached(priority: .userInitiated) { () -> ([GameLine], [String]) in
                var out: [GameLine] = [], bad: [String] = []
                for one in source() {
                    switch one {
                    case .failure(let r): bad.append(r.text)
                    case .success(let d):
                        let r = Notation.read(d)
                        bad += r.problems
                        do { for var g in r.games { g.changed = Date(); try store.save(g, isFlushed: false); out.append(GameLine(g)) } } catch { bad.append("Not all games could be saved. \(error.localizedDescription)") }
                    }
                }
                return (out, bad)
            }.value
            isImporting = false
            add(lines)
            let n = lines.count
            var t = n == 0 ? "No game was added." : n == 1 ? "1 game was added." : "\(n) games were added."
            if !problems.isEmpty { t += " " + problems.prefix(3).joined(separator: " ") + (problems.count > 3 ? " And \(problems.count - 3) more." : "") }
            say(t, lasting: true)
        }
    }
    nonisolated static func text(_ g: Game) -> String { Notation.text(g, south: g.name(.south), north: g.name(.north)) }
    func write(_ ids: [String], to url: URL) async {
        let store = store, here = Dictionary((Array(unsaved.values) + [game].compactMap { $0 }).map { ($0.id, $0) }) { $1 }
        let (n, size, why) = await Task.detached(priority: .userInitiated) { () -> (Int, Int, String?) in
            var parts: [String] = []
            for id in ids { if let g = here[id] ?? store.load(id).game { parts.append(Self.text(g)) } }
            let all = Data(parts.joined(separator: "\n").utf8)
            do { if !parts.isEmpty { try all.write(to: url, options: .atomic) }; return (parts.count, all.count, nil) } catch { return (parts.count, all.count, error.localizedDescription) }
        }.value
        if let why { troubles.append("The file cannot be written. \(why)"); return }
        if n < ids.count { troubles.append("\(ids.count - n) of \(ids.count) games could not be read and are not in the file.") }
        if size > Notation.mostBytes || n > Notation.mostGames { say("\(n) games are in “\(url.lastPathComponent)”. This app reads at most \(Notation.mostGames) games or 1 MB from one file, so save them in smaller parts if you want to read them back.", lasting: true); return }
        if n > 0 { say(n == 1 ? "The game is in “\(url.lastPathComponent)”." : "\(n) games are in “\(url.lastPathComponent)”.") }
    }
    /// The game that is seen, for copying.
    var shownGame: Game? { page == .games ? review?.game : page == .play && !isChoosing && game?.steps.isEmpty == false ? game : nil }
    func copyGame(_ g: Game? = nil) {
        guard let g = g ?? shownGame else { return }
        clipboard.clearContents()
        clipboard.setString(Self.text(g), forType: .string)
        say("The game is copied as text.")
    }
    @ObservationIgnored var clipboard = NSPasteboard.general
    func paste() {
        guard let t = clipboard.string(forType: .string), !t.isEmpty else { say("There is no text to paste."); return }
        guard t.utf8.count <= Notation.mostBytes else { say("This text is too long."); return }
        read(text: t)
    }

    // MARK: Words and sounds

    func sound(_ s: Sound) { player.play(s, settings) }
    func say(_ text: String, lasting: Bool = false) {
        notice = Notice(text: text, isLasting: lasting)
        announce(text)
        noticeEnd?.cancel()
        guard !lasting else { return }
        noticeEnd = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.notice = nil }
        }
    }
    func closeNotice() { notice = nil }
    func announce(_ text: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
extension String { var lowercasedFirst: String { hasPrefix("South") || hasPrefix("North") ? self : prefix(1).lowercased() + dropFirst() } }
