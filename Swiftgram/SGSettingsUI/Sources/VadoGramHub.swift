// MARK: VadoGram — the mod's main screen: categories with black-and-white icons, ViPN and links.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import SGStrings

func vadoGramHubController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { _ in
        return "VadoGram"
    }, sections: { locale in
        return [
            VadoGramListSection([
                .header(i18n("VadoGram.Hub.Settings", locale)),
                .iconLink(id: "ghost", icon: "eye.slash", title: i18n("VadoGram.Group.Ghost", locale), label: ""),
                .iconLink(id: "deleted", icon: "trash", title: i18n("VadoGram.Group.Deleted", locale), label: ""),
                .iconLink(id: "restrictions", icon: "lock.open", title: i18n("VadoGram.Group.Restrictions", locale), label: ""),
                .iconLink(id: "sending", icon: "waveform", title: i18n("VadoGram.Group.Sending", locale), label: ""),
                .iconLink(id: "ai", icon: "sparkles", title: i18n("VadoGram.Group.AI", locale), label: ""),
                .iconLink(id: "security", icon: "shield", title: i18n("VadoGram.Security.Header", locale), label: ""),
                .iconLink(id: "notifications", icon: "bell", title: i18n("VadoGram.Group.Notifications", locale), label: ""),
                .iconLink(id: "interface", icon: "paintbrush", title: i18n("VadoGram.Group.Interface", locale), label: ""),
                .iconLink(id: "backup", icon: "arrow.up.arrow.down", title: i18n("VadoGram.Group.Backup", locale), label: "")
            ]),
            VadoGramListSection([
                .header("ViPN"),
                .iconLink(id: "vipnConnect", icon: "bolt.horizontal", title: i18n("VadoGram.ViPN.Connect", locale), label: ""),
                .iconLink(id: "vipnTrial", icon: "gift", title: i18n("VadoGram.ViPN.Trial", locale), label: ""),
                .iconLink(id: "vipnChannel", icon: "megaphone", title: i18n("VadoGram.ViPN.Channel", locale), label: ""),
                .footer(i18n("VadoGram.ViPN.Notice", locale))
            ]),
            VadoGramListSection([
                .header(i18n("VadoGram.Hub.Links", locale)),
                .iconLink(id: "channel", icon: "megaphone", title: i18n("VadoGram.Hub.Channel", locale), label: "@VadoGram"),
                .iconLink(id: "chat", icon: "bubble.left.and.bubble.right", title: i18n("VadoGram.Hub.Chat", locale), label: ""),
                .iconLink(id: "contact", icon: "paperplane", title: i18n("VadoGram.ContactDeveloper", locale), label: "@vadr0p"),
                .footer(i18n("VadoGram.About.Notice", locale))
            ])
        ]
    }, tap: { id, controller in
        let navigationController = controller?.navigationController as? NavigationController
        let openTelegram: (String) -> Void = { url in
            context.sharedContext.openExternalUrl(context: context, urlContext: .generic, url: url, forceExternal: false, presentationData: context.sharedContext.currentPresentationData.with { $0 }, navigationController: navigationController, dismissInput: {})
        }
        let page: VadoGramSettingsPage?
        switch id {
        case "ghost": page = .ghost
        case "deleted": page = .deleted
        case "restrictions": page = .restrictions
        case "sending": page = .sending
        case "ai": page = .ai
        case "security": page = .security
        case "notifications": page = .notifications
        case "interface": page = .interface
        case "backup": page = .backup
        default: page = nil
        }
        if let page {
            navigationController?.pushViewController(sgSettingsPageController(context: context, page: page))
            return
        }
        switch id {
        case "vipnConnect", "vipnTrial":
            openTelegram(vadoGramViPNBotURL)
        case "vipnChannel":
            if let url = vadoGramViPNChannelURL {
                openTelegram(url)
            }
        case "channel":
            openTelegram("https://t.me/VadoGram")
        case "chat":
            openTelegram("https://t.me/VadoGram?direct")
        case "contact":
            openTelegram("https://t.me/vadr0p")
        default:
            break
        }
    }, toggle: { _, _ in
    })
}
