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
    // A single, bounded region around the tap, never an entire long webtoon.
    // OCR/contour coordinates select a crop from the original decoded bitmap.
    static func crop(image: CGImage, point: CGPoint) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        let roi = SmartBubbleGeometry.region(size: size, point: point)
        guard roi.width > 1, roi.height > 1, let local = image.cropping(to: roi) else { return nil }
        let localSize = CGSize(width: local.width, height: local.height)
        let tap = CGPoint(x: point.x * size.width - roi.minX, y: point.y * size.height - roi.minY)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        if let supported = try? request.supportedRecognitionLanguages() {
            let languages = ["ru-RU", "en-US", "ja-JP", "ko-KR", "zh-Hans"].filter { supported.contains($0) }
            if !languages.isEmpty { request.recognitionLanguages = languages }
        }
        let handler = VNImageRequestHandler(cgImage: local, options: [:])
        do { try handler.perform([request]) } catch { return nil }
        guard !Task.isCancelled else { return nil }
        let lines = (request.results ?? []).filter { $0.confidence >= 0.15 }
            .map { SmartBubbleGeometry.pixelRect($0.boundingBox, size: localSize) }
        guard let group = SmartBubbleGeometry.textGroup(lines, tap: tap, size: localSize) else { return nil }
        var selected = group
        let contours = VNDetectContoursRequest()
        contours.maximumImageDimension = 768
        contours.detectsDarkOnLight = true
        // Search the smallest credible enclosing outline. If no outline
        // survives the checks, retain the text cluster with padding.
        if (try? handler.perform([contours])) != nil, !Task.isCancelled,
           let observation = contours.results?.first {
            var stack = observation.topLevelContours
            var bestArea = CGFloat.greatestFiniteMagnitude
            let normalizedTap = CGPoint(x: tap.x / localSize.width, y: 1 - tap.y / localSize.height)
            var visited = 0
            let seed = lines.min { SmartBubbleGeometry.distance(tap, to: $0) < SmartBubbleGeometry.distance(tap, to: $1) }
            while let contour = stack.popLast(), visited < 3000, !Task.isCancelled {
                visited += 1
                stack.append(contentsOf: contour.childContours)
                let path = contour.normalizedPath
                let box = SmartBubbleGeometry.pixelRect(path.boundingBox, size: localSize)
                guard let seed, box.contains(seed), path.contains(normalizedTap),
                      box.width > seed.width * 1.12, box.height > seed.height * 1.2,
                      box.minX > 2, box.minY > 2,
                      box.maxX < localSize.width - 2, box.maxY < localSize.height - 2,
                      box.width < localSize.width * 0.94, box.height < localSize.height * 0.94,
                      box.width * box.height <= max(group.width * group.height * 5, seed.width * seed.height * 10),
                      box.width * box.height < bestArea else { continue }
                // Do not accept a small glyph contour enclosing only part of the selected dialogue.
                let overlap = box.intersection(group)
                guard !overlap.isNull, overlap.width * overlap.height >= group.width * group.height * 0.55 else { continue }
                bestArea = box.width * box.height
                selected = box.insetBy(dx: -6, dy: -6).union(group)
            }
        }
        guard !Task.isCancelled else { return nil }
        let final = selected.offsetBy(dx: roi.minX, dy: roi.minY).integral
            .intersection(CGRect(origin: .zero, size: size))
        guard final.width > 2, final.height > 2 else { return nil }
        return image.cropping(to: final)
    }
}

struct SmartBubbleOverlay: View {
    let request: SmartBubbleRequest
    let finish: (Bool) -> Void
    @State private var rendered: UIImage?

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
                        .frame(maxWidth: geo.size.width * 0.91, maxHeight: geo.size.height * 0.76)
                        .shadow(color: .black.opacity(0.45), radius: 12)
                        .onTapGesture { finish(false) }
                        .accessibilityLabel("Увеличенный фрагмент диалога")
                } else {
                    ProgressView().tint(.white).accessibilityLabel("Поиск диалога")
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
                .padding(.top, max(20, geo.safeAreaInsets.top))
                .padding(.horizontal, 16)
            }
        }
        .accessibilityAction(.escape) { finish(false) }
        .task(id: request.id) {
            let bitmap = request.image
            let point = request.point
            let worker = Task.detached(priority: .userInitiated) { SmartBubbleEngine.crop(image: bitmap, point: point) }
            let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            if let result { rendered = UIImage(cgImage: result) }
            else { finish(true) }
        }
    }
}
