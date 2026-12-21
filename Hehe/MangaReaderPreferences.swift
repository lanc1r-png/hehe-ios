import Foundation

/// New preferences are stored separately from the legacy global keys. The optional
/// title override permits decoding backups made before this update.
struct MangaReaderOptions: Codable, Equatable {
    var direction = "ltr"
    var crop = false
    var fit = "screen"
    var doubleTap = true
    var doubleTapScale = 2.6
    var tapMode = "edges"
    var orientation = "auto"
    var keepAwake = true
    var stripWidth = 100.0
    var stripGap = 0.0
    var immersive = true
    // Compact counter belongs to the default reading experience; persisted opt-outs remain valid.
    var showProgress = true
    var prefetch = "balanced"
    // Optional keys preserve decoding of existing complete v1 preferences.
    var seamlessChapters: Bool? = nil
    var inlineStripZoom: Bool? = nil
    var doublePages: Bool? = nil

    // Optional keys preserve complete v1 backups and per-title overrides.
    var visionTools: Bool? = nil
    var visionMagnifier: Bool? = nil
    var visionPanels: Bool? = nil
    var visionBubbles: Bool? = nil
    var visionNavigator: Bool? = nil

    var visionEnabled: Bool { visionTools ?? true }
    var magnifierEnabled: Bool { visionEnabled && (visionMagnifier ?? true) }
    var panelsEnabled: Bool { visionEnabled && (visionPanels ?? true) }
    var bubblesEnabled: Bool { visionEnabled && (visionBubbles ?? true) }
    var navigatorEnabled: Bool { visionEnabled && (visionNavigator ?? true) }
    var hasVisionTools: Bool { magnifierEnabled || panelsEnabled || bubblesEnabled || navigatorEnabled }

    var seamlessEnabled: Bool { seamlessChapters ?? false }
    var inlineZoomEnabled: Bool { inlineStripZoom ?? false }
    var spreadsEnabled: Bool { doublePages ?? false }

    var rtl: Bool { direction == "rtl" }
    var widthFactor: CGFloat { CGFloat(min(max(stripWidth.isFinite ? stripWidth : 100, 50), 100) / 100) }
    var gap: CGFloat { CGFloat(min(max(stripGap.isFinite ? stripGap : 0, 0), 24)) }
    var zoom: CGFloat { CGFloat(min(max(doubleTapScale.isFinite ? doubleTapScale : 2.6, 1.5), 4)) }

    func tapDelta(_ x: CGFloat) -> Int {
        guard tapMode != "center" else { return 0 }
        let edge: CGFloat = tapMode == "wide" ? 0.4 : 0.3
        let delta = x < edge ? -1 : (x > 1 - edge ? 1 : 0)
        return rtl ? -delta : delta
    }

    /// Keep long decoded images bounded; the extra window uses the existing disk cache.
    func decodedAhead(strip: Bool) -> Int {
        switch prefetch {
        case "off": return 0
        case "light": return 1
        default: return strip ? 1 : 3
        }
    }

    func diskAhead(cellular: Bool, count: Int) -> Int {
        switch prefetch {
        case "off": return 0
        case "light": return 3
        case "extended": return cellular ? 12 : count
        default: return cellular ? 12 : min(count, 20)
        }
    }
}

struct MangaTitlePrefs: Codable, Equatable {
    var enabled = false
    var anim = "slide"
    var autoBG = false
    var autoNext = true
    var speed = 60.0
    var dim = 0.0
    var warm = 0.0
    var gray = false
    var advanced: MangaReaderOptions? = nil
}
