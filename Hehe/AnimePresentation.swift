import SwiftUI
import AVKit
import UIKit

/// Native video-first AirPlay picker; no private route-selection APIs.
struct AnimeVideoRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = true
        view.accessibilityLabel = "Выбрать экран AirPlay"
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = .label
        uiView.activeTintColor = UIColor(Theme.accent)
    }
}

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
            if let decoded {
                image = decoded
                return
            }
        }
        failed = true
    }
}
