import Foundation
import SwiftUI

enum LocalNovelContent {
    static func blocks(book: LocalVolume, section: LocalNovelSection) throws -> [ReaderBlock] {
        let layout: LocalTextLayout
        if book.textLayoutVersion == 2 {
            let url = book.folder.appendingPathComponent(LocalTextLayout.filename)
            layout = try JSONDecoder().decode(LocalTextLayout.self, from: Data(contentsOf: url))
        } else {
            layout = LocalTextLayout()
        }
        var blocks = [ReaderBlock]()
        for i in section.start..<section.end {
            let url = book.pageURL(i)
            if book.illustrations?.contains(i) == true {
                blocks.append(.image(i, url))
                continue
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            let meta = layout.entries[i]
            switch meta?.kind {
            case .heading: blocks.append(.heading(i, text))
            case .quote: blocks.append(.quote(i, text))
            default:
                if let runs = meta?.runs, runs.map(\.text).joined() == text {
                    var rich = AttributedString("")
                    for run in runs {
                        var piece = AttributedString(run.text)
                        var intent: InlinePresentationIntent = []
                        if run.bold { intent.insert(.stronglyEmphasized) }
                        if run.italic { intent.insert(.emphasized) }
                        if !intent.isEmpty { piece.inlinePresentationIntent = intent }
                        rich.append(piece)
                    }
                    blocks.append(.rich(i, rich))
                } else {
                    blocks.append(.paragraph(i, text))
                }
            }
        }
        return blocks
    }
}
