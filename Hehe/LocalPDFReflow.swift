import Foundation
import UIKit
import PDFKit
import Vision

private final class LocalPDFReflowTicket: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    func cancel() { lock.lock(); stopped = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func check() throws { if cancelled { throw CancellationError() } }
}

private struct LocalPDFCachedPage: Codable {
    struct Entry: Codable {
        enum Kind: String, Codable, Equatable { case text, heading, image }
        let kind: Kind
        let text: String
        let asset: String?
    }
    let entries: [Entry]
    let usedOCR: Bool
}

enum LocalPDFReflow {
    private static let queue = DispatchQueue(label: "yume.pdf.reflow", qos: .userInitiated)
    private static let directory = "pdf-reflow-v1"

    static func blocks(book: LocalVolume, section: LocalNovelSection) async throws -> [ReaderBlock] {
        let ticket = LocalPDFReflowTicket()
        return try await withTaskCancellationHandler(operation: {
            try await StorageIO.perform(on: queue) {
                try ticket.check()
                let source = book.folder.appendingPathComponent("source.pdf")
                guard let doc = PDFDocument(url: source), !doc.isLocked else { throw LocalIssue.invalid }
                let folder = book.folder.appendingPathComponent(directory, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var result = [ReaderBlock]()
                for index in section.start..<min(section.end, doc.pageCount) {
                    try ticket.check()
                    let cached = try autoreleasepool {
                        try readOrPrepare(doc: doc, page: index, folder: folder, ticket: ticket)
                    }
                    for (ordinal, item) in cached.entries.enumerated() {
                        let id = LocalPDFBlockID.make(page: index, ordinal: ordinal)
                        switch item.kind {
                        case .text: result.append(.paragraph(id, item.text))
                        case .heading: result.append(.heading(id, item.text))
                        case .image:
                            if let asset = item.asset { result.append(.image(id, folder.appendingPathComponent(asset))) }
                        }
                    }
                }
                try ticket.check()
                return result
            }
        }, onCancel: { ticket.cancel() })
    }

    private static func readOrPrepare(doc: PDFDocument, page index: Int, folder: URL,
                                      ticket: LocalPDFReflowTicket) throws -> LocalPDFCachedPage {
        let file = folder.appendingPathComponent("page-\(index).json")
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(LocalPDFCachedPage.self, from: data),
           !saved.entries.isEmpty,
           saved.entries.allSatisfy({ entry in
               guard let asset = entry.asset else { return entry.kind != .image }
               return !asset.contains("/") && !asset.contains("..") &&
                   FileManager.default.fileExists(atPath: folder.appendingPathComponent(asset).path)
           }) { return saved }
        guard let page = doc.page(at: index) else { throw LocalIssue.missing }
        let box = page.bounds(for: .cropBox)
        guard box.width > 0, box.height > 0 else { throw LocalIssue.invalid }
        let layer = page.string ?? ""
        var lines = textLines(page, box: box)
        var usedOCR = false
        let count = layer.filter { $0.isLetter || $0.isNumber }.count
        let corrupt = layer.filter { $0 == "\u{FFFD}" }.count
        if count < 35 || lines.isEmpty || page.rotation != 0 || corrupt > max(2, count / 10) {
            try ticket.check()
            if let image = thumbnail(page, maxSide: 2200)?.cgImage,
               let recognized = try? recognize(image), !recognized.isEmpty {
                let recognizedCount = recognized.map(\.text).joined().filter { $0.isLetter || $0.isNumber }.count
                if recognizedCount >= count || lines.isEmpty || page.rotation != 0 || corrupt > max(2, count / 10) {
                    lines = recognized; usedOCR = true
                }
            }
        }
        try ticket.check()
        let paragraphs = LocalPDFReflowPolicy.paragraphs(lines)
        var items = [(rect: CGRect, entry: LocalPDFCachedPage.Entry)]()
        for p in paragraphs {
            items.append((p.rect, .init(kind: p.heading ? .heading : .text, text: p.text, asset: nil)))
        }
        // Some font encodings expose text but not reliable line geometries.
        // Keep that text instead of silently dropping a readable source page.
        let recoveredCount = paragraphs.map(\.text).joined().filter { $0.isLetter || $0.isNumber }.count
        if !usedOCR && count > 20 && recoveredCount < count * 8 / 10 {
            items.removeAll()
            items.append((CGRect(x: 0, y: 0.1, width: 1, height: 0.8), .init(kind: .text, text: layer, asset: nil)))
        }
        if items.isEmpty && !layer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.append((CGRect(x: 0, y: 0.1, width: 1, height: 0.8), .init(kind: .text, text: layer, asset: nil)))
        }
        if let image = thumbnail(page, maxSide: 1600), let cg = image.cgImage {
            let regions: [CGRect]
            if items.isEmpty || (lines.isEmpty && !layer.isEmpty) {
                regions = [CGRect(x: 0, y: 0, width: 1, height: 1)]
            } else {
                regions = LocalPDFRaster.illustrations(image: cg, text: lines.map(\.rect))
            }
            for (n, region) in regions.prefix(8).enumerated() {
                try ticket.check()
                let pixelRect = CGRect(x: region.minX * CGFloat(cg.width),
                                       y: (1 - region.maxY) * CGFloat(cg.height),
                                       width: region.width * CGFloat(cg.width),
                                       height: region.height * CGFloat(cg.height)).integral
                    .intersection(CGRect(x: 0, y: 0, width: CGFloat(cg.width), height: CGFloat(cg.height)))
                guard !pixelRect.isEmpty, let cut = cg.cropping(to: pixelRect),
                      let data = UIImage(cgImage: cut).jpegData(compressionQuality: 0.9) else { continue }
                let asset = "page-\(index)-art-\(n).jpg"
                try data.write(to: folder.appendingPathComponent(asset), options: .atomic)
                items.append((region, .init(kind: .image, text: "", asset: asset)))
            }
        }
        guard !items.isEmpty else { throw LocalIssue.missing }
        // Preserve the text reading order, inserting each image near its source
        // position. A full-page fallback follows the available text.
        var entries = items.filter { $0.entry.kind != .image }
        for item in items.filter({ $0.entry.kind == .image }).sorted(by: { $0.rect.midY > $1.rect.midY }) {
            if item.rect.height > 0.9 || entries.isEmpty { entries.append(item) }
            else {
                let at = entries.firstIndex { $0.rect.midY < item.rect.midY } ?? entries.endIndex
                entries.insert(item, at: at)
            }
        }
        guard entries.count < LocalPDFBlockID.stride else { throw LocalIssue.limit }
        let saved = LocalPDFCachedPage(entries: entries.map(\.entry), usedOCR: usedOCR)
        try ticket.check()
        try LocalFiles.save(saved, at: file)
        return saved
    }

    private static func textLines(_ page: PDFPage, box: CGRect) -> [LocalPDFLine] {
        guard page.rotation == 0, page.numberOfCharacters > 0,
              let value = page.selection(for: NSRange(location: 0, length: page.numberOfCharacters)) else { return [] }
        return value.selectionsByLine().compactMap { selection in
            guard let text = selection.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let r = selection.bounds(for: page).intersection(box)
            guard !r.isEmpty else { return nil }
            return LocalPDFLine(text: text, rect: CGRect(x: (r.minX - box.minX) / box.width,
                                                       y: (r.minY - box.minY) / box.height,
                                                       width: r.width / box.width, height: r.height / box.height))
        }
    }

    private static func recognize(_ image: CGImage) throws -> [LocalPDFLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let requested = ["ru-RU", "en-US", "ja-JP"].filter { supported.contains($0) }
        if !requested.isEmpty { request.recognitionLanguages = requested }
        if #available(iOS 16.0, *) { request.automaticallyDetectsLanguage = true }
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            // Some OS revisions support languages individually but reject mixed sets.
            let fallback = VNRecognizeTextRequest()
            fallback.recognitionLevel = .accurate
            fallback.usesLanguageCorrection = true
            if #available(iOS 16.0, *) { fallback.automaticallyDetectsLanguage = true }
            if supported.contains("ru-RU") { fallback.recognitionLanguages = ["ru-RU"] }
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([fallback])
            return (fallback.results ?? []).compactMap { observation in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                return LocalPDFLine(text: candidate.string, rect: observation.boundingBox)
            }
        }
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first,
                  !candidate.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return LocalPDFLine(text: candidate.string, rect: observation.boundingBox)
        }
    }

    static func thumbnail(_ page: PDFPage, maxSide: CGFloat) -> UIImage? {
        let box = page.bounds(for: .cropBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let rotated = page.rotation == 90 || page.rotation == 270
        let size = rotated ? CGSize(width: box.height, height: box.width) : box.size
        let scale = maxSide / max(size.width, size.height)
        return page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .cropBox)
    }
}

/// Small grayscale analysis, never used for rendering the readable text layer.
enum LocalPDFRaster {
    static func grayscale(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 255, count: width * height)
        let success = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            return true
        }
        return success ? pixels : nil
    }

    static func rowInk(_ image: CGImage) -> [Int] {
        let w = 160, h = 320
        guard let pixels = grayscale(image, width: w, height: h) else { return [] }
        return (0..<h).map { y in
            pixels[(y * w)..<((y + 1) * w)].reduce(0) { $0 + ($1 < 230 ? 1 : 0) }
        }
    }

    static func illustrations(image: CGImage, text: [CGRect]) -> [CGRect] {
        let w = 80, h = 112
        guard let pixels = grayscale(image, width: w, height: h) else { return [] }
        let padded = text.map { $0.insetBy(dx: -0.015, dy: -0.012) }
        var active = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let point = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(w), y: 1 - (CGFloat(y) + 0.5) / CGFloat(h))
                active[y * w + x] = pixels[y * w + x] < 218 && !padded.contains(where: { $0.contains(point) })
            }
        }
        // One-cell dilation joins neighboring illustration strokes.
        var expanded = active
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) where active[y * w + x] {
                for dy in -1...1 { for dx in -1...1 { expanded[(y + dy) * w + x + dx] = true } }
            }
        }
        var seen = [Bool](repeating: false, count: w * h)
        var regions = [CGRect]()
        for seed in 0..<expanded.count where expanded[seed] && !seen[seed] {
            var stack = [seed]; seen[seed] = true
            var minX = w, maxX = 0, minY = h, maxY = 0, ink = 0
            while let k = stack.popLast() {
                let x = k % w, y = k / w
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                if active[k] { ink += 1 }
                for (dx, dy) in [(-1,0),(1,0),(0,-1),(0,1)] {
                    let nx = x + dx, ny = y + dy
                    guard (0..<w).contains(nx), (0..<h).contains(ny) else { continue }
                    let n = ny * w + nx
                    if expanded[n] && !seen[n] { seen[n] = true; stack.append(n) }
                }
            }
            let rect = CGRect(x: CGFloat(minX) / CGFloat(w), y: 1 - CGFloat(maxY + 1) / CGFloat(h),
                              width: CGFloat(maxX - minX + 1) / CGFloat(w), height: CGFloat(maxY - minY + 1) / CGFloat(h))
            if rect.width >= 0.16 && rect.height >= 0.12 && rect.width * rect.height >= 0.035 && ink >= 45 {
                let padded = rect.insetBy(dx: -0.02, dy: -0.02).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                regions.append(padded)
            }
        }
        return regions.sorted { $0.width * $0.height > $1.width * $1.height }
    }
}
