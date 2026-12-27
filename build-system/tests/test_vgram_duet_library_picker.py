"""Scope and integration checks for the combined Listen Together picker."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
MUSIC = (ROOT / "submodules/TelegramUI/Sources/VGramMusic.swift").read_text(encoding="utf-8")
PICKER = MUSIC[MUSIC.index("private final class VGDuetPicker"):MUSIC.index("func vgDuetPick(")]
ROOM = (ROOT / "submodules/TelegramUI/Sources/VGDuet.swift").read_text(encoding="utf-8")


class DuetLibraryPickerTests(unittest.TestCase):
    def test_same_picker_has_playlist_section_first_and_songs_second(self):
        start = MUSIC[MUSIC.index("func vgStartTogether("):MUSIC.index("// MARK: VGRAM — the music section")]
        self.assertIn("VGDuetPicker(context, .library)", start)
        self.assertNotIn("hasSongs ?", start)
        self.assertIn("case .library:\n            loadPlaylists()\n            loadTracks()", PICKER)
        self.assertLess(PICKER.index('Section(title: ru ? "Плейлисты"'), PICKER.index('Section(title: ru ? "Песни"'))
        self.assertIn("matches($0.displayName(ru: ru))", PICKER)
        self.assertIn('matches($0.title + " " + $0.artist)', PICKER)
        self.assertIn("sections[safe: path.section]?.rows[safe: path.row]", PICKER)

    def test_full_selected_queue_and_current_account(self):
        self.assertIn("VGPlaylistStore.load(self.accountId)", PICKER)
        self.assertIn("ids: list.ids.compactMap(VGPlaylistStore.messageId)", PICKER)
        self.assertIn("VGDuetSelection.orderedUnique(songs.filter { VGDuet.track($0) != nil }", PICKER)
        self.assertIn("dismiss(completion: { vgDuetInvite(context, songs: valid, title: title) })", PICKER)
        self.assertIn("accounts.primary?.account.id == self.context.account.id", PICKER)
        self.assertIn("VGDuet.start(context:self.context,peer:peer,songs:songs,title:title,window:window)", PICKER)
        self.assertIn("guard room.add(songs,title:title,place:.end)", ROOM)
        self.assertIn("for (i,song) in valid.enumerated()", ROOM)
        self.assertIn("originals[first+i] = song", ROOM)
        self.assertIn("guard accepted,", ROOM)

    def test_existing_single_song_and_active_room_paths_remain(self):
        self.assertIn("case let .track(song): offer([song.message], title: song.title, playlist: false)", PICKER)
        self.assertIn("VGDuetSelection.canInvite(count: valid.count)", PICKER)
        self.assertIn("vgDuetOptions(room,songs,title:title,playlist:playlist", PICKER)
        self.assertIn("playlists ? .lists : .tracks,room:room", MUSIC)

if __name__ == "__main__":
    unittest.main()
