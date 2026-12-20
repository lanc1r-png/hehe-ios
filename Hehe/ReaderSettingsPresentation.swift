import Foundation

// Presentation choices use the existing persisted keys, not a second settings store.
enum ReaderSettingsMode: String, CaseIterable {
    case auto, pages, scroll
}

enum ReaderSettingsAnimation: String, CaseIterable {
    case slide, fade, book
}

enum ReaderSettingsSection: String, CaseIterable, Hashable {
    case image, gestures, screen, automaticReading, performance

    static func visible(strip: Bool) -> [Self] {
        strip ? [.image, .gestures, .screen, .automaticReading, .performance]
              : [.image, .gestures, .screen, .performance]
    }
}

struct ReaderSettingsPresentation {
    static func mode(own: Bool, title: String, global: String) -> ReaderSettingsMode {
        ReaderSettingsMode(rawValue: own ? title : global) ?? .auto
    }

    /// Auto stays in strip for an active seamless session, even if a neighbor
    /// has short pages. Both reader and settings use the same effective policy.
    static func automaticStrip(detectedStrip: Bool, seamlessEnabled: Bool, seamlessSession: Bool) -> Bool {
        detectedStrip || (seamlessEnabled && seamlessSession)
    }

    static func isStrip(mode: ReaderSettingsMode, detectedStrip: Bool) -> Bool {
        mode == .scroll || (mode == .auto && detectedStrip)
    }

    static func selecting(_ mode: ReaderSettingsMode, own: Bool, global: String) -> (title: String, global: String) {
        (mode.rawValue, own ? global : mode.rawValue)
    }

    // Diagram follows MangaReaderOptions.tapDelta: physical left, center, right.
    static func tapZones(options: MangaReaderOptions) -> (edge: CGFloat, left: Int, right: Int) {
        let edge: CGFloat = options.tapMode == "center" ? 0 : (options.tapMode == "wide" ? 0.4 : 0.3)
        return (edge, options.tapDelta(0), options.tapDelta(1))
    }
}
