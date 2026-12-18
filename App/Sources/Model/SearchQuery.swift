import Foundation

/// What was typed in the search field, split into words. A note matches when it contains
/// every word, anywhere, ignoring case.
struct SearchQuery: Sendable, Equatable {
    let text: String
    let terms: [String]

    init?(_ text: String) {
        let terms = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return nil }
        self.text = text
        self.terms = terms
    }

    /// The trigram index only finds words of three or more characters; shorter ones use LIKE.
    var usesFullText: Bool { terms.allSatisfy { $0.count >= 3 } }

    /// An FTS5 query: every word as a quoted string, all of them required.
    var ftsExpression: String {
        terms.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: " ")
    }

    static func escapeLike(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    /// Every match of every word in `string`, in order, without overlaps.
    func ranges(in string: String) -> [NSRange] {
        let ns = string as NSString
        var found: [NSRange] = []
        for term in terms {
            var search = NSRange(location: 0, length: ns.length)
            while search.length > 0 {
                let r = ns.range(of: term, options: [.caseInsensitive], range: search)
                if r.location == NSNotFound || r.length == 0 { break }
                found.append(r)
                let next = r.location + r.length
                search = NSRange(location: next, length: ns.length - next)
            }
        }
        found.sort { $0.location < $1.location }
        var merged: [NSRange] = []
        for r in found {
            if let last = merged.last, r.location < last.location + last.length { continue }
            merged.append(r)
        }
        return merged
    }

    /// One line of the note around the first match, trimmed to about `width` characters,
    /// for the list row.
    func snippet(in body: String, width: Int = 90) -> String? {
        let ns = body as NSString
        let all = ranges(in: body)
        // The title is already on the row: prefer a match further down.
        let firstText = ns.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted)
        let titleLine = firstText.location == NSNotFound ? nil : ns.lineRange(for: firstText)
        guard let first = all.first(where: { r in
            titleLine.map { NSLocationInRange(r.location, $0) == false } ?? true
        }) ?? all.first else { return nil }
        let line = ns.lineRange(for: first)
        var lineText = ns.substring(with: line).trimmingCharacters(in: .newlines)
        var matchOffset = first.location - line.location
        // Drop leading whitespace.
        let leading = lineText.prefix { $0 == " " || $0 == "\t" }.utf16.count
        lineText = String(lineText.dropFirst(lineText.prefix { $0 == " " || $0 == "\t" }.count))
        matchOffset -= leading
        let lineNS = lineText as NSString
        guard lineNS.length > width, matchOffset > width / 3 else { return lineText }
        let start = max(0, min(matchOffset - width / 3, lineNS.length - width))
        let safe = lineNS.rangeOfComposedCharacterSequence(at: start).location
        return "…" + lineNS.substring(from: safe)
    }
}
