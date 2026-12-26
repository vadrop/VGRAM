"""Smoke contracts for the existing Settings toggle hiding the compose button only."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
PANEL = (ROOT / "submodules/TelegramUI/Components/Chat/ChatTextInputPanelNode/Sources/ChatTextInputPanelNode.swift").read_text(encoding="utf-8")


class HideComposeAIButtonTests(unittest.TestCase):
    def test_preference_gates_button_and_attachment_capsule_geometry(self):
        self.assertIn("return self.isAIEnabled && !VadoGramSettings.hideTelegramAI", PANEL)
        cap = PANEL.split("// AI-button visibility + capsule height", 1)[1].split("if let context = self.context", 1)[0]
        self.assertIn("var attachmentPillHeight: CGFloat = 40.0", cap)
        self.assertIn("if self.vgramShowsAIButton, inputHasNonWhitespaceText", cap)
        self.assertIn("if self.vgramShowsAIButton {", cap)
        self.assertIn("self.attachmentAIButton = nil", cap)
        self.assertIn("aiButton.button.removeFromSuperview()", cap)
        self.assertIn("aiButton.icon.removeFromSuperview()", cap)
        self.assertIn("aiButton.button.isUserInteractionEnabled = isAIButtonVisible", cap)

    def test_live_preference_refresh_and_native_rich_editor(self):
        observer = PANEL.split("self.vgramHideAISettingObserver = NotificationCenter", 1)[1].split("self.view.addSubview(self.glassBackgroundContainer)", 1)[0]
        self.assertIn("AyuGramSettings.didChange", observer)
        self.assertIn("guard self.vgramLastHideAISetting != hidden", observer)
        self.assertIn("self.requestLayout()", observer)
        self.assertIn("NotificationCenter.default.removeObserver(observer)", PANEL)
        self.assertIn("guard self.vgramShowsAIButton else { return }", PANEL)
        self.assertIn("guard self.enableRichTextInput && self.isAIEnabled else", PANEL)
