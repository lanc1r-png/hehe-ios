import Foundation
import CoreGraphics
import CoreFoundation

@main
struct SmartBubbleGeometryTests {
    static func main() {
        let fitted = SmartBubbleGeometry.aspectFit(CGSize(width: 100, height: 200), in: CGRect(x: 0, y: 0, width: 200, height: 200))
        precondition(fitted == CGRect(x: 50, y: 0, width: 100, height: 200))
        precondition(SmartBubbleGeometry.normalizedPoint(CGPoint(x: 25, y: 100), in: fitted) == nil)
        precondition(SmartBubbleGeometry.normalizedPoint(CGPoint(x: 100, y: 100), in: fitted) == CGPoint(x: 0.5, y: 0.5))
        let size = CGSize(width: 1200, height: 10000)
        let roi = SmartBubbleGeometry.region(size: size, point: CGPoint(x: 0.5, y: 0.9))
        precondition(roi.contains(CGPoint(x: 600, y: 9000)) && roi.height <= 2000)
        let rect = SmartBubbleGeometry.pixelRect(CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.25), size: CGSize(width: 100, height: 200))
        precondition(rect == CGRect(x: 25, y: 100, width: 50, height: 50))
        let lines = [CGRect(x: 100, y: 100, width: 140, height: 20), CGRect(x: 110, y: 125, width: 130, height: 20), CGRect(x: 500, y: 500, width: 80, height: 20)]
        let group = SmartBubbleGeometry.textGroup(lines, tap: CGPoint(x: 150, y: 111), size: size)
        precondition(group?.contains(lines[1]) == true && group?.contains(lines[2]) == false)
        precondition(SmartBubbleGeometry.textGroup(lines, tap: CGPoint(x: 1000, y: 800), size: size) == nil)
        let legacy = MangaReaderOptions()
        precondition(!legacy.smartBubbleEnabled)
        var enabled = legacy
        enabled.smartBubble = true
        precondition(enabled.smartBubbleEnabled)
        enabled.doubleTap = false
        precondition(!enabled.smartBubbleEnabled)
        let immediate = SmartBubbleGeometry.previewRegion(size: size, point: CGPoint(x: 0.96, y: 0.9))
        precondition(immediate.contains(CGPoint(x: 1152, y: 9000)))
        precondition(immediate.width <= 361 && immediate.height <= 373 && immediate.maxX <= size.width)
        precondition(SmartBubbleGeometry.allowsRefinement(elapsed: 0.2))
        precondition(!SmartBubbleGeometry.allowsRefinement(elapsed: 1.51))
        precondition(!SmartBubbleGeometry.allowsRefinement(elapsed: .infinity))

        // Asymmetric synthetic dialogue, black gutters and letters; verifies
        // actual CGImage -> raster row order as well as region selection.
        let w = 200, h = 160
        var pixels = [UInt8](repeating: 40, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let dx = Double(x - 145) / 26.0, dy = Double(y - 43) / 34.0
                let nx = Double(x - 45) / 23.0, ny = Double(y - 116) / 24.0
                if dx * dx + dy * dy < 1 || nx * nx + ny * ny < 1 { pixels[y * w + x] = 245 }
                if x >= 136 && x <= 152 && y >= 40 && y <= 46 { pixels[y * w + x] = 15 }
            }
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        guard let sample = SmartBubbleRaster.sample(image) else { fatalError("Raster creation failed") }
        precondition(sample.bytes[25 * w + 145] > 205, "Raster y coordinates flipped")
        guard let dialogue = SmartBubbleRaster.outline(sample, tap: CGPoint(x: 145, y: 43)) else {
            fatalError("Tap on dark text should locate enclosing light bubble")
        }
        precondition(dialogue.contains(CGPoint(x: 145, y: 15)))
        precondition(!dialogue.contains(CGPoint(x: 45, y: 116)))
        let white = SmartBubbleRaster.Sample(bytes: [UInt8](repeating: 255, count: w * h), width: w, height: h)
        precondition(SmartBubbleRaster.outline(white, tap: CGPoint(x: 100, y: 80)) == nil)
        print("Smart Bubble geometry and raster tests passed")
    }
}
