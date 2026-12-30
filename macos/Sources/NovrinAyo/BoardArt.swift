import AppKit
import AyoCore

extension CGColor {
    static func hex(_ h: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: a) }
}

/// Where everything lies, in points of the view, y going down. `u` is the width of a house.
struct BoardPlace: Equatable {
    let u: Double, board: CGRect, mat: CGRect, isTurned: Bool
    static let wide = 6.7, high = 5.06, edge = 0.3
    init(width: Double, height: Double, isTurned: Bool, scale: Double) {
        let u = (max(20, min(width / (Self.wide + 2 * Self.edge), height / (Self.high + 2 * Self.edge))) * scale).rounded(.down) / scale
        self.u = u
        self.isTurned = isTurned
        func whole(_ x: Double) -> Double { (x * scale).rounded() / scale }
        board = CGRect(x: whole((width - u * Self.wide) / 2), y: whole((height - u * Self.high) / 2), width: whole(u * Self.wide), height: whole(u * Self.high))
        mat = board.insetBy(dx: -u * 0.22, dy: -u * 0.22)
    }
    /// The whole field of a house, which can be clicked.
    func field(_ place: Int) -> CGRect {
        let isLow = (place < 6) != isTurned, n = place % 6
        return CGRect(x: board.minX + u * (0.35 + Double(isLow ? n : 5 - n)), y: board.minY + u * (isLow ? 2.55 : 1.17), width: u, height: u * 1.34)
    }
    /// The middle of the hollow.
    func middle(_ place: Int) -> CGPoint { let f = field(place), isLow = (place < 6) != isTurned; return CGPoint(x: f.midX, y: isLow ? f.minY + u * 0.5 : f.maxY - u * 0.5) }
    /// Where the number of seeds stands.
    func number(_ place: Int) -> CGPoint { let f = field(place), isLow = (place < 6) != isTurned; return CGPoint(x: f.midX, y: isLow ? f.maxY - u * 0.17 : f.minY + u * 0.17) }
    func store(_ s: Side) -> CGRect { let isLow = (s == .south) != isTurned; return CGRect(x: board.minX + u * 0.4, y: board.minY + u * (isLow ? 3.99 : 0.3), width: u * 5.9, height: u * 0.77) }
    /// The seed with this number, from 0, in a house. Always the same, so nothing jumps about.
    func seed(_ n: Int, in place: Int) -> CGPoint {
        let layer = n / 12, i = n % 12, m = middle(place)
        let r = u * (0.094 - 0.012 * Double(layer)) * (Double(i) + 0.45).squareRoot(), a = Double(i) * 2.39996 + Double(place) * 1.7 + Double(layer) * 0.9
        return CGPoint(x: m.x + cos(a) * r, y: m.y + sin(a) * r - Double(layer) * u * 0.035)
    }
    /// The seed with this number in a store.
    func seed(_ n: Int, store s: Side) -> CGPoint {
        let r = store(s), long = r.width - u * 1.75, slot = long / 24, shake = Double((n * 7919 + 13) % 11) / 11 - 0.5, other = Double((n * 104_729 + 5) % 13) / 13 - 0.5
        return CGPoint(x: r.minX + u * 0.2 + slot * (Double(n / 2) + 0.5) + shake * u * 0.05, y: r.midY + (n % 2 == 0 ? -1 : 1) * u * 0.145 + other * u * 0.07)
    }
    /// The name and the number of a store.
    func label(_ s: Side) -> CGRect { let r = store(s); return CGRect(x: r.maxX - u * 1.5, y: r.minY + u * 0.12, width: u * 1.38, height: r.height - u * 0.24) }
    func place(at p: CGPoint) -> Int? { (0..<12).first { field($0).contains(p) } }
}

/// The board, the mat and the seeds, worked out in code. Nothing photographed.
@MainActor enum BoardArt {
    struct Look { let light, middle, dark, line: UInt32; let grain: Double }
    static func look(_ w: Settings.Wood) -> Look {
        switch w {
        case .iroko: Look(light: 0xDDAE66, middle: 0xBC853F, dark: 0x7E4F1E, line: 0x5E3812, grain: 1)
        case .mahogany: Look(light: 0xA9583A, middle: 0x843C26, dark: 0x4F1E12, line: 0x37110A, grain: 0.85)
        case .ebony: Look(light: 0x5C5049, middle: 0x3E3530, dark: 0x1E1916, line: 0x100C0A, grain: 0.8)
        }
    }
    static func canvas(_ w: Int, _ h: Int) -> CGContext {
        CGContext(data: nil, width: max(1, w), height: max(1, h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
    /// Smooth noise from 0 to 1.
    private nonisolated static func noise(_ x: Double, _ y: Double, _ seed: UInt64) -> Double {
        func at(_ a: Int, _ b: Int) -> Double {
            var n = UInt64(bitPattern: Int64(a &* 73_856_093 ^ b &* 19_349_663)) ^ seed &* 0x9E37_79B9_7F4A_7C15
            n = (n ^ n >> 31) &* 0xBF58_476D_1CE4_E5B9
            return Double((n ^ n >> 29) & 0xFFFF) / 65_535
        }
        let a = Int(x.rounded(.down)), b = Int(y.rounded(.down)), u = x - Double(a), v = y - Double(b), s = u * u * (3 - 2 * u), t = v * v * (3 - 2 * v)
        return (at(a, b) * (1 - s) + at(a + 1, b) * s) * (1 - t) + (at(a, b + 1) * (1 - s) + at(a + 1, b + 1) * s) * t
    }
    /// A plank, its grain along the long side. `u`: pixels of a house.
    private static func plank(_ w: Int, _ h: Int, _ u: Double, _ l: Look) -> CGImage {
        let c = canvas(w, h), row = c.bytesPerRow, k = 100 / u, grain = l.grain
        nonisolated(unsafe) let data = c.data!.assumingMemoryBound(to: UInt8.self)
        func part(_ x: UInt32) -> SIMD3<Double> { SIMD3(Double(x >> 16 & 255), Double(x >> 8 & 255), Double(x & 255)) }
        let light = part(l.light), middle = part(l.middle), dark = part(l.dark)
        DispatchQueue.concurrentPerform(iterations: h) { y in
            for x in 0..<w {
                let a = Double(x) * k, b = Double(y) * k
                let bend = noise(a / 190, b / 70, 3) * 60 + noise(a / 60, b / 30, 5) * 9
                let rings = sin((b + bend) * 0.17 + noise(a / 260, b / 22, 7) * 5)
                let fine = noise(a / 46, b / 1.5, 11) - 0.5, pores = noise(a / 11, b / 0.8, 13)
                var t = 0.5 + rings * 0.2 * grain + fine * 0.42 * grain + (noise(a / 210, b / 120, 17) - 0.5) * 0.5
                if pores > 0.8 { t -= (pores - 0.8) * 1.3 * grain }
                t = min(1, max(0, t))
                let color = t > 0.5 ? middle + (light - middle) * (t - 0.5) * 2 : dark + (middle - dark) * t * 2
                let o = y * row + x * 4
                data[o] = UInt8(min(255, max(0, color.x))); data[o + 1] = UInt8(min(255, max(0, color.y))); data[o + 2] = UInt8(min(255, max(0, color.z))); data[o + 3] = 255
            }
        }
        return c.makeImage()!
    }
    /// Straw, over and under.
    private static func weave(_ c: CGContext, _ r: CGRect, _ u: Double, isLight: Bool) {
        let tones: [UInt32] = isLight ? [0xDCC38F, 0xD2B67E, 0xE4CE9E] : [0x6E5836, 0x634E2E, 0x79623E], line: UInt32 = isLight ? 0x8C6E3C : 0x2E2210, band: UInt32 = isLight ? 0x8E3B24 : 0x5A2417
        c.saveGState()
        c.addPath(CGPath(roundedRect: r, cornerWidth: u * 0.1, cornerHeight: u * 0.1, transform: nil)); c.clip()
        c.setFillColor(.hex(line)); c.fill(r)
        let s = u * 0.135, columns = Int(r.width / s) + 1, rows = Int(r.height / s) + 1
        var dice = Dice(3)
        for y in 0..<rows { for x in 0..<columns {
            let q = CGRect(x: r.minX + Double(x) * s, y: r.minY + Double(y) * s, width: s, height: s), isFlat = (x + y) % 2 == 0
            // Two dyed stripes along the short sides
            let isBand = x == 1 || x == columns - 3
            c.setFillColor(.hex(isBand && isFlat ? band : tones[dice.below(3)]))
            c.fill(isFlat ? q.insetBy(dx: 0, dy: s * 0.07) : q.insetBy(dx: s * 0.07, dy: 0))
            c.setStrokeColor(.hex(line, 0.45)); c.setLineWidth(max(0.5, s * 0.05))
            for n in 1...2 {
                let d = s * Double(n) / 3
                if isFlat { c.move(to: CGPoint(x: q.minX, y: q.minY + d)); c.addLine(to: CGPoint(x: q.maxX, y: q.minY + d)) } else { c.move(to: CGPoint(x: q.minX + d, y: q.minY)); c.addLine(to: CGPoint(x: q.minX + d, y: q.maxY)) }
            }
            c.strokePath()
        } }
        c.restoreGState()
    }
    /// A hollow, light from the upper left.
    private static func hollow(_ c: CGContext, _ path: CGPath, _ u: Double, _ l: Look, isRound: Bool) {
        let b = path.boundingBox, d = u * 0.05, none = CGColorSpace(name: CGColorSpace.sRGB)
        // The lower right edge catches the light, the upper left one is rounded off
        for (x, y, color) in [(d * 0.5, d * 0.6, CGColor.hex(0xFFFFFF, 0.36)), (-d * 0.35, -d * 0.4, CGColor.hex(0x000000, 0.3))] {
            c.saveGState(); c.translateBy(x: x, y: y); c.addPath(path); c.setFillColor(color); c.fillPath(); c.restoreGState()
        }
        c.saveGState()
        c.addPath(path); c.clip()
        c.setFillColor(.hex(l.dark, 0.55)); c.fill(b)
        let g = CGGradient(colorsSpace: none, colors: [CGColor.hex(l.light, 0.42), .hex(l.middle, 0.2), .hex(l.line, 0.75)] as CFArray, locations: [0, 0.45, 1])!
        if isRound { c.drawRadialGradient(g, startCenter: CGPoint(x: b.midX + b.width * 0.14, y: b.midY + b.height * 0.17), startRadius: 0, endCenter: CGPoint(x: b.midX, y: b.midY), endRadius: b.width * 0.56, options: .drawsAfterEndLocation) } else {
            c.drawLinearGradient(g, start: CGPoint(x: b.midX, y: b.maxY - b.height * 0.2), end: CGPoint(x: b.midX - b.height * 0.1, y: b.minY - b.height * 0.1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // The shadow of the edge falls into it
        let ring = CGMutablePath(); ring.addRect(b.insetBy(dx: -u, dy: -u)); ring.addPath(path)
        // Shadows do not follow a turned context, so y is the other way round
        c.setShadow(offset: CGSize(width: u * 0.05, height: -u * 0.065), blur: u * 0.13, color: .hex(0x000000, 0.75))
        c.setFillColor(.hex(l.line)); c.addPath(ring); c.fillPath(using: .evenOdd)
        c.restoreGState()
        c.addPath(path); c.setStrokeColor(.hex(l.line, 0.7)); c.setLineWidth(max(1, u * 0.012)); c.strokePath()
    }

    /// Mat and board without seeds, for a view of this size.
    static func make(_ wood: Settings.Wood, isLight: Bool, size: CGSize, place g: BoardPlace, scale: Double) -> CGImage {
        let c = canvas(Int(size.width * scale), Int(size.height * scale)), l = look(wood), u = g.u
        c.translateBy(x: 0, y: size.height * scale)
        c.scaleBy(x: scale, y: -scale)
        let px = u * scale
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -px * 0.04), blur: px * 0.16, color: .hex(0x000000, 0.5))
        c.addPath(CGPath(roundedRect: g.mat, cornerWidth: u * 0.1, cornerHeight: u * 0.1, transform: nil)); c.setFillColor(.hex(0x2E2210)); c.fillPath()
        c.restoreGState()
        weave(c, g.mat, u, isLight: isLight)
        let shape = CGPath(roundedRect: g.board, cornerWidth: u * 0.42, cornerHeight: u * 0.42, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: px * 0.05, height: -px * 0.1), blur: px * 0.2, color: .hex(0x000000, 0.7))
        c.addPath(shape); c.setFillColor(.hex(l.dark)); c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(shape); c.clip()
        c.draw(plank(Int(g.board.width * scale), Int(g.board.height * scale), px, l), in: g.board)
        // A little more light at the upper left
        let sheen = CGGradient(colorsSpace: nil, colors: [CGColor.hex(0xFFF3D8, isLight ? 0.2 : 0.1), .hex(0xFFF3D8, 0), .hex(0x000000, isLight ? 0.12 : 0.28)] as CFArray, locations: [0, 0.45, 1])!
        c.drawLinearGradient(sheen, start: g.board.origin, end: CGPoint(x: g.board.maxX, y: g.board.maxY), options: [])
        // The rounded edge
        for (n, a) in [(0.0, 0.34), (0.018, 0.2), (0.036, 0.1)] {
            let r = g.board.insetBy(dx: u * (0.01 + n), dy: u * (0.01 + n)), p = CGPath(roundedRect: r, cornerWidth: u * 0.4, cornerHeight: u * 0.4, transform: nil)
            c.saveGState()
            c.addPath(p); c.setLineWidth(u * 0.018); c.replacePathWithStrokedPath(); c.clip()
            // Light above, dark below, and nothing in between
            let edge = CGGradient(colorsSpace: nil, colors: [CGColor.hex(0xFFF6E0, a), .hex(0xFFF6E0, 0), .hex(0x000000, 0), .hex(0x000000, a * 1.2)] as CFArray, locations: [0.05, 0.45, 0.55, 0.95])!
            c.drawLinearGradient(edge, start: r.origin, end: CGPoint(x: r.minX, y: r.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.restoreGState()
        }
        c.restoreGState()
        // Cut lines: a double groove between the rows and small notches along it and at the ends
        func groove(_ p: CGPath, _ w: Double) {
            c.saveGState(); c.translateBy(x: w * 0.4, y: w * 0.5); c.addPath(p); c.setStrokeColor(.hex(0xFFF1D0, 0.3)); c.setLineWidth(w); c.strokePath(); c.restoreGState()
            c.addPath(p); c.setStrokeColor(.hex(l.line, 0.85)); c.setLineWidth(w); c.strokePath()
        }
        let cut = CGMutablePath(), mid = g.board.midY, from = g.board.minX + u * 0.35, to = g.board.maxX - u * 0.35
        var x = from + u * 0.05
        while x < to - u * 0.08 { cut.move(to: CGPoint(x: x, y: mid + u * 0.022)); cut.addLine(to: CGPoint(x: x + u * 0.05, y: mid - u * 0.022)); cut.addLine(to: CGPoint(x: x + u * 0.1, y: mid + u * 0.022)); x += u * 0.1 }
        for s in [0.15, 6.55] { for n in 0..<11 {
            let y = g.board.minY + u * (1.33 + Double(n) * 0.24), a = g.board.minX + u * s
            cut.move(to: CGPoint(x: a - u * 0.05, y: y)); cut.addLine(to: CGPoint(x: a, y: y - u * 0.09)); cut.addLine(to: CGPoint(x: a + u * 0.05, y: y)); cut.addLine(to: CGPoint(x: a, y: y + u * 0.09)); cut.closeSubpath()
        } }
        groove(cut, max(1, u * 0.014))
        for i in 0..<12 { let m = g.middle(i), r = u * 0.435; hollow(c, CGPath(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r), transform: nil), u, l, isRound: true) }
        for s in Side.allCases { let r = g.store(s); hollow(c, CGPath(roundedRect: r, cornerWidth: r.height / 2, cornerHeight: r.height / 2, transform: nil), u, l, isRound: false) }
        return c.makeImage()!
    }

    // MARK: Seeds

    static func colors(_ s: Settings.Seed) -> (light: UInt32, middle: UInt32, dark: UInt32) {
        switch s {
        case .grey: (0xE3E6E0, 0x98A09A, 0x3F4845)
        case .red: (0xF58A62, 0xBE2F1C, 0x4E0A08)
        case .cream: (0xFFFBEB, 0xE6D2A4, 0x8A6A3A)
        }
    }
    private static var kept: [String: CGImage] = [:]
    static let kinds = 5
    /// One seed with its shadow. The picture is 1.6 times as wide as the seed.
    static func seed(_ s: Settings.Seed, kind: Int, pixels: Int) -> CGImage {
        let key = "\(s) \(kind) \(pixels)"
        if let k = kept[key] { return k }
        if kept.count > 60 { kept = [:] }
        let c = canvas(pixels, pixels), w = Double(pixels), d = w / 1.6, t = colors(s)
        c.translateBy(x: w / 2, y: w / 2)
        // Not quite round, each a little different
        let wide = d * [1, 0.97, 0.93, 0.99, 0.95][kind % 5], high = d * [0.93, 0.98, 0.99, 0.9, 0.96][kind % 5], turn = Double(kind) * 0.7
        var place = CGAffineTransform(rotationAngle: turn)
        let shape = CGPath(ellipseIn: CGRect(x: -wide / 2, y: -high / 2, width: wide, height: high), transform: &place)
        c.saveGState()
        c.setShadow(offset: CGSize(width: d * 0.09, height: -d * 0.13), blur: d * 0.18, color: .hex(0x000000, 0.7))
        c.addPath(shape); c.setFillColor(.hex(t.dark)); c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(shape); c.clip()
        let ball = CGGradient(colorsSpace: nil, colors: [CGColor.hex(t.light), .hex(t.middle), .hex(t.dark)] as CFArray, locations: [0, 0.48, 1])!
        c.drawRadialGradient(ball, startCenter: CGPoint(x: -d * 0.15, y: d * 0.17), startRadius: 0, endCenter: CGPoint(x: -d * 0.03, y: d * 0.04), endRadius: d * 0.6, options: .drawsAfterEndLocation)
        // Fine rings, as on the real thing, and the spot where it grew
        c.rotate(by: turn)
        c.setStrokeColor(.hex(t.dark, 0.16)); c.setLineWidth(d * 0.018)
        for n in 1...3 { let r = d * (0.13 + Double(n) * 0.1); c.strokeEllipse(in: CGRect(x: d * 0.2 - r, y: -d * 0.12 - r, width: 2 * r, height: 2 * r)) }
        c.setFillColor(.hex(t.dark, 0.45)); c.fillEllipse(in: CGRect(x: d * 0.15, y: -d * 0.17, width: d * 0.1, height: d * 0.075))
        c.rotate(by: -turn)
        let shine = CGGradient(colorsSpace: nil, colors: [CGColor.hex(0xFFFFFF, 0.95), .hex(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
        c.drawRadialGradient(shine, startCenter: CGPoint(x: -d * 0.17, y: d * 0.21), startRadius: 0, endCenter: CGPoint(x: -d * 0.17, y: d * 0.21), endRadius: d * 0.13, options: [])
        c.restoreGState()
        let i = c.makeImage()!
        kept[key] = i
        return i
    }
    private static var pictures: [String: CGImage] = [:]
    /// A small finished board, for lists and settings.
    static func picture(_ p: Position, _ s: Settings, isLight: Bool, isTurned: Bool = false, width: Double, height: Double, scale: Double = 2) -> CGImage {
        let key = "\(p.text) \(s.wood) \(s.seed) \(isLight) \(isTurned) \(width) \(height)"
        if let k = pictures[key] { return k }
        if pictures.count > 40 { pictures = [:] }
        let g = BoardPlace(width: width, height: height, isTurned: isTurned, scale: scale)
        let c = canvas(Int(width * scale), Int(height * scale)), all = CGRect(x: 0, y: 0, width: width, height: height), d = g.u * 0.2 * 1.6
        c.scaleBy(x: scale, y: scale)
        c.draw(make(s.wood, isLight: isLight, size: all.size, place: g, scale: scale), in: all)
        func put(_ q: CGPoint, _ n: Int) { c.draw(seed(s.seed, kind: n % kinds, pixels: max(4, Int(d * scale))), in: CGRect(x: q.x - d / 2, y: height - q.y - d / 2, width: d, height: d)) }
        for i in 0..<12 { for n in 0..<p[i] { put(g.seed(n, in: i), n + i) } }
        for side in Side.allCases { for n in 0..<p.store(side) { put(g.seed(n, store: side), n) } }
        let i = c.makeImage()!
        pictures[key] = i
        return i
    }
}
