// MARK: Swiftgram
import SGLogging
import SGSimpleSettings
import SGStrings
import SGAPIToken

import SGItemListUI
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import MtProtoKit
import MessageUI
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import PresentationDataUtils
import OverlayStatusController
import AccountContext
import AppBundle
import WebKit
import PeerNameColorScreen
import UndoUI


private enum SGControllerSection: Int32, SGItemListSection {
    case search
    case vadogram // MARK: VadoGram — about and contact
    case vgGhost
    case vgDeleted
    case vgRestrictions
    case vgSending
    case vgAI
    case vgSecurity
    case vgNotifications
    case vgViPN
    case vgBackup
    case trending
    case content
    case tabs
    case folders
    case chatList
    case profiles
    case stories
    case translation
    case voiceMessages
    case calls
    case photo
    case stickers
    case videoNotes
    case contextMenu
    case accountColors
    case other
    case mod
}

private enum SGBoolSetting: String {
    case hidePhoneInSettings
    case showTabNames
    case showContactsTab
    case showCallsTab
    case wideTabBar
    case foldersAtBottom
    case startTelescopeWithRearCam
    case hideStories
    case uploadSpeedBoost
    case showProfileId
    case warnOnStoriesOpen
    case sendWithReturnKey
    case rememberLastFolder
    case sendLargePhotos
    case storyStealthMode
    case disableSwipeToRecordStory
    case disableDeleteChatSwipeOption
    case quickTranslateButton
    case hideReactions
    case showRepostToStory
    case contextShowSelectFromUser
    case contextShowSaveToCloud
    case contextShowHideForwardName
    case contextShowRestrict
    case contextShowReport
    case contextShowReply
    case contextShowPin
    case contextShowSaveMedia
    case contextShowMessageReplies
    case contextShowJson
    case disableScrollToNextChannel
    case disableScrollToNextTopic
    case disableChatSwipeOptions
    case disableGalleryCamera
    case disableGalleryCameraPreview
    case disableSendAsButton
    case disableSnapDeletionEffect
    case stickerTimestamp
    case hideRecordingButton
    case hideTabBar
    case showDC
    case showCreationDate
    case showRegDate
    case compactChatList
    case compactMessagePreview
    case compactFolderNames
    case allChatsHidden
    case defaultEmojisFirst
    case messageDoubleTapActionOutgoingEdit
    case wideChannelPosts
    case forceEmojiTab
    case forceBuiltInMic
    case secondsInMessages
    case hideChannelBottomButton
    case confirmCalls
    case swipeForVideoPIP
    case enableVoipTcp
    case nyStyleSnow
    case nyStyleLightning
    case tabBarSearchEnabled
    case videoControlsInFooter
    case combinedMediaViewer
    case hideAccountInNotifications
    // MARK: Swiftgram Mod / VadoGram
    case keepDeletedMessages
    case ignoreProtectedContent
    case ghostReadReceipts
    case ghostTyping
    case ghostOnlineStatus
    case stealthViewOnce
    case showDeletedBadge
    case saveEditHistory
    case bypassIOSRestrictions
    case hideSponsoredMessages
    case ghostModeAll
    case hideBlockedUsers
    // MARK: VadoGram
    case vgHideSecretScreenshots
    case vgKeepRemovedChats
    case vgRestoreDeletedGifts
    case vgBlockQrLogin
    case vgGuardLoginCodes
    case vgBlockPhoneSharing
    case vgWarnMiniApps
    case vgConfirmWebsiteLinks
    case vgHideOnScreenRecording
    case vgPreviewVoice
    case vgAlwaysOnline
}

private enum SGOneFromManySetting: String {
    case nyStyle
    case bottomTabStyle
    case downloadSpeedBoost
    case allChatsTitleLengthOverride
//    case allChatsFolderPositionOverride
    case translationBackend
    case transcriptionBackend
    // MARK: Swiftgram Mod
    case deletedBadgeText
    case deletedBadgeColor
}

private enum SGSliderSetting: String {
    case accountColorsSaturation
    case outgoingPhotoQuality
    case stickerSize
}

private enum SGDisclosureLink: String {
    case contentSettings
    case languageSettings
    case deletedMessagesLog // MARK: Swiftgram Mod
    // MARK: VadoGram
    case plugins
    case assistant
    case background
    case textRules
    case voiceChanger
    case backup
    case notifications
    case contactDeveloper
    case vipnConnect
    case vipnTrial
    case vipnChannel
}

private struct PeerNameColorScreenState: Equatable {
    var updatedNameColor: PeerNameColor?
    var updatedBackgroundEmojiId: Int64?
}

private struct SGSettingsControllerState: Equatable {
    var searchQuery: String?
}

// MARK: VadoGram — the mod settings are split into pages that open from the VadoGram hub
public enum VadoGramSettingsPage: Equatable {
    case ghost
    case deleted
    case restrictions
    case sending
    case ai
    case security
    case notifications
    case backup
    case interface

    fileprivate var sections: Set<Int32> {
        let list: [SGControllerSection]
        switch self {
        case .ghost: list = [.vgGhost]
        case .deleted: list = [.vgDeleted]
        case .restrictions: list = [.vgRestrictions]
        case .sending: list = [.vgSending]
        case .ai: list = [.vgAI]
        case .security: list = [.vgSecurity]
        case .notifications: list = [.vgNotifications]
        case .backup: list = [.vgBackup]
        case .interface: list = [.search, .trending, .content, .tabs, .folders, .chatList, .profiles, .stories, .translation, .voiceMessages, .calls, .photo, .stickers, .videoNotes, .contextMenu, .accountColors, .other]
        }
        return Set(list.map { $0.rawValue })
    }

    public var titleKey: String {
        switch self {
        case .ghost: return "VadoGram.Group.Ghost"
        case .deleted: return "VadoGram.Group.Deleted"
        case .restrictions: return "VadoGram.Group.Restrictions"
        case .sending: return "VadoGram.Group.Sending"
        case .ai: return "VadoGram.Group.AI"
        case .security: return "VadoGram.Security.Header"
        case .notifications: return "VadoGram.Group.Notifications"
        case .backup: return "VadoGram.Group.Backup"
        case .interface: return "VadoGram.Group.Interface"
        }
    }
}

private typealias SGControllerEntry = SGItemListUIEntry<SGControllerSection, SGBoolSetting, SGSliderSetting, SGOneFromManySetting, SGDisclosureLink, AnyHashable>

private func SGControllerEntries(presentationData: PresentationData, callListSettings: CallListSettings, experimentalUISettings: ExperimentalUISettings, appConfiguration: AppConfiguration, nameColors: PeerNameColors, state: SGSettingsControllerState, page: VadoGramSettingsPage) -> [SGControllerEntry] {
    
    let lang = presentationData.strings.baseLanguageCode
    let strings = presentationData.strings
    let newStr = strings.Settings_New
    var entries: [SGControllerEntry] = []
    
    let id = SGItemListCounter()
    
    entries.append(.searchInput(id: id.count, section: .search, title: NSAttributedString(string: "🔍"), text: state.searchQuery ?? "", placeholder: strings.Common_Search))
    
    // MARK: VadoGram — every mod feature, grouped, each with a short description
    entries.append(.header(id: id.count, section: .vadogram, text: i18n("VadoGram.Header", lang), badge: nil))
    entries.append(.disclosure(id: id.count, section: .vadogram, link: .contactDeveloper, text: i18n("VadoGram.ContactDeveloper", lang)))
    entries.append(.notice(id: id.count, section: .vadogram, text: i18n("VadoGram.About.Notice", lang)))

    // Ghost mode and privacy
    entries.append(.header(id: id.count, section: .vgGhost, text: i18n("VadoGram.Group.Ghost", lang), badge: nil))
    let sgGhostModeAll = SGSimpleSettings.shared.ghostReadReceipts && SGSimpleSettings.shared.ghostTyping && SGSimpleSettings.shared.ghostOnlineStatus && SGSimpleSettings.shared.storyStealthMode
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .ghostModeAll, value: sgGhostModeAll, text: i18n("Settings.Mod.Ghost.All", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("Settings.Mod.Ghost.All.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .ghostReadReceipts, value: SGSimpleSettings.shared.ghostReadReceipts, text: i18n("Settings.Mod.Ghost.ReadReceipts", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("Settings.Mod.Ghost.ReadReceipts.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .ghostTyping, value: SGSimpleSettings.shared.ghostTyping, text: i18n("Settings.Mod.Ghost.Typing", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("VadoGram.Ghost.Typing.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .ghostOnlineStatus, value: SGSimpleSettings.shared.ghostOnlineStatus, text: i18n("Settings.Mod.Ghost.OnlineStatus", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("Settings.Mod.Ghost.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .vgAlwaysOnline, value: VadoGramSettings.alwaysOnline, text: i18n("VadoGram.AlwaysOnline", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("VadoGram.AlwaysOnline.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .vgHideSecretScreenshots, value: VadoGramSettings.hideSecretScreenshots, text: i18n("VadoGram.HideSecretScreenshots", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("VadoGram.HideSecretScreenshots.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .vgHideOnScreenRecording, value: VadoGramSettings.hideOnScreenRecording, text: i18n("VadoGram.ScreenShield", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("VadoGram.ScreenShield.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .hideBlockedUsers, value: SGSimpleSettings.shared.hideBlockedUsers, text: i18n("Settings.Mod.HideBlocked", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("Settings.Mod.HideBlocked.Notice", lang)))

    // Deleted and edited messages
    entries.append(.header(id: id.count, section: .vgDeleted, text: i18n("VadoGram.Group.Deleted", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .vgDeleted, settingName: .keepDeletedMessages, value: SGSimpleSettings.shared.keepDeletedMessages, text: i18n("Settings.Mod.KeepDeleted", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgDeleted, text: i18n("Settings.Mod.KeepDeleted.Notice", lang)))
    entries.append(.disclosure(id: id.count, section: .vgDeleted, link: .deletedMessagesLog, text: i18n("DeletedLog.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgDeleted, text: i18n("VadoGram.DeletedLog.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgDeleted, settingName: .showDeletedBadge, value: SGSimpleSettings.shared.showDeletedBadge, text: i18n("Settings.Mod.DeletedBadge", lang), enabled: true))
    entries.append(.oneFromManySelector(id: id.count, section: .vgDeleted, settingName: .deletedBadgeText, text: i18n("Settings.Mod.DeletedBadge.Label", lang), value: i18n("Settings.Mod.DeletedBadge.Label.\(SGSimpleSettings.shared.deletedBadgeText)", lang), enabled: SGSimpleSettings.shared.showDeletedBadge))
    entries.append(.oneFromManySelector(id: id.count, section: .vgDeleted, settingName: .deletedBadgeColor, text: i18n("Settings.Mod.DeletedBadge.Color", lang), value: i18n("Settings.Mod.DeletedBadge.Color.\(SGSimpleSettings.shared.deletedBadgeColor)", lang), enabled: SGSimpleSettings.shared.showDeletedBadge))
    entries.append(.notice(id: id.count, section: .vgDeleted, text: i18n("VadoGram.DeletedBadge.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgDeleted, settingName: .saveEditHistory, value: SGSimpleSettings.shared.saveEditHistory, text: i18n("Settings.Mod.EditHistory", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgDeleted, text: i18n("Settings.Mod.EditHistory.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgDeleted, settingName: .vgKeepRemovedChats, value: VadoGramSettings.keepRemovedChats, text: i18n("VadoGram.KeepRemovedChats", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgDeleted, text: i18n("VadoGram.KeepRemovedChats.Notice", lang)))

    // Restrictions
    entries.append(.header(id: id.count, section: .vgRestrictions, text: i18n("VadoGram.Group.Restrictions", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .ignoreProtectedContent, value: SGSimpleSettings.shared.ignoreProtectedContent, text: i18n("Settings.Mod.IgnoreProtected", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("Settings.Mod.IgnoreProtected.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .stealthViewOnce, value: SGSimpleSettings.shared.stealthViewOnce, text: i18n("Settings.Mod.StealthViewOnce", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("Settings.Mod.StealthViewOnce.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .bypassIOSRestrictions, value: SGSimpleSettings.shared.bypassIOSRestrictions, text: i18n("Settings.Mod.BypassRestrictions", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("Settings.Mod.BypassRestrictions.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .hideSponsoredMessages, value: SGSimpleSettings.shared.hideSponsoredMessages, text: i18n("Settings.Mod.HideSponsored", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("Settings.Mod.HideSponsored.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .vgRestoreDeletedGifts, value: VadoGramSettings.restoreDeletedGifts, text: i18n("VadoGram.RestoreDeletedGifts", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("VadoGram.RestoreDeletedGifts.Notice", lang)))

    // Messages and voice
    entries.append(.header(id: id.count, section: .vgSending, text: i18n("VadoGram.Group.Sending", lang), badge: nil))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .textRules, text: i18n("VadoGram.TextRules.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VadoGram.TextRules.Short", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .voiceChanger, text: i18n("VadoGram.Voice.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VadoGram.Voice.Short", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgPreviewVoice, value: VadoGramSettings.previewVoiceBeforeSending, text: i18n("VadoGram.PreviewVoice", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VadoGram.PreviewVoice.Notice", lang)))

    // AI and plugins
    entries.append(.header(id: id.count, section: .vgAI, text: i18n("VadoGram.Group.AI", lang), badge: nil))
    entries.append(.disclosure(id: id.count, section: .vgAI, link: .assistant, text: i18n("Ayu.AISection", lang)))
    entries.append(.notice(id: id.count, section: .vgAI, text: i18n("VadoGram.AI.Short", lang)))
    entries.append(.disclosure(id: id.count, section: .vgAI, link: .plugins, text: i18n("Ayu.Plugins.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgAI, text: i18n("VadoGram.Plugins.Short", lang)))

    // Account protection
    entries.append(.header(id: id.count, section: .vgSecurity, text: i18n("VadoGram.Security.Header", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .vgSecurity, settingName: .vgBlockQrLogin, value: VadoGramSettings.blockQrLogin, text: i18n("VadoGram.Security.BlockQr", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSecurity, text: i18n("VadoGram.Security.BlockQr.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSecurity, settingName: .vgGuardLoginCodes, value: VadoGramSettings.guardLoginCodes, text: i18n("VadoGram.Security.GuardCodes", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSecurity, text: i18n("VadoGram.Security.GuardCodes.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSecurity, settingName: .vgBlockPhoneSharing, value: VadoGramSettings.blockPhoneSharing, text: i18n("VadoGram.Security.BlockPhone", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSecurity, text: i18n("VadoGram.Security.BlockPhone.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSecurity, settingName: .vgWarnMiniApps, value: VadoGramSettings.warnMiniApps, text: i18n("VadoGram.Security.WarnMiniApps", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSecurity, text: i18n("VadoGram.Security.WarnMiniApps.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSecurity, settingName: .vgConfirmWebsiteLinks, value: VadoGramSettings.confirmWebsiteLinks, text: i18n("VadoGram.Security.ConfirmLinks", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSecurity, text: i18n("VadoGram.Security.ConfirmLinks.Notice", lang)))

    // Notifications
    entries.append(.header(id: id.count, section: .vgNotifications, text: i18n("VadoGram.Group.Notifications", lang), badge: nil))
    entries.append(.disclosure(id: id.count, section: .vgNotifications, link: .background, text: i18n("VadoGram.Background.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgNotifications, text: i18n("VadoGram.Background.Short", lang)))
    entries.append(.disclosure(id: id.count, section: .vgNotifications, link: .notifications, text: i18n("VadoGram.Bark.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgNotifications, text: i18n("VadoGram.Bark.Short", lang)))

    // ViPN, the developer's VPN: the buttons only open its bot and channel in Telegram
    entries.append(.header(id: id.count, section: .vgViPN, text: "ViPN", badge: nil))
    entries.append(.disclosure(id: id.count, section: .vgViPN, link: .vipnConnect, text: i18n("VadoGram.ViPN.Connect", lang)))
    entries.append(.disclosure(id: id.count, section: .vgViPN, link: .vipnTrial, text: i18n("VadoGram.ViPN.Trial", lang)))
    if vadoGramViPNChannelURL != nil {
        entries.append(.disclosure(id: id.count, section: .vgViPN, link: .vipnChannel, text: i18n("VadoGram.ViPN.Channel", lang)))
    } else {
        id.increment(1)
    }
    entries.append(.notice(id: id.count, section: .vgViPN, text: i18n("VadoGram.ViPN.Notice", lang)))

    // Settings backup
    entries.append(.header(id: id.count, section: .vgBackup, text: i18n("VadoGram.Group.Backup", lang), badge: nil))
    entries.append(.disclosure(id: id.count, section: .vgBackup, link: .backup, text: i18n("VadoGram.Backup.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgBackup, text: i18n("VadoGram.Backup.Notice", lang)))

    // Interface settings from Swiftgram follow below.
    
    
    if SGSimpleSettings.shared.canUseNY {
        entries.append(.header(id: id.count, section: .trending, text: i18n("Settings.NY.Header", lang), badge: newStr))
        entries.append(.toggle(id: id.count, section: .trending, settingName: .nyStyleSnow, value: SGSimpleSettings.shared.nyStyle == SGSimpleSettings.NYStyle.snow.rawValue, text: i18n("Settings.NY.Style.snow", lang), enabled: true))
        entries.append(.toggle(id: id.count, section: .trending, settingName: .nyStyleLightning, value: SGSimpleSettings.shared.nyStyle == SGSimpleSettings.NYStyle.lightning.rawValue, text: i18n("Settings.NY.Style.lightning", lang), enabled: true))
        // entries.append(.oneFromManySelector(id: id.count, section: .trending, settingName: .nyStyle, text: i18n("Settings.NY.Style", lang), value: i18n("Settings.NY.Style.\(SGSimpleSettings.shared.nyStyle)", lang), enabled: true))
        entries.append(.notice(id: id.count, section: .trending, text: i18n("Settings.NY.Notice", lang)))
    } else {
        id.increment(3)
    }
    
    if appConfiguration.sgWebSettings.global.canEditSettings {
        entries.append(.disclosure(id: id.count, section: .content, link: .contentSettings, text: i18n("Settings.ContentSettings", lang)))
    } else {
        id.increment(1)
    }
    
    entries.append(.header(id: id.count, section: .tabs, text: i18n("Settings.Tabs.Header", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .tabs, settingName: .hideTabBar, value: SGSimpleSettings.shared.hideTabBar, text: i18n("Settings.Tabs.HideTabBar", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .tabs, settingName: .showContactsTab, value: callListSettings.showContactsTab, text: i18n("Settings.Tabs.ShowContacts", lang), enabled: !SGSimpleSettings.shared.hideTabBar))
    entries.append(.toggle(id: id.count, section: .tabs, settingName: .showCallsTab, value: callListSettings.showTab, text: strings.CallSettings_TabIcon, enabled: !SGSimpleSettings.shared.hideTabBar))
    entries.append(.toggle(id: id.count, section: .tabs, settingName: .showTabNames, value: SGSimpleSettings.shared.showTabNames, text: i18n("Settings.Tabs.ShowNames", lang), enabled: !SGSimpleSettings.shared.hideTabBar))
    entries.append(.toggle(id: id.count, section: .tabs, settingName: .tabBarSearchEnabled, value: SGSimpleSettings.shared.tabBarSearchEnabled, text: i18n("Settings.Tabs.SearchButton", lang), enabled: !SGSimpleSettings.shared.hideTabBar))
    entries.append(.toggle(id: id.count, section: .tabs, settingName: .wideTabBar, value: SGSimpleSettings.shared.wideTabBar, text: i18n("Settings.Tabs.WideTabBar", lang), enabled: !SGSimpleSettings.shared.hideTabBar))
    entries.append(.notice(id: id.count, section: .tabs, text: i18n("Settings.Tabs.WideTabBar.Notice", lang)))
    
    entries.append(.header(id: id.count, section: .folders, text: strings.Settings_ChatFolders.uppercased(), badge: nil))
    entries.append(.toggle(id: id.count, section: .folders, settingName: .foldersAtBottom, value: experimentalUISettings.foldersTabAtBottom, text: i18n("Settings.Folders.BottomTab", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .folders, settingName: .allChatsHidden, value: SGSimpleSettings.shared.allChatsHidden, text: i18n("Settings.Folders.AllChatsHidden", lang, strings.ChatList_Tabs_AllChats), enabled: true))
    #if DEBUG
//    entries.append(.oneFromManySelector(id: id.count, section: .folders, settingName: .allChatsFolderPositionOverride, text: i18n("Settings.Folders.AllChatsPlacement", lang), value: i18n("Settings.Folders.AllChatsPlacement.\(SGSimpleSettings.shared.allChatsFolderPositionOverride)", lang), enabled: true))
    #endif
    entries.append(.toggle(id: id.count, section: .folders, settingName: .compactFolderNames, value: SGSimpleSettings.shared.compactFolderNames, text: i18n("Settings.Folders.CompactNames", lang), enabled: true))
    entries.append(.oneFromManySelector(id: id.count, section: .folders, settingName: .allChatsTitleLengthOverride, text: i18n("Settings.Folders.AllChatsTitle", lang), value: i18n("Settings.Folders.AllChatsTitle.\(SGSimpleSettings.shared.allChatsTitleLengthOverride)", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .folders, settingName: .rememberLastFolder, value: SGSimpleSettings.shared.rememberLastFolder, text: i18n("Settings.Folders.RememberLast", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .folders, text: i18n("Settings.Folders.RememberLast.Notice", lang)))
    
    entries.append(.header(id: id.count, section: .chatList, text: i18n("Settings.ChatList.Header", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .chatList, settingName: .compactChatList, value: SGSimpleSettings.shared.compactChatList, text: i18n("Settings.CompactChatList", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .chatList, settingName: .compactMessagePreview, value: SGSimpleSettings.shared.chatListLines != SGSimpleSettings.ChatListLines.three.rawValue, text: i18n("Settings.CompactMessagePreview", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .chatList, settingName: .disableChatSwipeOptions, value: !SGSimpleSettings.shared.disableChatSwipeOptions, text: i18n("Settings.ChatSwipeOptions", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .chatList, settingName: .disableDeleteChatSwipeOption, value: !SGSimpleSettings.shared.disableDeleteChatSwipeOption, text: i18n("Settings.DeleteChatSwipeOption", lang), enabled: !SGSimpleSettings.shared.disableChatSwipeOptions))
    
    entries.append(.header(id: id.count, section: .profiles, text: i18n("Settings.Profiles.Header", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .profiles, settingName: .showProfileId, value: SGSimpleSettings.shared.showProfileId, text: i18n("Settings.ShowProfileID", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .profiles, settingName: .showDC, value: SGSimpleSettings.shared.showDC, text: i18n("Settings.ShowDC", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .profiles, settingName: .showRegDate, value: SGSimpleSettings.shared.showRegDate, text: i18n("Settings.ShowRegDate", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .profiles, text: i18n("Settings.ShowRegDate.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .profiles, settingName: .showCreationDate, value: SGSimpleSettings.shared.showCreationDate, text: i18n("Settings.ShowCreationDate", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .profiles, text: i18n("Settings.ShowCreationDate.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .profiles, settingName: .confirmCalls, value: SGSimpleSettings.shared.confirmCalls, text: i18n("Settings.CallConfirmation", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .profiles, text: i18n("Settings.CallConfirmation.Notice", lang)))
    
    entries.append(.header(id: id.count, section: .stories, text: strings.AutoDownloadSettings_Stories.uppercased(), badge: nil))
    entries.append(.toggle(id: id.count, section: .stories, settingName: .hideStories, value: SGSimpleSettings.shared.hideStories, text: i18n("Settings.Stories.Hide", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .stories, settingName: .disableSwipeToRecordStory, value: SGSimpleSettings.shared.disableSwipeToRecordStory, text: i18n("Settings.Stories.DisableSwipeToRecord", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .stories, settingName: .warnOnStoriesOpen, value: SGSimpleSettings.shared.warnOnStoriesOpen, text: i18n("Settings.Stories.WarnBeforeView", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .stories, settingName: .showRepostToStory, value: SGSimpleSettings.shared.showRepostToStoryV2, text: strings.Share_RepostToStory.replacingOccurrences(of: "\n", with: " "), enabled: true))
    if SGSimpleSettings.shared.canUseStealthMode {
        entries.append(.toggle(id: id.count, section: .stories, settingName: .storyStealthMode, value: SGSimpleSettings.shared.storyStealthMode, text: strings.Story_StealthMode_Title, enabled: true))
        entries.append(.notice(id: id.count, section: .stories, text: strings.Story_StealthMode_ControlText))
    } else {
        id.increment(2)
    }

    
    entries.append(.header(id: id.count, section: .translation, text: strings.Localization_TranslateMessages.uppercased(), badge: nil))
    entries.append(.oneFromManySelector(id: id.count, section: .translation, settingName: .translationBackend, text: i18n("Settings.Translation.Backend", lang), value: i18n("Settings.Translation.Backend.\(SGSimpleSettings.shared.translationBackend)", lang), enabled: true))
    if SGSimpleSettings.shared.translationBackendEnum != .gtranslate {
        entries.append(.notice(id: id.count, section: .translation, text: i18n("Settings.Translation.Backend.Notice", lang, "Settings.Translation.Backend.\(SGSimpleSettings.TranslationBackend.gtranslate.rawValue)".i18n(lang))))
    } else {
        id.increment(1)
    }
    entries.append(.toggle(id: id.count, section: .translation, settingName: .quickTranslateButton, value: SGSimpleSettings.shared.quickTranslateButton, text: i18n("Settings.Translation.QuickTranslateButton", lang), enabled: true))
    entries.append(.disclosure(id: id.count, section: .translation, link: .languageSettings, text: strings.Localization_TranslateEntireChat))
    entries.append(.notice(id: id.count, section: .translation, text: i18n("Common.NoTelegramPremiumNeeded", lang, strings.Settings_Premium)))

    entries.append(.header(id: id.count, section: .voiceMessages, text: "Settings.Transcription.Header".i18n(lang), badge: nil))
    entries.append(.oneFromManySelector(id: id.count, section: .voiceMessages, settingName: .transcriptionBackend, text: i18n("Settings.Transcription.Backend", lang), value: i18n("Settings.Transcription.Backend.\(SGSimpleSettings.shared.transcriptionBackend)", lang), enabled: true))
    if SGSimpleSettings.shared.transcriptionBackendEnum != .apple {
        entries.append(.notice(id: id.count, section: .voiceMessages, text: i18n("Settings.Transcription.Backend.Notice", lang, "Settings.Transcription.Backend.\(SGSimpleSettings.TranscriptionBackend.apple.rawValue)".i18n(lang))))
    } else {
        id.increment(1)
    }
    entries.append(.header(id: id.count, section: .voiceMessages, text: strings.Privacy_VoiceMessages.uppercased(), badge: nil))
    entries.append(.toggle(id: id.count, section: .voiceMessages, settingName: .forceBuiltInMic, value: SGSimpleSettings.shared.forceBuiltInMic, text: i18n("Settings.forceBuiltInMic", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .voiceMessages, text: i18n("Settings.forceBuiltInMic.Notice", lang)))

    entries.append(.header(id: id.count, section: .calls, text: strings.Calls_TabTitle.uppercased(), badge: nil))
    entries.append(.toggle(id: id.count, section: .calls, settingName: .enableVoipTcp, value: experimentalUISettings.enableVoipTcp, text: "Force TCP", enabled: true))
    entries.append(.notice(id: id.count, section: .calls, text: "Common.KnowWhatYouDo".i18n(lang)))
    
    entries.append(.header(id: id.count, section: .photo, text: strings.NetworkUsageSettings_MediaImageDataSection, badge: nil))
    entries.append(.header(id: id.count, section: .photo, text: strings.PhotoEditor_QualityTool.uppercased(), badge: nil))
    entries.append(.percentageSlider(id: id.count, section: .photo, settingName: .outgoingPhotoQuality, value: SGSimpleSettings.shared.outgoingPhotoQuality))
    entries.append(.notice(id: id.count, section: .photo, text: i18n("Settings.Photo.Quality.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .photo, settingName: .sendLargePhotos, value: SGSimpleSettings.shared.sendLargePhotos, text: i18n("Settings.Photo.SendLarge", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .photo, text: i18n("Settings.Photo.SendLarge.Notice", lang)))
    
    entries.append(.header(id: id.count, section: .stickers, text: strings.StickerPacksSettings_Title.uppercased(), badge: nil))
    entries.append(.header(id: id.count, section: .stickers, text: i18n("Settings.Stickers.Size", lang), badge: nil))
    entries.append(.percentageSlider(id: id.count, section: .stickers, settingName: .stickerSize, value: SGSimpleSettings.shared.stickerSize))
    entries.append(.toggle(id: id.count, section: .stickers, settingName: .stickerTimestamp, value: SGSimpleSettings.shared.stickerTimestamp, text: i18n("Settings.Stickers.Timestamp", lang), enabled: true))
    
    
    entries.append(.header(id: id.count, section: .videoNotes, text: i18n("Settings.VideoNotes.Header", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .videoNotes, settingName: .startTelescopeWithRearCam, value: SGSimpleSettings.shared.startTelescopeWithRearCam, text: i18n("Settings.VideoNotes.StartWithRearCam", lang), enabled: true))
    
    entries.append(.header(id: id.count, section: .contextMenu, text: i18n("Settings.ContextMenu", lang), badge: nil))
    entries.append(.notice(id: id.count, section: .contextMenu, text: i18n("Settings.ContextMenu.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowSaveToCloud, value: SGSimpleSettings.shared.contextShowSaveToCloud, text: i18n("ContextMenu.SaveToCloud", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowHideForwardName, value: SGSimpleSettings.shared.contextShowHideForwardName, text: strings.Conversation_ForwardOptions_HideSendersNames, enabled: true))
    entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowSelectFromUser, value: SGSimpleSettings.shared.contextShowSelectFromUser, text: i18n("ContextMenu.SelectFromUser", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowRestrict, value: SGSimpleSettings.shared.contextShowRestrict, text: strings.Conversation_ContextMenuBan, enabled: true))
    entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowReport, value: SGSimpleSettings.shared.contextShowReport, text: strings.Conversation_ContextMenuReport, enabled: true))
    entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowReply, value: SGSimpleSettings.shared.contextShowReply, text: strings.Conversation_ContextMenuReply, enabled: true))
    entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowPin, value: SGSimpleSettings.shared.contextShowPin, text: strings.Conversation_Pin, enabled: true))
    entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowSaveMedia, value: SGSimpleSettings.shared.contextShowSaveMedia, text: strings.Conversation_SaveToFiles, enabled: true))
    entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowMessageReplies, value: SGSimpleSettings.shared.contextShowMessageReplies, text: strings.Conversation_ContextViewThread, enabled: true))
    entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowJson, value: SGSimpleSettings.shared.contextShowJson, text: "JSON", enabled: true))
    /* entries.append(.toggle(id: id.count, section: .contextMenu, settingName: .contextShowRestrict, value: SGSimpleSettings.shared.contextShowRestrict, text: strings.Conversation_ContextMenuBan)) */
    
    entries.append(.header(id: id.count, section: .accountColors, text: i18n("Settings.CustomColors.Header", lang), badge: nil))
    entries.append(.header(id: id.count, section: .accountColors, text: i18n("Settings.CustomColors.Saturation", lang), badge: nil))
    let accountColorSaturation = SGSimpleSettings.shared.accountColorsSaturation
    entries.append(.percentageSlider(id: id.count, section: .accountColors, settingName: .accountColorsSaturation, value: accountColorSaturation))
//    let nameColor: PeerNameColor
//    if let updatedNameColor = state.updatedNameColor {
//        nameColor = updatedNameColor
//    } else {
//        nameColor = .blue
//    }
//    let _ = nameColors.get(nameColor, dark: presentationData.theme.overallDarkAppearance)
//    entries.append(.peerColorPicker(id: entries.count, section: .other,
//        colors: nameColors,
//        currentColor: nameColor, // TODO: PeerNameColor(rawValue: <#T##Int32#>)
//        currentSaturation: accountColorSaturation
//    ))
    
    if accountColorSaturation == 0 {
        id.increment(100)
        entries.append(.peerColorDisclosurePreview(id: id.count, section: .accountColors, name: "\(strings.UserInfo_FirstNamePlaceholder) \(strings.UserInfo_LastNamePlaceholder)", color:         presentationData.theme.chat.message.incoming.accentTextColor))
    } else {
        id.increment(200)
        for index in nameColors.displayOrder.prefix(3) {
            let color: PeerNameColor = PeerNameColor(rawValue: index)
            let colors = nameColors.get(color, dark: presentationData.theme.overallDarkAppearance)
            entries.append(.peerColorDisclosurePreview(id: id.count, section: .accountColors, name: "\(strings.UserInfo_FirstNamePlaceholder) \(strings.UserInfo_LastNamePlaceholder)", color: colors.main))
        }
    }
    entries.append(.notice(id: id.count, section: .accountColors, text: i18n("Settings.CustomColors.Saturation.Notice", lang)))
    
    id.increment(10000)
    entries.append(.header(id: id.count, section: .other, text: strings.Appearance_Other.uppercased(), badge: nil))
    entries.append(.toggle(id: id.count, section: .other, settingName: .combinedMediaViewer, value: SGSimpleSettings.shared.combinedMediaViewer, text: i18n("Settings.CombinedMediaViewer", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .other, text: i18n("Settings.CombinedMediaViewer.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .other, settingName: .videoControlsInFooter, value: SGSimpleSettings.shared.videoControlsInFooter, text: i18n("Settings.videoControlsInFooter", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .swipeForVideoPIP, value: SGSimpleSettings.shared.videoPIPSwipeDirection == SGSimpleSettings.VideoPIPSwipeDirection.up.rawValue, text: i18n("Settings.swipeForVideoPIP", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .other, text: i18n("Settings.swipeForVideoPIP.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .other, settingName: .hideChannelBottomButton, value: !SGSimpleSettings.shared.hideChannelBottomButton, text: i18n("Settings.showChannelBottomButton", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .wideChannelPosts, value: SGSimpleSettings.shared.wideChannelPosts, text: i18n("Settings.wideChannelPosts", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .secondsInMessages, value: SGSimpleSettings.shared.secondsInMessages, text: i18n("Settings.secondsInMessages", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .messageDoubleTapActionOutgoingEdit, value: SGSimpleSettings.shared.messageDoubleTapActionOutgoing == SGSimpleSettings.MessageDoubleTapAction.edit.rawValue, text: i18n("Settings.messageDoubleTapActionOutgoingEdit", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .hideRecordingButton, value: !SGSimpleSettings.shared.hideRecordingButton, text: i18n("Settings.RecordingButton", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .disableSnapDeletionEffect, value: !SGSimpleSettings.shared.disableSnapDeletionEffect, text: i18n("Settings.SnapDeletionEffect", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .disableSendAsButton, value: !SGSimpleSettings.shared.disableSendAsButton, text: i18n("Settings.SendAsButton", lang, strings.Conversation_SendMesageAs), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .disableGalleryCamera, value: !SGSimpleSettings.shared.disableGalleryCamera, text: i18n("Settings.GalleryCamera", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .disableGalleryCameraPreview, value: !SGSimpleSettings.shared.disableGalleryCameraPreview, text: i18n("Settings.GalleryCameraPreview", lang), enabled: !SGSimpleSettings.shared.disableGalleryCamera))
    entries.append(.toggle(id: id.count, section: .other, settingName: .disableScrollToNextChannel, value: !SGSimpleSettings.shared.disableScrollToNextChannel, text: i18n("Settings.PullToNextChannel", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .disableScrollToNextTopic, value: !SGSimpleSettings.shared.disableScrollToNextTopic, text: i18n("Settings.PullToNextTopic", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .hideReactions, value: SGSimpleSettings.shared.hideReactions, text: i18n("Settings.HideReactions", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .uploadSpeedBoost, value: SGSimpleSettings.shared.uploadSpeedBoost, text: i18n("Settings.UploadsBoost", lang), enabled: true))
    entries.append(.oneFromManySelector(id: id.count, section: .other, settingName: .downloadSpeedBoost, text: i18n("Settings.DownloadsBoost", lang), value: i18n("Settings.DownloadsBoost.\(SGSimpleSettings.shared.downloadSpeedBoost)", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .other, text: i18n("Settings.DownloadsBoost.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .other, settingName: .sendWithReturnKey, value: SGSimpleSettings.shared.sendWithReturnKey, text: i18n("Settings.SendWithReturnKey", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .forceEmojiTab, value: SGSimpleSettings.shared.forceEmojiTab, text: i18n("Settings.ForceEmojiTab", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .other, settingName: .defaultEmojisFirst, value: SGSimpleSettings.shared.defaultEmojisFirst, text: i18n("Settings.DefaultEmojisFirst", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .other, text: i18n("Settings.DefaultEmojisFirst.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .other, settingName: .hidePhoneInSettings, value: SGSimpleSettings.shared.hidePhoneInSettings, text: i18n("Settings.HidePhoneInSettingsUI", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .other, text: i18n("Settings.HidePhoneInSettingsUI.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .other, settingName: .hideAccountInNotifications, value: SGSimpleSettings.shared.hideAccountInNotifications, text: i18n("Settings.HideAccountInNotifications", lang), enabled: true))
    
    
    // MARK: VadoGram — only this page's sections; a page header repeats the title, so it goes
    let pageSections = page.sections
    entries = entries.filter { pageSections.contains($0.section) }
    if page != .interface, let first = entries.first, case .header = first {
        entries.removeFirst()
    }
    return filterSGItemListUIEntrires(entries: entries, by: state.searchQuery)
}

// MARK: VadoGram — ViPN links
let vadoGramViPNBotURL = "https://t.me/V1PNBOT"
let vadoGramViPNChannelURL: String? = "https://t.me/V11PN"

public func sgSettingsController(context: AccountContext) -> ViewController {
    return vadoGramHubController(context: context) // MARK: VadoGram — the mod's main screen
}

public func sgSettingsPageController(context: AccountContext, page: VadoGramSettingsPage) -> ViewController {
    var presentControllerImpl: ((ViewController, ViewControllerPresentationArguments?) -> Void)?
    var pushControllerImpl: ((ViewController) -> Void)?
    var openTelegramUrlImpl: ((String) -> Void)? // MARK: VadoGram
    var presentOneFromManyImpl: ((SGOneFromManySetting, [SGOneFromManyOption]) -> Void)?
//    var getRootControllerImpl: (() -> UIViewController?)?
//    var getNavigationControllerImpl: (() -> NavigationController?)?
    var askForRestart: (() -> Void)?
    
    let initialState = SGSettingsControllerState()
    let statePromise = ValuePromise(initialState, ignoreRepeated: true)
    let stateValue = Atomic(value: initialState)
    let updateState: ((SGSettingsControllerState) -> SGSettingsControllerState) -> Void = { f in
        statePromise.set(stateValue.modify { f($0) })
    }
    
//    let sliderPromise = ValuePromise(SGSimpleSettings.shared.accountColorsSaturation, ignoreRepeated: true)
//    let sliderStateValue = Atomic(value: SGSimpleSettings.shared.accountColorsSaturation)
//    let _: ((Int32) -> Int32) -> Void = { f in
//        sliderPromise.set(sliderStateValue.modify( {f($0)}))
//    }
    
    let simplePromise = ValuePromise(true, ignoreRepeated: false)
    
    let arguments = SGItemListArguments<SGBoolSetting, SGSliderSetting, SGOneFromManySetting, SGDisclosureLink, AnyHashable>(
        context: context,
        /*updatePeerColor: { color in
          updateState { state in
              var updatedState = state
              updatedState.updatedNameColor = color
              return updatedState
          }
        },*/ setBoolValue: { setting, value in
        switch setting {
        case .hidePhoneInSettings:
            SGSimpleSettings.shared.hidePhoneInSettings = value
            askForRestart?()
        case .showTabNames:
            SGSimpleSettings.shared.showTabNames = value
            askForRestart?()
        case .showContactsTab:
            let _ = (
                updateCallListSettingsInteractively(
                    accountManager: context.sharedContext.accountManager, { $0.withUpdatedShowContactsTab(value) }
                )
            ).start()
        case .showCallsTab:
            let _ = (
                updateCallListSettingsInteractively(
                    accountManager: context.sharedContext.accountManager, { $0.withUpdatedShowTab(value) }
                )
            ).start()
        case .tabBarSearchEnabled:
            SGSimpleSettings.shared.tabBarSearchEnabled = value
        case .wideTabBar:
            SGSimpleSettings.shared.wideTabBar = value
            askForRestart?()
        case .foldersAtBottom:
            let _ = (
                updateExperimentalUISettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
                        var settings = settings
                        settings.foldersTabAtBottom = value
                        return settings
                    }
                )
            ).start()
        case .startTelescopeWithRearCam:
            SGSimpleSettings.shared.startTelescopeWithRearCam = value
        case .hideStories:
            SGSimpleSettings.shared.hideStories = value
        case .showProfileId:
            SGSimpleSettings.shared.showProfileId = value
        case .warnOnStoriesOpen:
            SGSimpleSettings.shared.warnOnStoriesOpen = value
        case .sendWithReturnKey:
            SGSimpleSettings.shared.sendWithReturnKey = value
        case .rememberLastFolder:
            SGSimpleSettings.shared.rememberLastFolder = value
        case .sendLargePhotos:
            SGSimpleSettings.shared.sendLargePhotos = value
        case .storyStealthMode:
            SGSimpleSettings.shared.storyStealthMode = value
            simplePromise.set(true) // MARK: Swiftgram Mod — refresh the Ghost Mode master toggle
        case .disableSwipeToRecordStory:
            SGSimpleSettings.shared.disableSwipeToRecordStory = value
        case .quickTranslateButton:
            SGSimpleSettings.shared.quickTranslateButton = value
        case .uploadSpeedBoost:
            SGSimpleSettings.shared.uploadSpeedBoost = value
        case .hideReactions:
            SGSimpleSettings.shared.hideReactions = value
        case .showRepostToStory:
            SGSimpleSettings.shared.showRepostToStoryV2 = value
        case .contextShowSelectFromUser:
            SGSimpleSettings.shared.contextShowSelectFromUser = value
        case .contextShowSaveToCloud:
            SGSimpleSettings.shared.contextShowSaveToCloud = value
        case .contextShowRestrict:
            SGSimpleSettings.shared.contextShowRestrict = value
        case .contextShowHideForwardName:
            SGSimpleSettings.shared.contextShowHideForwardName = value
        case .disableScrollToNextChannel:
            SGSimpleSettings.shared.disableScrollToNextChannel = !value
        case .disableScrollToNextTopic:
            SGSimpleSettings.shared.disableScrollToNextTopic = !value
        case .disableChatSwipeOptions:
            SGSimpleSettings.shared.disableChatSwipeOptions = !value
            simplePromise.set(true) // Trigger update for 'enabled' field of other toggles
            askForRestart?()
        case .disableDeleteChatSwipeOption:
            SGSimpleSettings.shared.disableDeleteChatSwipeOption = !value
            askForRestart?()
        case .disableGalleryCamera:
            SGSimpleSettings.shared.disableGalleryCamera = !value
            simplePromise.set(true)
        case .disableGalleryCameraPreview:
            SGSimpleSettings.shared.disableGalleryCameraPreview = !value
        case .disableSendAsButton:
            SGSimpleSettings.shared.disableSendAsButton = !value
        case .disableSnapDeletionEffect:
            SGSimpleSettings.shared.disableSnapDeletionEffect = !value
        case .contextShowReport:
            SGSimpleSettings.shared.contextShowReport = value
        case .contextShowReply:
            SGSimpleSettings.shared.contextShowReply = value
        case .contextShowPin:
            SGSimpleSettings.shared.contextShowPin = value
        case .contextShowSaveMedia:
            SGSimpleSettings.shared.contextShowSaveMedia = value
        case .contextShowMessageReplies:
            SGSimpleSettings.shared.contextShowMessageReplies = value
        case .stickerTimestamp:
            SGSimpleSettings.shared.stickerTimestamp = value
        case .contextShowJson:
            SGSimpleSettings.shared.contextShowJson = value
        case .hideRecordingButton:
            SGSimpleSettings.shared.hideRecordingButton = !value
        case .hideTabBar:
            SGSimpleSettings.shared.hideTabBar = value
            simplePromise.set(true) // Trigger update for 'enabled' field of other toggles
            askForRestart?()
        case .showDC:
            SGSimpleSettings.shared.showDC = value
        case .showCreationDate:
            SGSimpleSettings.shared.showCreationDate = value
        case .showRegDate:
            SGSimpleSettings.shared.showRegDate = value
        case .compactChatList:
            SGSimpleSettings.shared.compactChatList = value
            askForRestart?()
        case .compactMessagePreview:
            SGSimpleSettings.shared.chatListLines = value ? SGSimpleSettings.ChatListLines.one.rawValue : SGSimpleSettings.ChatListLines.three.rawValue
            askForRestart?()
        case .compactFolderNames:
            SGSimpleSettings.shared.compactFolderNames = value
            askForRestart?()
        case .allChatsHidden:
            SGSimpleSettings.shared.allChatsHidden = value
            askForRestart?()
        case .defaultEmojisFirst:
            SGSimpleSettings.shared.defaultEmojisFirst = value
        case .messageDoubleTapActionOutgoingEdit:
            SGSimpleSettings.shared.messageDoubleTapActionOutgoing = value ? SGSimpleSettings.MessageDoubleTapAction.edit.rawValue : SGSimpleSettings.MessageDoubleTapAction.default.rawValue
        case .wideChannelPosts:
            SGSimpleSettings.shared.wideChannelPosts = value
        case .forceEmojiTab:
            SGSimpleSettings.shared.forceEmojiTab = value
        case .forceBuiltInMic:
            SGSimpleSettings.shared.forceBuiltInMic = value
        case .hideChannelBottomButton:
            SGSimpleSettings.shared.hideChannelBottomButton = !value
        case .secondsInMessages:
            SGSimpleSettings.shared.secondsInMessages = value
        case .confirmCalls:
            SGSimpleSettings.shared.confirmCalls = value
        case .swipeForVideoPIP:
            SGSimpleSettings.shared.videoPIPSwipeDirection = value ? SGSimpleSettings.VideoPIPSwipeDirection.up.rawValue : SGSimpleSettings.VideoPIPSwipeDirection.none.rawValue
        case .enableVoipTcp:
            let _ = (
                updateExperimentalUISettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
                        var settings = settings
                        settings.enableVoipTcp = value
                        return settings
                    }
                )
            ).start()
        case .nyStyleSnow:
            SGSimpleSettings.shared.nyStyle = value ? SGSimpleSettings.NYStyle.snow.rawValue : SGSimpleSettings.NYStyle.default.rawValue
            simplePromise.set(true) // Trigger update for 'enabled' field of other toggles
        case .nyStyleLightning:
            SGSimpleSettings.shared.nyStyle = value ? SGSimpleSettings.NYStyle.lightning.rawValue : SGSimpleSettings.NYStyle.default.rawValue
            simplePromise.set(true) // Trigger update for 'enabled' field of other toggles
        case .combinedMediaViewer:
            SGSimpleSettings.shared.combinedMediaViewer = value
        case .videoControlsInFooter:
            SGSimpleSettings.shared.videoControlsInFooter = value
        case .hideAccountInNotifications:
            SGSimpleSettings.shared.hideAccountInNotifications = value
            SGSimpleSettings.shared.synchronizeShared()
        // MARK: Swiftgram Mod
        case .keepDeletedMessages:
            SGSimpleSettings.shared.keepDeletedMessages = value
        case .ignoreProtectedContent:
            SGSimpleSettings.shared.ignoreProtectedContent = value
        case .stealthViewOnce:
            SGSimpleSettings.shared.stealthViewOnce = value
            SGSimpleSettings.shared.synchronizeShared()
        case .showDeletedBadge:
            SGSimpleSettings.shared.showDeletedBadge = value
            SGSimpleSettings.shared.synchronizeShared()
        case .ghostReadReceipts:
            SGSimpleSettings.shared.ghostReadReceipts = value
            SGSimpleSettings.shared.synchronizeShared()
            simplePromise.set(true) // Refresh the Ghost Mode master toggle
        case .ghostTyping:
            SGSimpleSettings.shared.ghostTyping = value
            SGSimpleSettings.shared.synchronizeShared()
            simplePromise.set(true) // Refresh the Ghost Mode master toggle
        case .ghostOnlineStatus:
            SGSimpleSettings.shared.ghostOnlineStatus = value
            SGSimpleSettings.shared.synchronizeShared()
            simplePromise.set(true) // Refresh the Ghost Mode master toggle
        case .saveEditHistory:
            SGSimpleSettings.shared.saveEditHistory = value
        case .bypassIOSRestrictions:
            SGSimpleSettings.shared.bypassIOSRestrictions = value
        case .hideSponsoredMessages:
            SGSimpleSettings.shared.hideSponsoredMessages = value
        case .hideBlockedUsers:
            SGSimpleSettings.shared.hideBlockedUsers = value
        // MARK: VadoGram
        case .vgHideSecretScreenshots:
            VadoGramSettings.hideSecretScreenshots = value
        case .vgKeepRemovedChats:
            VadoGramSettings.keepRemovedChats = value
        case .vgRestoreDeletedGifts:
            VadoGramSettings.restoreDeletedGifts = value
        case .vgBlockQrLogin:
            VadoGramSettings.blockQrLogin = value
        case .vgGuardLoginCodes:
            VadoGramSettings.guardLoginCodes = value
        case .vgBlockPhoneSharing:
            VadoGramSettings.blockPhoneSharing = value
        case .vgWarnMiniApps:
            VadoGramSettings.warnMiniApps = value
        case .vgConfirmWebsiteLinks:
            VadoGramSettings.confirmWebsiteLinks = value
        case .vgHideOnScreenRecording:
            VadoGramSettings.hideOnScreenRecording = value
        case .vgPreviewVoice:
            VadoGramSettings.previewVoiceBeforeSending = value
        case .vgAlwaysOnline:
            VadoGramSettings.alwaysOnline = value
        case .ghostModeAll:
            SGSimpleSettings.shared.ghostReadReceipts = value
            SGSimpleSettings.shared.ghostTyping = value
            SGSimpleSettings.shared.ghostOnlineStatus = value
            SGSimpleSettings.shared.storyStealthMode = value
            SGSimpleSettings.shared.synchronizeShared()
            simplePromise.set(true) // Refresh the individual ghost toggles
        }
    }, updateSliderValue: { setting, value in
        switch (setting) {
            case .accountColorsSaturation:
                if SGSimpleSettings.shared.accountColorsSaturation != value {
                    SGSimpleSettings.shared.accountColorsSaturation = value
                    simplePromise.set(true)
                }
            case .outgoingPhotoQuality:
                if SGSimpleSettings.shared.outgoingPhotoQuality != value {
                    SGSimpleSettings.shared.outgoingPhotoQuality = value
                    simplePromise.set(true)
                }
            case .stickerSize:
                if SGSimpleSettings.shared.stickerSize != value {
                    SGSimpleSettings.shared.stickerSize = value
                    simplePromise.set(true)
                }
        }

    }, setOneFromManyValue: { setting in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        var options: [SGOneFromManyOption] = []
        
        switch (setting) {
            case .downloadSpeedBoost:
                let setAction: (String) -> Void = { value in
                    SGSimpleSettings.shared.downloadSpeedBoost = value
                    
                    let enableDownloadX: Bool
                    switch (value) {
                        case SGSimpleSettings.DownloadSpeedBoostValues.none.rawValue:
                            enableDownloadX = false
                        default:
                            enableDownloadX = true
                    }
                    
                    // Updating controller
                    simplePromise.set(true)

                    let _ = updateNetworkSettingsInteractively(postbox: context.account.postbox, network: context.account.network, { settings in
                        var settings = settings
                        settings.useExperimentalDownload = enableDownloadX
                        return settings
                    }).start(completed: {
                        Queue.mainQueue().async {
                            askForRestart?()
                        }
                    })
                }

                for value in SGSimpleSettings.DownloadSpeedBoostValues.allCases {
                    options.append(SGOneFromManyOption(title: i18n("Settings.DownloadsBoost.\(value.rawValue)", presentationData.strings.baseLanguageCode), isSelected: SGSimpleSettings.shared.downloadSpeedBoost == value.rawValue, action: {
                        setAction(value.rawValue)
                    }))
                }
            case .bottomTabStyle:
                let setAction: (String) -> Void = { value in
                    SGSimpleSettings.shared.bottomTabStyle = value
                    simplePromise.set(true)
                }

                for value in SGSimpleSettings.BottomTabStyleValues.allCases {
                    options.append(SGOneFromManyOption(title: i18n("Settings.Folders.BottomTabStyle.\(value.rawValue)", presentationData.strings.baseLanguageCode), isSelected: SGSimpleSettings.shared.bottomTabStyle == value.rawValue, action: {
                        setAction(value.rawValue)
                    }))
                }
            case .allChatsTitleLengthOverride:
                let setAction: (String) -> Void = { value in
                    SGSimpleSettings.shared.allChatsTitleLengthOverride = value
                    simplePromise.set(true)
                }

                for value in SGSimpleSettings.AllChatsTitleLengthOverride.allCases {
                    let title: String
                    switch (value) {
                        case SGSimpleSettings.AllChatsTitleLengthOverride.short:
                            title = "\"\(presentationData.strings.ChatList_Tabs_All)\""
                        case SGSimpleSettings.AllChatsTitleLengthOverride.long:
                            title = "\"\(presentationData.strings.ChatList_Tabs_AllChats)\""
                        default:
                            title = i18n("Settings.Folders.AllChatsTitle.none", presentationData.strings.baseLanguageCode)
                    }
                    options.append(SGOneFromManyOption(title: title, isSelected: SGSimpleSettings.shared.allChatsTitleLengthOverride == value.rawValue, action: {
                        setAction(value.rawValue)
                    }))
                }
//        case .allChatsFolderPositionOverride:
//            let setAction: (String) -> Void = { value in
//                SGSimpleSettings.shared.allChatsFolderPositionOverride = value
//                simplePromise.set(true)
//            }
//
//            for value in SGSimpleSettings.AllChatsFolderPositionOverride.allCases {
//                items.append(ActionSheetButtonItem(title: i18n("Settings.Folders.AllChatsTitle.\(value)", presentationData.strings.baseLanguageCode), color: .accent, action: { [weak actionSheet] in
//                    actionSheet?.dismissAnimated()
//                    setAction(value.rawValue)
//                }))
//            }
            case .translationBackend:
                let setAction: (String) -> Void = { value in
                    SGSimpleSettings.shared.translationBackend = value
                    simplePromise.set(true)
                }

                for value in SGSimpleSettings.TranslationBackend.allCases {
                    if value == .system {
                        if #available(iOS 18.0, *) {
                        } else {
                            continue // System translation is not available on iOS 17 and below
                        }
                    }
                    options.append(SGOneFromManyOption(title: i18n("Settings.Translation.Backend.\(value.rawValue)", presentationData.strings.baseLanguageCode), isSelected: SGSimpleSettings.shared.translationBackend == value.rawValue, action: {
                        setAction(value.rawValue)
                    }))
                }
            case .transcriptionBackend:
                let setAction: (String) -> Void = { value in
                    SGSimpleSettings.shared.transcriptionBackend = value
                    simplePromise.set(true)
                }

                for value in SGSimpleSettings.TranscriptionBackend.allCases {
                    if #available(iOS 13.0, *) {
                    } else {
                        if value == .apple {
                            continue // Apple recognition is not available on iOS 12
                        }
                    }
                    options.append(SGOneFromManyOption(title: i18n("Settings.Transcription.Backend.\(value.rawValue)", presentationData.strings.baseLanguageCode), isSelected: SGSimpleSettings.shared.transcriptionBackend == value.rawValue, action: {
                        setAction(value.rawValue)
                    }))
                }
            case .nyStyle:
                let setAction: (String) -> Void = { value in
                    SGSimpleSettings.shared.nyStyle = value
                    simplePromise.set(true)
                }

                for value in SGSimpleSettings.NYStyle.allCases {
                    options.append(SGOneFromManyOption(title: i18n("Settings.NY.Style.\(value.rawValue)", presentationData.strings.baseLanguageCode), isSelected: SGSimpleSettings.shared.nyStyle == value.rawValue, action: {
                        setAction(value.rawValue)
                    }))
                }
            // MARK: Swiftgram Mod / VadoGram
            case .deletedBadgeText:
                let setAction: (String) -> Void = { value in
                    SGSimpleSettings.shared.deletedBadgeText = value
                    simplePromise.set(true)
                }

                for value in ["deleted", "unsent", "removed", "voided"] {
                    options.append(SGOneFromManyOption(title: i18n("Settings.Mod.DeletedBadge.Label.\(value)", presentationData.strings.baseLanguageCode), isSelected: SGSimpleSettings.shared.deletedBadgeText == value, action: {
                        setAction(value)
                    }))
                }
            case .deletedBadgeColor:
                let setAction: (String) -> Void = { value in
                    SGSimpleSettings.shared.deletedBadgeColor = value
                    simplePromise.set(true)
                }

                for value in ["red", "orange", "green", "gray", "none"] {
                    options.append(SGOneFromManyOption(title: i18n("Settings.Mod.DeletedBadge.Color.\(value)", presentationData.strings.baseLanguageCode), isSelected: SGSimpleSettings.shared.deletedBadgeColor == value, action: {
                        setAction(value)
                    }))
                }
        }
        
        presentOneFromManyImpl?(setting, options)
    }, openDisclosureLink: { [weak context] link in
        guard let context else {
            return
        }
        switch (link) {
            case .languageSettings:
                pushControllerImpl?(context.sharedContext.makeLocalizationListController(context: context))
            // MARK: Swiftgram Mod
            case .deletedMessagesLog:
                pushControllerImpl?(sgDeletedMessagesLogController(context: context))
            // MARK: VadoGram
            case .plugins:
                pushControllerImpl?(ayuGramPluginsController(context: context))
            case .assistant:
                pushControllerImpl?(vadoGramAssistantSettingsController(context: context))
            case .background:
                pushControllerImpl?(vadoGramBackgroundSettingsController(context: context))
            case .textRules:
                pushControllerImpl?(vadoGramTextRulesSettingsController(context: context))
            case .voiceChanger:
                pushControllerImpl?(vadoGramVoiceSettingsController(context: context))
            case .backup:
                pushControllerImpl?(vadoGramBackupSettingsController(context: context))
            case .notifications:
                pushControllerImpl?(vadoGramNotificationsSettingsController(context: context))
            case .contactDeveloper:
                openTelegramUrlImpl?("https://t.me/vadr0p")
            case .vipnConnect, .vipnTrial:
                openTelegramUrlImpl?(vadoGramViPNBotURL)
            case .vipnChannel:
                if let url = vadoGramViPNChannelURL {
                    openTelegramUrlImpl?(url)
                }
            case .contentSettings:
                let _ = (getSGSettingsURL(context: context) |> deliverOnMainQueue).start(next: { [weak context] url in
                    guard let strongContext = context else {
                        return
                    }
                    strongContext.sharedContext.applicationBindings.openUrl(url)
                })
        }
    }, searchInput: { searchQuery in
        updateState { state in
            var updatedState = state
            updatedState.searchQuery = searchQuery
            return updatedState
        }
    })
    
    let sharedData = context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.callListSettings, ApplicationSpecificSharedDataKeys.experimentalUISettings])
    let preferences = context.engine.data.subscribe(TelegramEngine.EngineData.Item.Configuration.App())
    let updatedContentSettingsConfiguration = contentSettingsConfiguration(network: context.account.network)
    |> map(Optional.init)
    let contentSettingsConfiguration = Promise<ContentSettingsConfiguration?>()
    contentSettingsConfiguration.set(.single(nil)
    |> then(updatedContentSettingsConfiguration))
    
    let signal = combineLatest(simplePromise.get(), /*sliderPromise.get(),*/ statePromise.get(), context.sharedContext.presentationData, sharedData, preferences, contentSettingsConfiguration.get(),
        context.engine.accountData.observeAvailableColorOptions(scope: .replies),
        context.engine.accountData.observeAvailableColorOptions(scope: .profile)
    )
    |> map { _, /*sliderValue,*/ state, presentationData, sharedData, appConfiguration, contentSettingsConfiguration, availableReplyColors, availableProfileColors ->  (ItemListControllerState, (ItemListNodeState, Any)) in
        
        let callListSettings: CallListSettings = sharedData.entries[ApplicationSpecificSharedDataKeys.callListSettings]?.get(CallListSettings.self) ?? CallListSettings.defaultSettings
        let experimentalUISettings: ExperimentalUISettings = sharedData.entries[ApplicationSpecificSharedDataKeys.experimentalUISettings]?.get(ExperimentalUISettings.self) ?? ExperimentalUISettings.defaultSettings
        
        let presentationData = vadoGramMonochrome(presentationData) // MARK: VadoGram — black and white
        let entries = SGControllerEntries(presentationData: presentationData, callListSettings: callListSettings, experimentalUISettings: experimentalUISettings, appConfiguration: appConfiguration, nameColors: PeerNameColors.with(availableReplyColors: availableReplyColors, availableProfileColors: availableProfileColors), state: state, page: page)
        
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(i18n(page.titleKey, presentationData.strings.baseLanguageCode)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        
        // TODO(swiftgram): focusOnItemTag support
        /* var index = 0
        var scrollToItem: ListViewScrollToItem?
         if let focusOnItemTag = focusOnItemTag {
            for entry in entries {
                if entry.tag?.isEqual(to: focusOnItemTag) ?? false {
                    scrollToItem = ListViewScrollToItem(index: index, position: .top(0.0), animated: false, curve: .Default(duration: 0.0), directionHint: .Up)
                }
                index += 1
            }
        } */
        
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, ensureVisibleItemTag: /*focusOnItemTag*/ nil, initialScrollToItem: nil /* scrollToItem*/ )
        
        return (controllerState, (listState, arguments))
    }
    
    let controller = ItemListController(context: context, state: signal)
    presentOneFromManyImpl = { [weak controller] setting, options in
        guard let controller else {
            return
        }
        sgPresentOneFromManySelector(controller: controller, setting: setting, presentationData: context.sharedContext.currentPresentationData.with { $0 }, options: options)
    }
    presentControllerImpl = { [weak controller] c, a in
        controller?.present(c, in: .window(.root), with: a)
    }
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    // MARK: VadoGram — opens t.me links inside VadoGram
    openTelegramUrlImpl = { [weak controller] url in
        context.sharedContext.openExternalUrl(context: context, urlContext: .generic, url: url, forceExternal: false, presentationData: context.sharedContext.currentPresentationData.with { $0 }, navigationController: controller?.navigationController as? NavigationController, dismissInput: {})
    }
//    getRootControllerImpl = { [weak controller] in
//        return controller?.view.window?.rootViewController
//    }
//    getNavigationControllerImpl = { [weak controller] in
//        return controller?.navigationController as? NavigationController
//    }
    askForRestart = { [weak context] in
        guard let context = context else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(
            UndoOverlayController(
                presentationData: presentationData, 
                content: .info(title: nil, // i18n("Common.RestartRequired", presentationData.strings.baseLanguageCode),
                    text: i18n("Common.RestartRequired", presentationData.strings.baseLanguageCode),
                    timeout: nil,
                    customUndoText: i18n("Common.RestartNow", presentationData.strings.baseLanguageCode) //presentationData.strings.Common_Yes
                ),
                elevatedLayout: false,
                action: { action in if action == .undo { exit(0) }; return true }
            ),
            nil
        )
    }
    return controller

}
