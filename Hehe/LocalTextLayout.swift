import Foundation

/// A sanitized representation of source structure. It contains no executable markup.
struct LocalInlineRun: Codable, Equatable, Sendable {
    var text: String
    var bold = false
    var italic = false
}

struct LocalTextEntry: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case paragraph, heading, quote }
    var kind: Kind = .paragraph
    var runs: [LocalInlineRun]?
}

struct LocalTextLayout: Codable, Equatable, Sendable {
    var entries: [Int: LocalTextEntry] = [:]
    static let filename = "text-layout.json"

    /// Preserve inline style boundaries while collapsing formatting whitespace.
    /// Newlines explicitly inserted by the parser are retained.
    static func normalize(_ runs: [LocalInlineRun]) -> [LocalInlineRun] {
        var result = [LocalInlineRun]()
        var pendingSpace = false
        var sawText = false
        for run in runs {
            var out = ""
            for ch in run.text {
                if ch == "\n" {
                    if sawText && !out.hasSuffix("\n") { out.append("\n"); pendingSpace = false }
                } else if ch.isWhitespace {
                    pendingSpace = sawText
                } else {
                    if pendingSpace { out.append(" "); pendingSpace = false }
                    out.append(ch); sawText = true
                }
            }
            if !out.isEmpty {
                if let last = result.last, last.bold == run.bold && last.italic == run.italic {
                    result[result.count - 1].text += out
                } else {
                    result.append(LocalInlineRun(text: out, bold: run.bold, italic: run.italic))
                }
            }
        }
        while let last = result.last, last.text.last?.isWhitespace == true {
            result[result.count - 1].text.removeLast()
            if result.last?.text.isEmpty == true { result.removeLast() }
        }
        return result
    }

    /// Keep very large individual paragraphs bounded without splitting Unicode graphemes.
    static func fragments(_ runs: [LocalInlineRun], limit: Int = 4000) -> [[LocalInlineRun]] {
        let size = max(1, limit)
        var result = [[LocalInlineRun]]()
        var current = [LocalInlineRun]()
        var count = 0
        for run in runs {
            var remaining = run.text[...]
            while !remaining.isEmpty {
                let cap = size - count
                let end = remaining.index(remaining.startIndex, offsetBy: cap, limitedBy: remaining.endIndex) ?? remaining.endIndex
                let part = String(remaining[..<end])
                current.append(LocalInlineRun(text: part, bold: run.bold, italic: run.italic))
                count += part.count
                remaining = remaining[end...]
                if count == size { result.append(current); current = []; count = 0 }
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
