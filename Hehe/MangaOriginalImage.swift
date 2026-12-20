import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The original encoded image and its real type. Never instantiate a full-size
/// UIImage, resize, crop or transcode just to export.
struct MangaOriginalImage {
    let data: Data
    let type: UTType

    init?(data: Data) {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, options),
              CGImageSourceGetCount(source) > 0,
              let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String), type.conforms(to: .image),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? NSNumber, width.intValue > 0,
              let height = props[kCGImagePropertyPixelHeight] as? NSNumber, height.intValue > 0
        else { return nil }
        self.data = data
        self.type = type
    }

    var fileExtension: String { type.preferredFilenameExtension ?? "img" }
}

