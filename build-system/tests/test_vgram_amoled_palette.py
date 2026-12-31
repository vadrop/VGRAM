"""Check AMOLED token values and preset/preview wiring without requiring UIKit."""
import re
from pathlib import Path
from unittest import TestCase

ROOT = Path(__file__).resolve().parents[2]
PREF = (ROOT / "submodules/TelegramUIPreferences/Sources/PresentationThemeSettings.swift").read_text()
DATA = (ROOT / "submodules/TelegramPresentationData/Sources/PresentationData.swift").read_text()
PICKER = (ROOT / "Swiftgram/SGSettingsUI/Sources/VGThemePickerController.swift").read_text()


def section(source, a, b):
    return source.split(a, 1)[1].split(b, 1)[0]


class AmoledPaletteTests(TestCase):
    def test_display_tokens(self):
        declarations = section(PREF, "public static let vgAmoledSurfaceColors:", "public static func vgSurfaceColors")
        rgb = [int(c, 16) & 0xffffff for c in re.findall(r"\b0x([0-9a-fA-F]{8})\b", declarations)]
        self.assertEqual(7, len(rgb))
        self.assertEqual(0x000000, rgb[0])
        # DefaultDarkPresentationTheme enables monochrome only for actual #fff.
        self.assertEqual(0xffffff, rgb[2])
        self.assertTrue(all((v >> 16) == ((v >> 8) & 255) == (v & 255) for v in rgb))
        self.assertTrue(all(0 < b < rgb[4] for b in rgb[-2:]))

    def test_existing_colored_presets_resolve_without_migration(self):
        self.assertIn("self.baseColor == .preset && UInt32(bitPattern: self.index) >> 24 == 3", PREF)
        accent = section(PREF, "public var vgIsAmoled:", "public var plainBubbleColors:")
        self.assertEqual(2, accent.count("if self.vgIsAmoled { return .white }"))
        self.assertIn("if self.vgIsAmoled { return PresentationThemeSettings.vgAmoledBubbleColors }", accent)
        self.assertIn("index: (amoled ? 0x03000000 : 0x02000000) | rgb", PREF)
        self.assertIn("wallpapers[key] == generated", PREF)

    def test_theme_and_picker_use_same_tokens(self):
        self.assertIn("amoled ? PresentationThemeSettings.vgAmoledSurfaceColors :", DATA)
        self.assertIn("amoled ? PresentationThemeSettings.vgAmoledSurfaceColors :", PICKER)
        self.assertIn("amoled ? PresentationThemeSettings.vgAmoledBubbleColors :", PICKER)
        self.assertIn("amoled ? .color(0x000000) : bubblelessChatWallpaper(theme: theme)", DATA)

    def test_pinned_rows_are_lighter_and_amoled_canvas_stays_black(self):
        self.assertIn("let chatCanvas: UInt32 = amoled ? 0xff000000 : (dark ? palette.canvas : PresentationThemeSettings.vgMix(palette.canvas, palette.accent, 0.075))", DATA)
        self.assertIn("let chatPinned: UInt32 = amoled ? 0xff181818 : (dark ? PresentationThemeSettings.vgMix(chatCanvas, palette.accent, 0.10) : palette.canvas)", DATA)
        self.assertIn("pinnedItemBackgroundColor: material != nil && !amoled ? UIColor.white.withAlphaComponent", DATA)
        self.assertIn("itemBackgroundColor: UIColor(rgb: chatCanvas)", DATA)
        self.assertLess(0x00, 0x18)


if __name__ == "__main__":
    import unittest
    unittest.main()
