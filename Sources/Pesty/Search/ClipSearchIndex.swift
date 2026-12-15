import Foundation

/// Only the searchable fields participate in cache identity. Reordering a card
/// or changing its timestamp reuses its entry. Legacy pinboards can share IDs.
private struct SearchSource: Hashable {
    let id: UUID
    let title: String?
    let text: String?
    let app: String?
    let files: [String]
    let color: String?

    init(_ item: ClipItem) {
        id = item.id
        title = item.customTitle
        text = item.text
        app = item.sourceAppName
        files = item.fileURLs
        color = item.colorHex
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

private extension Unicode.Scalar {
    var isHan: Bool { properties.isIdeographic }
}

private struct SearchQuery {
    let raw: String
    let useUnicodeComparison: Bool
    let roman: String?
    let mixed: [Unicode.Scalar]?

    init(_ text: String) {
        raw = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        useUnicodeComparison = raw.unicodeScalars.contains { !$0.isASCII && !$0.isHan }
        let compact = raw.filter { !$0.isWhitespace }
        let hasLetters = compact.utf8.contains { (97...122).contains($0) }
        let hasHan = compact.unicodeScalars.contains(where: \.isHan)
        roman = hasLetters && !hasHan ? compact : nil
        mixed = hasLetters && hasHan ? Array(compact.unicodeScalars) : nil
    }
}

private enum Match { case spelling, initials }

/// Keep each field separate so a match cannot span two unrelated metadata fields.
private struct PinyinField {
    let original: [Unicode.Scalar]
    let spelling: String
    let initials: String
    // One byte per scalar maps the original text to syllables for mixed queries.
    let widths: [UInt8]

    init?(_ value: String) {
        let prefix = value.prefix(500)
        guard prefix.unicodeScalars.contains(where: \.isHan) else { return nil }
        let input = Array(prefix.lowercased().unicodeScalars)
        var original = "", spelling = "", initials = ""
        var widths: [UInt8] = []
        var i = 0
        while i < input.count {
            let start = i
            let han = input[i].isHan
            repeat { i += 1 } while i < input.count && input[i].isHan == han
            let run = String(String.UnicodeScalarView(input[start..<i]))
            // Transliterate phrases together so contextual readings such as 重庆 survive.
            if han, let latin = run.applyingTransform(.mandarinToLatin, reverse: false) {
                let words = latin.folding(options: .diacriticInsensitive, locale: nil)
                    .split(separator: " ")
                if words.count == i - start && words.allSatisfy({ $0.utf8.count < 256 }) {
                    original += run
                    for word in words {
                        spelling += word
                        initials.append(word.first!)
                        widths.append(UInt8(word.utf8.count))
                    }
                    continue
                }
            }
            for scalar in run.unicodeScalars where !scalar.properties.isWhitespace {
                original.unicodeScalars.append(scalar)
                spelling.unicodeScalars.append(scalar)
                initials.unicodeScalars.append(scalar)
                widths.append(UInt8(scalar.utf8.count))
            }
        }
        self.original = Array(original.unicodeScalars)
        self.spelling = spelling
        self.initials = initials
        self.widths = widths
    }

    func match(_ q: SearchQuery) -> Match? {
        if let roman = q.roman {
            if spelling.hasSubstring(roman) { return .spelling }
            if initials.hasSubstring(roman) { return .initials }
        } else if let mixed = q.mixed,
                  let anchor = mixed.first(where: \.isHan), original.contains(anchor) {
            let bytes = Array(spelling.utf8)
            if matchesMixed(mixed, bytes: bytes, abbreviated: false) { return .spelling }
            if matchesMixed(mixed, bytes: bytes, abbreviated: true) { return .initials }
        }
        return nil
    }

    /// A typed Han character must match literally, even when another character
    /// has the same pronunciation. Latin text consumes whole syllables or initials.
    private func matchesMixed(_ query: [Unicode.Scalar], bytes: [UInt8], abbreviated: Bool) -> Bool {
        var startByte = 0
        for start in original.indices {
            defer { startByte += Int(widths[start]) }
            var byte = startByte
            var pos = 0
            guard query[0] == original[start] || bytes[startByte] == query[0].value else { continue }
            for i in start..<original.count {
                let next = byte + Int(widths[i])
                if query[pos] == original[i] {
                    pos += 1
                } else if bytes[byte] == query[pos].value && original[i].isHan && !query[pos].isHan {
                    let count = abbreviated ? 1 : next - byte
                    guard pos + count <= query.count,
                          (1..<count).allSatisfy({ bytes[byte + $0] == query[pos + $0].value })
                    else { break }
                    pos += count
                } else { break }
                if pos == query.count { return true }
                byte = next
            }
        }
        return false
    }
}

private extension String {
    // Inputs are already lowercase. Use byte matching for pinyin and literal Han.
    func hasSubstring(_ needle: String) -> Bool {
        if needle.utf8.contains(0) || utf8.contains(0) {
            return contains(needle)
        }
        return withCString { haystack in needle.withCString { strstr(haystack, $0) != nil } }
    }
}

private struct SearchEntry {
    let raw: String?
    let fields: [PinyinField]

    init(_ item: ClipItem) {
        // Avoid retaining a second, lowercase copy of very large clipboard payloads.
        if (item.text?.utf8.count ?? 0) > 8192 {
            raw = nil
        } else {
            let rawText = item.searchableText
            raw = rawText.utf8.count <= 8192 ? rawText : nil
        }
        let names = item.fileURLs.compactMap { URL(string: $0)?.lastPathComponent }
        fields = [item.customTitle, item.text, item.sourceAppName, names.joined(separator: "/")]
            .compactMap { $0 }.compactMap(PinyinField.init)
    }
}

struct ClipSearchIndex {
    private var entries: [SearchSource: SearchEntry] = [:]

    func updated(for items: [ClipItem]) -> ClipSearchIndex {
        var next = ClipSearchIndex()
        next.entries.reserveCapacity(items.count)
        for item in items {
            if Task.isCancelled { break }
            let key = SearchSource(item)
            next.entries[key] = entries[key] ?? autoreleasepool { SearchEntry(item) }
        }
        return next
    }

    func results(for text: String, in items: [ClipItem]) -> [ClipItem] {
        let q = SearchQuery(text)
        guard !q.raw.isEmpty else { return items }
        var direct: [ClipItem] = [], spelling: [ClipItem] = [], initials: [ClipItem] = []
        for item in items {
            let entry = entries[SearchSource(item)]
            let raw = entry?.raw ?? item.searchableText
            if q.useUnicodeComparison ? raw.contains(q.raw) : raw.hasSubstring(q.raw) {
                direct.append(item)
                continue
            }
            guard let entry, q.roman != nil || q.mixed != nil else { continue }
            var best: Match?
            for field in entry.fields {
                if let match = field.match(q) {
                    best = match
                    if match == .spelling { break }
                }
            }
            if best == .spelling { spelling.append(item) }
            if best == .initials { initials.append(item) }
        }
        return direct + spelling + initials
    }
}
