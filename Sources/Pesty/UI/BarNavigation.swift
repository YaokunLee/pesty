import Carbon.HIToolbox

extension ClipboardStore {
    /// Called only after the native search editor has had first refusal.
    func handleBarNavigation(keyCode: Int, command: Bool, isRepeat: Bool) -> Bool {
        let onTabs = barInputMode == .tabs
        switch keyCode {
        case kVK_UpArrow:
            barInputMode = .tabs
        case kVK_DownArrow:
            if onTabs { enterCards() }
        case kVK_LeftArrow, kVK_RightArrow:
            let delta = keyCode == kVK_LeftArrow ? -1 : 1
            if onTabs || command {
                moveBarSection(by: delta)
            } else {
                moveSelection(by: delta)
            }
        case kVK_Return, kVK_ANSI_KeypadEnter:
            // Holding Return to enter the row must not immediately paste a clip.
            guard onTabs || isRepeat else { return false }
            if onTabs { enterCards() }
        case kVK_Delete, kVK_ForwardDelete:
            // The remembered card is not the keyboard target on the tab row.
            return onTabs
        case kVK_ANSI_C:
            return onTabs && command
        default:
            return false
        }
        return true
    }

    private func enterCards() {
        if selectedItem == nil { selectFirst() }
        if selectedID != nil { barInputMode = .cards }
    }

    private func moveBarSection(by delta: Int) {
        // The plus button is an action, not a source.
        guard !pinboards.isEmpty else { return }
        let sources: [BarSource] = [.history] + pinboards.map { .pinboard($0.id) }
        let index = sources.firstIndex(of: source) ?? 0
        source = sources[(index + delta + sources.count) % sources.count]
        selectFirst()
    }
}
