"""Integration contracts for VGRAM's two native peer profile implementations.

These checks cover production routing and data scope, not UIKit interaction on a device.
"""
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = ROOT / "submodules/TelegramUI/Components/PeerInfo"
def read(p):
    return p.read_text(encoding="utf-8")

class ProfileActionTests(unittest.TestCase):
    def setUp(self):
        self.helper = read(ROOT / "Swiftgram/SGSettingsUI/Sources/VGProfileChatActions.swift")
        self.old = read(HERE / "PeerInfoScreen/Sources/PeerInfoScreenPerformButtonAction.swift")
        self.v2 = read(HERE / "ProfileScreen/Sources/VGProfileExtras.swift")
        self.row = read(HERE / "PeerInfoScreen/Sources/PeerInfoProfileItems.swift")

    def test_both_native_more_builders_use_selected_chat_once(self):
        header = read(HERE / "ProfileScreen/Sources/ProfileScreenComponent.swift")
        self.assertIn("if case .more = kind", header)
        self.assertIn("vgProfileMoreMenuExtras(context: component.context", header)
        for code in (self.old, self.v2):
            self.assertEqual(code.count("vgProfileChatMenuItems("), 1)
            self.assertIn("peer: chatPeer, controller: controller, hide: vgHideChatFromList", code)
            self.assertIn("chatPeer = data.chatPeer", code)
            self.assertIn("data.threadData == nil, data.savedMessagesPeer == nil, data.sharedMediaPeer == nil", code)
            self.assertIn("import ChatListUI", code)

    def test_no_hidden_profile_leak_or_secret_chat_alias(self):
        gate = self.helper.split("public func vgOpenProfileDeletedChat", 1)[0]
        self.assertIn("!VadoGramSettings.hideModButton", gate)
        self.assertNotIn("allowsDeletedMessagePresentation", self.helper)
        self.assertIn("peer.id != context.account.peerId", gate)
        self.assertIn("case .user, .legacyGroup, .channel:", gate)
        self.assertIn("default:\n        return false", gate)
        self.assertIn("VadoGramSettings.hiddenChats(accountPeerId: owner).contains(id)", gate)
        self.assertIn('vadogram.chatLock.\\(owner)', gate)
        self.assertIn("guard !VadoGramSettings.hideModButton", self.v2)
        self.assertIn("let peer = data.chatPeer, vgProfileCanOpenDeletedChat", self.row)
        self.assertIn("vgOpenProfileDeletedChat(context: context, peer: peer, controller: controller)", self.row)

    def test_taps_recheck_protection_and_hide_is_non_destructive(self):
        self.assertIn("let afterDismiss", self.helper)
        after = self.helper.split("let afterDismiss", 1)[1].split("if let menu", 1)[0]
        self.assertIn("controller.viewIfLoaded?.window != nil", after)
        self.assertIn("vgProfileCanOpenDeletedChat(context: context, peer: peer)", after)
        self.assertIn("menu.dismiss(result: .dismissWithoutContent, completion: afterDismiss)", self.helper)
        self.assertIn("guard VadoGramSettings.hiddenChatsEnabled", self.helper)
        self.assertIn("hide(context, peer.id)", self.helper)
        self.assertIn("if succeeded {", self.helper)
        for operation in ("setChatHidden(", "updatePeerMuteSetting(", "deleteMessages(", "openLeavePeer(", "removeChat("):
            self.assertNotIn(operation, self.helper)

    def test_existing_journal_filters_by_account_selected_peer_and_deleted_kind(self):
        self.assertIn("vgJournalChatController(context: context, peerId: peer.id, title: peer.debugDisplayTitle, deletedOnly: true)", self.helper)
        self.assertIn("active.primary?.account.id == context.account.id", self.helper)
        mutator = read(ROOT / "submodules/ChatListUI/Sources/ChatContextMenus.swift")
        self.assertIn("public func vgHideChatFromList(context: AccountContext, peerId: EnginePeer.Id, completion: @escaping (Bool) -> Void)", mutator)
        contents = read(ROOT / "Swiftgram/SGSettingsUI/Sources/VGTrashChatContents.swift")
        self.assertIn("vgJournalBubbles(account: context.account, peerId: peerId, deletedOnly: deletedOnly", contents)
        storage = read(ROOT / "submodules/TelegramCore/Sources/TelegramEngine/SGMod/SGDeletedMessagesLog.swift")
        storage = storage.split("public func vgJournalBubbles(", 1)[1]
        self.assertIn("let postbox = account.postbox", storage)
        self.assertIn("let keys = deletedOnly ? [deletedKey] : [deletedKey, editedKey]", storage)
        self.assertIn("entry.messageId.peerId == peerId else { continue }", storage)
        self.assertNotIn("keepDeletedMessages =", self.helper)

if __name__ == "__main__":
    unittest.main()
