import SwiftUI
import UIKit
import Vision

typealias SmartBubbleHandler = (UIImage, CGPoint, @escaping () -> Void) -> Bool

struct SmartBubbleRequest: Identifiable {
    let id = UUID()
    let image: CGImage
    let point: CGPoint
    let fallback: () -> Void
}

enum SmartBubbleEngine {
    // At most one Vision request can be outstanding, even if a native request
    // stalls after cancellation. Fast outline detection is independent of it.
    private static let visionGate = NSLock()

    static func preview(image: CGImage, point: CGPoint) -> CGImage? {
        let size = CGSize(width: image.width, height: image.height)
        return image.cropping(to: SmartBubbleGeometry.previewRegion(size: size, point: point))
    }

    static func crop(image: CGImage, point: CGPoint) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        let roi = SmartBubbleGeometry.outlineRegion(size: size, point: point)
        guard roi.width > 1, roi.height > 1, let local = image.cropping(to: roi) else { return nil }
        let localSize = CGSize(width: local.width, height: local.height)
        let tap = CGPoint(x: point.x * size.width - roi.minX, y: point.y * size.height - roi.minY)
        if let sample = SmartBubbleRaster.sample(local) {
            let sx = CGFloat(sample.width) / localSize.width
            let sy = CGFloat(sample.height) / localSize.height
            let rasterTap = CGPoint(x: tap.x * sx, y: tap.y * sy)
            if let outline = SmartBubbleRaster.outline(sample, tap: rasterTap), !Task.isCancelled {
                let box = CGRect(x: outline.minX / sx, y: outline.minY / sy,
                                 width: outline.width / sx, height: outline.height / sy)
                return originalCrop(image, localBox: box, roi: roi, size: size)
            }
        }
        // Open/unusual balloons: optional text locator, not a prerequisite for
        // showing the original preview. It never waits behind a previous OCR.
        guard !Task.isCancelled, visionGate.try() else { return nil }
        defer { visionGate.unlock() }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        if let supported = try? request.supportedRecognitionLanguages() {
            let languages = ["ru-RU", "en-US", "ja-JP", "ko-KR", "zh-Hans"].filter { supported.contains($0) }
            if !languages.isEmpty { request.recognitionLanguages = languages }
        }
        do { try VNImageRequestHandler(cgImage: local, options: [:]).perform([request]) }
        catch { return nil }
        guard !Task.isCancelled else { return nil }
        let lines = (request.results ?? []).filter { $0.confidence >= 0.15 }
            .map { SmartBubbleGeometry.pixelRect($0.boundingBox, size: localSize) }
        guard let group = SmartBubbleGeometry.textGroup(lines, tap: tap, size: localSize) else { return nil }
        return originalCrop(image, localBox: group, roi: roi, size: size)
    }

    private static func originalCrop(_ image: CGImage, localBox: CGRect, roi: CGRect, size: CGSize) -> CGImage? {
        let final = localBox.offsetBy(dx: roi.minX, dy: roi.minY).integral
            .intersection(CGRect(origin: .zero, size: size))
        guard final.width > 2, final.height > 2 else { return nil }
        return image.cropping(to: final)
    }
}

struct SmartBubbleOverlay: View {
    let request: SmartBubbleRequest
    let finish: (Bool) -> Void
    @State private var rendered: UIImage?

    init(request: SmartBubbleRequest, finish: @escaping (Bool) -> Void) {
        self.request = request
        self.finish = finish
        // Show pixels immediately; no Vision result is needed to read the selected area.
        _rendered = State(initialValue: SmartBubbleEngine.preview(image: request.image, point: request.point)
            .map { UIImage(cgImage: $0) })
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.78)
                    .contentShape(Rectangle())
                    .onTapGesture { finish(false) }
                    .accessibilityHidden(true)
                if let rendered {
                    Image(uiImage: rendered)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: geo.size.width * 0.91, height: geo.size.height * 0.76)
                        .shadow(color: .black.opacity(0.45), radius: 12)
                        .onTapGesture { finish(false) }
                        .accessibilityLabel("Увеличенный фрагмент диалога")
                } else {
                    Text("Не удалось увеличить фрагмент").foregroundStyle(.white)
                }
                VStack {
                    HStack {
                        Spacer()
                        Button { finish(false) } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Закрыть диалог")
                    }
                    Spacer()
                }
                .padding(.top, max(54, geo.safeAreaInsets.top))
                .padding(.horizontal, 16)
            }
        }
        .accessibilityAction(.escape) { finish(false) }
        .task(id: request.id) {
            guard rendered != nil else { finish(true); return }
            let bitmap = request.image
            let point = request.point
            let start = ProcessInfo.processInfo.systemUptime
            let worker = Task.detached(priority: .userInitiated) { SmartBubbleEngine.crop(image: bitmap, point: point) }
            let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            // A slow recognition request never blocks the preview, and cannot
            // replace it after the user has had time to start reading.
            guard !Task.isCancelled, SmartBubbleGeometry.allowsRefinement(elapsed: ProcessInfo.processInfo.systemUptime - start) else { return }
            if let result { rendered = UIImage(cgImage: result) }
        }
    }
}
