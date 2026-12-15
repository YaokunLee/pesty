import XCTest
@testable import Pesty

final class NewPinboardClipTests: XCTestCase {
    @MainActor
    func testCreateSelectSearchAndPersist() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(directory: directory)
        let board = store.addPinboard(name: "Templates")
        let other = store.addPinboard(name: "Other")
        store.source = .pinboard(board.id)
        store.searchText = "no matches"
        store.barInputMode = .search
        let text = "  快粼光电\n第二行  "
        store.addTextClip(text, richTextData: nil, to: board.id)
        XCTAssertEqual(store.source, .pinboard(board.id))
        XCTAssertEqual(store.barInputMode, .cards)
        XCTAssertEqual(store.searchText, "")
        let saved = try XCTUnwrap(store.selectedItem)
        XCTAssertEqual(saved.text, text)
        XCTAssertTrue(store.history.isEmpty)
        XCTAssertTrue(store.pinboards.first { $0.id == other.id }!.items.isEmpty)
        store.addTextClip(text, richTextData: nil, to: board.id)
        XCTAssertEqual(store.visibleItems.count, 1)
        XCTAssertEqual(store.selectedID, saved.id)
        store.saveNow()
        let reopened = ClipboardStore(directory: directory)
        reopened.source = .pinboard(board.id)
        XCTAssertEqual(reopened.visibleItems, [saved])
        reopened.searchText = "klgd"
        for _ in 0..<100 {
            if !reopened.visibleItems.isEmpty { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(reopened.visibleItems, [saved])
    }

    @MainActor
    func testEmptyMissingBoardLinkAndRichText() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(directory: directory)
        let board = store.addPinboard(name: "Links")
        store.addTextClip("  \n ", richTextData: nil, to: board.id)
        store.addTextClip("missing", richTextData: nil, to: UUID())
        XCTAssertTrue(store.pinboards[0].items.isEmpty)
        store.addTextClip("https://example.com", richTextData: nil, to: board.id)
        XCTAssertEqual(store.selectedItem?.type, .link)
        let data = Data("formatted".utf8)
        store.addTextClip("text", richTextData: data, to: board.id)
        XCTAssertEqual(store.selectedItem?.type, .richText)
        XCTAssertEqual(store.selectedItem?.rtfData, data)
        XCTAssertEqual(store.visibleItems.map(\.type), [.richText, .link])
    }
}
