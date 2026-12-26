"""Integration guardrails for local music state. Swift fixtures exercise the reducer paths."""
import unittest
from pathlib import Path

SRC = Path(__file__).resolve().parents[2] / "submodules/TelegramUI/Sources"
def read(name):
    return (SRC / (name + ".swift")).read_text(encoding="utf-8")


class MusicAudit(unittest.TestCase):
    def test_covers_not_reused_between_accounts_or_after_an_edit(self):
        music = read("VGramMusic")
        helpers = music[music.index("private typealias VGArtworkBucket"):music.index("private func vgSongCoverUncached")]
        self.assertIn(r'"\(accountId):\(fileId)"', helpers)
        self.assertIn("vgArtworkBucket(accountId: context.account.peerId.toInt64(), fileId: file.fileId.id)", helpers)
        self.assertIn("bucket.setObject(image, forKey: key)", helpers)
        self.assertIn("vgArtworkBuckets.removeObject(forKey:", helpers)
        self.assertEqual(read("VGramMusicLibrary").count("vgInvalidateSongCover("), 2)
        self.assertEqual(read("VGramDownloads").count("vgInvalidateSongCover("), 2)

    def test_playlist_removal_has_no_joint_chat_side_effect(self):
        music = read("VGramMusic")
        remove = music[music.index("static func remove(at index:"):music.index("static func save(_ list:")]
        self.assertIn("VGPlaylist.removeIfUnchanged", remove)
        self.assertIn("VGPlaylist.store(list, accountId)", remove)
        self.assertNotIn("enqueueMessages", remove)
        self.assertNotIn("save(list, accountId)", remove)
        self.assertIn("completion(VGPlaylistStore.remove(at: index, expected: expected, accountId))", music)
        self.assertGreaterEqual(music.count("VGPlaylistStore.remove(at:"), 3)
        self.assertIn("previous.count == list.count", music)
        self.assertNotIn("let load = current.isEmpty ? ids : current", music)

    def test_voice_finish_reads_current_preference(self):
        player = read("SharedMediaPlayer")
        finish = player[player.index("let completionToken = strongSelf.playbackCompletionToken"):player.index("switch playbackItem {", player.index("let completionToken = strongSelf.playbackCompletionToken"))]
        self.assertIn("strongSelf.playbackCompletionToken == completionToken", finish)
        self.assertIn("stopAfterVoice: VadoGramSettings.stopAfterVoice", finish)
        self.assertIn("legacyStop: AyuGramSettings.shared.extra.noVoiceAutoplay", finish)
        self.assertIn("repeatRound: VadoGramSettings.repeatRound", finish)
        self.assertIn("strongSelf.playedToEnd?()", finish)
        self.assertIn("strongSelf.control(.next)", finish)
        self.assertLess(finish.index("case .voice ="), finish.index("VGDuet.active?.finished"))
        self.assertIn("strongSelf.playbackCompletionToken = UUID()",player)

    def test_only_current_lyrics_source_changes_live_activity(self):
        self.assertIn("change.affects(self.activeSource)", read("VGRAMLiveLyrics"))
        self.assertIn("VGRAMLiveLyricsSource(fileId: fileId, accountId: accountId)", read("VGramDownloads"))
        self.assertEqual(read("VGramLyrics").count("VGRAMLiveLyricsSource(fileId: fileId, accountId: nil)"), 2)

if __name__ == "__main__":
    unittest.main()
