@main
struct ReaderSettingsPresentationTests {
    static func main() {
        precondition(ReaderSettingsMode.allCases.map(\.rawValue) == ["auto", "pages", "scroll"])
        precondition(ReaderSettingsAnimation.allCases.map(\.rawValue) == ["slide", "fade", "book"])
        for own in [false, true] {
            for mode in ReaderSettingsMode.allCases {
                let write = ReaderSettingsPresentation.selecting(mode, own: own, global: "pages")
                precondition(write.title == mode.rawValue)
                precondition(write.global == (own ? "pages" : mode.rawValue))
                precondition(ReaderSettingsPresentation.mode(own: own, title: write.title, global: write.global) == mode)
                for detected in [false, true] {
                    let strip = ReaderSettingsPresentation.isStrip(mode: mode, detectedStrip: detected)
                    precondition(strip == (mode == .scroll || (mode == .auto && detected)))
                    let visible = ReaderSettingsSection.visible(strip: strip)
                    precondition(Set(visible).count == visible.count)
                    precondition(visible.contains(.automaticReading) == strip)
                    precondition(visible.contains(.image) && visible.contains(.gestures) && visible.contains(.screen) && visible.contains(.performance))
                }
            }
        }
        precondition(ReaderSettingsPresentation.mode(own: true, title: "unknown", global: "pages") == .auto)
        var options = MangaReaderOptions()
        for direction in ["ltr", "rtl"] {
            options.direction = direction
            for tap in ["edges", "wide", "center"] {
                options.tapMode = tap
                let zones = ReaderSettingsPresentation.tapZones(options: options)
                precondition(zones.left == options.tapDelta(0) && zones.right == options.tapDelta(1))
                if tap == "center" {
                    precondition(zones.edge == 0 && zones.left == 0 && zones.right == 0)
                } else {
                    precondition(zones.edge == (tap == "wide" ? 0.4 : 0.3))
                    precondition(options.tapDelta(zones.edge - 0.01) == zones.left)
                    precondition(options.tapDelta(zones.edge + 0.01) == 0)
                    precondition(options.tapDelta(1 - zones.edge + 0.01) == zones.right)
                }
            }
        }
        print("ReaderSettingsPresentationTests passed")
    }
}
