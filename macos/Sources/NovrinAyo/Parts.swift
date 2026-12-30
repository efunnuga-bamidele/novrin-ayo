import AyoCore
import NovrinUI
import SwiftUI

/// Something about saved files that the user must know.
struct TroubleBar: View {
    let text: String, close: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tone.warning).accessibilityHidden(true)
            Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Button("OK", action: close).buttonStyle(.chip)
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(Color(hex: 0x24140A, opacity: 0.96), in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Tone.edge))
        .frame(maxWidth: 640)
        .padding(20)
    }
}

/// A board inside SwiftUI. The model keeps the view, so seeds stay when pages change.
struct BoardHolder: NSViewRepresentable {
    let board: BoardView
    func makeNSView(context: Context) -> NSView {
        let box = NSView()
        board.removeFromSuperview()
        board.frame = box.bounds
        board.autoresizingMask = [.width, .height]
        box.addSubview(board)
        DispatchQueue.main.async { [weak board] in if let board { board.window?.makeFirstResponder(board) } }
        return box
    }
    func updateNSView(_ box: NSView, context: Context) {}
}

/// Scrolls up and down. Its content gets a width that does not depend on whether there is a scroll bar: otherwise the bar makes the content
/// narrower and so less high, needs to go, comes back, and the window never comes to rest.
struct SteadyScroll<Content: View>: View {
    @ViewBuilder let content: (Double) -> Content
    var body: some View {
        GeometryReader { g in
            let width = max(100, g.size.width - 56)
            ScrollView { content(width).frame(width: width).padding(.bottom, 24).padding(.leading, 28).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}

/// A button in the row above the board: a picture and a word.
struct ToolButton: View {
    let title: String, icon: String, help: String
    var isOn = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var isOver = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).frame(width: 17)
                Text(title).font(.system(size: 13, weight: .semibold)).fixedSize()
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(.white.opacity(isOn ? 0.34 : isOver ? 0.24 : 0.13), in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(isOn ? 0.5 : 0.16)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.55)
        .onHover { isOver = $0 && isEnabled }
        .help(help)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct Pill: ViewModifier {
    func body(content: Content) -> some View {
        content.foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 11)
            .background(Color(hex: 0x24140A, opacity: 0.93), in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.22)))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            .padding(16)
    }
}
struct Sheet: ViewModifier {
    var width = 440.0
    func body(content: Content) -> some View {
        content.foregroundStyle(.white).padding(26).frame(maxWidth: width)
            .background(Color(hex: 0x24140A, opacity: 0.96), in: .rect(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.22)))
            .shadow(color: .black.opacity(0.45), radius: 30, y: 12)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
    }
}
/// The glass beside a board.
struct SidePanel: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, alignment: .leading).padding(14).frame(width: 288).frame(maxHeight: .infinity, alignment: .top)
            .background(.white.opacity(0.09), in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Tone.edge))
    }
}

/// The word over a board.
struct NoticePill: View {
    let model: AppModel
    var body: some View {
        if let n = model.notice {
            HStack(spacing: 12) {
                Text(n.text).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                if n.isLasting { Button("OK") { model.closeNotice() }.buttonStyle(.chip) }
            }
            .modifier(Pill())
            // A house under a passing word can still be clicked
            .allowsHitTesting(n.isLasting)
            .transition(.opacity)
        }
    }
}

/// The same word in the panel beside a board, where it hides no house.
struct NoticeBox: View {
    let model: AppModel
    var body: some View {
        if let n = model.notice {
            HStack(spacing: 10) {
                Text(n.text).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if n.isLasting { Button("OK") { model.closeNotice() }.buttonStyle(.chip) }
            }
            .padding(10).background(.black.opacity(0.3), in: .rect(cornerRadius: 10))
            .transition(.opacity)
        }
    }
}

/// Two or three words side by side, one of them chosen.
struct Choices<T: Hashable>: View {
    let name: String, all: [(T, String)]
    @Binding var value: T
    var body: some View {
        Picker(name, selection: $value) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented).labelsHidden().accessibilityLabel(name)
    }
}

/// The moves of a game: which house, and what it took. Every row has the same height, so any length scrolls quickly.
struct MoveList: View {
    let game: Game
    /// After so many moves.
    let at: Int
    var slips: [Int: String] = [:]
    let choose: (Int) -> Void
    private var offset: Int { game.start.turn == .north ? 1 : 0 }
    private var rows: Int { (game.steps.count + offset + 1) / 2 }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) { Color.clear.frame(width: 36, height: 1); Text("South").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 7); Text("North").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 7) }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Tone.tertiary).padding(.trailing, 12).accessibilityHidden(true)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<rows, id: \.self) { r in
                            HStack(spacing: 4) {
                                Text("\(r + 1).").font(.system(size: 12)).foregroundStyle(Tone.tertiary).monospacedDigit().frame(width: 36, alignment: .trailing).accessibilityHidden(true)
                                cell(r * 2 - offset)
                                cell(r * 2 + 1 - offset)
                            }
                            .frame(height: 26)
                            .id(r)
                        }
                    }
                    .padding(.trailing, 12)
                }
                .onChange(of: at, initial: true) { reader.scrollTo(max(0, (at + offset - 1) / 2)) }
                .onChange(of: game.steps.count) { reader.scrollTo(max(0, (at + offset - 1) / 2)) }
            }
        }
        .accessibilityLabel("Moves")
    }
    @ViewBuilder private func cell(_ n: Int) -> some View {
        if game.steps.indices.contains(n) {
            let taken = game.taken(n), slip = slips[n]
            Button { choose(n + 1) } label: {
                HStack(spacing: 6) {
                    Text("\(game.steps[n].house + 1)").font(.system(size: 13, weight: slip == nil ? .medium : .bold))
                    if taken > 0 { Text("+\(taken)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: 0xFFD98A)) }
                    if slip != nil { Text("?").font(.system(size: 13, weight: .bold)) }
                }
                .foregroundStyle(slip == nil ? .white : Tone.warning)
                .padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 23, alignment: .leading)
                .background(.white.opacity(at == n + 1 ? 0.24 : 0), in: .rect(cornerRadius: 6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Move \(game.roundOf(n)). \(game.words(n))" + (slip.map { ", " + $0 } ?? ""))
            .accessibilityAddTraits(at == n + 1 ? .isSelected : [])
        } else { Color.clear.frame(maxWidth: .infinity).accessibilityHidden(true) }
    }
}
