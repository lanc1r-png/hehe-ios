import Foundation

enum LocalBookText {
    static func decode(_ data: Data) throws -> String {
        if data.starts(with: [0xff,0xfe]) || data.starts(with: [0xfe,0xff]) {
            if let value = String(data: data, encoding: .utf16) { return value }
        }
        guard !data.contains(0) else { throw LocalIssue.invalid }
        if let value = String(data: data, encoding: .utf8) { return value }
        if let value = String(data: data, encoding: .windowsCP1251) { return value }
        throw LocalIssue.invalid
    }

    /// Resolve EPUB links against the in-memory manifest, including ../Images.
    static func link(_ reference: String, from source: String) -> String? {
        let path = reference.prefix { $0 != "#" && $0 != "?" }
        guard let decoded = String(path).removingPercentEncoding,
              !decoded.isEmpty, !decoded.hasPrefix("/"), !decoded.contains(":"),
              !decoded.contains("\\") else { return nil }
        var result = source.split(separator: "/").dropLast().map(String.init)
        for part in decoded.split(separator: "/") {
            if part == ".." {
                guard !result.isEmpty else { return nil }
                result.removeLast()
            } else if part != "." { result.append(String(part)) }
        }
        return try? LocalFiles.safePath(result.joined(separator: "/"))
    }

    static func pages(_ value: String, limit: Int = 1100, write: (String) throws -> Void) rethrows {
        var rest = value[...]
        while !rest.isEmpty {
            var end = rest.index(rest.startIndex, offsetBy: limit, limitedBy: rest.endIndex) ?? rest.endIndex
            if end != rest.endIndex {
                let tail = rest[..<end].suffix(limit / 3)
                if let boundary = tail.lastIndex(of: "\n") ?? tail.lastIndex(where: { $0.isWhitespace }) {
                    end = rest.index(after: boundary)
                }
            }
            let page = rest[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            if !page.isEmpty { try write(page) }
            rest = rest[end...]
        }
    }
}
