import AppKit
import AyoCore
import Observation

/// A saved game that is looked at, and what the computer says about it.
@MainActor @Observable final class ReviewModel: Identifiable {
    private(set) var game: Game
    /// After so many moves.
    private(set) var at = 0
    private(set) var isWorking = false
    private(set) var slips: [Review.Slip] = []
    var isTurned: Bool { didSet { refresh() } }
    @ObservationIgnored let board = BoardView(frame: .zero)
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var job: Thinker.Job?
    @ObservationIgnored private var lastSaved = 0

    init(_ app: AppModel, _ g: Game) {
        self.app = app
        game = g
        at = g.steps.count
        isTurned = g.personSide == .north
        slips = g.review?.slips(in: g) ?? []
        lastSaved = g.review?.scores.count ?? 0
        board.onPress = { [weak self] _ in self?.step(1) }
        board.onSound = { [weak app] in app?.sound($0) }
        refresh()
    }
    var isDone: Bool { game.review?.isDone(for: game) == true }
    var progress: Double { Double(game.review?.scores.count ?? 0) / Double(game.positions.count) }
    /// The move after which the game was not the same.
    var turning: Review.Slip? { Review.turn(slips) }
    /// Made with the move that comes next here, or with the last one.
    var next: Review.Slip? { slips.first { $0.step == at } }
    var last: Review.Slip? { slips.first { $0.step == at - 1 } }
    func goTo(_ n: Int) {
        let to = min(game.steps.count, max(0, n)), isNext = to == at + 1
        board.finish()
        at = to
        refresh(sowing: isNext ? Sowing(before: game.positions[to - 1], house: game.steps[to - 1].house, rules: game.rules) : nil)
        if at > 0 { app.announce(game.words(at - 1)) }
    }
    func step(_ by: Int) { goTo(at + by) }
    func start() {
        guard !isWorking, !isDone else { return }
        isWorking = true
        let g = game
        job = app.thinker.start(.utility) { [weak self] e, stop in
            Review.make(for: g, engine: e, stop: stop) { r in Task { @MainActor in self?.take(r, for: g) } }
        } done: { [weak self] r in
            guard let self else { return }
            take(r, for: g)
            isWorking = false
            job = nil
            save()
            if isDone { app.announce("The review is ready.") }
        }
    }
    private func take(_ r: Review, for g: Game) {
        guard g.id == game.id, r.scores.count > game.review?.scores.count ?? 0 else { return }
        game.review = r
        // The reasons take a moment, so they are looked for once, at the end
        if r.isDone(for: game) { slips = r.slips(in: game); refresh() }
    }
    func save() { if let n = game.review?.scores.count, n != lastSaved { lastSaved = n; app.reviewed(game) } }
    func stop() { job?.cancel(); job = nil; isWorking = false; save() }
    func close() { board.finish(); stop() }
    func refresh(sowing: Sowing? = nil) {
        var s = app.scene(game, at: at, isTurned: isTurned)
        if let m = next { let p = game.positions[at]; s.marks = [p.place(m.played): .played, p.place(m.better): .better] }
        s.name = "Board, \(game.name(.south)) against \(game.name(.north)), after \(at) moves"
        board.show(s, sowing: sowing)
    }
}

/// The puzzle on the board.
@MainActor @Observable final class PuzzleModel {
    private(set) var now: Puzzle?
    /// Set when it is the puzzle of a day.
    private(set) var day: Day?
    private(set) var position = Position.start
    private(set) var left = 0
    private(set) var isSolved = false
    private(set) var isHelped = false
    private(set) var isClean = true
    private(set) var word: String?
    private(set) var isRight = true
    private(set) var isMoving = false
    private var last: BoardScene.Last?
    @ObservationIgnored private var after: (() -> Void)?
    @ObservationIgnored let board = BoardView(frame: .zero)
    @ObservationIgnored private unowned let app: AppModel

    init(_ app: AppModel) {
        self.app = app
        board.onPress = { [weak self] in self?.press($0) }
        board.onSound = { [weak app] in app?.sound($0) }
        board.onMoving = { [weak self] in self?.moving($0) }
    }
    private var canPlay: Bool { now != nil && !isSolved && !isMoving && after == nil }
    var isUntouched: Bool { now.map { position == $0.start } ?? true }
    /// The next one that is not solved, after this one or from the start.
    var nextOne: Puzzle? {
        let all = Puzzle.all, from = day == nil ? now.flatMap { n in all.firstIndex { $0.id == n.id } }.map { $0 + 1 } ?? 0 : 0
        return (all[from...] + all[..<from]).first { !app.record.solved.contains($0.id) && (day != nil || $0.id != now?.id) }
    }
    func open(_ p: Puzzle) { board.finish(); day = nil; now = p; isClean = true; again() }
    func open(_ d: Day) { board.finish(); day = d; now = Maker.daily(d); isClean = true; again() }
    func again() {
        after = nil
        board.finish()
        guard let p = now else { return }
        position = p.start
        left = p.goal.length
        last = nil
        word = nil
        isSolved = false
        isHelped = false
        refresh()
    }
    func close() { after = nil; board.finish(); now = nil }

    func press(_ place: Int) {
        guard canPlay, let z = now else { return }
        let h = place % 6
        isHelped = false
        guard Position.side(of: place) == .south, position.refusal(h, z.rules) == nil else {
            isRight = false
            word = AppModel.whyNot(position, place, z.rules)
            board.refuse(place)
            app.sound(.no)
            app.announce(word!)
            refresh()
            return
        }
        guard Puzzle.right(z.goal, position, z.rules, left: left).contains(h) else {
            isClean = false
            isRight = false
            word = Puzzle.wrong(z.goal, h, position, z.rules)
            board.refuse(place)
            app.sound(.no)
            app.announce(word!)
            refresh()
            return
        }
        left -= 1
        isRight = true
        word = nil
        play(h) { [weak self] in self?.answered(z) }
    }
    /// After a right move: solved, or North holds out as long as it can.
    private func answered(_ z: Puzzle) {
        if z.goal.length == 1 || position.isOver(z.rules) { solved(z); return }
        word = "Right. Go on."
        var s = Solver([z.start], z.rules)
        guard let h = s.defence(position, most: left) else { solved(z); return }
        play(h) { [weak self] in guard let self else { return }; if position.isOver(z.rules) { solved(z) } else { app.announce("North played the \(Words.order[h]) house. Go on.") } }
    }
    private func solved(_ z: Puzzle) {
        isSolved = true
        word = switch z.goal { case .most: "Solved. That was the most."; case .nothing: "Solved. North can take nothing now."; case .win2, .win3: "Solved. You win." }
        app.solved(z, day: day, isClean: isClean)
        app.sound(.right)
        app.announce(word!)
        refresh()
    }
    private func play(_ h: Int, _ then: @escaping () -> Void) {
        guard let z = now, let next = position.after(h, z.rules) else { return }
        let s = Sowing(before: position, house: h, rules: z.rules)
        position = next
        last = .init(from: s.from, to: s.end)
        after = then
        refresh(sowing: s)
        // Nothing moved
        if !board.isMoving { go() }
    }
    private func moving(_ isOn: Bool) { isMoving = isOn; if !isOn { go() } }
    private func go() { if let a = after { after = nil; a() } }
    func askHelp() {
        guard canPlay, !isHelped, let z = now, let h = Puzzle.right(z.goal, position, z.rules, left: left).first else { return }
        isHelped = true
        isClean = false
        isRight = true
        word = "Play your \(Words.order[h]) house."
        app.announce(word!)
        refresh()
    }
    func refresh(sowing: Sowing? = nil) {
        guard let z = now else { return }
        var s = app.scene("puzzle \(day?.text ?? "\(z.id)")", position, z.rules)
        s.last = last
        s.labels[.south] = "You"
        s.owners[.south] = "Your"
        if !isSolved, position.turn == .south { s.playable = Set(position.moves(z.rules)); if isHelped, let h = Puzzle.right(z.goal, position, z.rules, left: left).first { s.marks = [h: .hint] } }
        s.name = "Puzzle, \(z.goal.title)"
        board.show(s, sowing: sowing)
    }
}

/// The lesson on the board.
@MainActor @Observable final class LessonModel {
    private(set) var now: Lesson?
    private(set) var step = 0
    private(set) var position = Position.start
    private(set) var word: String?
    private(set) var isDone = false
    private(set) var isHelped = false
    private(set) var isMoving = false
    private var last: BoardScene.Last?
    @ObservationIgnored private var isFinishing = false
    @ObservationIgnored let board = BoardView(frame: .zero)
    @ObservationIgnored private unowned let app: AppModel

    init(_ app: AppModel) {
        self.app = app
        board.onPress = { [weak self] in self?.press($0) }
        board.onSound = { [weak app] in app?.sound($0) }
        board.onMoving = { [weak self] in self?.isMoving = $0; if !$0 { self?.done() } }
    }
    var one: Lesson.Step? { now?.steps[step] }
    var isLast: Bool { now.map { step == $0.steps.count - 1 } ?? true }
    var nextLesson: Lesson? { now.flatMap { n in Lesson.all.firstIndex { $0.id == n.id } }.flatMap { Lesson.all.indices.contains($0 + 1) ? Lesson.all[$0 + 1] : nil } }
    func open(_ l: Lesson, at n: Int = 0) { isFinishing = false; board.finish(); now = l; go(to: n) }
    func close() { isFinishing = false; board.finish(); now = nil }
    func go(to n: Int) { guard let l = now, l.steps.indices.contains(n) else { return }; step = n; again() }
    func again() {
        isFinishing = false
        board.finish()
        guard let s = one else { return }
        position = s.start
        last = nil
        word = nil
        isDone = false
        isHelped = false
        refresh()
    }
    func press(_ place: Int) {
        guard let s = one, !isDone, !isMoving, !isFinishing else { return }
        let h = place % 6, isAllowed = Position.side(of: place) == .south && position.refusal(h, s.rules) == nil
        guard isAllowed, s.right.contains(h) else {
            word = isAllowed ? s.wrong(h) : AppModel.whyNot(position, place, s.rules)
            board.refuse(place)
            app.sound(.no)
            app.announce(word!)
            refresh()
            return
        }
        let w = Sowing(before: position, house: h, rules: s.rules)
        position = position.after(h, s.rules)!
        last = .init(from: w.from, to: w.end)
        word = nil
        isHelped = false
        isFinishing = true
        refresh(sowing: w)
        if !board.isMoving { done() }
    }
    private func done() {
        guard isFinishing else { return }
        isFinishing = false
        isDone = true
        word = one?.done
        app.sound(.right)
        app.announce(word ?? "")
        if isLast, let now { app.learned(now) }
        refresh()
    }
    func askHelp() {
        guard let s = one, !isDone, !isMoving, let h = s.right.first else { return }
        isHelped = true
        word = "Play your \(Words.order[h]) house."
        app.announce(word!)
        refresh()
    }
    func refresh(sowing: Sowing? = nil) {
        guard let l = now, let one else { return }
        var s = app.scene("lesson \(l.id) \(step)", position, one.rules)
        s.last = last
        s.labels[.south] = "You"
        s.owners[.south] = "Your"
        if !isDone, last == nil { s.playable = Set(position.moves(one.rules)); if isHelped, let h = one.right.first { s.marks = [h: .hint] } }
        s.name = "Lesson, \(l.title)"
        board.show(s, sowing: sowing)
    }
}
