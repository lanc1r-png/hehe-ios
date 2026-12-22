import Foundation
import CoreGraphics

@main
struct ReaderVisionPolicyTests {
    static func main() throws {
        let w = 120, h = 180
        // Detail distributed over each simulated artwork panel; solid
        // monochrome areas should no longer count as separate frames.
        func textured(_ w: Int, _ h: Int) -> [UInt8] {
            (0..<(w*h)).map { i in
                let x=i%w,y=i/w
                return (x*73+y*131+x*y*17)%19<5 ? UInt8(145) : UInt8(190)
            }
        }
        var pixels = textured(w,h)
        for y in 0..<h {
            for x in 0..<w where (57..<63).contains(x) || (87..<93).contains(y) {
                pixels[y*w+x] = 255
            }
        }
        let ltr = ReaderVisionPolicy.panels(pixels:pixels,width:w,height:h,rtl:false,aspect:1.5)
        let rtl = ReaderVisionPolicy.panels(pixels:pixels,width:w,height:h,rtl:true,aspect:1.5)
        precondition(ltr.rects.count == 4 && rtl.rects.count == 4)
        precondition(!ltr.usedFallback && !rtl.usedFallback)
        precondition(ltr.rects[0].midX < ltr.rects[1].midX)
        precondition(rtl.rects[0].midX > rtl.rects[1].midX)
        precondition(ltr.rects[0].midY < ltr.rects[2].midY)
        let dark = pixels.map { $0 == 255 ? UInt8(0) : $0 }
        precondition(ReaderVisionPolicy.panels(pixels:dark,width:w,height:h,rtl:false,aspect:1.5).rects.count == 4)
        var thin = textured(w,h)
        for x in 0..<w { thin[70*w+x]=0 }
        for y in 71..<h { thin[y*w+50+(y-71)/12]=0 }
        let thinResult=ReaderVisionPolicy.panels(pixels:thin,width:w,height:h,rtl:false,aspect:1.5)
        precondition(thinResult.rects.count >= 3 && !thinResult.usedFallback)
        // Uniform side margin, isolated thin border, one art region.
        var margin = [UInt8](repeating:255,count:w*h)
        let artwork=textured(w,h)
        for y in 0..<h {
            for x in 29..<92 { margin[y*w+x]=artwork[y*w+x] }
            margin[y*w+27]=0; margin[y*w+93]=0
        }
        let marginResult=ReaderVisionPolicy.panels(pixels:margin,width:w,height:h,rtl:false,aspect:1.5)
        precondition(marginResult.usedFallback && marginResult.rects == [ReaderVisionPolicy.unit])
        // A narrow strip of genuine ink must not be separated as a frame.
        var narrow=textured(w,h)
        for y in 0..<h { for x in 18..<22 { narrow[y*w+x]=255 } }
        let narrowResult=ReaderVisionPolicy.panels(pixels:narrow,width:w,height:h,rtl:false,aspect:1.5)
        precondition(narrowResult.usedFallback)
        // Slanted crops can overlap narrowly, but cannot recurse into that overlap.
        for r in thinResult.rects {
            precondition(r.width >= 0.21 && r.height >= 0.10)
        }
        precondition(thinResult.rects.count == 3)
        let a=CGRect(x:0,y:0,width:0.45,height:0.4)
        let b=CGRect(x:0.47,y:0,width:0.53,height:0.4)
        precondition(ReaderVisionPolicy.merged(a,b) == CGRect(x:0,y:0,width:1,height:0.4))
        precondition(ReaderVisionPolicy.merged(a,CGRect(x:0.7,y:0.7,width:0.2,height:0.2)) == nil)
        var balloon=[UInt8](repeating:90,count:w*h)
        for y in 20..<80 { for x in 20..<80 { balloon[y*w+x]=255 } }
        for y in [35,48,61] { for x in 34..<66 { balloon[y*w+x]=0 } }
        let p=CGPoint(x:0.42,y:0.27)
        let bubble=ReaderVisionPolicy.bubbleAt(p,pixels:balloon,width:w,height:h,hints:[])!
        precondition(bubble.contains(CGPoint(x:0.2,y:0.13)) && bubble.contains(CGPoint(x:0.6,y:0.42)))
        let full = ReaderVisionPolicy.panels(pixels:[UInt8](repeating:100,count:w*h),width:w,height:h,rtl:false,aspect:1.5)
        precondition(full.usedFallback && full.rects == [ReaderVisionPolicy.unit])
        let tall = ReaderVisionPolicy.fallback(aspect:12)
        precondition(tall.usedFallback && tall.rects.count > 1)
        precondition(tall.rects.first?.minY == 0 && abs((tall.rects.last?.maxY ?? 0)-1)<0.00001)
        for i in 1..<tall.rects.count { precondition(tall.rects[i].minY <= tall.rects[i-1].maxY) }
        precondition(ReaderVisionPolicy.fallback(aspect:1_000_000).rects.count <= 32)
        precondition(ReaderVisionPolicy.panels(pixels:[],width:100,height:100,rtl:true,aspect:1).usedFallback)
        let manual = ReaderVisionPolicy.manual(from:CGPoint(x:0.9,y:0.8),to:CGPoint(x:0.2,y:0.1))
        precondition(manual != nil && abs(manual!.minX-0.2)<0.001)
        precondition(ReaderVisionPolicy.manual(from:.zero,to:CGPoint(x:0.001,y:0.001)) == nil)
        let lines = [CGRect(x:0.12,y:0.15,width:0.18,height:0.04),
                     CGRect(x:0.13,y:0.20,width:0.16,height:0.04),
                     CGRect(x:0.70,y:0.62,width:0.16,height:0.04)]
        let bubbles = ReaderVisionPolicy.bubbles(lines)
        precondition(bubbles.count == 2)
        precondition(bubbles[0].contains(lines[0]) && bubbles[0].contains(lines[1]))
        precondition(ReaderVisionPolicy.hit(bubbles,at:CGPoint(x:0.2,y:0.21)) == 0)
        precondition(ReaderVisionPolicy.hit(bubbles,at:CGPoint(x:0.5,y:0.5)) == nil)
        precondition(ReaderVisionPolicy.bubbleFallback(at:CGPoint(x:0.98,y:0.98))!.maxX == 1)
        // Old settings contain no new optional keys and can be restored.
        let original=MangaReaderOptions()
        var dictionary=try JSONSerialization.jsonObject(with:JSONEncoder().encode(original)) as! [String:Any]
        for k in ["visionTools","visionMagnifier","visionPanels","visionBubbles","visionNavigator"] { dictionary[k]=nil }
        var prefs=try JSONDecoder().decode(MangaReaderOptions.self,from:JSONSerialization.data(withJSONObject:dictionary))
        precondition(prefs.hasVisionTools && prefs.magnifierEnabled && prefs.panelsEnabled && prefs.bubblesEnabled && prefs.navigatorEnabled)
        prefs.visionPanels=false
        precondition(!prefs.panelsEnabled && prefs.magnifierEnabled && prefs.hasVisionTools)
        prefs.visionTools=false
        precondition(!prefs.hasVisionTools && !prefs.bubblesEnabled)
        prefs.visionTools=true
        precondition(!prefs.panelsEnabled && prefs.bubblesEnabled)
        prefs.visionMagnifier=false; prefs.visionBubbles=false; prefs.visionNavigator=false
        precondition(!prefs.hasVisionTools)
        let roundTrip=try JSONDecoder().decode(MangaReaderOptions.self,from:JSONEncoder().encode(prefs))
        precondition(roundTrip == prefs)
        print("Reader Vision policy tests passed")
    }
}
