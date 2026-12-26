"""Verify the Live Activity uses the actual music player and local timed data."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
def read(name):
    return (ROOT / ("submodules/TelegramUI/Sources/" + name)).read_text("utf8")
PLAYER = read("SharedMediaPlayer.swift")
MANAGER = read("MediaManager.swift")
LYRICS = read("VGramLyrics.swift")
RUNTIME = read("VGRAMLiveLyrics.swift")
TIMELINE = read("VGRAMLiveLyricsTimeline.swift")

class LiveLyricsRuntimeTests(unittest.TestCase):
    def test_not_tied_to_player_screen(self):
        self.assertIn("self.vgUpdateLiveLyrics(now: now)", PLAYER)
        self.assertIn("self?.vgUpdateLiveLyrics(now: CACurrentMediaTime())", PLAYER)
        self.assertIn("manager.vgOwnsLiveLyricsPlayer(self)", PLAYER)
        self.assertIn("RunLoop.main.add(clock, forMode: .common)", PLAYER)
        self.assertNotIn("vgShowLyricsActivity", LYRICS)
        self.assertIn("generationTimestamp", RUNTIME)
        self.assertIn("status.seekId", RUNTIME)
        self.assertIn("rate", TIMELINE)

    def test_local_source_and_serialized_activity(self):
        self.assertIn("VGUserLyrics.load(fileId:", RUNTIME)
        self.assertIn("VGDownloads.lyrics(fileId:", RUNTIME)
        self.assertNotIn("URLSession", RUNTIME)
        self.assertNotIn("vgFetchLyrics(", RUNTIME)
        self.assertIn("while self.processed != self.revision", RUNTIME)
        self.assertIn("Activity<VGLineAttributes>.activities", RUNTIME)
        self.assertIn("shouldPublish(state", RUNTIME)
        self.assertIn("staleInterval", RUNTIME)

    def test_track_handoff_and_teardown(self):
        self.assertIn("VGRAMLiveLyricsRuntime.shared.handoff(from: old.vgLiveLyricsOwner, to: next.vgLiveLyricsOwner", MANAGER)
        self.assertIn("vgStopLyricsActivity(owner: self.vgLiveLyricsOwner)", PLAYER)
        self.assertIn("requestedOwner == owner", RUNTIME)
        self.assertIn("self.sourceToken == token", RUNTIME)

if __name__ == "__main__":
    unittest.main()
