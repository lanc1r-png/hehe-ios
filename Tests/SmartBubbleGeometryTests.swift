import Foundation
import CoreGraphics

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
        print("Smart Bubble geometry tests passed")
    }
}
