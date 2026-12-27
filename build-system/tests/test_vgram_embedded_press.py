"""Contracts for embedded controls inside VGRAM's custom list items."""
from pathlib import Path
import unittest

SOURCES = Path(__file__).resolve().parents[2] / "Swiftgram/SGSettingsUI/Sources"


class EmbeddedPressTests(unittest.TestCase):
    def test_native_press_buttons_keep_their_original_actions(self):
        rows = {
            "AyuGramEqualizerItem.swift": ("resetButton = VGSettingsPressButton(frame: .zero)", "#selector(self.resetPressed)"),
            "AyuGramParticleDirectionItem.swift": ("reset = VGSettingsPressButton(frame: .zero)", "#selector(resetDirection)"),
            "AyuGramNftGridItem.swift": ("AyuGramNftPlaceholderView: VGSettingsPressButton", "#selector(self.placeholderPressed(_:))"),
            "AyuGramSettingsPreviews.swift": ("button = VGSettingsPressButton(frame: .zero)", "#selector(self.buttonPressed)"),
        }
        for file, (button, action) in rows.items():
            with self.subTest(file=file):
                code = (SOURCES / file).read_text()
                self.assertIn(button, code)
                self.assertIn(action, code)
                self.assertIn(".pressBackgroundColor = ", code)
                self.assertIn("itemHighlightedBackgroundColor", code)
        self.assertIn("feedbackEnabled: item.enabled && !reordering", (SOURCES / "AyuGramNftGridItem.swift").read_text())

    def test_floating_preview_keeps_single_original_tap_and_releases_press(self):
        preview = (SOURCES / "AyuGramSettingsPreviews.swift").read_text()
        tap = preview.split("class VGPreviewPressTap:", 1)[1].split("class AyuGramFloatingPreviewNode:", 1)[0]
        for event in ("touchesEnded", "touchesCancelled", "reset", "touchesMoved"):
            action = tap.split("override func " + event, 1)[1].split("override func", 1)[0]
            self.assertIn("pressChanged?(false)", action)
        self.assertIn("VGPreviewPressTap(target: self, action: #selector(self.tapped(_:)))", preview)
        self.assertNotIn("UITapGestureRecognizer(target: self, action: #selector(self.tapped(_:)))", preview)
        self.assertIn("override func didExitHierarchy()", preview)
        self.assertIn("self.card.backgroundColor = self.normalBackground", preview)
