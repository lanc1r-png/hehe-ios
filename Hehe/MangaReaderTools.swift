import SwiftUI
import UIKit

/// Conservative, reversible border crop. Work on a small sample, crop only
/// uniform near-white/near-black edges with a visible transition, at most 12%.
enum MangaPageCrop {
    nonisolated static func crop(_ image: UIImage) -> UIImage {
        guard image.imageOrientation == .up, let cg = image.cgImage, cg.width > 64, cg.height > 64 else { return image }
        let n = 128
        var data = [UInt8](repeating: 0, count: n * n * 4)
        let success = data.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: n, height: n, bitsPerComponent: 8,
                                          bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard success else { return image }
        func tone(x: Int, y: Int) -> Int {
            let i = (y * n + x) * 4
            guard data[i + 3] > 240 else { return -1 }
            let a = Int(data[i]), b = Int(data[i + 1]), c = Int(data[i + 2])
            if min(a, min(b, c)) >= 246 { return 1 }
            if max(a, max(b, c)) <= 9 { return 0 }
            return -1
        }
        func inset(horizontal: Bool, reverse: Bool) -> Int {
            func sample(_ line: Int, _ point: Int) -> Int {
                let v = reverse ? n - 1 - line : line
                return horizontal ? tone(x: v, y: point) : tone(x: point, y: v)
            }
            let first = sample(0, n / 2)
            guard first >= 0 else { return 0 }
            let limit = n * 12 / 100
            // Require every sample across the line to match except two isolated compression artifacts.
            for line in 0...limit {
                var mismatch = 0
                for point in 4..<(n - 4) {
                    if sample(line, point) != first { mismatch += 1 }
                    if mismatch > 2 { break }
                }
                if mismatch > 2 { return line >= 3 ? line - 1 : 0 }
            }
            return 0 // no demonstrated border transition
        }
        let left = cg.width * inset(horizontal: true, reverse: false) / n
        let right = cg.width * inset(horizontal: true, reverse: true) / n
        let top = cg.height * inset(horizontal: false, reverse: false) / n
        let bottom = cg.height * inset(horizontal: false, reverse: true) / n
        guard left + right + top + bottom > 0 else { return image }
        let rect = CGRect(x: left, y: top, width: cg.width - left - right, height: cg.height - top - bottom)
        guard let cropped = cg.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: .up)
    }
}

/// The app delegate exposes an orientation mask only while the reader is open.
/// Uses the supported scene geometry API, never private UIDevice KVC.
@MainActor
final class MangaOrientationDelegate: NSObject, UIApplicationDelegate {
    static var mask: UIInterfaceOrientationMask = .allButUpsideDown

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.mask
    }

    static func apply(_ setting: String) {
        switch setting {
        case "portrait": mask = .portrait
        case "landscape": mask = .landscape
        default: mask = .allButUpsideDown
        }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return }
        var controller: UIViewController? = root
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
        if setting != "auto" { scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
            // UIKit may decline a request (e.g. multitasking); the app mask still applies.
            print("Reader orientation: \(error.localizedDescription)")
        } }
    }
}

struct MangaImmersiveLayout: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.ignoresSafeArea() }
        else { content }
    }
}

struct MangaZoomSheet: View {
    let page: MangaPage
    let options: MangaReaderOptions
    @State private var image: UIImage?
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    private var zoomOptions: MangaReaderOptions {
        var value = options
        value.fit = "width"
        return value
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image {
                    ZoomableImageView(image: image, onTap: { _ in }, options: zoomOptions, startZoom: true)
                } else if failed {
                    Text("Изображение недоступно").foregroundStyle(.white)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .navigationTitle("Страница \(page.commentPage)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } } }
            .task(id: page.id) {
                image = await MangaImageStore.shared.image(for: page)
                failed = image == nil
            }
        }
        .preferredColorScheme(.dark)
    }
}
