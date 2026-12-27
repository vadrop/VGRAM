"""Static and synthetic contracts for the actual custom UIKit settings buttons."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "Swiftgram/SGSettingsUI/Sources"
PRESS = (UI / "VGSettingsPressFeedback.swift").read_text(encoding="utf-8")
PICKER = (UI / "VGThemePickerController.swift").read_text(encoding="utf-8")
HELP = (ROOT / "submodules/ItemListUI/Sources/Items/VGRowHelpTap.swift").read_text(encoding="utf-8")


class UIKitPressTests(unittest.TestCase):
    def test_native_tracking_is_visual_only_and_clears_all_exit_paths(self):
        self.assertIn("class VGSettingsPressButton: UIButton", PRESS)
        self.assertIn("override var isHighlighted: Bool", PRESS)
        self.assertIn("pressedLayer.opacity = pressed ? 1 : 0", PRESS)
        self.assertIn("layer.insertSublayer(pressedLayer, at: 0)", PRESS)
        self.assertIn("pressedLayer.cornerRadius = layer.cornerRadius", PRESS)
        self.assertIn("pressedLayer.cornerCurve = layer.cornerCurve", PRESS)
        self.assertIn("pressedLayer.maskedCorners = layer.maskedCorners", PRESS)
        self.assertIn("pressedLayer.removeAnimation(forKey:", PRESS)
        self.assertIn("!UIAccessibility.isReduceMotionEnabled", PRESS)
        for name in ("cancelTracking", "didMoveToWindow"):
            block = PRESS.split("override func " + name, 1)[1].split("override func", 1)[0]
            self.assertIn("clearPress()", block)
        for condition in ("!isEnabled", "isHidden", "!pressFeedbackEnabled"):
            self.assertIn(condition, PRESS)
        self.assertNotIn("addGestureRecognizer", PRESS)
        self.assertNotIn("addTarget", PRESS)
        self.assertNotIn("sendActions", PRESS)

    def test_light_dark_and_colored_controls_preserve_content_and_contrast(self):
        self.assertIn("color.resolvedColor(with: traitCollection)", PRESS)
        self.assertIn("traitCollection.userInterfaceStyle == .dark", PRESS)
        self.assertIn("dark ? 0.13 : 0.10", PRESS)
        # Synthetic examples of the helper's contrast overlay. No title/label
        # pixels are composited because pressedLayer is behind the content.
        def blend(base, dark):
            alpha = 0.13 if dark else 0.10
            target = 255 if dark else 0
            return tuple(round((1 - alpha) * c + alpha * target) for c in base)
        self.assertEqual(blend((22, 22, 22), True), (52, 52, 52))
        self.assertEqual(blend((250, 250, 250), False), (225, 225, 225))
        self.assertTrue(all(a > b for a, b in zip(blend((3, 35, 48), True), (3, 35, 48))))
        self.assertTrue(all(a < b for a, b in zip(blend((217, 190, 238), False), (217, 190, 238))))

    def test_palette_and_icon_tiles_share_pressed_state_without_changing_selection(self):
        self.assertIn("class VGStoneButton: VGSettingsPressButton", PICKER)
        self.assertGreaterEqual(PICKER.count("VGStoneButton(frame:"), 3)
        self.assertIn("palette.itemHighlightedBackgroundColor", PICKER)
        self.assertIn("b.isSelected = hero", PICKER)
        self.assertIn("b.accessibilityTraits.insert(.selected)", PICKER)
        self.assertIn("self.changeIcon(id)", PICKER)
        self.assertIn("VGSettingsPressScrollView(frame: .zero)", PICKER)
        self.assertIn("delaysContentTouches = false", PRESS)
        self.assertIn("canCancelContentTouches = true", PRESS)
        self.assertIn("if current is UIButton { return true }", PRESS)
        self.assertIn("return super.touchesShouldCancel(in: view)", PRESS)

    def test_custom_action_buttons_and_favorite_keep_existing_single_actions(self):
        eq = (UI / "VGEqualizerController.swift").read_text()
        clock = (UI / "VGRAMGhostScheduleController.swift").read_text()
        news = (UI / "VGramWhatsNew.swift").read_text()
        self.assertIn("button.configurationUpdateHandler", eq)
        self.assertIn("button.isHighlighted ? 0.20 : 0.08", eq)
        self.assertIn("#selector(self.presetPressed(_:))", eq)
        self.assertIn("previewButton = VGSettingsPressButton", eq)
        for button, action in (("cancel", "cancelPressed"), ("save", "savePressed")):
            self.assertIn(f"let {button} = VGSettingsPressButton", clock)
            self.assertIn(f"#selector({action})", clock)
        self.assertIn("button.pressBackgroundColor = self.theme.actionSheet.itemHighlightedBackgroundColor", news)
        self.assertIn("class VGRowFavoritePressButton: UIButton", HELP)
        self.assertIn("button.pressedColor = favoriteHighlightColor", HELP)
        self.assertIn("view.isDescendant(of: button)", HELP)
        self.assertIn("UIAccessibilityCustomAction(name: favorite.name()", HELP)


if __name__ == "__main__":
    unittest.main()
