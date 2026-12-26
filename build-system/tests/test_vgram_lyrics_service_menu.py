"""The new menu offers official navigation, never an automatic lyrics importer."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
PLAYER = (ROOT / "submodules/TelegramUI/Sources/VGramLyrics.swift").read_text("utf8")
LINKS = (ROOT / "submodules/TelegramUI/Sources/VGLyricsServiceLinks.swift").read_text("utf8")

class OfficialLyricsLinksTests(unittest.TestCase):
    def test_menu_order_and_user_action(self):
        self.assertIn("case appleMusic\n    case yandexMusic\n    case spotify\n    case soundCloud", LINKS)
        self.assertIn("Open in service (no import)", PLAYER)
        self.assertIn("VGLyricsService.allCases.map", PLAYER)
        self.assertIn("self?.openLyricsService(service)", PLAYER)
        open_action = PLAYER.split("private func openLyricsService(", 1)[1].split("private func updateMoreMenu()", 1)[0]
        self.assertIn("VGShazamCache.match(fileId:", open_action)
        self.assertIn("VGSongTags.get(fileId: fileId) == nil", open_action)
        self.assertIn("self.context.sharedContext.applicationBindings.openUrl(url.absoluteString)", open_action)
        self.assertNotIn("URLSession", open_action)
        self.assertNotIn("URLSession", LINKS)

    def test_local_lyrics_flow_preserved(self):
        self.assertIn("VGUserLyrics.load(fileId: fileId)", PLAYER)
        self.assertIn("self.showLyrics(own)", PLAYER)
        self.assertIn("let saved = VGDownloads.lyrics(fileId: fileId, self.accountId)", PLAYER)
        self.assertIn("self?.editOwnLyrics()", PLAYER)

if __name__ == "__main__":
    unittest.main()
