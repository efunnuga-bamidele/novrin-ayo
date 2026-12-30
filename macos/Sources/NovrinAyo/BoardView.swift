import AppKit
import AyoCore

/// What a board shows.
struct BoardScene: Equatable {
    enum Mark { case hint, better, played }
    /// Another one is another board: nothing moves between them.
    var id = ""
    var position = Position.start, rules = Rules.oware
    var wood = Settings.Wood.iroko, seed = Settings.Seed.grey, isLight = false
    var isTurned = false, showsCount = true, looksAhead = true
    /// 1 slow to 5 quick, 6 at once.
    var speed = 3
    /// Places that can be played now.
    var playable: Set<Int> = []
    /// Waits for the second click.
    var chosen: Int?
    /// Where the last move began, and where its last seed fell.
    var last: Last?
    struct Last: Equatable { var from: Int, to: Int }
    var marks: [Int: Mark] = [:]
    /// Nothing can be seen while the game rests.
    var isHidden = false
    /// What stands at the stores, and what VoiceOver says before a house: `Your`, `The computer’s`.
    var labels: [Side: String] = [.south: "South", .north: "North"], owners: [Side: String] = [.south: "South’s", .north: "North’s"]
    var name = "Board"
    init(id: String = "", _ p: Position = .start, rules: Rules = .oware, settings s: Settings = Settings(), isLight: Bool = false, isTurned: Bool = false) {
        self.id = id; position = p; self.rules = rules; self.isLight = isLight; self.isTurned = isTurned
        wood = s.wood; seed = s.seed; showsCount = s.showsCount; looksAhead = s.looksAhead; speed = s.speed
    }
}

/// A move to be shown seed by seed.
struct Sowing: Equatable {
    let before: Position, house: Int, rules: Rules
    var from: Int { before.place(house) }
    /// Where the last seed falls.
    var end: Int { before.trace(house, rules).reversed().lazy.compactMap { if case .sow(let i) = $0 { i } else { nil } }.first ?? from }
}

/// A board with seeds. Every seed is a layer with a finished picture, so nothing is drawn while nothing changes.
final class BoardView: NSView {
    /// A house was chosen, by click, key or VoiceOver.
    var onPress: (Int) -> Void = { _ in }
    var onEscape: () -> Void = {}
    /// Seeds begin or end to move.
    var onMoving: (Bool) -> Void = { _ in }
    var onSound: (Sound) -> Void = { _ in }

    private(set) var scene: BoardScene?
    private(set) var place: BoardPlace?
    /// The house the keyboard is on, and the one under the pointer.
    private(set) var cursor: Int? { didSet { if cursor != oldValue { drawTop() } } }
    private(set) var pointed: Int? { didSet { if pointed != oldValue { drawTop() } } }
    /// Where the seeds are that can be seen: twelve houses and two stores.
    private(set) var heaps: [[CALayer]] = Array(repeating: [], count: 14)
    private var hand: [CALayer] = []
    private let ground = CALayer(), marks = CALayer(), pile = CALayer(), numbers = CALayer(), top = CALayer(), bubble = CATextLayer(), bubbleBack = CALayer()
    private var counts: [(back: CALayer, text: CATextLayer)] = []
    private var groundKey = "", seedKey = ""
    private var elements: [Int: HouseElement] = [:]
    /// The move that is being shown.
    private var steps: ArraySlice<Position.Step> = [], sowing: Sowing?, timer: Timer?, sown = 0, at = 0
    var isMoving: Bool { sowing != nil }
    /// Tests set it; otherwise the Mac's own setting counts.
    var isCalm: Bool?
    private var calm: Bool { isCalm ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var pixel: Double { Double(window?.backingScaleFactor ?? 2) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = false
        for l in [ground, marks, pile, numbers, top, bubbleBack] { layer?.addSublayer(l) }
        for _ in 0..<14 {
            let b = CALayer(), t = CATextLayer()
            t.alignmentMode = .center
            t.truncationMode = .end
            b.addSublayer(t)
            numbers.addSublayer(b)
            counts.append((b, t))
        }
        bubble.alignmentMode = .center
        bubbleBack.addSublayer(bubble)
        bubbleBack.isHidden = true
        bubbleBack.zPosition = 50
        focusRingType = .none
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func layout() { super.layout(); arrange() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); arrange() }
    override func viewDidEndLiveResize() { super.viewDidEndLiveResize(); arrange() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { finish(); pointed = nil } }
    private func still(_ work: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); work(); CATransaction.commit() }

    // MARK: Showing

    /// Shows a scene at once, or the move that leads to it.
    func show(_ new: BoardScene, sowing s: Sowing? = nil) {
        guard new != scene || s != nil else { return }
        // Only the marks change while seeds move to the same position
        if isMoving, s == nil, new.position == scene?.position, new.id == scene?.id, !new.isHidden, new.isTurned == scene?.isTurned { scene = new; arrange(); return }
        finish()
        let old = scene
        scene = new
        if let c = cursor, new.isHidden || old?.id != new.id, new.position[c] == 0 { cursor = nil }
        guard let s, !new.isHidden, new.speed < 6, window != nil, bounds.width > 40, old?.position == s.before, old?.isTurned == new.isTurned else { arrange(); return }
        sowing = s
        steps = s.before.trace(s.house, s.rules)[...]
        sown = 0
        at = s.from
        arrange()
        onMoving(true)
        next()
    }
    /// Everything is at once where it belongs.
    func finish() {
        guard isMoving else { return }
        timer?.invalidate()
        timer = nil
        sowing = nil
        steps = []
        heaps[at] += hand
        hand = []
        for l in pile.sublayers ?? [] { l.removeAllAnimations() }
        arrange()
        onMoving(false)
    }
    private var pace: Double {
        let base = [0.62, 0.42, 0.28, 0.17, 0.09][min(5, max(1, scene?.speed ?? 3)) - 1]
        // A long way round goes quicker and quicker
        return base * (sown < 24 ? 1 : sown < 60 ? 0.55 : sown < 150 ? 0.25 : 0.08)
    }
    private func after(_ s: Double) {
        let t = Timer(timeInterval: s, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.next() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    /// One step of the move.
    private func next() {
        guard isMoving, let s = sowing, let g = place else { return }
        guard let step = steps.popFirst() else { finish(); return }
        let time = pace
        switch step {
        case .lift(let i):
            hand = heaps[i]
            heaps[i] = []
            at = i
            onSound(.lift)
            holdHand(over: i, g, time * 1.2)
            after(time * 1.5)
        case .sow(let i):
            at = i
            sown += 1
            if hand.isEmpty { finish(); return }
            // The lowest one falls, the others go along
            let l = hand.removeFirst()
            heaps[i].append(l)
            holdHand(over: i, g, time * 0.8)
            move(l, to: g.seed(heaps[i].count - 1, in: i), time * 0.95, z: Double(heaps[i].count), arc: g.u * 0.1)
            if time > 0.03 || sown % 6 == 0 { onSound(.seed) }
            after(time)
        case .take(let i, _):
            let me = s.before.turn, all = heaps[i]
            heaps[i] = []
            for l in all { heaps[12 + me.rawValue].append(l); let n = heaps[12 + me.rawValue].count; move(l, to: g.seed(n - 1, store: me), max(0.3, time * 1.6), z: Double(n), arc: g.u * 0.5) }
            onSound(.take)
            after(max(0.34, time * 1.8))
        case .spare(let all):
            flash(all, g)
            onSound(.no)
            after(max(0.5, time * 2))
        case .stop: onSound(.no); after(0.3)
        }
        drawNumbers()
    }
    /// The seeds in the hand lie close together above a house.
    private func holdHand(over i: Int, _ g: BoardPlace, _ time: Double) {
        let m = g.middle(i), up = CGPoint(x: m.x, y: m.y - g.u * 0.2)
        for (n, l) in hand.enumerated() {
            let r = g.u * 0.062 * (Double(n) + 0.4).squareRoot() * (hand.count > 16 ? 0.75 : 1), a = Double(n) * 2.39996
            move(l, to: CGPoint(x: up.x + cos(a) * r, y: up.y + sin(a) * r * 0.8), time, z: 30 + Double(n) / 100, arc: 0)
        }
        still {
            let isShown = scene?.showsCount == true && !hand.isEmpty
            bubbleBack.isHidden = !isShown
            guard isShown else { return }
            let w = g.u * 0.36, h = g.u * 0.27
            bubbleBack.frame = CGRect(x: up.x - w / 2, y: up.y - g.u * 0.56, width: w, height: h)
            bubbleBack.backgroundColor = .hex(0xFFFFFF, 0.95)
            bubbleBack.cornerRadius = h / 2
            write("\(hand.count)", bubble, in: CGRect(x: 0, y: 0, width: w, height: h), size: g.u * 0.2, .hex(0x201408))
        }
    }
    private func move(_ l: CALayer, to p: CGPoint, _ time: Double, z: Double, arc: Double) {
        let from = l.presentation()?.position ?? l.position
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.position = p
        l.zPosition = z
        l.removeAnimation(forKey: "go")
        if calm {
            // Nothing flies: it is simply there, softly
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 0.2
            a.duration = min(0.2, time)
            l.add(a, forKey: "go")
        } else {
            let a = CAKeyframeAnimation(keyPath: "position"), way = CGMutablePath()
            way.move(to: from)
            way.addQuadCurve(to: p, control: CGPoint(x: (from.x + p.x) / 2, y: min(from.y, p.y) - arc))
            a.path = way
            a.duration = time
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            l.add(a, forKey: "go")
        }
        CATransaction.commit()
    }
    /// These would have been taken.
    private func flash(_ all: [Int], _ g: BoardPlace) {
        still { for i in all {
            let l = ring(i, g, .hex(0xFFFFFF, 0.95), 0.05, 0.45)
            l.lineDashPattern = [NSNumber(value: g.u * 0.1), NSNumber(value: g.u * 0.07)]
            top.addSublayer(l)
        } }
    }

    /// Everything lies where it should, without any movement.
    private func arrange() {
        guard let scene, bounds.width > 40, bounds.height > 40 else { return }
        let new = BoardPlace(width: bounds.width, height: bounds.height, isTurned: scene.isTurned, scale: pixel)
        still {
            for l in [ground, marks, pile, numbers, top] { l.frame = bounds }
            if new != place || groundKey.isEmpty { place = new }
            // The picture is stretched while the window changes its size, and made again at the end
            let key = "\(scene.wood) \(scene.isLight) \(bounds.size) \(pixel)"
            if key != groundKey, !inLiveResize || ground.contents == nil {
                groundKey = key
                ground.contents = BoardArt.make(scene.wood, isLight: scene.isLight, size: bounds.size, place: new, scale: pixel)
                ground.contentsScale = pixel
            }
            let d = new.u * 0.2 * 1.6, look = "\(scene.seed) \(Int(d * pixel))", isNew = look != seedKey
            seedKey = look
            if !isMoving {
                let p = scene.position
                // Seeds are never made or lost, so all 48 layers stay
                if pile.sublayers?.count != 48 { heaps[0] = (0..<48).map { _ in let l = CALayer(); pile.addSublayer(l); return l } }
                var free: [CALayer] = []
                for i in 0..<14 { while heaps[i].count > p[i] { free.append(heaps[i].removeLast()) } }
                for i in 0..<14 { while heaps[i].count < p[i] { heaps[i].append(free.removeLast()) } }
                bubbleBack.isHidden = true
            }
            for (n, l) in (pile.sublayers ?? []).enumerated() where isNew || l.contents == nil || l.bounds.width != d {
                l.bounds = CGRect(x: 0, y: 0, width: d, height: d)
                l.contents = BoardArt.seed(scene.seed, kind: n % BoardArt.kinds, pixels: max(4, Int(d * pixel)))
                l.contentsScale = pixel
            }
            for i in 0..<12 { for (n, l) in heaps[i].enumerated() { l.position = new.seed(n, in: i); l.zPosition = Double(n) } }
            for s in Side.allCases { for (n, l) in heaps[12 + s.rawValue].enumerated() { l.position = new.seed(n, store: s); l.zPosition = Double(n) } }
            pile.isHidden = scene.isHidden
            numbers.isHidden = scene.isHidden
        }
        drawNumbers()
        drawTop()
    }

    // MARK: Numbers and marks

    private func write(_ s: String, _ t: CATextLayer, in r: CGRect, size: Double, _ color: CGColor) {
        let font = NSFont.systemFont(ofSize: size, weight: .semibold), high = Double(font.ascender - font.descender)
        t.font = font
        t.fontSize = size
        t.foregroundColor = color
        t.contentsScale = pixel
        t.string = s
        t.frame = CGRect(x: r.minX, y: r.midY - high / 2, width: r.width, height: high * 1.05)
    }
    private func drawNumbers() {
        guard let scene, let g = place else { return }
        still {
            for i in 0..<12 {
                let m = g.number(i), w = g.u * 0.44, h = g.u * 0.27, c = counts[i], n = heaps[i].count
                c.back.isHidden = !scene.showsCount
                c.back.frame = CGRect(x: m.x - w / 2, y: m.y - h / 2, width: w, height: h)
                c.back.cornerRadius = h / 2
                c.back.backgroundColor = .hex(0x140C06, n == 0 ? 0.3 : 0.66)
                write("\(n)", c.text, in: CGRect(x: 0, y: 0, width: w, height: h), size: g.u * 0.19, .hex(0xFFF6E4, n == 0 ? 0.65 : 1))
            }
            for s in Side.allCases {
                let r = g.label(s), c = counts[12 + s.rawValue]
                c.back.frame = r
                c.back.cornerRadius = r.height / 2
                c.back.backgroundColor = .hex(0x140C06, 0.72)
                write("\(scene.labels[s] ?? s.name) · \(heaps[12 + s.rawValue].count)", c.text, in: CGRect(x: g.u * 0.08, y: 0, width: r.width - g.u * 0.16, height: r.height), size: g.u * 0.2, .hex(0xFFF6E4))
            }
        }
    }
    private func ring(_ i: Int, _ g: BoardPlace, _ color: CGColor, _ width: Double, _ radius: Double) -> CAShapeLayer {
        let l = CAShapeLayer(), m = g.middle(i), r = g.u * radius
        l.path = CGPath(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r), transform: nil)
        l.fillColor = nil
        l.strokeColor = color
        l.lineWidth = max(1.5, g.u * width)
        l.contentsScale = pixel
        return l
    }
    private func badge(_ s: String, at m: CGPoint, _ g: BoardPlace, _ back: UInt32, _ fore: UInt32) {
        let b = CALayer(), t = CATextLayer(), w = g.u * (0.24 + 0.1 * Double(s.count)), h = g.u * 0.28
        b.frame = CGRect(x: m.x - w / 2, y: m.y - h / 2, width: w, height: h)
        b.cornerRadius = h / 2
        b.backgroundColor = .hex(back, 0.96)
        b.borderColor = .hex(0xFFFFFF, 0.9)
        b.borderWidth = 1
        t.alignmentMode = .center
        write(s, t, in: b.bounds, size: g.u * 0.18, .hex(fore))
        b.addSublayer(t)
        top.addSublayer(b)
    }
    /// The house that is looked at before a move: waiting, under the pointer, or under the keyboard.
    var looked: Int? {
        guard let scene, !isMoving, !scene.isHidden else { return nil }
        if let c = scene.chosen { return c }
        guard scene.looksAhead, let i = pointed ?? (window?.firstResponder === self ? cursor : nil), scene.playable.contains(i) else { return nil }
        return i
    }
    private func drawTop() {
        still {
            marks.sublayers?.forEach { $0.removeFromSuperlayer() }
            top.sublayers?.forEach { $0.removeFromSuperlayer() }
            guard let scene, let g = place, !scene.isHidden else { return }
            if !isMoving {
                if let l = scene.last {
                    let from = ring(l.from, g, .hex(0xFFE9B0, 0.75), 0.02, 0.455)
                    from.lineDashPattern = [NSNumber(value: g.u * 0.05), NSNumber(value: g.u * 0.05)]
                    marks.addSublayer(from)
                    marks.addSublayer(ring(l.to, g, .hex(0xFFE9B0, 0.95), 0.03, 0.455))
                }
                for (i, m) in scene.marks {
                    let l = ring(i, g, m == .hint ? .hex(0x35C6FF) : m == .better ? .hex(0x43D672) : .hex(0xFF6A50), 0.06, 0.47)
                    // Broken lines tell the played move from the better one without colour
                    if m == .played { l.lineDashPattern = [NSNumber(value: g.u * 0.13), NSNumber(value: g.u * 0.09)] }
                    top.addSublayer(l)
                    let p = g.middle(i)
                    badge(m == .hint ? "Hint" : m == .better ? "Better" : "Played", at: CGPoint(x: p.x, y: p.y - g.u * 0.46), g, m == .hint ? 0x0B5F80 : m == .better ? 0x14602F : 0x8A2413, 0xFFFFFF)
                }
            }
            if let i = looked { lookAhead(i, scene, g) }
            if let c = cursor, window?.firstResponder === self {
                let l = CAShapeLayer(), f = g.field(c).insetBy(dx: g.u * 0.03, dy: g.u * 0.01)
                l.path = CGPath(roundedRect: f, cornerWidth: g.u * 0.2, cornerHeight: g.u * 0.2, transform: nil)
                l.fillColor = nil; l.strokeColor = .hex(0xFFFFFF); l.lineWidth = max(2, g.u * 0.028)
                l.shadowOpacity = 0.9; l.shadowRadius = 2; l.shadowOffset = .zero
                top.addSublayer(l)
            }
        }
    }
    /// What the move would do: how many seeds more or less in each house, where the last one falls, and what is taken.
    private func lookAhead(_ i: Int, _ scene: BoardScene, _ g: BoardPlace) {
        let p = scene.position, h = i % 6, t = p.trace(h, scene.rules)
        var b = p.houses, last = i, taken: [Int] = [], n = 0
        for s in t { switch s {
        case .lift(let k): b[k] = 0
        case .sow(let k): b[k] += 1; last = k
        case .take(let k, let c): taken.append(k); n += c
        default: break
        } }
        top.addSublayer(ring(i, g, .hex(0xFFFFFF), 0.045, 0.46))
        for k in 0..<12 where k != i && b[k] != p[k] { badge(b[k] > p[k] ? "+\(b[k] - p[k])" : "−\(p[k] - b[k])", at: g.middle(k), g, taken.contains(k) ? 0xFFD25A : 0xFFFFFF, 0x201408) }
        // The last seed: a ring with a cross
        let end = ring(last, g, .hex(0xFFD25A), 0.045, 0.46), m = g.middle(last), cross = CGMutablePath(), r = g.u * 0.46
        for a in 0..<4 { let w = Double(a) * .pi / 2 + .pi / 4; cross.move(to: CGPoint(x: m.x + cos(w) * r * 0.86, y: m.y + sin(w) * r * 0.86)); cross.addLine(to: CGPoint(x: m.x + cos(w) * r * 1.12, y: m.y + sin(w) * r * 1.12)) }
        let c = CAShapeLayer()
        c.path = cross; c.strokeColor = .hex(0xFFD25A); c.lineWidth = g.u * 0.05; c.lineCap = .round
        top.addSublayer(end); top.addSublayer(c)
        for k in taken where k != last { top.addSublayer(ring(k, g, .hex(0xFFD25A), 0.045, 0.46)) }
        if n > 0 { let s = g.store(p.turn); badge("+\(n)", at: CGPoint(x: g.label(p.turn).minX - g.u * 0.32, y: s.midY), g, 0xFFD25A, 0x201408) }
        if case .spare? = t.last { badge("Takes nothing", at: CGPoint(x: m.x, y: m.y + g.u * 0.3), g, 0x3A2A1C, 0xFFFFFF) }
    }
    /// It cannot be played: its seeds shake a little.
    func refuse(_ i: Int) {
        guard !calm, !isMoving else { return }
        for l in heaps[i] {
            let a = CAKeyframeAnimation(keyPath: "transform.translation.x")
            a.values = [0, -4, 4, -2, 0]
            a.duration = 0.25
            l.add(a, forKey: "no")
        }
    }

    // MARK: Mouse

    #if DEBUG
    /// For pictures: as if the pointer were there.
    func lookAt(_ i: Int?) { pointed = i }
    #endif
    func middle(_ i: Int) -> CGPoint { place?.middle(i) ?? .zero }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for a in trackingAreas { removeTrackingArea(a) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { pointed = place?.place(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { pointed = nil }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        cursor = nil
        if isMoving { finish(); return }
        if scene?.isHidden == false, let i = place?.place(at: convert(event.locationInWindow, from: nil)) { onPress(i) }
    }

    // MARK: Keys

    private func go(_ dx: Int, _ dy: Int) {
        guard let scene, !scene.isHidden, !isMoving else { return }
        pointed = nil
        let low = scene.isTurned ? 6 : 0, high = 6 - low
        guard let c = cursor else { cursor = scene.position.turn.rawValue * 6; speak(); return }
        // The upper row counts from the right
        let isLow = (c < 6) != scene.isTurned, x = isLow ? c % 6 : 5 - c % 6, newX = min(5, max(0, x + dx)), newLow = dy == 0 ? isLow : dy > 0
        cursor = newLow ? low + newX : high + 5 - newX
        speak()
    }
    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.command, .control]).isEmpty else { super.keyDown(with: event); return }
        switch event.keyCode {
        case 123: go(-1, 0)
        case 124: go(1, 0)
        case 125: go(0, 1)
        case 126: go(0, -1)
        case 36, 76, 49:
            if isMoving { finish() } else if !event.isARepeat, let c = cursor ?? scene?.chosen, scene?.isHidden == false { onPress(c) }
        case 53: if isMoving { finish() } else { cursor = nil; onEscape() }
        case 48: if event.modifierFlags.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
        default:
            if let t = event.characters, let n = Int(t), (1...6).contains(n), scene?.isHidden == false, !event.isARepeat {
                if isMoving { finish() }
                if let scene { onPress(scene.position.turn.rawValue * 6 + n - 1) }
            } else { super.keyDown(with: event) }
        }
    }
    override func becomeFirstResponder() -> Bool { DispatchQueue.main.async { [weak self] in self?.drawTop() }; return true }
    override func resignFirstResponder() -> Bool { DispatchQueue.main.async { [weak self] in self?.drawTop() }; return true }

    // MARK: VoiceOver

    /// The upper row from left to right, then the lower one, then the stores.
    override func accessibilityChildren() -> [Any]? {
        guard let scene, !scene.isHidden, place != nil else { return [] }
        let low = scene.isTurned ? 6 : 0, high = 6 - low
        return ((0..<6).map { high + 5 - $0 } + (0..<6).map { low + $0 } + [12, 13]).map(element)
    }
    func element(_ i: Int) -> HouseElement {
        if let e = elements[i] { return e }
        let e = HouseElement(board: self, place: i)
        elements[i] = e
        return e
    }
    override func accessibilityLabel() -> String? { scene.map { $0.isHidden ? "Board, paused" : $0.name } ?? "Board" }
    func words(for i: Int) -> String {
        guard let scene else { return "" }
        let p = scene.position, whose = scene.owners
        if i > 11 { let s: Side = i == 12 ? .south : .north; return "\(whose[s] ?? s.name) store, \(Words.seeds(p[i]))" }
        func name(_ k: Int) -> String { Words.house(k) { whose[$0] ?? $0.name } }
        var t = "\(name(i)), \(Words.seeds(p[i]))"
        if let m = scene.marks[i] { t += m == .hint ? ", hint" : m == .better ? ", the better move" : ", was played" }
        if scene.chosen == i { t += ", chosen, press again to play" }
        if scene.last?.to == i { t += ", the last seed fell here" }
        guard scene.playable.contains(i), scene.looksAhead || scene.chosen == i else { return t }
        let s = Sowing(before: p, house: i % 6, rules: scene.rules), n = p.taken(i % 6, scene.rules)
        return t + ". Ends in \(name(s.end).prefix(1).lowercased() + name(s.end).dropFirst())" + (n > 0 ? " and takes \(n)." : ".")
    }
    fileprivate func screenFrame(_ i: Int) -> NSRect {
        guard let window, let place else { return .zero }
        return window.convertToScreen(convert(i < 12 ? place.field(i) : place.store(i == 12 ? .south : .north), to: nil))
    }
    fileprivate func press(_ i: Int) { if isMoving { finish() }; if i < 12, scene?.isHidden == false { onPress(i) } }
    private func speak() { if let cursor { NSAccessibility.post(element: element(cursor), notification: .focusedUIElementChanged) } }
    override var accessibilityFocusedUIElement: Any? {
        // AppKit asks on the main thread
        nonisolated(unsafe) var found: Any?
        MainActor.assumeIsolated { found = cursor.map { element($0) } ?? self }
        return found
    }
}

/// One house or store for VoiceOver.
final class HouseElement: NSAccessibilityElement {
    private weak var board: BoardView?
    let place: Int
    init(board: BoardView, place: Int) {
        self.board = board
        self.place = place
        super.init()
        setAccessibilityRole(place < 12 ? .button : .staticText)
        setAccessibilityParent(board)
        setAccessibilityEnabled(true)
    }
    /// AppKit asks on the main thread.
    private func ask<T: Sendable>(_ work: @MainActor @Sendable (BoardView, Int) -> T) -> T? {
        let b = board, p = place
        return MainActor.assumeIsolated { b.map { work($0, p) } }
    }
    override func accessibilityLabel() -> String? { ask { $0.words(for: $1) } }
    override func accessibilityValue() -> Any? { place < 12 ? nil : accessibilityLabel() }
    override func accessibilityFrame() -> NSRect { ask { $0.screenFrame($1) } ?? .zero }
    override func isAccessibilitySelected() -> Bool { ask { $0.scene?.chosen == $1 } ?? false }
    override func isAccessibilityFocused() -> Bool { ask { $0.cursor == $1 } ?? false }
    override func accessibilityPerformPress() -> Bool { ask { $0.press($1) }; return true }
}
