import Foundation

enum LocalDecoder {
    static func decode(_ url: URL, stage: URL, title: String, format: String) throws -> LocalVolume {
        guard LocalFiles.images.contains(format) else { throw LocalIssue.unsupported }
        _ = try LocalFiles.bytes(url, max: LocalFiles.maxPage)
        try FileManager.default.copyItem(at: url, to: stage.appendingPathComponent("p-0"))
        return LocalVolume(title: title, format: format, kind: .pictures, pages: 1)
    }
}
