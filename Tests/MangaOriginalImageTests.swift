import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main
struct MangaOriginalImageTests {
    static func main() {
        // Real encoded images: metadata is read, and bytes are never rewritten.
        let pixels = Data(repeating: 255, count: 8 * 4 * 4)
        let provider = CGDataProvider(data: pixels as CFData)!
        let image = CGImage(width: 8, height: 4, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        for type in [UTType.png, UTType.jpeg] {
            let buffer = NSMutableData()
            let destination = CGImageDestinationCreateWithData(buffer as CFMutableData, type.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, image, nil)
            precondition(CGImageDestinationFinalize(destination))
            let bytes = buffer as Data
            guard let source = MangaOriginalImage(data: bytes) else { fatalError("Original rejected") }
            precondition(source.data == bytes)
            precondition(source.type == type)
            precondition(source.fileExtension == type.preferredFilenameExtension)
        }
        precondition(MangaOriginalImage(data: Data()) == nil)
        precondition(MangaOriginalImage(data: Data("<html>error</html>".utf8)) == nil)
        print("Original manga image export tests passed")
    }
}
