// MARK: VadoGram — settings for word replacement and anti-caps (from BananaGram by decoder-dev).
import Foundation
import UIKit
import Display
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import PromptUI
import SGSimpleSettings
import SGStrings

public func vadoGramTextRulesSettingsController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { locale in
        return i18n("VadoGram.TextRules.Title", locale)
    }, sections: { locale in
        let rules = VadoGramSettings.textReplacementRules.components(separatedBy: "\n").filter { $0.contains("=") }
        return [
            VadoGramListSection([
                .toggle(id: "antiCaps", title: i18n("VadoGram.TextRules.AntiCaps", locale), value: VadoGramSettings.antiCaps),
                .footer(i18n("VadoGram.TextRules.AntiCaps.Notice", locale))
            ]),
            VadoGramListSection([
                .link(id: "rules", title: i18n("VadoGram.TextRules.Rules", locale), label: rules.isEmpty ? "" : "\(rules.count)"),
                .footer(i18n("VadoGram.TextRules.Rules.Notice", locale))
            ])
        ]
    }, tap: { id, controller in
        guard id == "rules" else {
            return
        }
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        controller?.present(promptController(context: context, text: i18n("VadoGram.TextRules.Rules.Prompt", locale), value: VadoGramSettings.textReplacementRules, placeholder: "спс = спасибо", characterLimit: 4000, apply: { value in
            if let value {
                VadoGramSettings.textReplacementRules = value
            }
        }), in: .window(.root))
    }, toggle: { id, value in
        if id == "antiCaps" {
            VadoGramSettings.antiCaps = value
        }
    })
}
