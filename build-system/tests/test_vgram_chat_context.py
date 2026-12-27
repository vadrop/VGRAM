"""Source integration and synthetic state tests for existing chat menu actions.

No network, user data or iOS runtime is needed for these host checks.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
CHAT = ROOT / "submodules/ChatListUI/Sources"
PROFILES = ROOT / "Swiftgram/SGSettingsUI/Sources/VGProfileChatActions.swift"
SETTINGS = ROOT / "Swiftgram/SGSimpleSettings/Sources/VadoGramSettings.swift"


def read(path):
    return path.read_text(encoding="utf-8")


class ChatContextRegressionTests(unittest.TestCase):
    def test_shared_menu_and_profile_actions(self):
        code = read(CHAT / "ChatContextMenus.swift")
        hidden = code.split("public func vgHideChatFromList(", 1)[1].split("public func chatContextMenuItems", 1)[0]
        self.assertIn("active.primary?.account.id == context.account.id", hidden)
        self.assertIn("info.0 != nil", hidden)
        self.assertIn("VadoGramSettings.hiddenChatsEnabled", hidden)
        self.assertIn("!VadoGramSettings.hideModButton", hidden)
        self.assertIn("accountPeerId = context.account.peerId.toInt64()", hidden)
        self.assertIn("VadoGramSettings.setChatHidden(accountPeerId: accountPeerId, peerId: peerId.toInt64(), hidden: true)", hidden)
        self.assertNotIn("deletePeerChat(", hidden)
        self.assertIn("if case .chatList = source, peerGroup != nil, !VadoGramSettings.hideModButton", code)
        self.assertIn("vgHideChatFromList(context: context, peerId: peerId", code)
        self.assertIn("context.sharedContext.canOpenVGDeletedChat(context: context, peer: peer)", code)
        self.assertIn("context.sharedContext.makeVGDeletedChatController(context: context, peer: peer)", code)
        self.assertIn('text: ru ? "Посмотреть удалённые сообщения" : "View deleted messages"', code)
        self.assertIn('return vgFilterMenu(items, menu: "chat")', code)
        self.assertIn("chatListController.deletePeerChat(peerId: peerId, joined: joined)", code)
        self.assertIn("!VadoGramSettings.hideModButton, isUnread", code)
        self.assertIn("!VadoGramSettings.hideModButton, !isCommunity, SGSimpleSettings.shared.ghostReadReceipts", code)

    def test_contact_eligibility_and_mute_scope_compile_regression(self):
        code = read(CHAT / "ChatContextMenus.swift")
        helper = code.split("private func chatContextMenuCanAddContact(", 1)[1].split("public func vgHideChatFromList(", 1)[0]
        for requirement in ("!isSavedMessages, !isContact", "case let .user(user) = peer",
                            "user.flags.contains(.isSupport)", "user.botInfo != nil", "user.isDeleted"):
            self.assertIn(requirement, helper)
        menu = code.split("public func chatContextMenuItems(", 1)[1].split("return vgFilterMenu(items, menu: ", 1)[0]
        self.assertIn("let canAddContact = chatContextMenuCanAddContact(", menu)
        self.assertNotIn("if !isSavedMessages, case let .user(peer)", menu)
        self.assertEqual(menu.count("let isMuted: Bool = chatContextMenuPeerIsMuted("), 1)
        self.assertEqual(menu.count("isRemovedFromTotalUnreadCount: isMuted"), 2)
        self.assertLess(menu.index("let isMuted: Bool"), menu.index("isRemovedFromTotalUnreadCount: isMuted"))
        self.assertLess(menu.index("let isMuted: Bool"), menu.index("text: isMuted ? strings.ChatList_Context_Unmute"))
        self.assertNotIn("let isMuted = chatContextMenuPeerIsMuted(", menu)

    def test_journal_routes_existing_account_peer_only(self):
        code = read(ROOT / "submodules/TelegramUI/Sources/SharedAccountContext.swift")
        archive = code.split("public func makeVGDeletedChatController", 1)[1].split("public func vgOpenFeed", 1)[0]
        self.assertIn("guard self.canOpenVGDeletedChat(context: context, peer: peer)", archive)
        self.assertIn("SGSettingsUI.vgJournalChatController(context: context, peerId: peer.id", archive)
        self.assertIn("deletedOnly: true", archive)
        p = read(PROFILES)
        self.assertIn("!VadoGramSettings.hideModButton", p)
        self.assertIn("context.account.peerId.toInt64()", p)

    def test_hidden_is_not_pending_deletion(self):
        node = read(CHAT / "Node/ChatListNode.swift")
        entries = read(CHAT / "Node/ChatListNodeEntries.swift")
        controller = read(CHAT / "ChatListController.swift")
        self.assertIn("public var vgHiddenPeerIds: Set<Int64>?", node)
        self.assertIn("if lhs.vgHiddenPeerIds != rhs.vgHiddenPeerIds", node)
        self.assertIn("if !areFoundPeerArraysEqual(lhs.foundPeers, rhs.foundPeers)", node)
        self.assertIn("self?.vgRefreshHiddenChats()", node)
        self.assertIn("self.vgRefreshHiddenChats()", node)
        self.assertIn("VadoGramSettings.hiddenChats(accountPeerId: self.context.account.peerId.toInt64())", node)
        self.assertIn("state.vgHiddenPeerIds = hiddenPeerIds", node)
        self.assertIn("NotificationCenter.default.removeObserver(observer)", node)
        self.assertIn("if let hidden = state.vgHiddenPeerIds", entries)
        self.assertIn("vgHiddenPeerIds.contains(peerId.toInt64())", entries)
        self.assertIn("groupReference.items.filter { !vgHiddenPeerIds.contains($0.peer.peerId.toInt64()) }", entries)
        self.assertIn("groupReference.topMessage.flatMap { vgHiddenPeerIds.contains($0.id.peerId.toInt64()) ? nil : $0 }", entries)
        self.assertIn("state.selectedPeerIds.subtract(hiddenSelection)", node)
        self.assertNotIn("func vgHideChatNow(", controller)
        self.assertNotIn("func vgSyncHiddenChats(", controller)
        change = read(SETTINGS).split("public static func setChatHidden", 1)[1].split("public static var", 1)[0]
        self.assertIn("NotificationCenter.default.post(name: AyuGramSettings.didChange", change)

    def test_synthetic_account_switch_toggle_and_pending_deletion(self):
        # The rendering state contract: hidden ids are separate from Undo and
        # scoped by the node's account, not whichever account opened first.
        saved = {101: {9, 42}, 202: {11}}
        temp_deletions = {42}
        peers = {9, 11, 42, 70}
        def visible(account, enabled):
            hidden = saved[account] if enabled else set()
            return peers - hidden - temp_deletions
        self.assertEqual(visible(101, True), {11, 70})
        self.assertEqual(visible(202, True), {9, 70})
        self.assertEqual(visible(101, False), {9, 11, 70})
        self.assertEqual(visible(101, True), {11, 70})
        saved[101].remove(9)
        self.assertEqual(visible(101, True), {9,11,70})
        self.assertEqual(visible(202, True), {9,70})


if __name__ == "__main__":
    unittest.main()