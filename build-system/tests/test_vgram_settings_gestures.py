from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
ITEMS = ROOT / "submodules/ItemListUI/Sources/Items"
HELP = (ITEMS / "VGRowHelpTap.swift").read_text(encoding="utf-8")
DISCLOSURE = (ITEMS / "ItemListDisclosureItem.swift").read_text(encoding="utf-8")
SWITCH = (ITEMS / "ItemListSwitchItem.swift").read_text(encoding="utf-8")
FAVORITE = (ROOT / "Swiftgram/SGSettingsUI/Sources/VGFavorite.swift").read_text(encoding="utf-8")
SG = (ROOT / "Swiftgram/SGItemListUI/Sources/SGItemListUI.swift").read_text(encoding="utf-8")
RICH = (ROOT / "Swiftgram/SGSettingsUI/Sources/VadoGramList.swift").read_text(encoding="utf-8")


class VGRAMSettingsGestures(unittest.TestCase):
    def test_single_touch_does_not_wait_for_a_second_tap(self):
        self.assertEqual(HELP.count("let single = UITapGestureRecognizer"), 1)
        self.assertNotIn("numberOfTapsRequired = 2", HELP)
        self.assertIn("single.require(toFail: hold)", HELP)
        self.assertIn("class VGRowDescriptionPress: UILongPressGestureRecognizer", HELP)
        # Releasing a short touch fails a UIKit long press immediately.
        # No timer, dispatch-after or extra double-tap recognizer may gate the row.
        self.assertNotIn("DispatchQueue", HELP)
        self.assertNotIn("Timer(", HELP)

    def test_hold_is_once_on_began_and_scroll_displacement_cancels(self):
        primary = HELP.split("func activate(_ recognizer:", 1)[1].split("@objc", 1)[0]
        hold = HELP.split("func toggleHelp(_ recognizer:", 1)[1].split("@objc", 1)[0]
        self.assertIn("recognizer.state == .ended", primary)
        self.assertNotIn("self.help?()", primary)
        self.assertIn("recognizer.state == .began", hold)
        self.assertNotIn("self.primary?()", hold)
        self.assertIn("hold.allowableMovement = 10.0", HELP)
        self.assertIn("hold.cancelsTouchesInView = true", HELP)
        self.assertNotIn("shouldRecognizeSimultaneouslyWith", HELP)
        self.assertIn("removeGestureRecognizer(hold)", HELP)

    def test_controls_and_disclosures_have_one_primary_owner(self):
        self.assertIn("if vgDetailAction != nil { self.selectable = false }", DISCLOSURE)
        self.assertIn("self.action != nil && self.enabled && self.vgHelp == nil", SWITCH)
        self.assertIn("item.enableInteractiveChanges && item.vgHelp == nil", SWITCH)
        self.assertIn("strongSelf.switchGestureNode.isHidden = item.vgHelp != nil", SWITCH)
        self.assertIn("_ = strongSelf?.activateArea.activate?()", SWITCH)
        self.assertIn("item.action?()", DISCLOSURE)
        self.assertIn("args.toggle(id, !value)", RICH)
        self.assertEqual(SG.count("vgFavorite: favorite)"), 3)

    def test_favorite_action_does_not_compete_with_help_or_primary_tap(self):
        self.assertIn("if vgRowHasDescriptionGesture(node.view) { return }", FAVORITE)
        self.assertIn("let favorite = self.favorite", HELP)
        self.assertIn("view.isDescendant(of: button)", HELP)
        self.assertIn("for: .touchUpInside", HELP)
        self.assertIn("UIAccessibilityCustomAction(name: favorite.name()", HELP)
        self.assertIn("vgFavorite != nil ? 44.0 : 0.0", DISCLOSURE)
        self.assertIn("vgFavorite != nil ? 44.0 : 0.0", SWITCH)
        self.assertIn("self.favoriteButton?.removeFromSuperview()", HELP)
        self.assertIn("accessibilityCustomActions = nil", HELP)
