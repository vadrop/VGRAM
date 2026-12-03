// MARK: VadoGram — the mod's main screen: categories with black-and-white icons, ViPN and links.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import SGStrings

// MARK: VGRAM — every open VGRAM menu, so a shake can tell that you are inside the mod and close it
let vgOpenHubControllers = NSHashTable<ViewController>.weakObjects()

func vadoGramHubController(context: AccountContext) -> ViewController {
    let controller = vadoGramHubListController(context: context)
    vgOpenHubControllers.add(controller)
    return controller
}

private func vadoGramHubListController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { _ in
        return "VGRAM"
    }, sections: { locale in
        // MARK: VGram — laid out like AorusGram's menu: the wordmark on top,
        // a few large groups, each row with a bold title, a grey line saying what is inside, and a plain white icon.
        let row: (String, String, String) -> VadoGramListRow = { id, icon, titleKey in
            return .richLink(id: id, icon: icon, title: i18n(titleKey, locale), subtitle: i18n("VGram.Hub.Sub." + id, locale))
        }
        return [
            VadoGramListSection([
                .logo
            ]),
            VadoGramListSection([
                row("ghost", "moon", "VGram.P.Ghost"),
                row("privacy", "hand.raised", "VGram.P.Privacy"),
                row("security", "lock.shield", "VGram.P.Security"),
                row("ninja", "clock.arrow.circlepath", "VGram.P.Ninja")
            ]),
            VadoGramListSection([
                row("messages", "bubble.left.and.bubble.right", "VGram.P.Messages"),
                row("calls", "phone", "VGram.P.Calls"),
                row("profile", "person.crop.circle", "VGram.P.Profile"),
                row("network", "globe", "VGram.P.Network")
            ]),
            VadoGramListSection([
                row("chatList", "list.bullet.rectangle", "VGram.P.ChatList"),
                row("tabBar", "square.bottomhalf.filled", "VGram.P.TabBar"),
                row("appearance", "paintbrush", "VGram.P.Appearance")
            ]),
            VadoGramListSection([
                row("bookmarks", "bookmark", "VGram.Bookmarks"),
                row("activity", "clock.arrow.circlepath", "VGram.Activity"),
                row("ai", "sparkles", "VGram.P.AI"),
                row("backup", "arrow.up.arrow.down", "VGram.P.Backup")
            ]),
            VadoGramListSection([
                .header("ViPN"),
                .richLink(id: "vipnConnect", icon: "bolt", title: i18n("VadoGram.ViPN.Connect", locale), subtitle: i18n("VGram.Hub.Sub.vipnConnect", locale)),
                .richLink(id: "vipnTrial", icon: "gift", title: i18n("VadoGram.ViPN.Trial", locale), subtitle: i18n("VGram.Hub.Sub.vipnTrial", locale)),
                .richLink(id: "vipnChannel", icon: "megaphone", title: i18n("VadoGram.ViPN.Channel", locale), subtitle: i18n("VGram.Hub.Sub.vipnChannel", locale)),
                .footer(i18n("VadoGram.ViPN.Notice", locale))
            ]),
            VadoGramListSection([
                .header(i18n("VadoGram.Hub.Links", locale)),
                .richLink(id: "whatsNew", icon: "sparkles.rectangle.stack", title: i18n("VGram.WhatsNew.Button", locale), subtitle: ""),
                .richLink(id: "channel", icon: "megaphone", title: i18n("VadoGram.Hub.Channel", locale), subtitle: "@VGRAM_iOS"),
                .richLink(id: "chat", icon: "bubble.left", title: i18n("VadoGram.Hub.Chat", locale), subtitle: i18n("VGram.Hub.Sub.chat", locale)),
                .richLink(id: "contact", icon: "paperplane", title: i18n("VadoGram.ContactDeveloper", locale), subtitle: "@vadr0p"),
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
        if id == "bookmarks" {
            navigationController?.pushViewController(vgBookmarksController(context: context))
            return
        }
        if id == "activity" {
            navigationController?.pushViewController(vgActivityLogController(context: context))
            return
        }
        switch id {
        case "whatsNew":
            vgPresentWhatsNew(context: context)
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
    }) // MARK: VGRAM — no settings search: removed at the user's request (item 55)
}
