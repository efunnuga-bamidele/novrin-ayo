import Foundation
import os

/// Ends a search from another thread.
public final class Stop: Sendable {
    private let flag = OSAllocatedUnfairLock(initialState: false)
    public init() {}
    public func now() { flag.withLock { $0 = true } }
    public var isSet: Bool { flag.withLock { $0 } }
}

public struct Limit: Sendable {
    public var nodes: Int, seconds: Double, depth: Int
    public init(nodes: Int = .max, seconds: Double = .infinity, depth: Int = Engine.deepest) { self.nodes = nodes; self.seconds = seconds; self.depth = depth }
}

/// What a search found, for the side to move.
public struct Finding: Sendable, Equatable {
    /// 0 to 5. Nil when the game is over there.
    public var house: Int?
    /// Hundredths of a seed ahead; above `Engine.sure` a win was found.
    public var score = 0
    public var depth = 0, nodes = 0
}

/// What a quiet position is worth beside the seeds taken, in hundredths of a seed.
public struct Weights: Sendable, Equatable {
    /// A seed in the own row, an own house that can be played, an own house with one or two seeds, a house with twelve or more.
    public var row: Int, move: Int, weak: Int, big: Int
    public init(row: Int, move: Int, weak: Int, big: Int) { self.row = row; self.move = move; self.weak = weak; self.big = big }
    public static let once = Weights(row: 8, move: 60, weak: 40, big: 60), relay = Weights(row: 20, move: 10, weak: 0, big: 0)
}

/// Looks for the best move. One thread; a limit or a stop always ends it, and a move is always found when there is one.
public final class Engine {
    public static let deepest = 60, sure = 9_000
    static let win = 10_000
    private struct Entry { var key: UInt64 = 0, score: Int16 = 0, depth: Int8 = -1, bound: UInt8 = 0, house: Int8 = -1 }
    private struct Child { var p = Position.start, house = 0, taken = 0, rank = 0 }
    private let table: UnsafeMutablePointer<Entry>, size: Int
    private let children: UnsafeMutablePointer<Child>
    private static let rows = deepest + 12
    /// Positions on the way to the one that is looked at, since the last taking.
    private var path: [UInt64] = []
    private var rules = Rules.oware, weights = Weights.once
    private var nodes = 0, mostNodes = 0, end = 0.0, stop = Stop(), isStopped = false
    /// For trying out.
    public var trial: Weights?

    public init(megabytes: Int = 16) {
        size = max(1, megabytes) << 20 / MemoryLayout<Entry>.stride
        table = .allocate(capacity: size)
        table.initialize(repeating: Entry(), count: size)
        children = .allocate(capacity: Self.rows * 6)
        children.initialize(repeating: Child(), count: Self.rows * 6)
    }
    deinit { table.deallocate(); children.deallocate() }
    public func forget() { table.update(repeating: Entry(), count: size) }

    /// `since`: the positions since the last taking, the one to look at last.
    private func begin(_ since: [Position], _ r: Rules, _ limit: Limit, _ stop: Stop) {
        if r != rules { forget() }
        rules = r
        weights = trial ?? (r.isRelay ? .relay : .once)
        path = since.dropLast().map(\.key)
        nodes = 0
        mostNodes = max(1, limit.nodes)
        end = limit.seconds.isFinite ? now() + limit.seconds : .infinity
        self.stop = stop
        isStopped = stop.isSet
    }
    private func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

    /// The best move, looking deeper step by step.
    public func search(_ since: [Position], rules r: Rules, limit: Limit, stop: Stop = Stop()) -> Finding {
        guard let p = since.last else { return Finding() }
        begin(since, r, limit, stop)
        var f = Finding()
        guard !p.isOver(r) else { f.score = final(p.gathered.store(p.turn), p.gathered.store(p.turn.other), 0); return f }
        var order = p.moves(r)
        f.house = order[0]
        for depth in 1...max(1, min(limit.depth, Self.deepest)) {
            var best = -Self.win * 2, house = order[0]
            for (n, h) in order.enumerated() {
                let s = p.sown(h, r)
                path.append(p.key)
                var v: Int
                if n == 0 { v = -look(s.after, depth - 1, -Self.win * 2, Self.win * 2, 1, s.taken > 0 ? path.count : 0) } else {
                    v = -look(s.after, depth - 1, -best - 1, -best, 1, s.taken > 0 ? path.count : 0)
                    if v > best, !isStopped { v = -look(s.after, depth - 1, -Self.win * 2, -best, 1, s.taken > 0 ? path.count : 0) }
                }
                path.removeLast()
                if isStopped { break }
                if v > best { best = v; house = h }
            }
            // What was found before the break is better than nothing: the first move is the best one so far
            if isStopped { if best > -Self.win * 2 { f.house = house; f.score = best }; break }
            f.house = house
            f.score = best
            f.depth = depth
            order.removeAll { $0 == house }
            order.insert(house, at: 0)
            // Everything is known, or there is nothing to choose
            if abs(best) > Self.sure, Self.win - abs(best) <= depth { break }
            if order.count == 1, depth >= 6 { break }
        }
        f.nodes = nodes
        return f
    }
    /// What each move is worth when looking exactly so far. For the lower levels and for tests. Nil when it was stopped.
    public func values(_ since: [Position], rules r: Rules, depth: Int, follows: Bool = true, stop: Stop = Stop()) -> [(house: Int, value: Int)]? {
        guard let p = since.last, !p.isOver(r) else { return [] }
        begin(since, r, Limit(), stop)
        var out: [(Int, Int)] = []
        for h in p.moves(r) {
            let s = p.sown(h, r)
            path.append(p.key)
            let v = depth <= 1 && !follows ? -still(s.after, 1) : -look(s.after, depth - 1, -Self.win * 2, Self.win * 2, 1, s.taken > 0 ? path.count : 0, follows: follows)
            path.removeLast()
            if isStopped { return nil }
            out.append((h, v))
        }
        return out
    }

    private func final(_ mine: Int, _ theirs: Int, _ ply: Int) -> Int { mine == theirs ? 0 : mine > theirs ? Self.win - ply : ply - Self.win }
    /// Without looking further.
    private func still(_ p: Position, _ ply: Int) -> Int {
        let me = p.turn.rawValue, mine = Int(p.seeds[12 + me]), theirs = Int(p.seeds[13 - me])
        if mine > 24 || theirs > 24 { return final(mine, theirs, ply) }
        var v = (mine - theirs) * 100
        let own = me * 6, other = 6 - own
        for i in 0..<6 {
            let a = Int(p.seeds[own + i]), b = Int(p.seeds[other + i])
            v += (a - b) * weights.row
            if a > 0 { v += weights.move; if a < 3 { v += weights.weak } else if a > 11 { v += weights.big } }
            if b > 0 { v -= weights.move; if b < 3 { v -= weights.weak } else if b > 11 { v -= weights.big } }
        }
        return v
    }
    /// `from`: where in `path` the positions since the last taking begin.
    private func look(_ p: Position, _ depth: Int, _ low: Int, _ high: Int, _ ply: Int, _ from: Int, follows: Bool = true) -> Int {
        nodes += 1
        if nodes >= mostNodes { isStopped = true }
        if nodes & 1_023 == 0, stop.isSet || now() > end { isStopped = true }
        if isStopped { return 0 }
        let me = p.turn.rawValue, mine = Int(p.seeds[12 + me]), theirs = Int(p.seeds[13 - me])
        if mine > 24 || theirs > 24 { return final(mine, theirs, ply) }
        let mask = p.mask(rules)
        if mask == 0 { let g = p.gathered; return final(g.store(p.turn), g.store(p.turn.other), ply) }
        let key = p.key
        // The second time here is as good as the third: nobody has to leave the circle
        if path.count - from >= Rules.mostQuiet || (path.count - from >= 4 && path[from...].contains(key)) {
            let e = p.endless(rules)
            return me == 0 ? final(e.south, e.north, ply) : final(e.north, e.south, ply)
        }
        let isEnd = depth <= 0
        var low = low, best = -Self.win * 2, bestHouse = -1
        if isEnd {
            let v = still(p, ply)
            if !follows || depth <= -8 || ply >= Self.rows - 1 { return v }
            if v >= high { return v }
            best = v
            low = max(low, v)
        }
        let slot = Int(key % UInt64(size)), e = table[slot]
        var first = -1
        if !isEnd, follows, e.key == key {
            first = Int(e.house)
            if Int(e.depth) >= depth {
                var v = Int(e.score)
                if v > Self.sure { v -= ply } else if v < -Self.sure { v += ply }
                if e.bound == 0 || (e.bound == 1 && v >= high) || (e.bound == 2 && v <= low) { return v }
            }
        }
        // All moves are played first: what they take gives the order
        let row = children + ply * 6
        var count = 0
        for h in 0..<6 where mask & 1 << UInt8(h) != 0 {
            let s = p.sown(h, rules)
            if isEnd, s.taken == 0 { continue }
            row[count] = Child(p: s.after, house: h, taken: s.taken, rank: h == first ? 1_000 : s.taken * 8 + h)
            count += 1
        }
        let began = low
        path.append(key)
        defer { path.removeLast() }
        for n in 0..<count {
            var top = n
            for k in (n + 1)..<max(count, n + 1) where row[k].rank > row[top].rank { top = k }
            if top != n { let t = row[n]; row[n] = row[top]; row[top] = t }
            let c = row[n], next = c.taken > 0 ? path.count : from
            var v: Int
            if n == 0 || isEnd { v = -look(c.p, depth - 1, -high, -low, ply + 1, next, follows: follows) } else {
                v = -look(c.p, depth - 1, -low - 1, -low, ply + 1, next, follows: follows)
                if v > low, v < high { v = -look(c.p, depth - 1, -high, -low, ply + 1, next, follows: follows) }
            }
            if isStopped { return 0 }
            if v > best { best = v; bestHouse = c.house; if v > low { low = v; if v >= high { break } } }
        }
        if !isEnd, follows {
            var v = best
            if v > Self.sure { v += ply } else if v < -Self.sure { v -= ply }
            table[slot] = Entry(key: key, score: Int16(clamping: v), depth: Int8(clamping: depth), bound: best >= high ? 1 : best <= began ? 2 : 0, house: Int8(bestHouse))
        }
        return best
    }
}
