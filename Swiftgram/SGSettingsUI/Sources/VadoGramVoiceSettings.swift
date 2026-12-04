// MARK: VadoGram — voice changer settings (voice changer from BananaGram by decoder-dev, originally Ghostgram).
import Foundation
import UIKit
import Display
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import PromptUI
import SGSimpleSettings
import SGStrings

private let vadoGramVoicePresets = ["Anonymous", "Female", "Male", "Child", "Robot", "Custom", "Livesey"]

public func vadoGramVoiceSettingsController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { locale in
        return i18n("VadoGram.Voice.Title", locale)
    }, sections: { locale in
        let preset = max(0, min(vadoGramVoicePresets.count - 1, VadoGramSettings.voiceChangerPreset))
        var rows: [VadoGramListRow] = [
            .toggle(id: "enabled", title: i18n("VadoGram.Voice.Enabled", locale), value: VadoGramSettings.voiceChangerEnabled),
            .link(id: "preset", title: i18n("VadoGram.Voice.Preset", locale), label: i18n("VadoGram.Voice.Preset." + vadoGramVoicePresets[preset], locale))
        ]
        if preset == 5 {
            rows.append(.link(id: "pitch", title: i18n("VadoGram.Voice.Pitch", locale), label: "\(VadoGramSettings.voiceChangerPitch)"))
            rows.append(.link(id: "reverb", title: i18n("VadoGram.Voice.Reverb", locale), label: "\(VadoGramSettings.voiceChangerReverb)"))
            rows.append(.link(id: "echo", title: i18n("VadoGram.Voice.Echo", locale), label: "\(VadoGramSettings.voiceChangerEcho)"))
        }
        // MARK: VGram — item 247: bass / middle / treble for recorded voice messages, with a quick check
        let ru = locale.hasPrefix("ru")
        rows.append(.link(id: "equalizer", title: ru ? "Эквалайзер и проверка голоса" : "Equalizer and voice check", label: VGEqualizer.voiceEnabled ? (ru ? "Вкл" : "On") : (ru ? "Выкл" : "Off")))
        rows.append(.footer(i18n("VadoGram.Voice.Notice", locale)))
        return [VadoGramListSection(rows)]
    }, tap: { id, controller in
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        switch id {
        case "equalizer":
            vgPresentEqualizer(mode: .voice, ru: locale.hasPrefix("ru"), dark: data.theme.overallDarkAppearance)
        case "preset":
            let sheet = ActionSheetController(presentationData: data)
            var items: [ActionSheetItem] = []
            for (index, name) in vadoGramVoicePresets.enumerated() {
                items.append(ActionSheetButtonItem(title: (index == VadoGramSettings.voiceChangerPreset ? "✓ " : "") + i18n("VadoGram.Voice.Preset." + name, locale), color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    VadoGramSettings.voiceChangerPreset = index
                }))
            }
            sheet.setItemGroups([
                ActionSheetItemGroup(items: items),
                ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
            ])
            controller?.present(sheet, in: .window(.root))
        case "pitch", "reverb", "echo":
            let current: Int
            let hint: String
            switch id {
            case "pitch":
                current = VadoGramSettings.voiceChangerPitch
                hint = "-12…12"
            case "reverb":
                current = VadoGramSettings.voiceChangerReverb
                hint = "0…100"
            default:
                current = VadoGramSettings.voiceChangerEcho
                hint = "0…100"
            }
            controller?.present(promptController(context: context, text: i18n("VadoGram.Voice." + String(id.prefix(1)).uppercased() + String(id.dropFirst()), locale) + " (" + hint + ")", value: "\(current)", placeholder: hint, characterLimit: 4, apply: { value in
                guard let value, let number = Int(value.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    return
                }
                switch id {
                case "pitch":
                    VadoGramSettings.voiceChangerPitch = number
                case "reverb":
                    VadoGramSettings.voiceChangerReverb = number
                default:
                    VadoGramSettings.voiceChangerEcho = number
                }
            }), in: .window(.root))
        default:
            break
        }
    }, toggle: { id, value in
        if id == "enabled" {
            VadoGramSettings.voiceChangerEnabled = value
        }
    })
}
