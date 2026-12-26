// MARK: VadoGram — export and import of the Swiftgram and VadoGram settings as a JSON file (idea from AorusGram, own code).
import Foundation
import UIKit
import UniformTypeIdentifiers
import Display
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import SGSimpleSettings
import SGStrings

private let vgManualGhostBackupKeys: [String: VGRAMGhostSchedule.Feature] = [
    SGSimpleSettings.Keys.ghostReadReceipts.rawValue: .readReceipts,
    SGSimpleSettings.Keys.ghostTyping.rawValue: .typing,
    SGSimpleSettings.Keys.ghostOnlineStatus.rawValue: .online,
    SGSimpleSettings.Keys.storyStealthMode.rawValue: .stories
]

// A settings file is not a backup of accounts, messages, Bark pairing keys,
// assistant caches or local rollback state. Pick settings, never an entire namespace.
private let vgPortableSimpleKeys = Set(SGSimpleSettings.Keys.allCases.map { $0.rawValue }).subtracting([
    "lastAccountFolders", "outgoingLanguageTranslation", "regDateCache", "primaryUserId",
    "dismissedSGSuggestions", "canUseStealthMode", "canUseNY", "duckyAppIconAvailable", "status"
])
private let vgPortableSwitches = Set(VadoGramSettings.vgAllSwitchKeys)
    .union(VGRAMHiddenModPresentation.allCases.map { $0.rawValue })
    .union(["vadogram.newsTab", "vadogram.classicProfile", "vadogram.langRu", "vadogram.gradient.enabled"])
private let vgPortableChoiceKeys = Set(VadoGramSettings.vgAllChoiceKeys).union([
    "vadogram.backgroundMode", "vadogram.ghostSendDelaySeconds", "vadogram.glassOpacity",
    "vadogram.stopWords", "vadogram.tabOrder", "vadogram.text.rules", "vadogram.quickPins", "vadogram.quickPinLabels",
    "vadogram.particleBearing", "vadogram.particlesColor", "vadogram.particlesDensity", "vadogram.particlesKind",
    "vadogram.particlesSize", "vadogram.particlesSpeed", "vadogram.gradient.colors", "vadogram.gradient.custom",
    "vadogram.gradient.style", "vadogram.gradient.speed", "vadogram.gradient.angle", "vadogram.gradient.animation",
    "ayugram.assistant.provider", "ayugram.assistant.language", "ayugram.assistant.persona",
    "ayugram.assistant.model.gemini", "ayugram.assistant.model.groq", "ayugram.assistant.model.openrouter"
])
private let vgOtherPortableKeys = vgPortableSimpleKeys.union(vgPortableChoiceKeys).union(VGRAMGhostSchedule.preferenceKeys)
private func vgPortableSetting(_ key: String, _ value: Any) -> Bool {
    return VGRAMSettingsSchema.isPortable(key: key, value: value,
        switchKeys: vgPortableSwitches, otherKeys: vgOtherPortableKeys)
}

private func vadoGramBackupKeys() -> [String] {
    let known = Set(UserDefaults.standard.dictionaryRepresentation().compactMap { (key, value) -> String? in
        return vgPortableSetting(key, value) ? key : nil
    })
    return known.union(vgManualGhostBackupKeys.keys).sorted()
}

private func vadoGramIsJSONValue(_ value: Any) -> Bool {
    if value is String || value is NSNumber {
        return true
    }
    if let array = value as? [Any] {
        return array.allSatisfy(vadoGramIsJSONValue)
    }
    if let dict = value as? [String: Any] {
        return dict.values.allSatisfy(vadoGramIsJSONValue)
    }
    return false
}

func vadoGramExportSettings(context: AccountContext, from controller: ViewController?) {
    var result: [String: Any] = [:]
    let simple = SGSimpleSettings.shared
    for key in vadoGramBackupKeys() {
        if let feature = vgManualGhostBackupKeys[key] {
            result[key] = simple.isGhostManuallyEnabled(feature)
        } else if let value = UserDefaults.standard.object(forKey: key), vadoGramIsJSONValue(value) {
            result[key] = value
        }
    }
    // Save the normalized local schedule, not any transient pause or runtime state.
    let schedule = simple.ghostSchedule
    result["vg.schedule"] = schedule.enabled ? "on" : "off"
    result["vg.start"] = schedule.startMinute
    result["vg.end"] = schedule.endMinute
    result["vg.scheduleDays"] = schedule.days.sorted()
    result["vg.scheduleFeatures"] = schedule.features.map(\.rawValue).sorted()
    let payload: [String: Any] = ["app": "VadoGram", "version": 1, "settings": result]
    guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) else {
        return
    }
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("VGRAM-settings-\(formatter.string(from: Date())).json")
    guard (try? data.write(to: url, options: .atomic)) != nil else {
        return
    }
    let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    if let view = controller?.view {
        activity.popoverPresentationController?.sourceView = view
        activity.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1.0, height: 1.0)
    }
    controller?.view.window?.rootViewController?.present(activity, animated: true)
}

private final class VadoGramSettingsPickerDelegate: NSObject, UIDocumentPickerDelegate {
    let picked: (URL) -> Void
    var keepAlive: VadoGramSettingsPickerDelegate?

    init(picked: @escaping (URL) -> Void) {
        self.picked = picked
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first {
            self.picked(url)
        }
        self.keepAlive = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        self.keepAlive = nil
    }
}

func vadoGramImportSettings(context: AccountContext, from controller: ViewController?) {
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .data], asCopy: true)
    let delegate = VadoGramSettingsPickerDelegate(picked: { [weak controller] url in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let locale = presentationData.strings.baseLanguageCode
        guard let data = try? Data(contentsOf: url), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let settings = object["settings"] as? [String: Any] else {
            controller?.present(textAlertController(context: context, title: nil, text: i18n("VadoGram.Backup.BadFile", locale), actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), in: .window(.root))
            return
        }
        let simple = SGSimpleSettings.shared
        let snapshot = VGRAMSettingsSchema.migratedBookmarkSwitch(in: VGRAMSettingsSchema.cleanedSnapshot(settings))
        var schedule = simple.ghostSchedule
        var changedSchedule = false
        var count = 0
        for (key, value) in snapshot where vadoGramIsJSONValue(value) && vgPortableSetting(key, value) {
            if let feature = vgManualGhostBackupKeys[key] {
                guard let enabled = value as? Bool else { continue }
                simple.setManualGhostFeature(feature, enabled: enabled)
            } else if VGRAMGhostSchedule.preferenceKeys.contains(key) {
                // Import only the documented schedule fields; never trust ephemeral pause state.
                switch key {
                case "vg.schedule":
                    guard let mode = value as? String, mode == "on" || mode == "off" else { continue }
                    schedule.enabled = mode == "on"
                    if snapshot["vg.scheduleDays"] == nil { schedule.days = VGRAMGhostSchedule.allDays }
                    if snapshot["vg.scheduleFeatures"] == nil { schedule.features = VGRAMGhostSchedule.allFeatures }
                case "vg.start":
                    guard let minute = value as? Int else { continue }
                    schedule.startMinute = min(1439, max(0, minute))
                case "vg.end":
                    guard let minute = value as? Int else { continue }
                    schedule.endMinute = min(1439, max(0, minute))
                case "vg.scheduleDays":
                    guard let days = value as? [Int] else { continue }
                    schedule.days = Set(days).intersection(VGRAMGhostSchedule.allDays)
                case "vg.scheduleFeatures":
                    guard let features = value as? [String] else { continue }
                    schedule.features = Set(features.compactMap(VGRAMGhostSchedule.Feature.init(rawValue:)))
                default: continue
                }
                changedSchedule = true
            } else {
                UserDefaults.standard.set(value, forKey: key)
            }
            count += 1
        }
        if changedSchedule { simple.ghostSchedule = schedule }
        simple.synchronizeShared()
        vadoGramNotifySettingsChanged()
        controller?.present(textAlertController(context: context, title: nil, text: i18n("VadoGram.Backup.Imported", locale).replacingOccurrences(of: "%@", with: "\(count)"), actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), in: .window(.root))
    })
    delegate.keepAlive = delegate
    picker.delegate = delegate
    controller?.view.window?.rootViewController?.present(picker, animated: true)
}

public func vadoGramBackupSettingsController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { locale in
        return i18n("VadoGram.Backup.Title", locale)
    }, sections: { locale in
        return [
            VadoGramListSection([
                .link(id: "export", title: i18n("VadoGram.Backup.Export", locale), label: ""),
                .link(id: "import", title: i18n("VadoGram.Backup.Import", locale), label: ""),
                .footer(i18n("VadoGram.Backup.Notice", locale))
            ]),
            // MARK: VGRAM — every mod switch off in one go, and back as it was
            VadoGramListSection(([
                vgDisableAllSnapshotExists() ? nil : .link(id: "disableAll", title: locale == "ru" ? "Выключить все функции мода" : "Turn off all mod features", label: ""),
                vgDisableAllSnapshotExists() ? .link(id: "restoreAll", title: locale == "ru" ? "Вернуть как было" : "Put them back", label: "") : nil,
                .footer(locale == "ru" ? "Выключает все переключатели VGRAM и режим призрака. Текущие значения запоминаются, и «Вернуть как было» включает их обратно." : "Turns off every VGRAM switch and ghost mode. The current values are remembered, and Put them back turns them on again.")
            ] as [VadoGramListRow?]).compactMap { $0 })
        ]
    }, tap: { id, controller in
        if id == "export" {
            vadoGramExportSettings(context: context, from: controller)
        } else if id == "import" {
            vadoGramImportSettings(context: context, from: controller)
        } else if id == "disableAll" || id == "restoreAll" {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let ru = presentationData.strings.baseLanguageCode == "ru"
            let disable = id == "disableAll"
            let text = disable ? (ru ? "Выключить все функции VGRAM? Вернуть их можно здесь же." : "Turn off all VGRAM features? You can put them back here.") : (ru ? "Вернуть функции, как они были до выключения?" : "Put the features back as they were?")
            controller?.present(textAlertController(context: context, title: nil, text: text, actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .defaultAction, title: disable ? (ru ? "Выключить" : "Turn off") : (ru ? "Вернуть" : "Put back"), action: {
                    if disable {
                        vgDisableAllModFeatures()
                    } else {
                        vgRestoreModFeatures()
                    }
                    vadoGramNotifySettingsChanged()
                    controller?.present(textAlertController(context: context, title: nil, text: ru ? "Готово. Часть изменений применится после перезапуска VGRAM." : "Done. Some changes apply after VGRAM restarts.", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), in: .window(.root))
                })
            ]), in: .window(.root))
        }
    }, toggle: { _, _ in
    })
}

// MARK: VGRAM — "Turn off all mod features": every VGRAM switch (vadogram.* on/off values) and Swiftgram's ghost mode go
// off; what was on is remembered so it can be put back.
private let vgDisableAllSnapshotKey = VGRAMSettingsSchema.disableSnapshotKey

private func vgDisableAllSnapshotExists() -> Bool {
    return UserDefaults.standard.string(forKey: vgDisableAllSnapshotKey) != nil
}

private func vgDisableAllModFeatures() {
    let standard = UserDefaults.standard
    guard VGRAMSettingsSchema.canStartTemporaryDisable(defaults: standard) else { return }
    var turnedOff: [String] = []
    for (key, value) in standard.dictionaryRepresentation() where key.hasPrefix("vadogram.") {
        if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID(), number.boolValue {
            standard.set(false, forKey: key)
            turnedOff.append(key)
        }
    }
    let settings = SGSimpleSettings.shared
    var schedule = settings.ghostSchedule
    if schedule.enabled {
        turnedOff.append("vg.schedule")
        schedule.enabled = false
        settings.ghostSchedule = schedule
    }
    for (key, feature) in vgManualGhostBackupKeys where settings.isGhostManuallyEnabled(feature) {
        settings.setManualGhostFeature(feature, enabled: false)
        turnedOff.append("sg." + key)
    }
    settings.synchronizeShared()
    if let data = try? JSONSerialization.data(withJSONObject: turnedOff), let string = String(data: data, encoding: .utf8) {
        standard.set(string, forKey: vgDisableAllSnapshotKey)
    }
}

private func vgRestoreModFeatures() {
    let standard = UserDefaults.standard
    guard let string = standard.string(forKey: vgDisableAllSnapshotKey), let data = string.data(using: .utf8), let keys = (try? JSONSerialization.jsonObject(with: data)) as? [String] else {
        return
    }
    let settings = SGSimpleSettings.shared
    var restoreSchedule = false
    for rawKey in keys {
        let key = rawKey == VGRAMSettingsSchema.oldBookmarkKey ? VGRAMSettingsSchema.bookmarkMenuKey : rawKey
        if key == "vg.schedule" {
            restoreSchedule = true
        } else if key.hasPrefix("sg."), let feature = vgManualGhostBackupKeys[String(key.dropFirst(3))] {
            settings.setManualGhostFeature(feature, enabled: true)
        } else if key.hasPrefix("vadogram."), key != vgDisableAllSnapshotKey, VGRAMSettingsSchema.booleanValue(standard.object(forKey: key)) != nil {
            standard.set(true, forKey: key)
        }
    }
    if restoreSchedule {
        var schedule = settings.ghostSchedule
        schedule.enabled = true
        settings.ghostSchedule = schedule
    }
    settings.synchronizeShared()
    standard.removeObject(forKey: vgDisableAllSnapshotKey)
}
