"""Source integration checks for the chat-only presentation exceptions.

The Swift settings tests cover the persisted mask and its exception truth tables.
These checks guard the consumers and their re-render triggers. They do not
replace running the iOS interface on a device.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


def read(relative):
    return (ROOT / relative).read_text(encoding="utf-8")


class ChatPresentationIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.history = read("submodules/TelegramUI/Sources/ChatHistoryListNode.swift")
        self.entries = read("submodules/TelegramUI/Sources/ChatHistoryEntriesForView.swift")
        self.associated = read("submodules/AccountContext/Sources/ChatController.swift")
        self.presentation = read("submodules/TelegramPresentationData/Sources/ChatPresentationData.swift")
        self.status = read("submodules/TelegramUI/Components/Chat/ChatMessageDateAndStatusNode/Sources/ChatMessageDateAndStatusNode.swift")
        self.timestamp = read("submodules/TelegramUI/Components/Chat/ChatMessageDateAndStatusNode/Sources/StringForMessageTimestampStatus.swift")
        self.bubble = read("submodules/TelegramUI/Components/Chat/ChatMessageBubbleItemNode/Sources/ChatMessageBubbleItemNode.swift")

    def test_effective_visibility_refreshes_without_data_mutation(self):
        signal = self.history.split("private struct VGHistoryPresentationVisibility", 1)[1].split("enum ChatHistoryViewScrollPosition", 1)[0]
        self.assertIn("!VadoGramSettings.allowsDeletedMessagePresentation", signal)
        self.assertIn("!VadoGramSettings.allowsEditIndicatorPresentation", signal)
        self.assertIn("subscriber.putNext(.current)", signal)
        self.assertIn("AyuGramSettings.didChange", signal)
        self.assertIn("NotificationCenter.default.removeObserver(observer)", signal)
        self.assertIn("distinctUntilChanged", signal)
        self.assertNotIn("UserDefaults.standard.set", signal)
        self.assertNotIn("postbox", signal)
        self.assertIn("combineLatest(self.chatPresentationDataPromise.get(), vgHistoryPresentationVisibilitySignal(enabled: vgOrdinaryHistory))", self.history)

    def test_scope_and_normal_entries(self):
        self.assertIn("if case .default = source, mode == .bubbles, tag == nil, let peerId = chatLocation.peerId, peerId.namespace != Namespaces.Peer.SecretChat", self.history)
        self.assertIn("return .single(.unchanged)", self.history)
        self.assertIn("hideKeptDeletedMessages: nil, useNativeEditedMark: false", self.history)
        self.assertIn("vgHideKeptDeletedMessages: vgVisibility.hideKeptDeletedMessages", self.history)
        self.assertIn("let vgHideKeptDeleted = associatedData.vgHideKeptDeletedMessages ??", self.entries)
        self.assertIn("if vgHideKeptDeleted, message.attributes.contains(where: { $0 is SGDeletedMessageAttribute })", self.entries)
        self.assertIn("let messages = associatedData.vgHideKeptDeletedMessages == true ? sourceMessages.filter", self.entries)

    def test_diff_refresh_and_native_marker(self):
        self.assertIn("if lhs.vgHideKeptDeletedMessages != rhs.vgHideKeptDeletedMessages", self.associated)
        self.assertIn("withVGNativeEditedMark(visibility.useNativeEditedMark)", self.history)
        self.assertIn("vgUseNativeEditedMark: self.vgUseNativeEditedMark", self.presentation)
        self.assertIn("if associatedData.vgHideKeptDeletedMessages != true, SGSimpleSettings.shared.showDeletedBadge", self.timestamp)
        for surface in [self.status, self.bubble]:
            self.assertIn("vgUseNativeEditedMark ? 0 : VadoGramSettings.editedMarkStyle", surface)
            # Style zero must remain Telegram's native text-only label.
            style = surface.split("vgUseNativeEditedMark ? 0 : VadoGramSettings.editedMarkStyle", 1)[1].split("case 1:", 1)[0]
            self.assertIn("case 0:", style)
            self.assertIn("Conversation_MessageEditedLabel", style)
            self.assertNotIn(r"\u{E002}", style)


if __name__ == "__main__":
    unittest.main()
