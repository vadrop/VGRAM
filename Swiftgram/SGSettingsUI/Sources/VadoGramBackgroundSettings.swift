// MARK: VadoGram — background mode for notifications without a push server (keep-alive from AyuGram iOS by mapix, GPL-2.0).
import Foundation
import UIKit
import Display
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import SGSimpleSettings
import SGStrings

public func vadoGramBackgroundSettingsController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { locale in
        return i18n("VadoGram.Background.Title", locale)
    }, sections: { locale in
        return [
            VadoGramListSection([
                .header(i18n("Ayu.BackgroundMode.Header", locale)),
                .link(id: "mode", title: i18n("Ayu.BackgroundMode", locale), label: i18n(AyuGramBackgroundMode.current.titleKey, locale)),
                .footer(i18n("VadoGram.Background.Notice", locale))
            ])
        ]
    }, tap: { id, controller in
        guard id == "mode" else {
            return
        }
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = []
        for mode in AyuGramBackgroundMode.allCases {
            items.append(ActionSheetButtonItem(title: (mode == AyuGramBackgroundMode.current ? "✓ " : "") + i18n(mode.titleKey, locale), color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                AyuGramBackgroundMode.current = mode
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        controller?.present(sheet, in: .window(.root))
    }, toggle: { _, _ in
    })
}
