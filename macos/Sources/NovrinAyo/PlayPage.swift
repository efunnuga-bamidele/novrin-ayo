import AyoCore
import NovrinUI
import SwiftUI

struct PlayPage: View {
    @Bindable var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        ZStack {
            if let g = model.game { table(g) } else if !model.isChoosing { start }
            if model.isChoosing { Color.black.opacity(0.001); NewGameCard(model: model) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var start: some View {
        IntroPage(.ayo, title: "Ayò", tagline: "The seed game of West Africa, against the computer or for two at one Mac.", features: ["Two ways to play, and every rule can be chosen", "Eight levels, hints that say why, and a look back at each game", "\(Puzzle.all.count) puzzles, one more every day, and \(Lesson.all.count) short lessons"]) {
            HStack(spacing: 26) {
                GoButton("Start") { model.choose() }.keyboardShortcut(.defaultAction)
                VStack(alignment: .leading, spacing: 8) {
                    Text("New to the game?").font(.system(size: 15, weight: .semibold))
                    Button("Learn it by playing") { model.page = .lessons }.buttonStyle(.chip)
                }
            }
            .padding(.leading, 14)
        }
    }

    private func table(_ g: Game) -> some View {
        VStack(spacing: 10) {
            bar(g)
            HStack(spacing: 14) {
                ZStack {
                    BoardHolder(board: model.board)
                    if model.isPaused, !model.isChoosing { paused }
                    if let q = model.question { QuestionCard(model: model, question: q) }
                }
                panel(g).disabled(model.isChoosing)
            }
            .accessibilityHidden(model.isChoosing)
        }
        .padding(EdgeInsets(top: 2, leading: 6, bottom: 16, trailing: 16))
        .animation(calm ? nil : .easeOut(duration: 0.2), value: model.notice)
        .animation(calm ? nil : .easeOut(duration: 0.2), value: model.isPaused)
    }

    private func bar(_ g: Game) -> some View {
        HStack(spacing: 7) {
            Text(g.rules.name + (g.isUsualStart ? "" : " · own position")).font(.system(size: 13, weight: .medium)).foregroundStyle(Tone.secondary).lineLimit(1).layoutPriority(-1)
            Spacer(minLength: 6)
            ToolButton(title: "Hint", icon: "lightbulb", help: "Show a good move, and why (⌘I)", isOn: model.isHinting) { model.askHint() }.disabled(!model.canPlay)
            ToolButton(title: "Take back", icon: "arrow.uturn.backward", help: "Back to your last move (⌘Z)") { model.takeBack() }.disabled(!model.canTakeBack)
            ToolButton(title: "Bring back", icon: "arrow.uturn.forward", help: "Play again what was taken back (⇧⌘Z)") { model.bringBack() }.disabled(!model.canBringBack)
            ToolButton(title: model.isPaused ? "Go on" : "Pause", icon: model.isPaused ? "play.fill" : "pause.fill", help: "Rest, and cover the seeds (⌘P)") { model.pause() }.disabled(g.isOver)
            ToolButton(title: "New", icon: "plus", help: "A new game (⌘N). This one is kept under Games.") { model.choose() }
        }
        .frame(height: 38)
        .padding(.leading, 6)
    }

    // MARK: Beside the board

    private func panel(_ g: Game) -> some View {
        let down: Side = model.isTurned ? .north : .south
        return VStack(spacing: 10) {
            PlayerLine(model: model, game: g, side: down.other)
            Divider().overlay(Tone.edge)
            if g.steps.isEmpty {
                Text(g[g.turn].isPerson && g.personSide != nil ? "You begin. Click one of your houses, the lower row." : "\(g.name(g.turn)) begins.").font(.system(size: 13)).foregroundStyle(Tone.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { MoveList(game: g, at: model.look ?? g.steps.count) { model.goTo($0) }.frame(maxHeight: .infinity) }
            word(g)
            if let r = g.result, !model.isMoving { over(g, r) } else { state(g); actions(g) }
            Divider().overlay(Tone.edge)
            PlayerLine(model: model, game: g, side: down)
        }
        .modifier(SidePanel())
    }
    private func state(_ g: Game) -> some View {
        HStack {
            Text(model.isMoving ? "Sowing …" : model.isThinking ? "Thinking …" : model.isHinting ? "Looking for a hint …" : model.chosen != nil ? "Click again to play" : model.canPlay ? (g.personSide == nil ? "\(g.turn.name) to move" : "Your move") : " ").foregroundStyle(Tone.tertiary)
            Spacer()
            if model.isThinking, case .level(let n) = g[g.turn], n >= 7 { Button("Move now") { model.hurry() }.buttonStyle(.chip).help("Play the best move found so far (⌘.)") }
        }
        .font(.system(size: 13)).frame(height: 32).padding(.horizontal, 8)
        .accessibilityElement(children: .contain)
    }
    private func actions(_ g: Game) -> some View {
        HStack(spacing: 8) {
            Button("Give up") { model.ask(.resign) }.buttonStyle(.chip).disabled(!model.isFree || g.steps.isEmpty)
            if g.personSide == nil { Button("Agree on a draw") { model.ask(.draw) }.buttonStyle(.chip).disabled(!model.isFree || g.steps.isEmpty) }
            Spacer(minLength: 0)
        }
    }
    private func over(_ g: Game, _ r: AyoCore.Result) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(g.personSide.map { s in r.winner == nil ? "A draw" : r.winner == s ? "You won!" : "You lost" } ?? r.winner.map { "\($0.name) won" } ?? "A draw").font(.system(size: 21, weight: .medium)).accessibilityAddTraits(.isHeader)
            Text(r.words(g.rules)).font(.system(size: 13)).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Look back") { model.look(at: g) }.buttonStyle(.chip).help("See who was better, and where the game turned")
                Button("Play again") { model.again() }.buttonStyle(.chip).help("Another game with the same players and rules")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    // MARK: Over the board

    private var paused: some View {
        VStack(spacing: 18) {
            Text("Paused").font(.system(size: 30, weight: .light))
            GoButton("Go on") { model.pause() }.keyboardShortcut(.defaultAction)
        }
        .padding(34)
        .background(Color(hex: 0x1A120A, opacity: 0.94), in: .rect(cornerRadius: 24))
    }
    @ViewBuilder private func word(_ g: Game) -> some View {
        if let n = model.look {
            HStack(spacing: 12) {
                Text(n == 0 ? "The start" : "After \(g.number(n - 1))").font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
                Button("Back to now") { model.goTo(nil) }.buttonStyle(.chip)
            }
            .padding(10).background(.black.opacity(0.3), in: .rect(cornerRadius: 10))
        } else if !model.isChoosing { NoticeBox(model: model) }
    }
}

/// Who plays, whose turn it is, and the clock. The seeds taken stand on the board.
private struct PlayerLine: View {
    let model: AppModel, game: Game, side: Side
    private var isTurn: Bool { !game.isOver && (model.isMoving ? game.turn != side : game.turn == side) }
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: game[side].isPerson ? "person.fill" : "cpu").font(.system(size: 13)).frame(width: 18).foregroundStyle(Tone.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(game.name(side)).font(.system(size: 15, weight: isTurn ? .bold : .medium)).lineLimit(1).truncationMode(.tail)
                if game.name(side) != side.name { Text(side.name).font(.system(size: 11)).foregroundStyle(Tone.tertiary) }
            }
            Spacer(minLength: 4)
            if let t = model.clocks[side] {
                Text(t).font(.system(size: 19, weight: .semibold)).monospacedDigit()
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .foregroundStyle(isTurn && model.isShort ? Color(hex: 0x2A0800) : .white)
                    .background(isTurn && model.isShort ? Tone.warning : .white.opacity(isTurn ? 0.26 : 0.08), in: .rect(cornerRadius: 8))
                    .accessibilityLabel("Clock of \(side.name) \(t)")
            } else if isTurn { Image(systemName: "arrowtriangle.left.fill").font(.system(size: 10)).accessibilityLabel("On the move") }
        }
        .frame(height: 38)
    }
}

struct QuestionCard: View {
    let model: AppModel, question: AppModel.Question
    private var words: (String, String, String, String) {
        switch question {
        case .resign: ("Give up this game?", model.game?.personSide == nil ? "\(model.game?.turn.name ?? "") loses." : "The computer wins.", "Keep playing", "Give up now")
        case .draw: ("End as a draw?", "Both players should agree.", "Keep playing", "Draw")
        case .delete(let ids): (ids.count == 1 ? "Delete this game?" : "Delete \(ids.count) games?", (ids.count == 1 ? "It goes" : "They go") + " to the Trash of your Mac. Your results stay.", "Keep", "Delete")
        }
    }
    var body: some View {
        VStack(spacing: 14) {
            Text(words.0).font(.system(size: 22, weight: .medium)).accessibilityAddTraits(.isHeader)
            Text(words.1).font(.system(size: 14)).foregroundStyle(Tone.secondary).multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button(words.2) { model.answer(false) }.buttonStyle(.chip).keyboardShortcut(.cancelAction)
                Button(words.3) { model.answer(true) }.buttonStyle(.chip)
            }
            .padding(.top, 6)
        }
        .modifier(Sheet(width: 400))
    }
}

/// Everything that is chosen before a game.
struct NewGameCard: View {
    @Bindable var model: AppModel
    private static let clocks: [ClockRule?] = [nil] + ClockRule.common

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("New game").font(.system(size: 24, weight: .light)).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            Choices(name: "Opponent", all: [(true, "Against the computer"), (false, "Two people")], value: $model.settings.isAlone)
            if model.settings.isAlone {
                levels
                row("Who begins") { Choices(name: "Who begins", all: [(Settings.Choice.first, "You"), (.second, "Computer"), (.any, "Either")], value: $model.settings.begins).frame(width: 250) }
            }
            row("Rules") {
                HStack(spacing: 8) {
                    RulePicker(model: model).frame(width: 330)
                    Button("See them") { model.isChoosing = false; model.page = .rules }.buttonStyle(.chip)
                }
            }
            row("Clock") {
                Picker("Clock", selection: $model.settings.clock) { ForEach(Self.clocks, id: \.self) { Text($0?.name ?? "No clock").tag($0) } }.labelsHidden().frame(width: 170)
            }
            if let p = model.start {
                row("From the position you chose, \(p.turn.name) begins") {
                    Button("Usual start") { model.start = nil }.buttonStyle(.chip)
                }
            }
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { model.isChoosing = false }.buttonStyle(.chip).keyboardShortcut(.cancelAction)
                Button("Start the game") { model.begin() }.buttonStyle(.chip).keyboardShortcut(.defaultAction)
                Spacer()
            }
            .padding(.top, 4)
            if let n = model.notice { Text(n.text).font(.system(size: 12)).foregroundStyle(Tone.warning).frame(maxWidth: .infinity) }
        }
        .modifier(Sheet(width: 620))
    }
    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack { Text(title).font(.system(size: 14, weight: .medium)).accessibilityHidden(true); Spacer(); control() }.frame(minHeight: 30)
    }
    private var levels: some View {
        let scores = model.scores
        return VStack(alignment: .leading, spacing: 8) {
            ForEach([0, 4], id: \.self) { first in
                HStack(spacing: 8) {
                    ForEach(Level.all[first..<(first + 4)], id: \.number) { l in
                        let isOn = model.settings.level == l.number, won = scores[l.number]?.won ?? 0
                        Button { model.settings.level = l.number } label: {
                            VStack(spacing: 2) {
                                HStack(spacing: 5) {
                                    Text("\(l.number)").font(.system(size: 17, weight: .semibold))
                                    if won > 0 { Image(systemName: "checkmark.seal.fill").font(.system(size: 11)).foregroundStyle(Tone.warning).accessibilityHidden(true) }
                                }
                                Text(l.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(.white.opacity(isOn ? 0.24 : 0.07), in: .rect(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(isOn ? 0.8 : 0.14), lineWidth: isOn ? 2 : 1))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Level \(l.number), \(l.name)" + (won > 0 ? ", won \(won == 1 ? "once" : "\(won) times")" : ""))
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
            let l = Level[model.settings.level], s = scores[l.number]
            Text(l.about + (s.map { " Your results: \($0.won) won, \($0.drawn) drawn, \($0.lost) lost." } ?? "")).font(.system(size: 12)).foregroundStyle(Tone.secondary)
        }
    }
}

/// Which set of rules the next game has.
struct RulePicker: View {
    @Bindable var model: AppModel
    private enum Which: Hashable { case once, relay, own }
    var body: some View {
        let own = model.settings.own, now: Which = model.settings.rules == .oware ? .once : model.settings.rules == .relay ? .relay : .own
        Choices(name: "Rules", all: [(Which.once, "Twos and Threes"), (.relay, "Relay")] + (own != nil || now == .own ? [(.own, "My rules")] : []), value: Binding { now } set: { w in
            switch w {
            case .once: model.settings.rules = .oware
            case .relay: model.settings.rules = .relay
            case .own: if let own { model.settings.rules = own }
            }
        })
    }
}
