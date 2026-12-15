import SwiftUI

struct PinboardTabs: View {
    @Bindable private var store = ClipboardStore.shared

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                tabs
            }
            .onChange(of: store.source) { _, source in
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(source) }
            }
            .onChange(of: store.barInputMode) { _, mode in
                if mode == .tabs { proxy.scrollTo(store.source) }
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 8) {
            pill(title: "Clipboard", dot: nil, icon: "clock", source: .history)

            ForEach(store.pinboards) { board in
                pill(title: board.name, dot: board.color, source: .pinboard(board.id))
                    // Rename lived only in the context menu, which nobody found (#100).
                    .simultaneousGesture(TapGesture(count: 2).onEnded { rename(board) })
                    .help("Double-click or right-click to rename")
                    .contextMenu {
                        Button("Rename…") { rename(board) }
                        Button("Delete Pinboard", role: .destructive) {
                            store.deletePinboard(board.id)
                        }
                    }
            }
            Button(action: addPinboard) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.chromeTextSecondary)
                    .frame(width: 26, height: 26)
                    .background(Theme.fieldBG, in: Circle())
            }
            .buttonStyle(.plain)
            .help("New Pinboard")
        }
    }

    private func pill(title: String, dot: Color?, icon: String? = nil,
                      source: BarSource) -> some View {
        let selected = store.source == source
        let focused = selected && store.barInputMode == .tabs
        return Button {
            store.source = source
            store.selectFirst()
        } label: {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                }
                if let dot {
                    Circle().fill(dot).frame(width: 7, height: 7)
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Theme.chromeTextPrimary : Theme.chromeTextSecondary)
            .padding(.horizontal, 12)
            .frame(height: 29)
            .background(focused ? Theme.selection : (selected ? Theme.pillSelected : Theme.pillBG),
                        in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(focused ? "Keyboard focus" : "")
        .id(source)
        .animation(.easeOut(duration: 0.15), value: selected)
    }

    private func addPinboard() {
        let board = store.addPinboard(name: "New Pinboard")
        store.source = .pinboard(board.id)
    }

    private func rename(_ board: Pinboard) {
        if let name = TextPrompt.run(title: "Rename Pinboard",
                                     message: "Enter a new name",
                                     defaultValue: board.name) {
            store.renamePinboard(board.id, to: name)
        }
    }
}

@MainActor
enum TextPrompt {
    static func run(title: String, message: String, defaultValue: String = "") -> String? {
        AppController.shared.suppressAutoHide = true
        defer { AppController.shared.suppressAutoHide = false }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultValue
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return nil }
        let v = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : v
    }
}
