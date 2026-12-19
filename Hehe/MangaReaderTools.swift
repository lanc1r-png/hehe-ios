import SwiftUI
import UIKit
import VisionKit
import Translation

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

/// Reuse one VisionKit analyzer, never start a second OCR operation while
/// a cancelled operation is still unwinding. No transcript or image cache.
@MainActor
private final class ReaderTextAnalyzer {
    static let shared = ReaderTextAnalyzer()
    private let analyzer = ImageAnalyzer()
    private var active: (id: UUID, task: Task<ImageAnalysis, Error>)?

    func analyze(_ image: UIImage) async throws -> ImageAnalysis {
        while let previous = active {
            try Task.checkCancellation()
            _ = await previous.task.result
            if active?.id == previous.id { active = nil }
        }
        try Task.checkCancellation()
        let id = UUID()
        let task = Task { @MainActor in
            try Task.checkCancellation()
            let span = ReaderDiagnostics.begin("LiveTextAnalysis")
            defer { ReaderDiagnostics.end("LiveTextAnalysis", span) }
            return try await self.analyzer.analyze(image, configuration: ImageAnalyzer.Configuration([.text]))
        }
        active = (id, task)
        defer { if active?.id == id { active = nil } }
        let result = try await withTaskCancellationHandler(operation: {
            try await task.value
        }, onCancel: {
            task.cancel()
        })
        try Task.checkCancellation()
        return result
    }
}

/// A dedicated text-selection sheet avoids installing text recognizers on
/// every reader cell or interfering with page swipes.
@MainActor
final class MangaLiveTextModel: ObservableObject {
    let interaction = ImageAnalysisInteraction()
    @Published var image: UIImage?
    @Published var scanning = true
    @Published var message: String?
    private var transcript = ""
    private var generation = UUID()

    var selectedOrAll: String {
        if #available(iOS 17.0, *) {
            let selected = interaction.selectedText
            return selected.isEmpty ? transcript : selected
        }
        // iOS 16 offers selection/copy via VisionKit's native context menu.
        // Our separate copy button can copy the recognized transcript.
        return transcript
    }

    func load(_ page: MangaPage) async {
        let token = UUID()
        generation = token
        image = nil
        transcript = ""
        interaction.analysis = nil
        scanning = true
        message = nil
        defer {
            if generation == token && !Task.isCancelled { scanning = false }
        }
        guard let img = await MangaImageStore.shared.image(for: page), !Task.isCancelled, generation == token else {
            if !Task.isCancelled && generation == token { message = "Изображение недоступно." }
            return
        }
        image = img
        guard ImageAnalyzer.isSupported else {
            message = "Live Text не поддерживается этим устройством."
            return
        }
        do {
            let analysis = try await ReaderTextAnalyzer.shared.analyze(img)
            guard !Task.isCancelled, generation == token else { return }
            transcript = analysis.transcript
            interaction.analysis = analysis
            interaction.preferredInteractionTypes = .textSelection
            if transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                message = "Текст на изображении не распознан."
            }
        } catch {
            if !Task.isCancelled && generation == token { message = "Не удалось распознать текст: \(error.localizedDescription)" }
        }
    }
}

struct MangaLiveTextImage: UIViewRepresentable {
    let image: UIImage
    let interaction: ImageAnalysisInteraction

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView(image: image)
        view.contentMode = .scaleAspectFit
        view.isUserInteractionEnabled = true
        view.addInteraction(interaction)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        if view.image !== image { view.image = image }
    }

    static func dismantleUIView(_ view: UIImageView, coordinator: ()) {
        for interaction in view.interactions where interaction is ImageAnalysisInteraction {
            view.removeInteraction(interaction)
        }
        view.image = nil
    }
}

struct MangaLiveTextSheet: View {
    let page: MangaPage
    @StateObject private var model = MangaLiveTextModel()
    @Environment(\.dismiss) private var dismiss
    @State private var translation = false
    @State private var text = ""
    @State private var copied = false

    @ViewBuilder private var translateButton: some View {
        if #available(iOS 17.4, *) {
            Button {
                text = model.selectedOrAll
                if !text.isEmpty { translation = true }
            } label: { Label("Перевести", systemImage: "translate") }
            .translationPresentation(isPresented: $translation, text: text)
            .disabled(model.scanning || model.selectedOrAll.isEmpty)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if model.scanning {
                    ProgressView("Распознавание текста…").padding(12)
                }
                if let message = model.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary).padding(10)
                }
                if let image = model.image {
                    GeometryReader { geo in
                        ScrollView {
                            MangaLiveTextImage(image: image, interaction: model.interaction)
                                .frame(width: geo.size.width,
                                       height: geo.size.width * image.size.height / max(image.size.width, 1))
                        }
                    }
                }
                HStack(spacing: 24) {
                    Button {
                        let value = model.selectedOrAll
                        guard !value.isEmpty else { return }
                        UIPasteboard.general.string = value
                        copied = true
                    } label: { Label(copied ? "Скопировано" : "Копировать", systemImage: "doc.on.doc") }
                    .disabled(model.scanning || model.selectedOrAll.isEmpty)
                    translateButton
                }
                .font(.subheadline.weight(.semibold))
                .padding(14)
            }
            .navigationTitle("Текст · стр. \(page.commentPage)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } } }
            .task(id: page.id) { await model.load(page) }
            .tint(Theme.accent)
        }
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
