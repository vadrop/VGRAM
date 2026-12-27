"""Keep ViPN's existing trial/channel and the official VGRAM news distinct."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SETTINGS = ROOT / "Swiftgram/SGSettingsUI/Sources"


class HubLinksTests(unittest.TestCase):
    def test_official_vgram_updates_label_and_route(self):
        strings = ROOT / "Swiftgram/SGStrings/Strings"
        ru = (strings / "ru.lproj/SGLocalizable.strings").read_text(encoding="utf-8")
        en = (strings / "en.lproj/SGLocalizable.strings").read_text(encoding="utf-8")
        self.assertIn('"VadoGram.Hub.Channel" = "Обновления VGRAM";', ru)
        self.assertIn('"VadoGram.Hub.Channel" = "VGRAM Updates";', en)
        hub = (SETTINGS / "VadoGramHub.swift").read_text(encoding="utf-8")
        self.assertIn('title: i18n("VadoGram.Hub.Channel", locale)', hub)
        self.assertIn('case "channel":\n            openTelegram(vgOfficialNewsChannelURL)', hub)

    def test_only_connect_row_retired(self):
        hub = (SETTINGS / "VadoGramHub.swift").read_text(encoding="utf-8")
        controller = (SETTINGS / "SGSettingsController.swift").read_text(encoding="utf-8")
        self.assertNotIn("vipnConnect", hub)
        self.assertNotIn("vipnConnect", controller)
        for id in ("vipnTrial","vipnChannel"):
            self.assertIn(f'.richLink(id: "{id}"', hub)
            self.assertIn(f'case "{id}":', hub)
            self.assertIn(f'.{id}', controller)
        self.assertIn(".footer(i18n(\"VadoGram.ViPN.Notice\", locale))", hub)
        self.assertIn('case "vipnTrial":\n            openTelegram(vadoGramViPNBotURL)', hub)
        self.assertIn('case "channel":\n            openTelegram(vgOfficialNewsChannelURL)', hub)
        self.assertIn('case "chat":\n            openTelegram("https://t.me/vTalk1ng")', hub)
        schema = (SETTINGS / "VGRAMSettingsSchema.swift").read_text(encoding="utf-8")
        retired = schema.split("private static let retiredPins", 1)[1].split("private static let schedulePin", 1)[0]
        self.assertIn('"list/hub/vipnConnect"', retired)
        self.assertNotIn('"list/hub/vipnTrial"', retired)
        self.assertNotIn('"list/hub/vipnChannel"', retired)


if __name__ == "__main__":
    unittest.main()