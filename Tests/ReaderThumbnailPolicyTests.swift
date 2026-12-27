import Foundation

@main
struct ReaderThumbnailPolicyTests {
    static func main() {
        let normal = ReaderThumbnailPolicy.dimensions(width: 1600, height: 2400)
        precondition(normal?.width == 160 && normal?.height == 240)
        let landscape = ReaderThumbnailPolicy.dimensions(width: 2400, height: 1600)
        precondition(landscape?.width == 240 && landscape?.height == 160)
        let originalSmall = ReaderThumbnailPolicy.dimensions(width: 30, height: 20)
        precondition(originalSmall?.width == 30 && originalSmall?.height == 20)
        let long = ReaderThumbnailPolicy.dimensions(width: 1600, height: 16000)
        precondition(long?.width == 24 && long?.height == 240)
        let extreme = ReaderThumbnailPolicy.dimensions(width: 1, height: 16000)
        precondition(extreme?.width == 1 && extreme?.height == 240)
        precondition(ReaderThumbnailPolicy.dimensions(width: 0, height: 12) == nil)
        precondition(ReaderThumbnailPolicy.dimensions(width: 16, height: -1) == nil)
        precondition(ReaderThumbnailPolicy.maxPixel == 240)
        precondition(ReaderThumbnailPolicy.cacheBytes <= 16 * 1024 * 1024)
        precondition(ReaderThumbnailPolicy.cacheCount <= 128)
        precondition(ReaderThumbnailPolicy.concurrency == 1)
        print("ReaderThumbnailPolicyTests passed")
    }
}
