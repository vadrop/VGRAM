// MARK: VadoGram — settings for the AI assistant and Copilot (ported from AyuGram iOS by mapix, GPL-2.0).
// Requests go straight to the provider you pick, with your own key; nothing passes through AyuGram's servers.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import PromptUI
import SGSimpleSettings
import SGStrings

public func vadoGramAssistantSettingsController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { locale in
        return i18n("Ayu.AISection", locale)
    }, sections: { locale in
        let ai = AyuGramAssistantConfig.current
        return [
            VadoGramListSection([
                .link(id: "open", title: i18n("Ayu.Assistant", locale), label: ""),
                .toggle(id: "copilot", title: i18n("Ayu.CopilotToggle", locale), value: VadoGramSettings.chatCopilot)
            ]),
            VadoGramListSection([
                .header(i18n("Ayu.AIProvider", locale)),
                .link(id: "provider", title: i18n("Ayu.AIProvider", locale), label: ai.provider.title),
                .link(id: "key", title: i18n("Ayu.AIKey", locale), label: ai.key.isEmpty ? i18n("Ayu.AIKeyNone", locale) : "••••"),
                .link(id: "deleteKey", title: i18n("Ayu.AIKeyDelete", locale), label: ""),
                .link(id: "model", title: i18n("Ayu.AIModel", locale), label: ai.model),
                .footer(i18n("VadoGram.AI.Footer", locale))
            ]),
            VadoGramListSection([
                .link(id: "language", title: i18n("Ayu.AILanguage", locale), label: AyuGramAssistantPreferences.language.isEmpty ? i18n("Ayu.AILanguageAuto", locale) : AyuGramAssistantPreferences.language),
                .link(id: "persona", title: i18n("Ayu.AIPersona", locale), label: AyuGramAssistantPreferences.persona.isEmpty ? "" : "✓"),
                .toggle(id: "styleLearning", title: i18n("Ayu.AIStyleLearn", locale), value: AyuGramStyleLearning.enabled),
                .link(id: "style", title: i18n("Ayu.AIStyle", locale), label: AyuGramStyleLearning.notes.isEmpty ? "" : "✓"),
                .footer(i18n("Ayu.AIStyleLearnInfo", locale))
            ])
        ]
    }, tap: { id, controller in
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let present: (ViewController) -> Void = { next in
            controller?.present(next, in: .window(.root))
        }
        switch id {
        case "open":
            (controller?.navigationController as? NavigationController)?.pushViewController(ayuGramAssistantController(context: context))
        case "provider":
            let sheet = ActionSheetController(presentationData: data)
            let current = AyuGramAssistantConfig.providerIndex
            var items: [ActionSheetItem] = []
            for (index, provider) in AyuGramAssistantProvider.all.enumerated() {
                items.append(ActionSheetButtonItem(title: (index == current ? "✓ " : "") + provider.title, color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    AyuGramAssistantConfig.providerIndex = index
                }))
            }
            sheet.setItemGroups([
                ActionSheetItemGroup(items: items),
                ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
            ])
            present(sheet)
        case "deleteKey":
            let provider = AyuGramAssistantConfig.current.provider
            present(textAlertController(context: context, title: provider.title, text: i18n("Ayu.AIKeyDelete", locale), actions: [
                TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .defaultAction, title: data.strings.Common_Delete, action: {
                    if !AyuGramAssistantConfig.removeKey(for: provider) {
                        present(textAlertController(context: context, title: nil, text: i18n("Ayu.AIKeyFailed", locale), actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
                    }
                })
            ]))
        case "key":
            let config = AyuGramAssistantConfig.current
            present(promptController(context: context, text: i18n("Ayu.AIKey", locale) + " · " + config.provider.title, value: "", placeholder: config.provider.keyHint, characterLimit: 400, apply: { value in
                guard let value, !value.isEmpty else { return }
                let success = AyuGramAssistantConfig.setKey(value, for: config.provider)
                present(textAlertController(context: context, title: config.provider.title, text: i18n(success ? "Ayu.AIKeyStored" : "Ayu.AIKeyFailed", locale), actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
            }))
        case "model":
            let config = AyuGramAssistantConfig.current
            present(promptController(context: context, text: i18n("Ayu.AIModel", locale) + " · " + config.provider.title, value: config.model, placeholder: config.provider.model, characterLimit: 200, apply: { value in
                if let value {
                    AyuGramAssistantConfig.setModel(value.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }))
        case "language":
            present(promptController(context: context, text: i18n("Ayu.AILanguageInfo", locale), value: AyuGramAssistantPreferences.language, placeholder: "Русский", characterLimit: 40, apply: { value in
                if let value {
                    AyuGramAssistantPreferences.language = value
                }
            }))
        case "persona":
            present(promptController(context: context, text: i18n("Ayu.AIPersonaInfo", locale), value: AyuGramAssistantPreferences.persona, placeholder: i18n("Ayu.AIPersonaHint", locale), characterLimit: 600, apply: { value in
                if let value {
                    AyuGramAssistantPreferences.persona = value
                }
            }))
        case "style":
            present(promptController(context: context, text: i18n("Ayu.AIStyleInfo", locale), value: AyuGramStyleLearning.notes, placeholder: i18n("Ayu.AIStyleHint", locale), characterLimit: 900, apply: { value in
                if let value {
                    if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        AyuGramStyleLearning.reset()
                    } else {
                        AyuGramStyleLearning.notes = value
                    }
                }
            }))
        default:
            break
        }
    }, toggle: { id, value in
        switch id {
        case "copilot":
            VadoGramSettings.chatCopilot = value
        case "styleLearning":
            AyuGramStyleLearning.enabled = value
        default:
            break
        }
    })
}
