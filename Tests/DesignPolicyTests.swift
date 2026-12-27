import Foundation

@main
struct DesignPolicyTests {
    static func main() {
        precondition(YumeDesign.control >= 44 && YumeDesign.search >= YumeDesign.control)
        precondition(YumeDesign.primary >= YumeDesign.search)
        precondition(YumeDesign.pressScale(pressed: true, reduceMotion: true) == 1)
        precondition(YumeDesign.pressScale(pressed: false, reduceMotion: false) == 1)
        precondition(YumeDesign.pressScale(pressed: true, reduceMotion: false) < 1)
        precondition(YumeDesign.profileShield(at: 100) == YumeDesign.profileShield(at: 0))
        precondition(YumeDesign.profileShield(at: -22) > YumeDesign.profileShield(at: 0))
        precondition(YumeDesign.profileShield(at: -44) == 1)
        precondition(YumeDesign.profileShield(at: -2000) == 1)
        for r in stride(from: 0, through: 255, by: 17) {
            for g in stride(from: 0, through: 255, by: 17) {
                for b in stride(from: 0, through: 255, by: 17) {
                    let light = YumeDesign.luminance(Double(r)/255, Double(g)/255, Double(b)/255)
                    let ratio = YumeDesign.darkInk(light) ? (light + 0.05)/0.05 : 1.05/(light + 0.05)
                    precondition(ratio >= 4.5)
                }
            }
        }
        precondition(YumeDesign.darkInk(YumeDesign.luminance(1,1,0)))
        precondition(!YumeDesign.darkInk(YumeDesign.luminance(0,0,0)))
        print("Design controls and 4096 sRGB samples passed")
    }
}
