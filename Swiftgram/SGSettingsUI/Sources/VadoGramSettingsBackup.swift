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

private func vadoGramBackupKeys() -> [String] {
    var keys = Set(SGSimpleSettings.Keys.allCases.map { $0.rawValue })
    for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("vadogram.") || key.hasPrefix("ayugram.assistant.") {
        // API keys stay on this device.
        if key.hasPrefix("ayugram.assistant.key") {
            continue
        }
        keys.insert(key)
    }
    return Array(keys).sorted()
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
    for key in vadoGramBackupKeys() {
        if let value = UserDefaults.standard.object(forKey: key), vadoGramIsJSONValue(value) {
            result[key] = value
        }
    }
    let payload: [String: Any] = ["app": "VadoGram", "version": 1, "settings": result]
    guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) else {
        return
    }
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("VadoGram-settings-\(formatter.string(from: Date())).json")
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
        let allowed = Set(SGSimpleSettings.Keys.allCases.map { $0.rawValue })
        var count = 0
        for (key, value) in settings where (allowed.contains(key) || key.hasPrefix("vadogram.") || key.hasPrefix("ayugram.assistant.")) && !key.hasPrefix("ayugram.assistant.key") && vadoGramIsJSONValue(value) {
            UserDefaults.standard.set(value, forKey: key)
            count += 1
        }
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
            ])
        ]
    }, tap: { id, controller in
        if id == "export" {
            vadoGramExportSettings(context: context, from: controller)
        } else if id == "import" {
            vadoGramImportSettings(context: context, from: controller)
        }
    }, toggle: { _, _ in
    })
}
