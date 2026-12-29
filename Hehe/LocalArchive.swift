import Foundation
import libarchive

/// Archive names are lookup keys only. Never resolve a supplied path on disk.
enum LocalArchive {
    static func read(_ url: URL, into directory: URL, picturesOnly: Bool) throws -> [String: URL] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        guard let reader = archive_read_new() else { throw LocalIssue.invalid }
        defer { archive_read_free(reader) }
        archive_read_support_format_zip(reader)
        if picturesOnly {
            archive_read_support_format_rar(reader)
            archive_read_support_format_rar5(reader)
            archive_read_support_format_7zip(reader)
        }
        guard archive_read_open_filename(reader, url.path, 65536) == 0 else { throw LocalIssue.invalid }
        var result = [String: URL]()
        var names = Set<String>()
        var total = 0
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            var entry: OpaquePointer?
            let status = archive_read_next_header(reader, &entry)
            if status == 1 { break }
            guard status == 0, let entry else { throw LocalIssue.invalid }
            let type = archive_entry_filetype(entry)
            if type == 0o040000 { continue }
            guard type == 0o100000, archive_entry_hardlink(entry) == nil,
                  archive_entry_symlink(entry) == nil,
                  let raw = archive_entry_pathname_utf8(entry) ?? archive_entry_pathname(entry),
                  let path = String(validatingUTF8: raw) else { throw LocalIssue.unsafe }
            if archive_entry_is_encrypted(entry) > 0 { throw LocalIssue.protected }
            let key = try LocalFiles.safePath(path)
            guard names.insert(key).inserted else { throw LocalIssue.unsafe }
            guard names.count <= LocalFiles.maxPages * 2 else { throw LocalIssue.limit }
            let size = archive_entry_size(entry)
            guard size >= 0, size <= LocalFiles.maxPage, size <= LocalFiles.maxExpanded - total else { throw LocalIssue.limit }
            if picturesOnly && !LocalDecoder.isPage(key) {
                total += Int(size)
                guard archive_read_data_skip(reader) == 0 else { throw LocalIssue.invalid }
                continue
            }
            let file = directory.appendingPathComponent(String(result.count))
            try Data().write(to: file)
            let output = try FileHandle(forWritingTo: file)
            defer { try? output.close() }
            var written = 0
            while true {
                let count = buffer.withUnsafeMutableBytes { archive_read_data(reader, $0.baseAddress, $0.count) }
                if count == 0 { break }
                guard count > 0 else { throw LocalIssue.invalid }
                written += count
                total += count
                guard written <= LocalFiles.maxPage, total <= LocalFiles.maxExpanded else { throw LocalIssue.limit }
                try output.write(contentsOf: Data(buffer.prefix(count)))
            }
            if archive_entry_size_is_set(entry) != 0 && written != size { throw LocalIssue.invalid }
            result[key] = file
        }
        return result
    }
}
