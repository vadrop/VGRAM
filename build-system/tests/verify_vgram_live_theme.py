"""Check the wiring of the VGRAM live theme sheet without starting UIKit."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
source = (ROOT / "Swiftgram/SGSettingsUI/Sources/VGThemePickerController.swift").read_text("utf-8")
prefs = (ROOT / "submodules/TelegramUIPreferences/Sources/PresentationThemeSettings.swift").read_text("utf-8")
tabs = (ROOT / "submodules/TabBarUI/Sources/TabBarNode.swift").read_text("utf-8")


def between(s, start, end):
    return s.split(start, 1)[1].split(end, 1)[0]


sheet = between(source, "private func themes() {", "private func updateSliderValues()")
assert "saveTheme(" not in source and '"Apply theme"' not in sheet
assert "private func confirmSelection() { done() }" in source
mode = between(sheet, "modePicker.addAction", "stack.addArrangedSubview(modePicker)")
assert "self.commitPalette()" in mode and "vgCheckpoint()" in mode
assert "self.selectColor(vgPalette[i].1, continuous: false)" in sheet
assert "self?.selectColor(0xff000000 | rgb, continuous: true)" in sheet
selector = between(source, "private func selectColor", "private func publishPalette")
assert 'forKey: "vg.appearance"' in selector and "forKey: vgThemeKey" in selector
assert "pendingPalette == nil" in selector and "customCheckpointed" in selector
publish = between(source, "private func publishPalette", "private func queueMaterialRefresh")
assert "appearanceMode: selectedMode" in publish and "updatePresentationThemeSettingsInteractively" in publish
assert "dismiss(" not in publish and "isUserInteractionEnabled = false" not in publish
slider = between(sheet, "slider.addAction(", "let track =")
assert "vgPrefs.set(slider.value, forKey: key)" in slider
assert "queueMaterialRefresh()" in slider and "flushLiveUpdates()" in slider
assert "commitPalette(" not in slider and "updatePresentationThemeSettingsInteractively" not in slider
throttle = between(source, "private func queueMaterialRefresh()", "private func flushLiveUpdates()")
assert "pendingMaterials == nil" in throttle and "asyncAfter(" in throttle
assert "VGQuartz.refresh()" in throttle
assert "flushLiveUpdates()" in between(source, "override func viewWillDisappear", "private func done()")
assert 'prefs.object(forKey:"vg.blur") != nil' in tabs and "vgMaterialBlurBand != blurBand" in tabs
assert "appearanceMode ?? UserDefaults.standard.integer" in prefs
assert "trigger: mode == 0 ? .system : .explicitNone" in prefs and "amoled ? .color(0x000000)" in prefs
assert "wallpapers[key] == generated" in prefs and "!currentKeys.contains(key)" in prefs
assert "useSystemFont: self.useSystemFont, fontSize: self.fontSize, listsFontSize: self.listsFontSize" in prefs
assert "chooseCustom" in source and "vgPalette.count" in source
assert "isAccessibilityCategory ? 1 : 2" in source
assert "124" in sheet and "heightAnchor.constraint(greaterThanOrEqualToConstant: 44)" in sheet
print("Live theme UI wiring: mode, both color sources, both slider events, flush, handoff, unmodified wallpaper cleanup, adaptive palette, compact controls.")
