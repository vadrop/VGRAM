import Foundation

/// All Live Activity surfaces use the same title fallback, including an older
/// activity that provided an empty line or an ellipsis while waiting for lyrics.
struct VGLiveLyricsPresentation {
    let title: String
    let line: String?

    init(title: String, line: String, isStale: Bool) {
        let normalizedTitle = Self.normalized(title) ?? "VGRAM"
        self.title = normalizedTitle
        if !isStale, let normalizedLine = Self.normalized(line), normalizedLine != normalizedTitle {
            self.line = normalizedLine
        } else {
            self.line = nil
        }
    }

    var primaryText: String {
        return self.line ?? self.title
    }

    var accessibilityText: String {
        if let line = self.line {
            return "\(self.title). \(line)"
        }
        return self.title
    }

    private static func normalized(_ text: String) -> String? {
        let result = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return result.isEmpty || result == ":" || result == "\u{2026}" || result == "..." ? nil : result
    }
}
