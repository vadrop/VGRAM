"""Ensure compact and expanded Live Activity surfaces share the tested fallback."""
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]
WIDGET = (ROOT / "Telegram/WidgetKitWidget/TodayViewController.swift").read_text("utf-8")
APP_ACTIVITY = (ROOT / "submodules/TelegramUI/Sources/VGRAMLiveLyrics.swift").read_text("utf-8")
BUILD = (ROOT / "Telegram/BUILD").read_text("utf-8")


class LiveLyricsWidgetTests(unittest.TestCase):
    def test_activity_content_state_remains_compatible(self):
        state = r"struct VGLineAttributes: ActivityAttributes\s*\{\s*struct ContentState: Codable, Hashable\s*\{([^}]+)\}"
        fields = lambda source: re.findall(r"var\s+(\w+)\s*:\s*(\w+)", re.search(state, source).group(1))
        self.assertEqual(fields(WIDGET), [("title", "String"), ("line", "String")])
        self.assertEqual(fields(APP_ACTIVITY), fields(WIDGET))

    def test_widget_surfaces_use_fallback(self):
        lyrics = WIDGET.split("struct VGLiveLyrics: Widget", 1)[1].split("@main", 1)[0]
        self.assertEqual(lyrics.count("VGLiveLyricsPresentation(title: context.state.title, line: context.state.line, isStale: context.isStale)"), 2)
        self.assertNotIn("context.isStale ?", lyrics)
        compact = lyrics.split("compactTrailing:", 1)[1].split("minimal:", 1)[0]
        self.assertIn("Text(verbatim: presentation.primaryText)", compact)
        self.assertIn(".lineLimit(1)", compact)
        self.assertIn(".truncationMode(.tail)", compact)
        self.assertIn("presentation.accessibilityText", compact)
        self.assertIn('Image(systemName: "music.note")', lyrics.split("minimal:", 1)[1])
        self.assertIn('presentation.accessibilityText', lyrics.split("minimal:", 1)[1])
        self.assertIn("if let line = presentation.line", lyrics)
        self.assertIn(".lineLimit(2)", lyrics)

    def test_widget_registered_and_built(self):
        self.assertIn("if #available(iOSApplicationExtension 16.2, iOS 16.2, *) { VGLiveLyrics() }", WIDGET)
        self.assertIn('"WidgetKitWidget/**/*.swift"', BUILD)
        self.assertIn("<key>NSSupportsLiveActivities</key>", BUILD)


if __name__ == "__main__":
    unittest.main()
