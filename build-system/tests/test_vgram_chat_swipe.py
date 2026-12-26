"""Swipe policy regressions. Native fixture runs against the production Swift predicate on Xcode hosts."""
from pathlib import Path
import os
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
ROW = (ROOT / "submodules/ChatListUI/Sources/Node/ChatListItem.swift").read_text(encoding="utf-8")
UI = (ROOT / "Swiftgram/SGSettingsUI/Sources/SGSettingsController.swift").read_text(encoding="utf-8")
SETTINGS = (ROOT / "Swiftgram/SGSimpleSettings/Sources/SimpleSettings.swift").read_text(encoding="utf-8")
V2 = (ROOT / "submodules/TelegramUI/Components/ChatList/ChatListV2Screen/Sources/ChatListV2PageView.swift").read_text(encoding="utf-8")


class ChatSwipeTests(unittest.TestCase):
    def test_toggle_matches_existing_preference_and_notifies_without_restart(self):
        line = next(line for line in UI.splitlines() if "settingName: .disableDeleteChatSwipeOption," in line)
        self.assertIn("value: SGSimpleSettings.shared.disableDeleteChatSwipeOption,", line)
        self.assertIn("text: deleteSwipeTitle", line)
        self.assertIn("Hide Delete on swipe", UI)
        write = UI.split("case .disableDeleteChatSwipeOption:", 1)[1].split("case .", 1)[0]
        self.assertIn("disableDeleteChatSwipeOption = value", write)
        self.assertIn("post(name: SGSimpleSettings.chatSwipeOptionsDidChange", write)
        self.assertNotIn("askForRestart", write)
        self.assertIn("Keys.disableDeleteChatSwipeOption.rawValue: false,", SETTINGS)

    def test_all_swipe_layouts_and_voiceover_share_main_apply_filter(self):
        apply = ROW.split("// Apply the latest preference here", 1)[1].split("if !strongSelf.customAnimationInProgress", 1)[0]
        for options in ["peerLeftRevealOptions", "peerRevealOptions"]:
            self.assertIn(options + ".filter { vgAllowsChatSwipeAction($0.key, hideDelete: hideDelete) }", apply)
        self.assertIn("setRevealOptions((left: left, right: right)", apply)
        self.assertIn("customActionOptions = (left + right)", apply)
        self.assertNotIn("peerRevealOptions.removeLast()", ROW)
        self.assertIn("ListViewItemCoreListView)?.itemNode as? ChatListItemNode", V2)
        self.assertIn("subChatRevealOptions(subChatActions.trailingSwipe", ROW)
        self.assertIn("case let .custom(actions):", ROW)

    def test_remove_from_community_is_not_delete_chat(self):
        self.assertIn("RevealOptionKey.removeFromList.rawValue, title: item.presentationData.strings.ChatList_Remove", ROW)
        self.assertIn("case RevealOptionKey.delete.rawValue, RevealOptionKey.removeFromList.rawValue:", ROW)
        self.assertIn("key: RevealOptionKey.hidePsa.rawValue", ROW)

    def test_reused_and_already_revealed_rows_do_not_deliver_stale_deletion(self):
        self.assertIn("addObserver(forName: SGSimpleSettings.chatSwipeOptionsDidChange", ROW)
        self.assertIn("let self, let p = self.layoutParams", ROW)
        self.assertIn("NotificationCenter.default.removeObserver(observer)", ROW)
        dispatch = ROW.split("override public func revealOptionSelected(", 1)[1]
        self.assertLess(dispatch.index("vgAllowsChatSwipeAction(option.key"), dispatch.index("item.interaction.deletePeer("))
        self.assertLess(dispatch.index("return\n        }", dispatch.index("vgAllowsChatSwipeAction(option.key")), dispatch.index("item.interaction.deletePeer("))

    @unittest.skipUnless(shutil.which("swiftc"), "swiftc unavailable; native regression runs on build host")
    def test_native_swipe_matrix(self):
        enum = re.search(r"enum RevealOptionKey: Int32 \{.*?\n\}", ROW, re.S).group(0)
        predicate = re.search(r"private func vgAllowsChatSwipeAction\(.*?\n\}", ROW, re.S).group(0)
        with tempfile.TemporaryDirectory() as path:
            f = Path(path) / "main.swift"
            f.write_text(enum + "\n" + predicate + """
let rows: [(source: [RevealOptionKey], whenHidden: [RevealOptionKey])] = [
    ([.mute, .delete, .archive], [.mute, .archive]), // root/folder
    ([.pin, .delete, .unarchive], [.pin, .unarchive]), // archive
    ([.toggleMarkedUnread, .delete], [.toggleMarkedUnread]), // inline search
    ([.unpin, .delete], [.unpin]), ([], []), // saved subchats
    ([.delete, .close, .unmute], [.close, .unmute]), // forum
    ([.hidePsa], [.hidePsa]), ([.mute, .ungroup], [.mute, .ungroup]),
    ([.removeFromList], [.removeFromList]), ([.edit, .delete], [.edit])
]
for hide in [false, true, false] {
    for row in rows {
        let result = row.source.filter { vgAllowsChatSwipeAction($0.rawValue, hideDelete: hide) }
        precondition(result == (hide ? row.whenHidden : row.source))
    }
}
""", encoding="utf-8")
            out = Path(path) / ("check.exe" if os.name == "nt" else "check")
            subprocess.run([shutil.which("swiftc"), str(f), "-o", str(out)], check=True)
            subprocess.run([str(out)], check=True)
