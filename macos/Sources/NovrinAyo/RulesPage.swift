import AyoCore
import NovrinUI
import SwiftUI

/// The rules in words, and every choice there is.
struct RulesPage: View {
    @Bindable var model: AppModel
    private var r: Rules { model.settings.rules }

    var body: some View {
        VStack(spacing: 16) {
            PageHead("Rules", note: "The game is played in many places and in more than one way. Choose the way you know. Your choice counts for the next game.")
            RulePicker(model: model).frame(width: 420)
            SteadyScroll { width in
                VStack(spacing: 16) {
                    Card("In every game here") {
                        text("There are two rows of six houses, with four seeds in each: 48 seeds. The lower row is South’s, the upper row North’s, and each side has a store for the seeds it takes.")
                        text("A move takes all seeds of one of your own houses and sows them one by one: along your row to the right, then along the other row, and round again. The house you emptied is passed over.")
                        text("Who has 25 seeds has more than half and wins at once. 24 each is a draw. When the side to move has no move, the game ends, and each side keeps the seeds in its own row.")
                    }
                    Card(r.isRelay ? "Relay" : "Twos and Threes") {
                        if r.isRelay {
                            text("When the last seed falls into a house with seeds, in either row, all of them are picked up and sown on. This goes on until the last seed falls into an empty house.")
                            text("If that empty house is in your own row, you take the seeds in the house opposite.")
                            text("A few moves would never end. After \(Rules.mostRounds) rounds the sowing stops and takes nothing. That is a rule of this app.")
                            text("This way follows one short published description of Ayò Ọlọ́pọ́n. If you grew up with the game and play it differently, use the choices below.")
                        } else {
                            text("Each move sows once. When the last seed makes two or three in a house of the other row, you take those seeds.")
                            text("These are the well-known rules of Oware, also called Abapa. Some descriptions of Ayò from Nigeria take in the same way.")
                        }
                    }
                    Card("Your choices") {
                        if r.isRelay {
                            choice("Your last seed", "What happens to your own last seed when you take the house opposite.", [(Rules.Take.opposite, "Stays"), (.both, "Is taken too")], \.take)
                        } else {
                            choice("How much is taken", "Houses directly before the last one that also hold two or three now.", [(Rules.Take.row, "They are taken too"), (.last, "Only the last house")], \.take)
                        }
                        choice("The other row is empty", "Before your move there are no seeds in the other row.", [(Rules.Empty.feed, "You must give seeds"), (.free, "Play what you like")], \.empty)
                        choice("A move would take everything", "All seeds the other row holds. When only such moves are left, “not allowed” lets you play one, and it takes nothing.", [(Rules.All.nothing, "It takes nothing"), (.banned, "Not allowed"), (.takes, "It takes all")], \.all)
                        choice("A game without an end", "The same position comes for the third time, or \(Rules.mostQuiet) moves in a row take nothing. These numbers are the app’s own.", [(Rules.Endless.own, "Each keeps their row"), (.shared, "Share the seeds")], \.endless)
                    }
                    Card("The words") {
                        text("Ayò is the Yoruba name of the game, and Ayò Ọlọ́pọ́n a longer one. The board is ọpọ́n ayò, the seeds are ọmọ ayò. Oware is a name used in Ghana.")
                    }
                }
                .frame(width: min(820, width))
            }
        }
        .padding(.top, 6)
    }
    private func text(_ t: String) -> some View { Text(t).font(.system(size: 13.5)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
    private func choice<T: Hashable>(_ name: String, _ note: String, _ all: [(T, String)], _ path: WritableKeyPath<Rules, T>) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(name).font(.system(size: 14, weight: .semibold))
            Text(note).font(.system(size: 12)).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true)
            Choices(name: name, all: all, value: Binding { r[keyPath: path] } set: { new in
                var next = r
                next[keyPath: path] = new
                model.settings.rules = next
                // Another set can be chosen meanwhile without losing this one
                if next != .oware, next != .relay { model.settings.own = next }
            })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
}
