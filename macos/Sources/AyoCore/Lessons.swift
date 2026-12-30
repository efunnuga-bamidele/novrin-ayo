/// Something to learn by playing it, one move at a time. South is always the one who learns.
public struct Lesson: Sendable, Identifiable {
    public enum Goal: Sendable, Equatable {
        /// Any move the rules allow.
        case any
        case play(Int)
        /// The last seed falls into this place.
        case reach(Int)
        case take(Int)
        /// No other move takes more.
        case most
        /// The other side can take nothing after it.
        case safe
        /// This place then holds so many.
        case holds(Int, Int)
        case win
    }
    public struct Step: Sendable {
        public let text: String, start: Position, rules: Rules, goal: Goal, done: String
        /// Which houses do what is asked.
        public var right: [Int] {
            let p = start, most = p.most(rules)?.seeds ?? 0
            return p.moves(rules).filter { h in
                let q = p.after(h, rules)!, taken = p.taken(h, rules)
                switch goal {
                case .any: return true
                case .play(let n): return h == n
                case .reach(let place): return p.trace(h, rules).last { if case .sow = $0 { true } else { false } } == .sow(place)
                case .take(let n): return taken >= n
                case .most: return taken > 0 && taken == most
                case .safe: return q.isOver(rules) || q.most(rules) == nil
                case .holds(let place, let n): return q[place] == n
                case .win: return q.store(.south) > 24
                }
            }
        }
        /// What came of a move that was not asked for.
        public func wrong(_ house: Int) -> String {
            let p = start, t = p.taken(house, rules)
            switch goal {
            case .take, .most: return t == 0 ? "That takes nothing. Try another house." : "That takes \(t). There is more to take."
            case .safe: return "Then North takes \(p.after(house, rules)?.most(rules)?.seeds ?? 0). Try another house."
            case .win: return t == 0 ? "That takes nothing, and the game goes on." : "That takes \(t), which is not enough."
            default: return "That is allowed, but it is not what is asked. Try another house."
            }
        }
    }
    public let id: String, title: String, about: String, steps: [Step]

    /// What is not on the board lies in the two stores.
    private static func s(_ text: String, _ south: [Int], _ north: [Int], _ goal: Goal, _ done: String, stores: (Int, Int)? = nil, _ rules: Rules = .oware) -> Step {
        let rest = 48 - (south + north).reduce(0, +), st = stores ?? (rest / 2, rest - rest / 2)
        return Step(text: text, start: Position(south + north, st.0, st.1, .south)!, rules: rules, goal: goal, done: done)
    }
    public static let all: [Lesson] = [
        Lesson(id: "sowing", title: "Sowing", about: "How seeds go round the board.", steps: [
            s("The lower row is yours. Every house holds four seeds. Choose any of your houses: its seeds are sown one by one, to the right and then along the other row.",
              [4, 4, 4, 4, 4, 4], [4, 4, 4, 4, 4, 4], .any, "That is a move. The house you chose is empty now, and four others have one seed more."),
            s("It matters where the last seed falls. Make it fall into your fifth house, counted from your left.",
              [0, 3, 1, 0, 1, 0], [4, 0, 5, 0, 6, 1], .reach(4), "Three seeds, three houses further. Counting ahead is most of this game."),
            s("Seeds go on into the other row. North counts from their own left, so their first house is the upper right one. Make your last seed fall into North’s third house.",
              [5, 0, 4, 1, 5, 3], [2, 6, 4, 0, 5, 1], .reach(8), "Right: three houses further, round the corner."),
            s("Your third house holds 12 seeds, enough to go all the way round. Play it.",
              [0, 1, 12, 0, 1, 0], [2, 1, 3, 0, 2, 1], .play(2), "The house you emptied is passed over and stays empty. The house after it got two seeds."),
        ]),
        Lesson(id: "taking", title: "Taking", about: "Two or three, and they are yours.", steps: [
            s("When your last seed makes two or three in a house of the other row, you take those seeds. Take two.",
              [2, 0, 3, 0, 0, 2], [4, 1, 5, 0, 3, 4], .take(2), "One seed was there, yours made it two."),
            s("Now take three.", [1, 0, 0, 5, 0, 1], [0, 4, 2, 6, 0, 1], .take(3), "Two were there, yours made it three."),
            s("Four or more are safe. One of your houses ends where three seeds lie: that makes four, and takes nothing. Find the house that takes.",
              [0, 3, 0, 0, 4, 2], [1, 3, 1, 5, 0, 2], .take(2), "Houses with one or two seeds are in danger. An empty house and one with three or more are not."),
        ]),
        Lesson(id: "several", title: "Taking several", about: "Going back from the last seed.", steps: [
            s("If the house before the last one also holds two or three now, it is taken too, and so on, without a gap. Take four houses with one move.",
              [2, 0, 1, 3, 0, 4], [1, 2, 1, 2, 5, 0], .take(10), "Ten seeds with one move."),
            s("The first house with another number ends it. Two of your houses take something. Find the one that takes more.",
              [0, 1, 0, 0, 3, 4], [1, 1, 6, 1, 4, 0], .take(4), "The other move also ends well, but the big house before it stops the taking."),
            s("Compare all your houses, and take the most.", [0, 5, 5, 0, 2, 3], [1, 1, 0, 5, 1, 1], .most, "Looking at every house before you move is a good habit.", stores: (20, 4)),
            s("With these rules nobody may take everything the other row holds: such a move takes nothing. Your sixth house would take all. Find a move that takes something.",
              [0, 0, 0, 3, 0, 2], [1, 1, 0, 0, 0, 0], .take(2), "North keeps one seed, so this taking counts. In the rules you can choose what happens instead."),
        ]),
        Lesson(id: "giving", title: "Giving seeds", about: "The other side must be able to play.", steps: [
            s("North’s row is empty. Then you must play a move that brings seeds there, if you have one. Look which houses can do it.",
              [1, 0, 2, 0, 3, 1], [0, 0, 0, 0, 0, 0], .any, "North can play again."),
            s("Here only one house reaches the other row.", [4, 0, 0, 3, 0, 0], [0, 0, 0, 0, 0, 0], .any, "If no house could do it, the game would end, and each side would keep the seeds in their own row."),
        ]),
        Lesson(id: "defending", title: "Defending", about: "See what the other side is going to take.", steps: [
            s("North’s sixth house holds two seeds. They would end in your second house, make three there, and take them. Move, so that North can take nothing.",
              [0, 2, 1, 5, 0, 3], [0, 4, 0, 2, 0, 2], .safe, "Seeds that are in danger can simply go away.", stores: (18, 11)),
            s("North’s fourth house reaches your third, which holds two seeds. This time there is another way: make the house in danger fuller.",
              [2, 3, 2, 0, 3, 3], [0, 0, 5, 5, 2, 1], .safe, "It holds three now. One more would make four, and four are safe.", stores: (12, 10)),
            s("North’s sixth house, with one seed, is after your first. The best defence is to take the attacker.",
              [2, 5, 1, 0, 1, 6], [2, 1, 0, 0, 6, 1], .safe, "Two seeds for you, and the danger is gone.", stores: (13, 10)),
        ]),
        Lesson(id: "large", title: "A large house", about: "Gather seeds, then go round.", steps: [
            s("A house with many seeds is safe, and it grows. With 12 or more it goes round the whole board. Your fifth house holds 11: make it 12.",
              [1, 3, 0, 1, 11, 0], [2, 4, 0, 1, 3, 0], .holds(4, 12), "While it grows, play your other houses. Do not wait too long: the other side sees it too."),
            s("Now it holds 14. Going round, it puts two seeds into some houses of the other row. Take five.",
              [1, 0, 2, 0, 14, 0], [1, 0, 0, 4, 2, 5], .take(5), "A large house fills empty houses to two and takes them in the same move."),
        ]),
        Lesson(id: "end", title: "The end of the game", about: "Twenty-five seeds win.", steps: [
            s("There are 48 seeds. Who has 25 has more than half, and has won. You have 22. Win now.",
              [1, 0, 0, 2, 0, 3], [1, 2, 2, 0, 0, 1], .win, "25 or more: it is over.", stores: (22, 14)),
            s("Close to the end a small taking is enough. You have 23. Win now.",
              [3, 0, 1, 0, 4, 1], [1, 0, 1, 5, 0, 1], .win, "Well counted. The game also ends when a side has no move: then each keeps the seeds in their own row, so seeds at home are worth something late in the game.", stores: (23, 8)),
        ]),
        Lesson(id: "relay", title: "Relay", about: "Another way to play: sowing on and on.", steps: [
            s("With the relay rules a move goes on: when the last seed falls into a house with seeds, all of them are picked up and sown on. Play your first house and watch.",
              [2, 1, 1, 0, 1, 3], [2, 0, 3, 1, 4, 2], .play(0), "It ends only when the last seed falls into an empty house.", .relay),
            s("When that empty house is your own, you take what lies opposite, in the house above it. Take five or more.",
              [1, 0, 0, 2, 0, 1], [1, 3, 0, 2, 5, 1], .take(5), "Your own last seed stays where it is. In the rules you can choose to take it too.", .relay),
            s("Follow each move to its end, and take the most.", [2, 0, 3, 1, 0, 2], [1, 2, 0, 4, 3, 1], .most, "That is hard to see. Let the pointer rest on a house to look ahead.", .relay),
        ]),
    ]
}
