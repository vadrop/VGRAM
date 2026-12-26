"""Wiring contracts for settings that share neither account data nor rollback snapshots."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "Swiftgram/SGSettingsUI/Sources"
BACKUP = (UI / "VadoGramSettingsBackup.swift").read_text(encoding="utf-8")
SCHEMA = (UI / "VGRAMSettingsSchema.swift").read_text(encoding="utf-8")
MOD = (ROOT / "Swiftgram/SGSimpleSettings/Sources/VadoGramSettings.swift").read_text(encoding="utf-8")
BOOKMARKS = (UI / "VGBookmarksController.swift").read_text(encoding="utf-8")
THEME = (UI / "VGThemePickerController.swift").read_text(encoding="utf-8")


class SettingsDataBoundaryTests(unittest.TestCase):
    def test_bookmark_list_not_switch_or_backup(self):
        self.assertIn('vgBookmarksKey = "vadogram.bookmarks"', BOOKMARKS)
        self.assertNotIn('"vadogram.bookmarks"', MOD)
        self.assertIn('bool("vadogram.bookmarksMenuEnabled", true)', MOD)
        self.assertIn('set("vadogram.bookmarksMenuEnabled", newValue)', MOD)
        self.assertIn("migratedBookmarkSwitch(in: VGRAMSettingsSchema.cleanedSnapshot(settings))", BACKUP)
        self.assertIn("for (key, value) in snapshot where vadoGramIsJSONValue(value) && vgPortableSetting(key, value)", BACKUP)
        self.assertIn("vgPortableSetting(key, value) ? key : nil", BACKUP)
        keys = MOD.split("static let vgAllSwitchKeys:")[1].split("static func turnEverythingOff")[0]
        for prefix in ['"vadogram.bookmarks"', '"vadogram.hiddenChats.', '"vadogram.bark.', '"vadogram.inotes.', '"vadogram.disableAllSnapshot"']:
            self.assertNotIn(prefix, keys)

    def test_repeat_disable_does_not_change_existing_snapshot(self):
        disable = BACKUP.split("private func vgDisableAllModFeatures()")[1].split("private func vgRestoreModFeatures")[0]
        self.assertLess(disable.index("guard VGRAMSettingsSchema.canStartTemporaryDisable"), disable.index("standard.set(false"))
        self.assertIn("vgDisableAllSnapshotExists() ? nil : .link(id: \"disableAll\"", BACKUP)
        self.assertIn('key.hasPrefix("vadogram."), key != vgDisableAllSnapshotKey', BACKUP)

    def test_theme_history_titles_follow_keys_not_array_offsets(self):
        self.assertIn("VGRAMSettingsSchema.styleFields.map { $0.key }", THEME)
        self.assertIn("VGRAMSettingsSchema.changedStyleTitles(entry, newer", THEME)
        self.assertNotIn("titles[$0]", THEME)
        fields = re.findall(r'^        \("(.*?)", "(.*?)", "(.*?)"\)', SCHEMA, re.M)
        self.assertEqual(len(fields), len({field[0] for field in fields}))
        for key in ["vg.scheduleDays", "vg.scheduleFeatures", "vadogram.quickPins", "vadogram.quickPinLabels"]:
            self.assertIn(key, {field[0] for field in fields})
        self.assertTrue(all(ru and en for _,ru,en in fields))
