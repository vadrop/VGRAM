import Foundation

// Runs on the macOS build host without ActivityKit or SwiftUI.
@main
struct VGLiveLyricsPresentationTests {
    static func main() {
        let current = VGLiveLyricsPresentation(title: "  Demo track  ", line: "first\n second", isStale: false)
        precondition(current.title == "Demo track")
        precondition(current.primaryText == "first second")
        precondition(current.accessibilityText == "Demo track. first second")
        for (line, stale) in [("previous line", true), ("", false), ("\n \t", false), ("\u{2026}", false), ("...", false), (":", false), (" Demo track ", false)] {
            let fallback = VGLiveLyricsPresentation(title: "Demo track", line: line, isStale: stale)
            precondition(fallback.line == nil)
            precondition(fallback.primaryText == "Demo track")
            precondition(fallback.accessibilityText == "Demo track")
        }
        let empty = VGLiveLyricsPresentation(title: "\t", line: "\n", isStale: false)
        precondition(empty.primaryText == "VGRAM")
        let foreignLine = "\u{65E5}\u{672C}\u{8A9E} \u{1F44B}\u{1F3FF}"
        let unknownTitle = VGLiveLyricsPresentation(title: "", line: foreignLine, isStale: false)
        precondition(unknownTitle.title == "VGRAM")
        precondition(unknownTitle.primaryText == foreignLine)
        print("Live Activity presentation: current line, title fallback, stale and missing data, multiline and Unicode text passed")
    }
}
