"""Source integration checks for VGRAM's native local schedule editor.

Calendar, weekday and feature-composition behavior is covered by the actual
Foundation Swift tests for VGRAMGhostSchedule in CI. These verify that the
real on-device settings route consumes that model without maintaining shadow
preferences. UIKit interaction still needs an iPhone/simulator.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SETTINGS = (ROOT / "Swiftgram/SGSettingsUI/Sources/SGSettingsController.swift").read_text(encoding="utf-8")
EDITOR = (ROOT / "Swiftgram/SGSettingsUI/Sources/VGRAMGhostScheduleController.swift").read_text(encoding="utf-8")
ITEMS = (ROOT / "Swiftgram/SGItemListUI/Sources/SGItemListUI.swift").read_text(encoding="utf-8")


class GhostScheduleUIIntegrationTests(unittest.TestCase):
    def test_primary_navigation_search_and_favorite(self):
        self.assertIn('link: .ghostSchedule, text: vgT("Расписание", "Schedule")', SETTINGS)
        self.assertIn('[.bool(.ghostModeAll), .link(.ghostSchedule)', SETTINGS)
        self.assertIn('pushControllerImpl?(vgGhostScheduleController(context: context))', SETTINGS)
        self.assertIn('vgGhostScheduleFavoriteId = "pin/ghost/schedule"', EDITOR)
        self.assertIn('VGFavorite(vgGhostScheduleFavoriteId, title, section)', SETTINGS)
        self.assertIn('self.key == .link(.ghostSchedule) ? vgGhostScheduleFavoriteId', SETTINGS)
        self.assertIn('if id == vgGhostScheduleFavoriteId', SETTINGS)
        self.assertIn('self?.openScreen(vgGhostScheduleController(context: context))', SETTINGS)

    def test_compact_rows_and_current_state(self):
        self.assertIn('vgGhostScheduleShortStatus(lang: presentationData.strings.baseLanguageCode)', SETTINGS)
        self.assertIn('lhs.disclosureLabel == rhs.disclosureLabel', SETTINGS)
        self.assertIn('label: disclosureLabel, additionalDetailLabel:', ITEMS)
        self.assertIn('VGRAMGhostSchedule.didChange', EDITOR)
        self.assertIn('schedule.nextTransition(after: now)', EDITOR)
        self.assertIn('schedule.isActive(at: now)', EDITOR)
        self.assertIn('schedule.pausedUntil', EDITOR)
        self.assertIn('if schedule.days.isEmpty', EDITOR)
        self.assertIn('if schedule.features.isEmpty', EDITOR)
        self.assertIn('vgCompact: true', EDITOR)
        self.assertIn('arguments.toggle(action, !value)', EDITOR)

    def test_picker_day_and_feature_updates(self):
        self.assertIn('picker.datePickerMode = .time', EDITOR)
        self.assertIn('picker.minuteInterval = 1', EDITOR)
        self.assertIn('if isStart { updated.startMinute = minute } else { updated.endMinute = minute }', EDITOR)
        self.assertIn('for day in 1...7', EDITOR)
        self.assertIn('for feature in VGRAMGhostSchedule.Feature.allCases', EDITOR)
        self.assertIn('schedule.days.insert(day)', EDITOR)
        self.assertIn('schedule.days.remove(day)', EDITOR)
        self.assertIn('schedule.features.insert(feature)', EDITOR)
        self.assertIn('schedule.features.remove(feature)', EDITOR)
        self.assertIn('schedule.startMinute == schedule.endMinute', EDITOR)
        self.assertIn('schedule.startMinute > schedule.endMinute', EDITOR)
        self.assertIn('SGSimpleSettings.shared.ghostSchedule = updated', EDITOR)
        self.assertNotIn('UserDefaults', EDITOR)

    def test_manual_settings_and_master(self):
        self.assertIn('let sgGhostModeAll = SGSimpleSettings.shared.isGhostModeActive', SETTINGS)
        for feature in ['typing', 'online', 'stories']:
            self.assertIn('SGSimpleSettings.shared.isGhostManuallyEnabled(.' + feature + ')', SETTINGS)
            self.assertIn('SGSimpleSettings.shared.setManualGhostFeature(.' + feature + ', enabled: value)', SETTINGS)
        self.assertIn('SGSimpleSettings.shared.setGhostMode(value)', SETTINGS)


if __name__ == "__main__":
    unittest.main()
