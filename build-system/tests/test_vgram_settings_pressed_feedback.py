from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
ITEMS = ROOT / "submodules/ItemListUI/Sources/Items"
HELP = (ITEMS / "VGRowHelpTap.swift").read_text(encoding="utf-8")
DISCLOSURE = (ITEMS / "ItemListDisclosureItem.swift").read_text(encoding="utf-8")
SWITCH = (ITEMS / "ItemListSwitchItem.swift").read_text(encoding="utf-8")
CONTROL = (ROOT / "Swiftgram/SGItemListUI/Sources/SGItemListUI.swift").read_text(encoding="utf-8")


class VGRAMSettingsPressedFeedback(unittest.TestCase):
    def test_touch_down_uses_existing_recognizer_without_tap_delay(self):
        self.assertIn("class VGRowDescriptionPress: UILongPressGestureRecognizer", HELP)
        self.assertEqual(HELP.count("let single = UITapGestureRecognizer"), 1)
        self.assertIn("single.require(toFail: hold)", HELP)
        self.assertIn("hold.minimumPressDuration = 0.42", HELP)
        self.assertNotIn("numberOfTapsRequired = 2", HELP)
        began = HELP.split("override func touchesBegan", 1)[1].split("override func touchesMoved", 1)[0]
        self.assertIn("self.pressedFeedback.begin(at: touch.location", began)
        self.assertIn("self.state == .possible", began)

    def test_release_move_cancel_and_reuse_clear_press(self):
        self.assertIn("self.pressedFeedback.move(to: touch.location", HELP)
        self.assertIn("hypot(point.x - origin.x, point.y - origin.y) > allowableMovement", HELP)
        ended = HELP.split("override func touchesEnded", 1)[1].split("override func touchesCancelled", 1)[0]
        self.assertIn("self.releasePressedFeedback(animated: true)", ended)
        cancelled = HELP.split("override func touchesCancelled", 1)[1].split("override func reset", 1)[0]
        self.assertIn("self.releasePressedFeedback(animated: false)", cancelled)
        reset = HELP.split("override func reset()", 1)[1].split("func releasePressedFeedback", 1)[0]
        self.assertIn("self.releasePressedFeedback(animated: false)", reset)
        self.assertIn("self.highlight?(false, .zero, false)", HELP)
        self.assertIn("self.hold?.releasePressedFeedback(animated: true)\n        self.help?()", HELP)

    def test_native_rows_use_theme_corners_and_generation_safe_fade(self):
        for row in [DISCLOSURE, SWITCH]:
            self.assertIn("setHighlighted(highlighted && (strongSelf.item?.enabled ?? false)", row)
            self.assertIn("highlightedBackgroundNode.backgroundColor = item.presentationData.theme.list.itemHighlightedBackgroundColor", row)
            self.assertIn("itemListHasRoundedBlockLayout(params)", row)
            self.assertIn("width: max(0.0, params.width - params.leftInset - params.rightInset), height: contentSize.height", row)
            self.assertIn("cornersImage(item.presentationData.theme, top: hasTopCorners, bottom: hasBottomCorners", row)
            self.assertIn('highlightedBackgroundNode.layer.removeAnimation(forKey: "opacity")', row)
            self.assertIn("highlightedBackgroundGeneration == generation", row)
            self.assertIn("highlightedBackgroundNode.alpha = 0.0", row)

    def test_custom_control_uses_theme_pressed_background_and_rebind_cleanup(self):
        block = CONTROL.split("private final class VGControlSurface", 1)[1]
        self.assertIn("model.data.theme.list.itemHighlightedBackgroundColor", block)
        self.assertIn("self.backgroundColor = self.normalBackgroundColor", block)
        self.assertIn('self.layer.removeAnimation(forKey: "backgroundColor")', block)
        self.assertIn("self.showDetails = false", block)
        self.assertIn("clipsToBounds = true", block)
        self.assertNotIn("active ? 0.68 : 1", block)
