"""Wiring regression for moving the existing scoped history command into the search menu."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SOURCE = (ROOT / "submodules/TelegramUI/Sources/VGramMusic.swift").read_text("utf-8")
STORE = (ROOT / "submodules/TelegramUI/Sources/VGMusicPlaylist.swift").read_text("utf-8")

class SearchHistoryMenuTests(unittest.TestCase):
    def test_search_filter_action_and_confirmation(self):
        menu = SOURCE.split("@objc private func searchSettingsPressed()", 1)[1].split("private func chooseBot()", 1)[0]
        self.assertIn("self.destination == nil && !self.recentQueries.isEmpty", menu)
        self.assertIn('color: .destructive', menu)
        self.assertIn("confirmClearMusicSearchHistory()", menu)
        self.assertIn("TextAlertAction(type: .destructiveAction", menu)
        self.assertIn("self?.clearMusicSearchHistory()", menu)

    def test_no_duplicate_row_and_pending_query(self):
        self.assertIn("return self.showingRecents ? self.recentQueries.count : self.songs.count", SOURCE)
        self.assertNotIn("self.recentQueries.count + 1", SOURCE)
        self.assertNotIn("indexPath.row == self.recentQueries.count", SOURCE)
        clear = SOURCE.split("private func clearMusicSearchHistory()", 1)[1].split("private func chooseBot()", 1)[0]
        self.assertIn("self.searchBot(rememberRecent: false)", clear)
        self.assertIn("VGMusicSearchHistory.clear(self.accountId)", clear)
        self.assertIn("self.tableView.reloadData()", clear)
        self.assertEqual(SOURCE.count("VGMusicSearchHistory.clear(self.accountId)"), 1)
        self.assertNotIn("VGPlaylist", clear)
        scoped = STORE.split("enum VGMusicSearchHistory", 1)[1]
        self.assertIn("defaults.removeObject(forKey: key(account))", scoped)

if __name__ == "__main__":
    unittest.main()
