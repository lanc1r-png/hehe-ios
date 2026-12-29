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

extension LocalBookText {
    /// Palm database record 0 contains the PalmDOC encryption type.
    static func checkKindle(_ data: Data) throws {
        guard data.count >= 86, data[60..<68].elementsEqual("BOOKMOBI".utf8) else { throw LocalIssue.invalid }
        let offset = data[78..<82].reduce(0) { ($0 << 8) | Int($1) }
        guard offset >= 86, offset + 20 <= data.count,
              data[(offset+16)..<(offset+20)].elementsEqual("MOBI".utf8) else { throw LocalIssue.invalid }
        guard data[offset+12] == 0, data[offset+13] == 0 else { throw LocalIssue.protected }
    }

    static func checkDjvu(_ data: Data) throws {
        guard data.count >= 16, data.prefix(8).elementsEqual("AT&TFORM".utf8) else { throw LocalIssue.invalid }
        if data[12..<16].elementsEqual("DJVU".utf8) { return }
        guard data.count >= 25, data[12..<20].elementsEqual("DJVMDIRM".utf8),
              data[24] & 0x80 != 0 else { throw LocalIssue.unsupported }
    }
}
