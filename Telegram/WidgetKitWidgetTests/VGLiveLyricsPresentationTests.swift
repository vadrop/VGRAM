import XCTest
@testable import WidgetExtensionLib

final class VGLiveLyricsPresentationTests: XCTestCase {
    func testCurrentLineAndAccessibleTitle() {
        let presentation = VGLiveLyricsPresentation(title: "  Demo One  ", line: "  first\n second  ", isStale: false)
        XCTAssertEqual(presentation.title, "Demo One")
        XCTAssertEqual(presentation.line, "first second")
        XCTAssertEqual(presentation.primaryText, "first second")
        XCTAssertEqual(presentation.accessibilityText, "Demo One. first second")
    }

    func testStaleOrMissingLineUsesTrackTitle() {
        for (line, stale) in [("previous line", true), (" ", false), ("\n \t", false), ("\u{2026}", false), ("...", false), (":", false), ("Demo One", false)] {
            let presentation = VGLiveLyricsPresentation(title: "Demo One", line: line, isStale: stale)
            XCTAssertNil(presentation.line)
            XCTAssertEqual(presentation.primaryText, "Demo One")
            XCTAssertEqual(presentation.accessibilityText, "Demo One")
        }
    }

    func testMissingTrackNeverMakesEverySurfaceEmpty() {
        let empty = VGLiveLyricsPresentation(title: "\n", line: "", isStale: false)
        XCTAssertEqual(empty.primaryText, "VGRAM")
        XCTAssertEqual(empty.accessibilityText, "VGRAM")

        let current = VGLiveLyricsPresentation(title: "\n", line: "example line", isStale: false)
        XCTAssertEqual(current.title, "VGRAM")
        XCTAssertEqual(current.primaryText, "example line")
    }
}
