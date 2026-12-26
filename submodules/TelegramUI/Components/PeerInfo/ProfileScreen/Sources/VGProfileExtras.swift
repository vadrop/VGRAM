// MARK: VGRAM — item 269: the mod's extras in Telegram 13.5's new profile (Profile v2), as the classic profile has them.
// - The «⋯» menu: «Открыть в окне», «Локальное имя», and for groups and channels «Закреплённые», «Недавние действия»
//   (admins) and «Администраторы» (groups).
// - The info card: ID, data centre and the phone's country, the channel's or group's creation date, the registration date
//   and «Взаимный контакт», each under the same Swiftgram switches as in the classic profile; a tap copies the value.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ContextUI
import ChatListUI
import PeerInfoData
import PeerInfoUI
import ProfileModel
import TelegramStringFormatting
import SGSimpleSettings
import SGStrings
import SGSettingsUI

func vgProfileExtraRows(data: PeerInfoScreenData?, context: AccountContext, strings: PresentationStrings, isMyProfile: Bool) -> [ProfileInfoRow] {
    guard !VadoGramSettings.hideModButton, let data, let peer = data.peer else {
        return []
    }
    let lang = strings.baseLanguageCode
    var rows: [ProfileInfoRow] = []
    var idText = ""
    var isMutualContact = false
    switch peer {
    case let .user(user):
        idText = String(user.id.id._internalGetInt64Value())
        isMutualContact = user.flags.contains(.mutualContact)
    case let .channel(channel):
        idText = "-100" + String(channel.id.id._internalGetInt64Value())
    case let .legacyGroup(group):
        idText = "-" + String(group.id.id._internalGetInt64Value())
    default:
        break
    }
    // item 279: streamer mode hides IDs, data centre and country
    let streamerHides = VadoGramSettings.hideUsernamesAndIds
    if SGSimpleSettings.shared.showProfileId, !idText.isEmpty, !streamerHides {
        rows.append(.vgExtra(key: "id", label: "ID", value: idText))
    }
    if SGSimpleSettings.shared.showDC, !streamerHides {
        var dcId: Int?
        if let smallProfileImage = peer.smallProfileImage, let cloudResource = smallProfileImage.resource as? CloudPeerPhotoSizeMediaResource {
            dcId = cloudResource.datacenterId
        }
        var country = ""
        if let cachedData = data.cachedData as? CachedUserData, let phoneCountry = cachedData.peerStatusSettings?.phoneCountry {
            let countries = context.currentCountriesConfiguration.with { $0 }
            if let found = countries.countries.first(where: { $0.id == phoneCountry }) {
                country = found.localizedName ?? found.name
            } else if phoneCountry == "FT" {
                country = strings.Chat_NonContactUser_AnonymousNumber
            }
        }
        if dcId != nil || !country.isEmpty {
            let label = "dc: " + (dcId.flatMap { String($0) } ?? "?")
            rows.append(.vgExtra(key: "dc", label: label, value: country.isEmpty ? "—" : country))
        }
    }
    if SGSimpleSettings.shared.showCreationDate, let created = data.channelCreationTimestamp {
        rows.append(.vgExtra(key: "created", label: i18n("Chat.Created.Label", lang), value: stringForDate(timestamp: created, strings: strings)))
    }
    if SGSimpleSettings.shared.showRegDate {
        var regDateString = ""
        if let cachedData = data.cachedData as? CachedUserData, let registrationDate = cachedData.peerStatusSettings?.registrationDate {
            let components = registrationDate.components(separatedBy: ".")
            if components.count == 2, let first = Int32(components[0]), let second = Int32(components[1]) {
                regDateString = stringForMonth(strings: strings, month: first - 1, ofYear: second - 1900)
            }
        }
        if regDateString.isEmpty, let regDate = data.regDate {
            let timestamp = Int32((regDate.from + regDate.to) / 2)
            regDateString = stringForDateWithoutDay(date: Date(timeIntervalSince1970: Double(timestamp)), strings: strings)
        }
        if !regDateString.isEmpty {
            rows.append(.vgExtra(key: "regDate", label: i18n("Chat.RegDate", lang), value: regDateString))
        }
    }
    if isMutualContact && !isMyProfile {
        rows.append(.vgExtra(key: "mutual", label: "", value: i18n("MutualContact.Label", lang)))
    }
    return rows
}

/// The mod's items for the header's «⋯» menu.
func vgProfileMoreMenuExtras(context: AccountContext, data: PeerInfoScreenData?, controller: ViewController) -> [ContextMenuItem] {
    guard !VadoGramSettings.hideModButton, let data, let peer = data.peer else {
        return []
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    var items: [ContextMenuItem] = []
    if data.threadData == nil, data.savedMessagesPeer == nil, data.sharedMediaPeer == nil, let chatPeer = data.chatPeer {
        items += vgProfileChatMenuItems(context: context, peer: chatPeer, controller: controller, hide: vgHideChatFromList)
    }

    var canFloat = data.chatPeer?.id.namespace != Namespaces.Peer.SecretChat
    var isGroup = false
    var isChannel = false
    switch peer {
    case let .channel(channel):
        isChannel = true
        if case .group = channel.info {
            isGroup = true
        }
    case .legacyGroup:
        isGroup = true
    case .secretChat:
        canFloat = false
    default:
        break
    }
    weak let weakController = controller
    if canFloat {
        let title = peer.compactDisplayTitle
        items.append(.action(ContextMenuActionItem(text: i18n("VGram.FloatChat", lang), icon: { theme in
            generateTintedImage(image: UIImage(systemName: "rectangle.on.rectangle"), color: theme.contextMenu.primaryColor)
        }, action: { _, f in
            f(.dismissWithoutContent)
            let navigationController = weakController?.navigationController as? NavigationController
            ayuGramOpenFloatingChat(context: context, peerId: peer.id, title: title, isGroup: isGroup, openChat: { [weak navigationController] in
                guard let navigationController else {
                    return
                }
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), keepStack: .default))
            })
        })))
    }
    items.append(.action(ContextMenuActionItem(text: i18n("VGram.LocalName", lang), icon: { theme in
        generateTintedImage(image: UIImage(systemName: "character.cursor.ibeam"), color: theme.contextMenu.primaryColor)
    }, action: { _, f in
        f(.dismissWithoutContent)
        weakController?.present(vgLocalNameController(context: context, peer: peer), in: .window(.root))
    })))
    if isChannel || isGroup {
        items.append(.action(ContextMenuActionItem(text: presentationData.strings.Channel_AdminLogFilter_EventsPinned, icon: { theme in
            generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/PinnedList"), color: theme.contextMenu.primaryColor)
        }, action: { _, f in
            f(.dismissWithoutContent)
            NotificationCenter.default.post(name: NSNotification.Name("SGShowHiddenPinnedMessages"), object: peer.id)
            if let navigationController = weakController?.navigationController as? NavigationController {
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), keepStack: .default))
            }
        })))
    }
    if case let .channel(channel) = peer, channel.adminRights != nil || channel.flags.contains(.isCreator) {
        items.append(.action(ContextMenuActionItem(text: presentationData.strings.Group_Info_AdminLog, icon: { theme in
            generateTintedImage(image: UIImage(bundleImageName: "Peer Info/RefProgram/IntroListEye"), color: theme.contextMenu.primaryColor)
        }, action: { _, f in
            f(.dismissWithoutContent)
            let recent = context.sharedContext.makeChatRecentActionsController(context: context, peer: peer, adminPeerId: nil, starsState: data.starsRevenueStatsState)
            (weakController?.navigationController as? NavigationController)?.pushViewController(recent)
        })))
    }
    if isGroup, case .channel = peer {
        items.append(.action(ContextMenuActionItem(text: presentationData.strings.GroupInfo_Administrators, icon: { theme in
            generateTintedImage(image: UIImage(bundleImageName: "Chat List/ProxyShieldIcon"), color: theme.contextMenu.primaryColor)
        }, action: { _, f in
            f(.dismissWithoutContent)
            (weakController?.navigationController as? NavigationController)?.pushViewController(channelAdminsController(context: context, peerId: peer.id))
        })))
    }
    return items
}

/// MARK: VGRAM — item 279: streamer mode in the new profile: your number (hidePhoneInSettings), other people's numbers
/// (hideAllPhones) and every username (hideUsernamesAndIds) are left out of the info card.
func vgStreamerFilteredRows(_ rows: [ProfileInfoRow], isMyProfile: Bool) -> [ProfileInfoRow] {
    let hidePhone = isMyProfile ? (SGSimpleSettings.shared.hidePhoneInSettings || VadoGramSettings.hideAllPhones) : VadoGramSettings.hideAllPhones
    let hideUsername = VadoGramSettings.hideUsernamesAndIds
    if !hidePhone && !hideUsername {
        return rows
    }
    return rows.filter { row in
        switch row {
        case .phone:
            return !hidePhone
        case .username:
            return !hideUsername
        default:
            return true
        }
    }
}
