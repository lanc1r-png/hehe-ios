import Foundation
import CoreGraphics

/// Unit, top-left-origin image rectangles; preserve source reading direction.
enum ReaderVisionPolicy {
    static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
    static func clipped(_ rect: CGRect) -> CGRect? {
        guard rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite else { return nil }
        let r = rect.standardized.intersection(unit)
        return r.isNull || r.width < 0.015 || r.height < 0.015 ? nil : r
    }

    static func manual(from a: CGPoint, to b: CGPoint) -> CGRect? {
        clipped(CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y)))
    }

    static func ordered(_ input: [CGRect], rtl: Bool) -> [CGRect] {
        var remaining = input.compactMap(clipped).sorted { $0.minY < $1.minY }
        var result: [CGRect] = []
        while let first = remaining.first {
            let limit = first.minY + min(0.12, first.height * 0.35)
            let row = remaining.filter { $0.minY <= limit }
            result += row.sorted { rtl ? $0.midX > $1.midX : $0.midX < $1.midX }
            remaining.removeAll { $0.minY <= limit }
        }
        return result
    }

    struct PanelResult {
        let rects: [CGRect]
        let usedFallback: Bool
    }

    /// Conservative recursive separation by nearly solid light/dark gutters.
    /// No claimed semantic panel detector: irregular pages remain selectable manually.
    static func panels(pixels: [UInt8], width: Int, height: Int, rtl: Bool, aspect: CGFloat) -> PanelResult {
        guard width >= 24, height >= 24, width <= 640, height <= 1024,
              pixels.count == width * height else { return fallback(aspect: aspect) }
        struct Region { let x: Int; let y: Int; let w: Int; let h: Int }
        struct Cut { let start: Int; let end: Int; let horizontal: Bool; let weight: Double }
        func bestCut(_ r: Region, horizontal: Bool) -> Cut? {
            let count = horizontal ? r.h : r.w
            let span = horizontal ? r.w : r.h
            let margin = max(8, Int(Double(count) * 0.14))
            guard count > margin * 2 + 3, span >= 24 else { return nil }
            var runStart: Int? = nil
            var best: Cut?
            func evaluate(_ a: Int, _ b: Int) {
                let thickness = b - a
                guard thickness >= max(2, count / 160), a >= margin, count-b >= margin,
                      thickness <= count / 2 else { return }
                let candidate = Cut(start: a, end: b, horizontal: horizontal,
                                    weight: Double(thickness) / Double(count) + (horizontal ? 0.025 : 0))
                if candidate.weight > (best?.weight ?? -1) { best = candidate }
            }
            for i in margin..<(count-margin) {
                var light = 0, dark = 0
                for j in 0..<span {
                    let x = horizontal ? r.x+j : r.x+i
                    let y = horizontal ? r.y+i : r.y+j
                    let p = pixels[y*width+x]
                    if p >= 242 { light += 1 }
                    if p <= 13 { dark += 1 }
                }
                let solid = max(light, dark) * 100 >= span * 97
                if solid {
                    if runStart == nil { runStart = i }
                } else if let a = runStart {
                    evaluate(a,i); runStart = nil
                }
            }
            if let a = runStart { evaluate(a, count-margin) }
            return best
        }
        func ink(_ r: Region) -> Bool {
            let step = max(1, min(r.w,r.h)/40)
            var lo: UInt8 = 255, hi: UInt8 = 0
            for y in stride(from: r.y, to: r.y+r.h, by: step) {
                for x in stride(from: r.x, to: r.x+r.w, by: step) {
                    let p = pixels[y*width+x]; lo = min(lo,p); hi = max(hi,p)
                    if Int(hi)-Int(lo) > 35 { return true }
                }
            }
            // Flat-color panels may be legitimate; treat a non-extreme solid as content.
            return lo > 15 && hi < 240
        }
        func normalized(_ r: Region) -> CGRect {
            CGRect(x: CGFloat(r.x)/CGFloat(width), y: CGFloat(r.y)/CGFloat(height),
                   width: CGFloat(r.w)/CGFloat(width), height: CGFloat(r.h)/CGFloat(height))
        }
        func split(_ r: Region, depth: Int) -> [CGRect] {
            guard depth < 5 else { return [normalized(r)] }
            let candidates = [bestCut(r,horizontal:true),bestCut(r,horizontal:false)].compactMap { $0 }.sorted { $0.weight > $1.weight }
            for c in candidates {
                let a: Region, b: Region
                if c.horizontal {
                    a = Region(x:r.x,y:r.y,w:r.w,h:c.start)
                    b = Region(x:r.x,y:r.y+c.end,w:r.w,h:r.h-c.end)
                } else {
                    a = Region(x:r.x,y:r.y,w:c.start,h:r.h)
                    b = Region(x:r.x+c.end,y:r.y,w:r.w-c.end,h:r.h)
                }
                if ink(a) && ink(b) {
                    let left = split(a,depth:depth+1), right = split(b,depth:depth+1)
                    return !c.horizontal && rtl ? right+left : left+right
                }
            }
            return [normalized(r)]
        }
        let found = split(Region(x:0,y:0,w:width,h:height),depth:0)
        return found.count > 1 ? PanelResult(rects:found,usedFallback:false) : fallback(aspect:aspect)
    }

    static func fallback(aspect: CGFloat) -> PanelResult {
        guard aspect.isFinite, aspect > 2.6 else { return PanelResult(rects:[unit], usedFallback:true) }
        let count = min(32,max(2,Int(min(32,ceil(aspect/1.7)))))
        let height = 1 / CGFloat(count)
        return PanelResult(rects:(0..<count).map { i in
            let y = max(0, CGFloat(i)*height-height*0.06)
            return CGRect(x:0,y:y,width:1,height:min(1-y,height*1.12))
        },usedFallback:true)
    }

    /// Vision rectangles describe text geometry, not bubble boundaries. Merge
    /// close lines, then conservatively pad; user may select a custom rectangle.
    static func bubbles(_ lines: [CGRect]) -> [CGRect] {
        var groups: [CGRect] = []
        for line in lines.prefix(180).compactMap(clipped).sorted(by: { $0.minY < $1.minY }) {
            var combined = line
            var i = 0
            while i < groups.count {
                let g = groups[i]
                let overlap = min(combined.maxX,g.maxX)-max(combined.minX,g.minX)
                let gap = max(0,max(combined.minY,g.minY)-min(combined.maxY,g.maxY))
                if overlap > min(combined.width,g.width)*0.25 && gap < min(0.028,max(combined.height,g.height)*0.9) &&
                    combined.union(g).height < 0.40 {
                    combined = combined.union(groups.remove(at:i)); i = 0
                } else { i += 1 }
            }
            groups.append(combined)
        }
        return groups.compactMap { clipped($0.insetBy(dx:-max(0.018,$0.width*0.20), dy:-max(0.012,$0.height*0.25))) }
    }

    static func hit(_ rects: [CGRect], at point: CGPoint) -> Int? {
        rects.indices.filter { rects[$0].contains(point) }.min {
            rects[$0].width * rects[$0].height < rects[$1].width * rects[$1].height
        }
    }

    static func bubbleFallback(at p: CGPoint) -> CGRect? {
        clipped(CGRect(x:p.x-0.18,y:p.y-0.10,width:0.36,height:0.20))
    }
}
