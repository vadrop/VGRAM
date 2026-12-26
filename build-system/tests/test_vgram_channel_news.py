"""Static route guards; the native host runs VGChannelNewsStateTests.swift."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]

def read(name):
    return (ROOT / name).read_text(encoding="utf-8")

SOURCE = read("Swiftgram/SGServerSuggestions/Sources/SGServerSuggestions.swift")
HUB = read("Swiftgram/SGSettingsUI/Sources/VadoGramHub.swift")
GLOBALS = read("submodules/TelegramUI/Components/GlobalControlPanelsContext/Sources/GlobalControlPanelsContext.swift")
FEATURES = read("Swiftgram/SGSettingsUI/Sources/VadoGramFeatures.swift")
STATE = read("Swiftgram/SGServerSuggestions/Sources/VGChannelNewsState.swift")
BACKUP = read("Swiftgram/SGSettingsUI/Sources/VadoGramSettingsBackup.swift")

class ChannelNewsWiringTests(unittest.TestCase):
    def test_read_only_exact_public_broadcast(self):
        self.assertIn('vgOfficialNewsChannelUsername = "VGRAM_iOS"', SOURCE)
        self.assertIn('engine.peers.resolvePeerByName(name: vgOfficialNewsChannelUsername', SOURCE)
        self.assertIn('case .broadcast = channel.info', SOURCE)
        self.assertIn('engine.messages.searchMessages(location: .peer(peerId: peer.id', SOURCE)
        self.assertIn('$0.id.peerId == peer.id', SOURCE)
        self.assertNotIn('api.github.com', SOURCE)
        for forbidden in ('joinChannel(', 'leaveChannel(', 'updateChannelMembership(', 'markMessagesAsRead(', 'incrementMessageViews('):
            self.assertNotIn(forbidden, SOURCE)
            self.assertNotIn(forbidden, HUB)

    def test_bounded_foreground_polling_and_dedup(self):
        self.assertIn('active && accounts.primary?.account.id == context.account.id', GLOBALS)
        self.assertIn('if active && enabled', SOURCE)
        self.assertIn('UserDefaults.didChangeNotification', SOURCE)
        self.assertIn('schedule(300)', SOURCE)
        self.assertIn('gate.failures = min(3, gate.failures + 1)', SOURCE)
        self.assertIn('pending: nil', STATE)
        self.assertIn('if latest > previous.latest', STATE)

    def test_voluntary_prompt_and_local_only_cursor(self):
        self.assertIn('vg.channelNews.inviteShown.', HUB)
        self.assertIn('UserDefaults.standard.set(true, forKey: key)', HUB)
        self.assertIn('vgHubTap("channel", context: context', HUB)
        self.assertIn('openTelegram(vgOfficialNewsChannelURL)', HUB)
        self.assertNotIn('vgShowWhatsNewIfNeeded(context:', FEATURES)
        self.assertNotIn('vg.channelNews.cursor.', BACKUP)
        self.assertNotIn('vg.channelNews.inviteShown.', BACKUP)

if __name__ == "__main__":
    unittest.main()
