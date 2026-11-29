import SwiftUI

private struct Hover: ViewModifier {
    let shape: AnyShape
    var resting: Color = .clear
    var hover = Color.primary.opacity(0.14)
    var suppressed = false
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(hovering && !suppressed ? hover : resting, in: shape)
            .onHover { hovering = $0 }
    }
}

struct FindBar: View {
    let model: EditorModel
    let background: Color
    @FocusState private var focus: Field?

    private enum Field { case find, replace }

    private var find: FindState { model.find }

    private var countText: String {
        if find.search.isEmpty { return "" }
        return find.count == 0 ? "No results" : "\(find.position) of \(find.count)"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            Button { model.toggleReplaceRow() } label: {
                Image(systemName: find.showReplace ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    .frame(width: 16, height: 26)
                    .modifier(Hover(shape: AnyShape(Capsule()), hover: Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain).help("Toggle Replace")
            VStack(alignment: .leading, spacing: 4) {
                findRow
                if find.showReplace { replaceRow }
            }
        }
        .padding(.vertical, 6).padding(.leading, 4).padding(.trailing, 8)
        .background {
            RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(background)
            RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(Color.primary.opacity(0.07))
        }
        .overlay(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        .onAppear { focus = .find }
        .onChange(of: model.findFocusTick) { _, _ in focus = model.findFocusReplace ? .replace : .find }
    }

    private var findRow: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                TextField("Find", text: Binding(get: { find.search }, set: { model.setSearch($0) }))
                    .textFieldStyle(.plain).font(.system(size: 12.5)).focused($focus, equals: .find)
                    .onKeyPress(keys: [.return], phases: .down) { press in
                        if press.modifiers.contains(.shift) { model.findPrevious() } else { model.findNext() }
                        return .handled
                    }
                    .onKeyPress(.escape) { model.closeFind(); return .handled }
                toggle("Aa", on: find.matchCase, help: "Match Case (⌥⌘C)", key: "c") { model.toggleCase() }
                toggle("ab", on: find.word, help: "Match Whole Word (⌥⌘W)", key: "w", underline: true) { model.toggleWord() }
                toggle(".*", on: find.regex, help: "Use Regular Expression (⌥⌘R)", key: "r", mono: true) { model.toggleRegex() }
            }
            .padding(.leading, 10).padding(.trailing, 3).frame(width: 214, height: 26)
            .background(Color.primary.opacity(0.07), in: Capsule())
            Text(countText).font(.system(size: 11.5)).monospacedDigit()
                .foregroundStyle(find.count == 0 && !find.search.isEmpty ? Color.orange : .secondary)
                .frame(width: 60, alignment: .leading)
            iconButton("arrow.up", "Previous Match (⇧↩)") { model.findPrevious() }
            iconButton("arrow.down", "Next Match (↩)") { model.findNext() }
            toggleIcon("text.alignleft", on: find.inSelection, help: "Find in Selection (⌥⌘L)", key: "l") { model.toggleInSelection() }
            iconButton("checklist", "Select All Matches (⌥↩)") { model.selectAllMatches() }
            iconButton("xmark", "Close (Esc)") { model.closeFind() }
        }
    }

    private var replaceRow: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                TextField("Replace", text: Binding(get: { find.replace }, set: { model.setReplace($0) }))
                    .textFieldStyle(.plain).font(.system(size: 12.5)).focused($focus, equals: .replace)
                    .onKeyPress(.return) { model.replaceOne(); return .handled }
                    .onKeyPress(.escape) { model.closeFind(); return .handled }
                toggle("AB", on: find.preserve, help: "Preserve Case (⌥⌘P)", key: "p") { model.togglePreserve() }
            }
            .padding(.leading, 10).padding(.trailing, 3).frame(width: 214, height: 26)
            .background(Color.primary.opacity(0.07), in: Capsule())
            iconButton("arrow.turn.down.right", "Replace (↩)") { model.replaceOne() }
            iconButton("arrow.2.squarepath", "Replace All (⌘↩)") { model.replaceAll() }
                .keyboardShortcut(.return, modifiers: .command)
        }
    }

    private func toggle(_ label: String, on: Bool, help: String, key: Character, underline: Bool = false, mono: Bool = false,
                        _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).underline(underline)
                .font(.system(size: 11, weight: .medium, design: mono ? .monospaced : .default))
                .foregroundStyle(on ? Theme.brand : .secondary)
                .frame(width: 22, height: 20)
                .background(on ? Theme.brand.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .modifier(Hover(shape: AnyShape(RoundedRectangle(cornerRadius: 8, style: .continuous)), hover: Color.primary.opacity(0.08), suppressed: on))
        }
        .buttonStyle(.plain).help(help)
        .keyboardShortcut(KeyEquivalent(key), modifiers: [.command, .option])
    }

    private func toggleIcon(_ icon: String, on: Bool, help: String, key: Character, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(on ? Theme.brand : .primary)
                .frame(width: 24, height: 24)
                .modifier(Hover(shape: AnyShape(Circle()), resting: on ? Theme.brand.opacity(0.16) : Color.primary.opacity(0.07), suppressed: on))
        }
        .buttonStyle(.plain).help(help)
        .keyboardShortcut(KeyEquivalent(key), modifiers: [.command, .option])
    }

    private func iconButton(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                .frame(width: 24, height: 24)
                .modifier(Hover(shape: AnyShape(Circle()), resting: Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain).help(help)
    }

    private func pill(_ title: String, help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12).frame(height: 28)
                .modifier(Hover(shape: AnyShape(Capsule()), resting: Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain).help(help)
    }
}
