import XCTest
@testable import YumeCore

final class DesignTokensTests: XCTestCase {
    func testSurfaces() {
        for native in [true, false] { for reduced in [true, false] { for contrast in [true, false] {
            let expected: YumeDesignTokens.Surface = reduced || contrast ? .opaque : (native ? .liquidGlass : .material)
            XCTAssertEqual(YumeDesignTokens.surface(nativeGlass: native, reduceTransparency: reduced, increasedContrast: contrast), expected)
        } } }
        XCTAssertGreaterThanOrEqual(YumeDesignTokens.touchTarget, 44)
    }
    func testAccentContrast() {
        XCTAssertEqual(YumeDesignTokens.accent(" #fFaBCC "), "FFABCC")
        XCTAssertEqual(YumeDesignTokens.accent("bad"), YumeDesignTokens.accentDefault)
        for value in ["000000", "FFFFFF", "FFFF00", "A87AFF", "FF5A5F", "777777"] {
            let l = YumeDesignTokens.luminance(hex: value)
            let ratio = YumeDesignTokens.darkInk(l) ? (l + 0.05) / 0.05 : 1.05 / (l + 0.05)
            XCTAssertGreaterThanOrEqual(ratio, 4.5)
        }
    }
    func testResponsiveColumnsAndSafeProgress() {
        XCTAssertEqual(YumeDesignTokens.discoveryColumns(contentWidth: 651), 1)
        XCTAssertEqual(YumeDesignTokens.discoveryColumns(contentWidth: 652), 2)
        XCTAssertEqual(YumeDesignTokens.discoveryColumns(contentWidth: 1920), 2)
        XCTAssertEqual(YumeDesignTokens.discoveryColumns(contentWidth: .nan), 1)
        XCTAssertEqual(YumeDesignTokens.columns(width: .greatestFiniteMagnitude, minimum: 20, gap: 5, maximum: 7), 7)
        XCTAssertGreaterThan(YumeDesignTokens.mobileCatalogMinimum(accessibility: true), YumeDesignTokens.mobileCatalogMinimum(accessibility: false))
        XCTAssertNil(YumeDesignTokens.progress(.nan))
        XCTAssertEqual(YumeDesignTokens.progress(2), 1)
        XCTAssertEqual(YumeDesignTokens.progress(-1), 0)
    }
}
