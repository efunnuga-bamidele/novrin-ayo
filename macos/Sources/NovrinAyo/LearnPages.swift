import AyoCore
import NovrinUI
import SwiftUI

struct PuzzlesPage: View {
    let model: AppModel
    private var puzzles: PuzzleModel { model.puzzles }
    var body: some View { if let p = puzzles.now { board(p) } else { list } }

    private var list: some View {
        let done = model.record.solved, all = Puzzle.all, solved = all.count { done.contains($0.id) }
        return VStack(spacing: 16) {
            PageHead("Puzzles", note: "\(solved) of \(all.count) solved. You play the lower row. One first move is right.")
            SteadyScroll { width in
                VStack(spacing: 16) {
                    days(width)
                    ForEach(1...5, id: \.self) { d in
                        let part = all.filter { $0.difficulty == d }, columns = max(4, Int(width - 36) / 58)
                        if !part.isEmpty {
                            Card(["Easy", "Look closely", "Think ahead", "Hard", "Very hard"][d - 1] + " · \(part.count { done.contains($0.id) }) of \(part.count)") {
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(Array(stride(from: 0, to: part.count, by: columns)), id: \.self) { first in
                                        HStack(spacing: 8) { ForEach(part[first..<min(part.count, first + columns)]) { number($0) } }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.top, 6)
    }
    /// Today and the days before.
    private func days(_ width: Double) -> some View {
        let today = model.today(), count = min(14, max(5, Int(width - 240) / 52))
        return Card("Puzzle of the day") {
            HStack(spacing: 14) {
                Button(model.record.days.contains(today.text) ? "Today, solved" : "Play today’s puzzle") { puzzles.open(today) }.buttonStyle(.chip).keyboardShortcut(.defaultAction)
                Spacer(minLength: 0)
                ForEach((1..<count).reversed(), id: \.self) { n in
                    let d = today.adding(-n), isDone = model.record.days.contains(d.text)
                    Button { puzzles.open(d) } label: { tile("\(d.day)", isDone: isDone, isClean: isDone) }
                        .buttonStyle(.plain).help(d.name).accessibilityLabel("Puzzle of \(d.name)" + (isDone ? ", solved" : ""))
                }
            }
        }
    }
    private func tile(_ s: String, isDone: Bool, isClean: Bool) -> some View {
        Text(s).font(.system(size: 14, weight: .semibold)).monospacedDigit()
            .frame(width: 44, height: 36)
            .background(.white.opacity(isDone ? 0.28 : 0.08), in: .rect(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Tone.edge))
            .overlay(alignment: .topTrailing) { if isDone { Image(systemName: isClean ? "checkmark.circle.fill" : "checkmark.circle").font(.system(size: 11)).foregroundStyle(Tone.warning).padding(3) } }
            .contentShape(Rectangle())
    }
    private func number(_ p: Puzzle) -> some View {
        let isDone = model.record.solved.contains(p.id), isClean = model.record.clean.contains(p.id), words = "\(p.goal.title)\(p.rules.isRelay ? ", relay" : "")" + (isClean ? ", solved without help" : isDone ? ", solved" : "")
        return Button { puzzles.open(p) } label: { tile("\(p.id)", isDone: isDone, isClean: isClean) }
            .buttonStyle(.plain).help(words).accessibilityLabel("Puzzle \(p.id), \(words)")
    }

    private func board(_ p: Puzzle) -> some View {
        HStack(spacing: 14) {
            BoardHolder(board: puzzles.board)
            VStack(alignment: .leading, spacing: 14) {
                Button("All puzzles") { puzzles.close() }.buttonStyle(.chip)
                VStack(alignment: .leading, spacing: 4) {
                    Text(puzzles.day.map { "Puzzle of \($0.name)" } ?? "Puzzle \(p.id)").font(.system(size: 13)).foregroundStyle(Tone.secondary)
                    Text(p.goal.title).font(.system(size: 26, weight: .light)).accessibilityAddTraits(.isHeader)
                    Text("Rules: \(p.rules.name)").font(.system(size: 12)).foregroundStyle(Tone.secondary)
                    HStack(spacing: 3) { ForEach(0..<5, id: \.self) { Image(systemName: $0 < p.difficulty ? "circle.fill" : "circle").font(.system(size: 7)) } }.foregroundStyle(Tone.secondary).padding(.top, 4)
                        .accessibilityElement(children: .ignore).accessibilityLabel("Difficulty \(p.difficulty) of 5")
                }
                Text(p.goal.words).font(.system(size: 15)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                if p.goal.length > 1, !puzzles.isSolved { Text(puzzles.left == 1 ? "1 move left" : "\(puzzles.left) moves left").font(.system(size: 13, weight: .semibold)).foregroundStyle(Tone.secondary) }
                if let w = puzzles.word { WordBox(text: w, isDone: puzzles.isSolved, isRight: puzzles.isRight) }
                Spacer(minLength: 0)
                NoticeBox(model: model)
                if puzzles.isSolved, let n = puzzles.nextOne { GoButton("Next") { puzzles.open(n) }.keyboardShortcut(.defaultAction).frame(maxWidth: .infinity) }
                HStack(spacing: 8) {
                    if !puzzles.isSolved { Button("Hint") { puzzles.askHelp() }.buttonStyle(.chip).disabled(puzzles.isHelped) }
                    Button("Again") { puzzles.again() }.buttonStyle(.chip).disabled(puzzles.isUntouched)
                    if !puzzles.isSolved, let n = puzzles.nextOne { Button("Skip") { puzzles.open(n) }.buttonStyle(.chip) }
                }
            }
            .modifier(SidePanel())
        }
        .padding(EdgeInsets(top: 8, leading: 6, bottom: 16, trailing: 16))
    }
}

/// What came of a move in a puzzle or a lesson.
private struct WordBox: View {
    let text: String, isDone: Bool, isRight: Bool
    var body: some View {
        Label(text, systemImage: isDone ? "checkmark.circle.fill" : isRight ? "arrow.right.circle" : "arrow.uturn.backward.circle").font(.system(size: 14, weight: .medium)).foregroundStyle(isDone ? Color(hex: 0xB6FF9A) : .white)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(11).background(.black.opacity(0.25), in: .rect(cornerRadius: 11))
    }
}

struct LessonsPage: View {
    let model: AppModel
    private var lessons: LessonModel { model.lessons }
    var body: some View { if let l = lessons.now { board(l) } else { list } }

    private var list: some View {
        VStack(spacing: 18) {
            PageHead("Lessons", note: "The game from the beginning, one small step at a time. You play every step.")
            SteadyScroll { width in
                let columns = min(4, max(2, Int((width + 14) / 220))), all = Lesson.all
                VStack(spacing: 14) {
                    ForEach(Array(stride(from: 0, to: all.count, by: columns)), id: \.self) { first in
                        HStack(spacing: 14) {
                            ForEach(first..<(first + columns), id: \.self) { n in
                                if n < all.count { card(all[n]) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1).accessibilityHidden(true) }
                            }
                        }
                    }
                }
            }
        }
        .padding(.top, 6)
    }
    private func card(_ l: Lesson) -> some View {
        let isDone = model.record.lessons.contains(l.id)
        return Button { lessons.open(l) } label: {
            VStack(spacing: 8) {
                Image(decorative: BoardArt.picture(l.steps[min(1, l.steps.count - 1)].start, model.settings, isLight: model.isLight, width: 190, height: 146), scale: 2)
                Text(l.title).font(.system(size: 16, weight: .semibold))
                Text(l.about).font(.system(size: 12)).foregroundStyle(Tone.secondary).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
            }
            .padding(14).frame(maxWidth: .infinity)
            .background(.white.opacity(isDone ? 0.2 : 0.1), in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Tone.edge))
            .overlay(alignment: .topTrailing) { if isDone { Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(Tone.warning).padding(12) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(l.title), \(l.about)" + (isDone ? " Done." : ""))
    }

    private func board(_ l: Lesson) -> some View {
        HStack(spacing: 14) {
            BoardHolder(board: lessons.board)
            VStack(alignment: .leading, spacing: 14) {
                Button("All lessons") { lessons.close() }.buttonStyle(.chip)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Step \(lessons.step + 1) of \(l.steps.count)").font(.system(size: 13)).foregroundStyle(Tone.secondary)
                    Text(l.title).font(.system(size: 26, weight: .light)).accessibilityAddTraits(.isHeader)
                }
                Text(lessons.one?.text ?? "").font(.system(size: 15)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                if let w = lessons.word { WordBox(text: w, isDone: lessons.isDone, isRight: lessons.isHelped) }
                Spacer(minLength: 0)
                NoticeBox(model: model)
                if lessons.isDone {
                    Group {
                        if !lessons.isLast { GoButton("Next") { lessons.go(to: lessons.step + 1) } }
                        else if let n = lessons.nextLesson { GoButton("Next lesson") { lessons.open(n) } }
                        else { GoButton("Play a game") { model.choose() } }
                    }
                    .keyboardShortcut(.defaultAction).frame(maxWidth: .infinity)
                }
                HStack(spacing: 8) {
                    Button("Back") { lessons.go(to: lessons.step - 1) }.buttonStyle(.chip).disabled(lessons.step == 0)
                    if lessons.isDone { Button("Again") { lessons.again() }.buttonStyle(.chip) } else { Button("Hint") { lessons.askHelp() }.buttonStyle(.chip).disabled(lessons.isHelped) }
                    if !lessons.isDone, !lessons.isLast { Button("Skip") { lessons.go(to: lessons.step + 1) }.buttonStyle(.chip) }
                }
            }
            .modifier(SidePanel())
        }
        .padding(EdgeInsets(top: 8, leading: 6, bottom: 16, trailing: 16))
    }
}

struct SettingsPage: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            PageHead("Settings")
            SteadyScroll { width in
                VStack(spacing: 16) {
                    Card("Board") {
                        HStack(spacing: 12) {
                            ForEach(Settings.Wood.allCases, id: \.self) { w in
                                choice(w.rawValue.capitalized, isOn: model.settings.wood == w) { picture { $0.wood = w } } action: { model.settings.wood = w }
                            }
                        }
                        SettingRow("Light") { Choices(name: "Light", all: [(Settings.Light.system, "As the Mac"), (.light, "Light"), (.dark, "Dark")], value: $model.settings.light).frame(width: 260) }
                    }
                    Card("Seeds") {
                        HStack(spacing: 12) {
                            ForEach(Settings.Seed.allCases, id: \.self) { s in
                                choice(s.rawValue.capitalized, isOn: model.settings.seed == s) {
                                    HStack(spacing: 2) { ForEach(0..<5, id: \.self) { Image(decorative: BoardArt.seed(s, kind: $0, pixels: 64), scale: 2) } }.frame(height: 40)
                                } action: { model.settings.seed = s }
                            }
                        }
                    }
                    HStack(alignment: .top, spacing: 16) {
                        Card("Moving") {
                            SettingRow("Speed", note: ["", "Very slow, to follow each seed", "Slow", "Usual", "Quick", "Very quick", "At once"][model.settings.speed]) {
                                Slider(value: Binding { Double(model.settings.speed) } set: { model.settings.speed = Int($0.rounded()) }, in: 1...6, step: 1).frame(width: 150).accessibilityLabel("Speed of the seeds")
                            }
                            SettingRow("Show numbers", note: "How many seeds lie in each house and in the hand.") { toggle($model.settings.showsCount, "Show numbers") }
                            SettingRow("Look ahead", note: "The pointer on a house shows what its move would do.") { toggle($model.settings.looksAhead, "Look ahead") }
                            SettingRow("Ask before each move", note: "The first click looks, the second plays.") { toggle($model.settings.asks, "Ask before each move") }
                        }
                        Card("Sound") {
                            SettingRow("Sounds") { toggle($model.settings.hasSound, "Sounds") }
                            SettingRow("Volume") {
                                Slider(value: $model.settings.volume, in: 0...1) { if !$0 { model.sound(.seed) } }.frame(width: 150).disabled(!model.settings.hasSound).accessibilityLabel("Volume")
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: min(820, width))
            }
        }
        .padding(.top, 6)
    }
    private func picture(_ change: (inout Settings) -> Void) -> some View {
        var s = model.settings
        change(&s)
        return Image(decorative: BoardArt.picture(Position([4, 0, 5, 1, 7, 2, 3, 0, 6, 1, 4, 2], 8, 5, .south)!, s, isLight: model.isLight, width: 220, height: 168), scale: 2).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 220)
    }
    private func toggle(_ b: Binding<Bool>, _ name: String) -> some View { Toggle(name, isOn: b).toggleStyle(.switch).labelsHidden() }
    private func choice(_ name: String, isOn: Bool, @ViewBuilder picture: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                picture()
                HStack(spacing: 6) {
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 13)).accessibilityHidden(true)
                    Text(name).font(.system(size: 13, weight: .medium))
                }
            }
            .padding(10).frame(maxWidth: .infinity)
            .background(.white.opacity(isOn ? 0.18 : 0.06), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(isOn ? 0.75 : 0.14), lineWidth: isOn ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityLabel(name)
    }
}
