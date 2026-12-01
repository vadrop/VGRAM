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
        return "VGram"
    }, sections: { locale in
        return [
            // MARK: VGram — laid out like BananaGram's Extras: search, Sections, Interface; black and white icons
            VadoGramListSection([
                .iconLink(id: "search", icon: "magnifyingglass", title: i18n("VGram.P.SearchRow", locale), label: "")
            ]),
            VadoGramListSection([
                .header(i18n("VGram.Hub.Sections", locale)),
                .iconLink(id: "ninja", icon: "bookmark.fill", title: i18n("VGram.P.Ninja", locale), label: ""),
                .iconLink(id: "ghost", icon: "moon.circle.fill", title: i18n("VGram.P.Ghost", locale), label: ""),
                .iconLink(id: "privacy", icon: "hand.raised.fill", title: i18n("VGram.P.Privacy", locale), label: ""),
                .iconLink(id: "security", icon: "checkmark.shield.fill", title: i18n("VGram.P.Security", locale), label: ""),
                .iconLink(id: "messages", icon: "bubble.left.and.bubble.right.fill", title: i18n("VGram.P.Messages", locale), label: ""),
                .iconLink(id: "calls", icon: "mic.fill", title: i18n("VGram.P.Calls", locale), label: ""),
                .iconLink(id: "profile", icon: "person.crop.circle.fill", title: i18n("VGram.P.Profile", locale), label: ""),
                .iconLink(id: "network", icon: "globe", title: i18n("VGram.P.Network", locale), label: "")
            ]),
            VadoGramListSection([
                .header(i18n("VGram.Hub.Look", locale)),
                .iconLink(id: "chatList", icon: "folder.fill", title: i18n("VGram.P.ChatList", locale), label: ""),
                .iconLink(id: "tabBar", icon: "list.bullet.rectangle.fill", title: i18n("VGram.P.TabBar", locale), label: ""),
                .iconLink(id: "appearance", icon: "paintbrush.pointed.fill", title: i18n("VGram.P.Appearance", locale), label: ""),
                .footer(i18n("VGram.Hub.Footer", locale))
            ]),
            VadoGramListSection([
                .header("VGram"),
                .iconLink(id: "ai", icon: "sparkles", title: i18n("VGram.P.AI", locale), label: ""),
                .iconLink(id: "backup", icon: "arrow.up.arrow.down", title: i18n("VGram.P.Backup", locale), label: "")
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
                .iconLink(id: "channel", icon: "megaphone", title: i18n("VadoGram.Hub.Channel", locale), label: "@VGRAM_iOS"),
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
        case "search": page = .search
        case "ninja": page = .ninja
        case "ghost": page = .ghost
        case "privacy": page = .privacy
        case "security": page = .security
        case "messages": page = .messages
        case "calls": page = .calls
        case "profile": page = .profile
        case "network": page = .network
        case "chatList": page = .chatList
        case "tabBar": page = .tabBar
        case "appearance": page = .appearance
        case "ai": page = .ai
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
            openTelegram("https://t.me/VGRAM_iOS")
        case "chat":
            openTelegram("https://t.me/VGRAM_iOS?direct")
        case "contact":
            openTelegram("https://t.me/vadr0p")
        default:
            break
        }
    }, toggle: { _, _ in
    })
}
