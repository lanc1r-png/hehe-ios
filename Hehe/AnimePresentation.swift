import SwiftUI
import UIKit
import CoreImage

/// Open only on demand. The catalog continues to request small thumbnails.
struct TitleCoverViewer: View {
    let title: String
    let urls: [URL]
    let referer: String
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var failed = false
    @State private var retry = 0

    // A generous decode ceiling for one image, not a catalog cache entry.
    private let maxPixel: CGFloat = 4096

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Group {
                if let image {
                    ZoomableImageView(image: image, onTap: { _ in })
                        .accessibilityLabel("Обложка: \(title)")
                } else if failed {
                    VStack(spacing: 12) {
                        Image(systemName: "photo").font(.largeTitle)
                        Text("Обложка не загрузилась").font(.headline)
                        Button { retry += 1 } label: {
                            Label("Повторить", systemImage: "arrow.clockwise")
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                    }
                    .foregroundStyle(.white)
                    .padding(24)
                } else {
                    ProgressView().tint(.white)
                        .accessibilityLabel("Загрузка обложки")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.black.opacity(0.7), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть обложку")
            .padding(12)
        }
        .preferredColorScheme(.dark)
        .task(id: retry) { await load() }
    }

    @MainActor private func load() async {
        failed = false
        image = nil
        var best: UIImage?
        var bestArea = 0
        for url in AnimePlaybackPolicy.uniqueURLs(urls) {
            guard !Task.isCancelled else { return }
            let decoded: UIImage?
            if url.isFileURL {
                let limit = maxPixel
                decoded = await Task.detached(priority: .userInitiated) {
                    guard let data = try? Data(contentsOf: url) else { return nil as UIImage? }
                    return ImageLoader.downsample(data, maxPixel: limit)
                }.value
            } else {
                decoded = await ImageLoader.shared.image(url, referer: referer, maxPixel: maxPixel)
            }
            guard !Task.isCancelled else { return }
            if let decoded, let pixels = decoded.cgImage {
                let area = pixels.width * pixels.height
                if area > bestArea { best = decoded; bestArea = area }
                if TitleCoverQuality.sufficient(width: pixels.width, height: pixels.height) { break }
            }
        }
        guard !Task.isCancelled else { return }
        guard let best else { failed = true; return }
        // GPU-backed Core Image where available. No generated/imagined detail.
        let enhanced = await Task.detached(priority: .userInitiated) {
            Self.enhance(best)
        }.value
        guard !Task.isCancelled else { return }
        image = enhanced
    }

    nonisolated private static func enhance(_ original: UIImage) -> UIImage {
        guard let pixels = original.cgImage else { return original }
        let factor = TitleCoverQuality.upscaleFactor(longSide: max(pixels.width, pixels.height))
        guard factor > 1 else { return original }
        let image = CIImage(cgImage: pixels)
        let scaled = image.applyingFilter("CILanczosScaleTransform", parameters: [
            kCIInputScaleKey: factor, kCIInputAspectRatioKey: 1.0
        ])
        let sharpened = scaled.applyingFilter("CISharpenLuminance", parameters: [
            "inputSharpness": 0.22
        ])
        let context = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])
        guard let rendered = context.createCGImage(sharpened, from: scaled.extent.integral) else { return original }
        return UIImage(cgImage: rendered, scale: original.scale, orientation: original.imageOrientation)
    }
}

/// Display provider dates without predicting the next release from upload dates.
struct AnimeReleaseCard: View {
    let metadata: AnimeTitleMetadata
    let status: String?
    let sourceURL: URL?
    @State private var showAll = false

    private var isOngoing: Bool {
        let s = status?.lowercased() ?? ""
        return ["онгоинг", "анонс", "выходит", "ongoing", "airing", "announced"].contains { s.contains($0) }
    }

    var body: some View {
        let dates = metadata.upcoming()
        if !dates.isEmpty || isOngoing || metadata.publisher != nil {
            VStack(alignment: .leading, spacing: 12) {
                if !dates.isEmpty || isOngoing {
                    Label("Расписание выхода", systemImage: "calendar.badge.clock")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    if dates.isEmpty {
                        Text("Ближайшие даты не предоставлены источником.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let sourceURL {
                            Link(destination: sourceURL) {
                                Label("Расписание на AnimeLib", systemImage: "arrow.up.right")
                                    .font(.subheadline.weight(.medium))
                                    .frame(minHeight: 44, alignment: .leading)
                            }
                            .foregroundStyle(Theme.accent)
                        }
                    } else {
                        ForEach(Array(dates.prefix(showAll ? dates.count : 3))) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text("Серия \(entry.episode)").font(.subheadline.weight(.semibold))
                                Spacer(minLength: 4)
                                Text(entry.dateText)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        Text("Даты выхода по японскому календарю, не даты появления озвучки.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if dates.count > 3 {
                            Button(showAll ? "Свернуть" : "Все даты") { showAll.toggle() }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Theme.accent)
                                .frame(minHeight: 44)
                        }
                    }
                }
                if let publisher = metadata.publisher {
                    if !dates.isEmpty || isOngoing { Divider() }
                    Label("Издатель: \(publisher)", systemImage: "building.2")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
        }
    }
}
