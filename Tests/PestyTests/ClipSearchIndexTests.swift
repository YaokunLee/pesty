import XCTest
@testable import Pesty

final class ClipSearchIndexTests: XCTestCase {
    private let company = ClipItem(type: .text, text: "上海快粼光电科技有限公司")

    func testInitialsSpellingAndMixedInput() {
        let items = [company]
        let index = ClipSearchIndex().updated(for: items)
        for q in ["快粼光电", " klGD ", "kuailin", "kuai lin guang dian", "shkl", "kl光电",
                  "快粼gd", "快linguang电", "上海kl光电"] {
            XCTAssertEqual(index.results(for: q, in: items), items, q)
        }
        for q in ["kl光店", "kl酒店", "上海gd", "missing"] {
            XCTAssertTrue(index.results(for: q, in: items).isEmpty, q)
        }
    }

    func testRankingAndStableOrderWithinTiers() {
        let items = ["苏杭", "上海", "SHanghai", "生活", "上班", "sh"].map {
            ClipItem(type: .text, text: $0)
        }
        let index = ClipSearchIndex().updated(for: items)
        XCTAssertEqual(index.results(for: "sh", in: items).compactMap(\.text),
                       ["SHanghai", "sh", "上海", "生活", "上班", "苏杭"])
        let ranked = ["西安", "下", "Xia"].map { ClipItem(type: .text, text: $0) }
        let other = ClipSearchIndex().updated(for: ranked)
        XCTAssertEqual(other.results(for: "xia", in: ranked).compactMap(\.text), ["Xia", "西安", "下"])
        XCTAssertEqual(index.results(for: "  ", in: items), items)
    }

    func testTitleAppFilesAndEnglishInText() {
        let items = [ClipItem(type: .image, customTitle: "项目报价"),
                     ClipItem(type: .image, sourceAppName: "微信"),
                     ClipItem(type: .file, fileURLs: [URL(fileURLWithPath: "/目录/会议纪要.pdf").absoluteString]),
                     ClipItem(type: .richText, text: "快粼 OA 报销")]
        let index = ClipSearchIndex().updated(for: items)
        XCTAssertEqual(index.results(for: "会议纪要", in: items), [items[2]])
        for (i, q) in ["xmbj", "wx", "hyjy", "kloabx"].enumerated() {
            XCTAssertEqual(index.results(for: q, in: items), [items[i]], q)
        }
    }

    func testOriginalUnicodeAndEmbeddedNullRemainSearchable() {
        let items = [ClipItem(type: .text, text: "cafe\u{301}\0English快粼光电")]
        let index = ClipSearchIndex().updated(for: items)
        for query in ["CAFÉ", "english", "klgd", "光电"] {
            XCTAssertEqual(index.results(for: query, in: items), items, query)
        }
    }

    func testPrefixLimitDoesNotTruncateLiteralSearch() {
        let items = [ClipItem(type: .text, text: String(repeating: "a", count: 9000) + "快粼光电")]
        let index = ClipSearchIndex().updated(for: items)
        XCTAssertEqual(index.results(for: "快粼光电", in: items), items)
        XCTAssertTrue(index.results(for: "klgd", in: items).isEmpty)
    }

    func testEditReorderAndLegacySameID() {
        var edited = company
        edited.text = "北京大学"
        let old = ClipSearchIndex().updated(for: [company])
        XCTAssertTrue(old.results(for: "klgd", in: [edited]).isEmpty)
        XCTAssertEqual(old.results(for: "北京", in: [edited]), [edited])
        let both = old.updated(for: [edited, company])
        XCTAssertEqual(both.results(for: "bjdx", in: [edited, company]), [edited])
        XCTAssertEqual(both.results(for: "klgd", in: [edited, company]), [company])
        let removed = both.updated(for: [edited])
        XCTAssertTrue(removed.results(for: "klgd", in: [company]).isEmpty)
    }
}

extension ClipSearchIndexTests {
    @MainActor
    func testStoreRefreshAndPinboardIsolation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(directory: directory)
        func waitForResult(in store: ClipboardStore) async throws {
            for _ in 0..<100 {
                if !store.visibleItems.isEmpty { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTFail("Index did not update for \(store.searchText)")
        }

        store.addCaptured(company)
        store.searchText = "klgd"
        store.selectFirst()
        try await waitForResult(in: store)
        XCTAssertEqual(store.selectedItem?.id, company.id)
        let board = store.addPinboard(name: "Test")
        store.saveToPinboard(company, boardID: board.id)
        XCTAssertTrue(store.updateTextContent("北京大学", for: company))
        XCTAssertTrue(store.visibleItems.isEmpty)
        store.source = .pinboard(board.id)
        try await waitForResult(in: store)
        XCTAssertEqual(store.visibleItems.first?.text, company.text)
        store.source = .history
        XCTAssertTrue(store.visibleItems.isEmpty)
        store.searchText = "bjdx"
        try await waitForResult(in: store)
        store.setTitle("上海招聘", for: company)
        store.searchText = "shzp"
        try await waitForResult(in: store)
        store.delete(company, permanently: true)
        XCTAssertTrue(store.visibleItems.isEmpty)
        store.saveNow()
        let reopened = ClipboardStore(directory: directory)
        reopened.source = .pinboard(board.id)
        reopened.searchText = "klgd"
        try await waitForResult(in: reopened)
        XCTAssertEqual(reopened.visibleItems.first?.text, company.text)
    }
}
