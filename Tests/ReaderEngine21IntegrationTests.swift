import Foundation
import CoreGraphics

/// Deterministic cross-stage contracts; no network, UI or device emulation.
@main
struct ReaderEngine21IntegrationTests {
    static func main() throws {
        let sources = [2, 4, 8, 11, 15, 20]
        let ratios: [CGFloat] = [1.5, 1.4, 1.6, 0.8, 1.7, 1.5]
        let saved = ReadPos(c: 101, p: 0, b: 0, pct: 42, t: 1,
                            mangaFraction: 0.51, mangaSourcePage: 8)
        let restored = MangaStripPosition.restore(saved, sourcePages: sources)
        precondition(restored.page == 2 && restored.fraction == 0.51)

        let keys = sources.indices.map { ReaderStripKey(chapterID: 101, sourceIndex: $0) }
        let neighbor = sources.indices.map { ReaderStripKey(chapterID: 100, sourceIndex: $0) }
        let expanded = neighbor + keys
        let edits = ReaderStripEdits.between(old: keys, new: expanded)!
        precondition(edits.removed.isEmpty && edits.inserted == Array(neighbor.indices))
        let rebased = ReaderChapterWindow.rebase(.page(restored), old: keys, new: expanded, fallback: .init())
        guard case .page(let anchor) = rebased else { fatalError("anchor lost") }
        precondition(expanded[anchor.page] == keys[restored.page] && anchor.fraction == restored.fraction)

        let local = URL(fileURLWithPath: "/reader/offline/2.jpg")
        let remote = URL(string: "https://example.invalid/2.jpg")!
        precondition(ReaderImageFetchPolicy.ordered([remote, local, local], preferredHost: remote.host) == [local, remote])
        precondition(ReaderImageFetchPolicy.ordered([local], preferredHost: remote.host) == [local])
        precondition(!ReaderImageFetchPolicy.retryHTTP(404) && ReaderImageFetchPolicy.retryHTTP(503))
        precondition(ReaderImageFetchPolicy.remaining(start: 10, now: 70) == 0)

        var cases = 0
        for mode in ReaderSettingsMode.allCases {
            for detected in [false, true] {
                for seamless in [false, true] {
                    for session in [false, true] {
                        for own in [false, true] {
                            for rtl in [false, true] {
                                for animation in ReaderSettingsAnimation.allCases {
                                    for reduceMotion in [false, true] {
                                        for spread in [false, true] {
                                            for reduceTransparency in [false, true] {
                                                let automatic = ReaderSettingsPresentation.automaticStrip(
                                                    detectedStrip: detected, seamlessEnabled: seamless, seamlessSession: session)
                                                let choice = ReaderSettingsPresentation.selecting(mode, own: own, global: "auto")
                                                let effective = ReaderSettingsPresentation.mode(own: own, title: choice.title, global: choice.global)
                                                let strip = ReaderSettingsPresentation.isStrip(mode: effective, detectedStrip: automatic)
                                                precondition(strip == (mode == .scroll || (mode == .auto && (detected || (seamless && session)))))
                                                precondition(ReaderSettingsSection.visible(strip: strip).contains(.automaticReading) == strip)

                                                var opts = MangaReaderOptions()
                                                opts.direction = rtl ? "rtl" : "ltr"
                                                opts.doublePages = spread
                                                opts.seamlessChapters = seamless
                                                opts.prefetch = "extended"
                                                let original = opts
                                                let plan = ReaderSpreadPlan(ratios: ratios, enabled: !strip && opts.spreadsEnabled)
                                                let slot = plan.slot(for: restored.page)
                                                precondition(plan.slots[slot].contains(restored.page))
                                                let pagerMode = ReaderPagerMode(setting: animation.rawValue, reduceMotion: reduceMotion)
                                                precondition(pagerMode.rawValue == (reduceMotion && animation == .book ? "fade" : animation.rawValue))

                                                if !strip {
                                                    var pager = ReaderPagerState(shown: slot)
                                                    precondition(pager.beginInteractive())
                                                    let next = ReaderPagerState.neighbor(of: slot, forward: !rtl, rtl: rtl, count: plan.terminal + 1)!
                                                    precondition(pager.finishInteractive(actual: next, completed: false, requested: slot) == nil)
                                                    precondition(pager.shown == slot)
                                                    if pagerMode == .book {
                                                        let viewport = CGSize(width: 402, height: 844)
                                                        let images = plan.slots[slot].map { CGSize(width: 1000, height: 1000 * ratios[$0]) }
                                                        let rect = ReaderBookGeometry.surface(viewport: viewport, sizes: images, fit: opts.fit, scale: 3)
                                                        precondition(abs(rect.midX - viewport.width / 2) < 0.001)
                                                        precondition(abs(rect.midY - viewport.height / 2) < 0.001)
                                                        precondition(rect.width <= viewport.width && rect.height <= viewport.height)
                                                        var layout = ReaderBookLayoutState()
                                                        _ = layout.update(proposed: rect, viewport: viewport, transitioning: false, blocked: false)
                                                        precondition(layout.update(proposed: CGRect(origin: .zero, size: viewport), viewport: viewport,
                                                                                   transitioning: true, blocked: false) == rect)
                                                    }
                                                }

                                                var selection = ReaderCommentSelection(context: ReaderCommentContext(
                                                    chapterID: saved.c, pageNumbers: sources, initialPage: sources[restored.page])!)
                                                precondition(selection.postPage == saved.mangaSourcePage && selection.context.chapterID == saved.c)
                                                selection.move(by: 1)
                                                selection.setWholeChapter(true)
                                                precondition(selection.postPage == nil && selection.refreshPages == [11, 8])
                                                selection.setWholeChapter(false)
                                                precondition(selection.postPage == 11 && restored.fraction == 0.51)
                                                var generation = ReaderCommentGeneration()
                                                let old = generation.ticket
                                                generation.advance()
                                                let fresh = generation.ticket
                                                precondition(!generation.matches(old) && generation.matches(fresh))
                                                generation.advance()
                                                precondition(!generation.matches(fresh))

                                                let chrome = ReaderChromePolicy(nativeGlass: true, reduceTransparency: reduceTransparency, increasedContrast: true)
                                                precondition(chrome.surface == (reduceTransparency ? .opaque : .liquidGlass))
                                                for resource in [ReaderResourcePolicy.normal,
                                                    ReaderResourcePolicy(lowPower: true, thermal: .nominal, memoryWarning: false),
                                                    ReaderResourcePolicy(lowPower: false, thermal: .serious, memoryWarning: false),
                                                    ReaderResourcePolicy(lowPower: false, thermal: .nominal, memoryWarning: true)] {
                                                    let window = resource.prefetchWindow(current: restored.page, count: sources.count,
                                                        requestedDecoded: opts.decodedAhead(strip: strip),
                                                        requestedDisk: opts.diskAhead(cellular: false, count: sources.count), backwardWarm: true)
                                                    precondition(!(window.near + window.disk).contains(restored.page))
                                                    precondition(Set(window.near + window.disk).count == window.near.count + window.disk.count)
                                                    if resource.level == .pressure || resource.level == .constrained {
                                                        precondition(window.near.isEmpty && window.disk.isEmpty)
                                                    }
                                                }
                                                precondition(opts == original)
                                                cases += 1
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        let roundTrip = try JSONDecoder().decode(ReadPos.self, from: JSONEncoder().encode(saved))
        precondition(MangaStripPosition.restore(roundTrip, sourcePages: sources) == restored)
        print("ReaderEngine21IntegrationTests passed: \(cases) cross-stage cases")
    }
}
