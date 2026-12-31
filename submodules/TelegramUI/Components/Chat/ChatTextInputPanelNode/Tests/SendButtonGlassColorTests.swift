import XCTest
import UIKit
import Display
import ChatTextInputActionButtonsNode

final class SendButtonGlassColorTests: XCTestCase {
    func testThemeAccentsSurviveGlassAndHaveContrastingGlyphs() {
        for dark in [true, false] {
            for color in [UIColor.white, .black, UIColor(rgb: 0x0088ff), UIColor(rgb: 0x3e88f7), UIColor(rgb: 0x2ea6ff)] {
                XCTAssertEqual(bubblelessSendButtonGlassColor(accentColor: color, dark: dark).argb, color.argb)
            }
        }
        XCTAssertEqual(vgSendGlyphColor(on: .white).rgb, UIColor.black.rgb)
        XCTAssertEqual(vgSendGlyphColor(on: .black).rgb, UIColor.white.rgb)
        XCTAssertEqual(vgSendGlyphColor(on: UIColor(rgb: 0xfff185)).rgb, UIColor.black.rgb)
        XCTAssertEqual(vgSendGlyphColor(on: UIColor(rgb: 0x19203d)).rgb, UIColor.white.rgb)
    }

    // In slow mode the countdown is a ring just inside the button's frame: the glass stands 4pt in, as master's disc
    // shrinks, so the ring shows on the page around it.
    func testTheGlassLeavesTheSlowModeRingRoom() {
        let frame = CGRect(x: 3.0, y: 3.0, width: 40.0, height: 40.0)
        XCTAssertEqual(bubblelessSendButtonGlassFrame(backgroundFrame: frame, hasSlowmodeTimer: false), frame)
        XCTAssertEqual(bubblelessSendButtonGlassFrame(backgroundFrame: frame, hasSlowmodeTimer: true), CGRect(x: 7.0, y: 7.0, width: 32.0, height: 32.0))
    }

    func testAPickedAccentIsKept() {
        let orange = UIColor(rgb: 0xff9500)
        XCTAssertEqual(bubblelessSendButtonGlassColor(accentColor: orange, dark: false).argb, orange.argb)
    }
}
