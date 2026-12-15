import Carbon.HIToolbox
import XCTest
@testable import Pesty

final class BarNavigationTests: XCTestCase {
    @MainActor
    private func withStore(_ body: (ClipboardStore) -> Void) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        body(ClipboardStore(directory: url))
    }

    @MainActor
    func testRoundTripPreservesSelectionAndReopenResetsFocus() async {
        withStore { store in
            store.addCaptured(ClipItem(type: .text, text: "older"))
            store.addCaptured(ClipItem(type: .text, text: "newer"))
            store.prepareForBarPresentation()
            store.press(kVK_RightArrow)
            let older = store.history[1]
            XCTAssertTrue(store.isSelected(older.id))
            store.press(kVK_UpArrow)
            store.press(kVK_RightArrow)
            XCTAssertEqual(store.barInputMode, .tabs)
            XCTAssertFalse(store.isSelected(older.id))
            XCTAssertEqual(store.selectedID, older.id)
            XCTAssertTrue(store.press(kVK_Delete))
            XCTAssertTrue(store.press(kVK_ForwardDelete))
            store.press(kVK_DownArrow)
            XCTAssertTrue(store.isSelected(older.id))
            store.press(kVK_UpArrow)
            store.prepareForBarPresentation()
            XCTAssertEqual(store.barInputMode, .cards)
            XCTAssertTrue(store.isSelected(store.history[0].id))
        }
    }

    @MainActor
    func testTabsCycleAndEmptyBoardKeepsTabFocus() async {
        withStore { store in
            let a = store.addPinboard(name: "A")
            let b = store.addPinboard(name: "B")
            store.saveToPinboard(ClipItem(type: .text, text: "a1"), boardID: a.id)
            store.saveToPinboard(ClipItem(type: .text, text: "a2"), boardID: a.id)
            store.press(kVK_UpArrow)
            store.press(kVK_LeftArrow)
            XCTAssertEqual(store.source, .pinboard(b.id))
            store.press(kVK_DownArrow)
            XCTAssertEqual(store.barInputMode, .tabs)
            store.press(kVK_RightArrow)
            XCTAssertEqual(store.source, .history)
            store.press(kVK_RightArrow)
            XCTAssertEqual(store.source, .pinboard(a.id))
            XCTAssertEqual(store.barInputMode, .tabs)
            store.press(kVK_DownArrow)
            XCTAssertEqual(store.barInputMode, .cards)
            XCTAssertEqual(store.selectedItem?.text, "a2")
            store.press(kVK_RightArrow)
            XCTAssertEqual(store.selectedItem?.text, "a1")
            XCTAssertEqual(store.pinboards.count, 2)
        }
    }

    @MainActor
    func testCommandArrowsMouseAndReturn() async {
        withStore { store in
            let board = store.addPinboard(name: "Work")
            store.saveToPinboard(ClipItem(type: .text, text: "note"), boardID: board.id)
            store.press(kVK_RightArrow, command: true)
            XCTAssertEqual(store.source, .pinboard(board.id))
            XCTAssertEqual(store.barInputMode, .cards)
            store.press(kVK_UpArrow)
            store.select(store.visibleItems[0].id)
            XCTAssertEqual(store.barInputMode, .cards)
            store.press(kVK_UpArrow)
            XCTAssertTrue(store.press(kVK_Return))
            XCTAssertEqual(store.barInputMode, .cards)
            XCTAssertTrue(store.handleBarNavigation(keyCode: kVK_Return, command: false, isRepeat: true))
            XCTAssertFalse(store.press(kVK_Return))
        }
    }
}

private extension ClipboardStore {
    @discardableResult
    func press(_ code: Int, command: Bool = false) -> Bool {
        handleBarNavigation(keyCode: code, command: command, isRepeat: false)
    }
}
