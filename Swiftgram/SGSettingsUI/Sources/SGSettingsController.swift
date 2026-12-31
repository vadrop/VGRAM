// MARK: Swiftgram
import SGLogging
import SGSimpleSettings
import SGStrings
import SGAPIToken

import SGItemListUI
import Foundation
import UIKit
import Display
import AsyncDisplayKit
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
import PromptUI // MARK: VGram
import LocalAuthentication // MARK: VGram — hidden accounts


// MARK: VGram — a struct, so pages can make as many blocks (rounded cards) as they need
private struct SGControllerSection: SGItemListSection, Hashable {
    let rawValue: Int32
    static let search = SGControllerSection(rawValue: 0)
    static let vadogram = SGControllerSection(rawValue: 1)
    static let vgGhost = SGControllerSection(rawValue: 2)
    static let vgDeleted = SGControllerSection(rawValue: 3)
    static let vgRestrictions = SGControllerSection(rawValue: 4)
    static let vgSending = SGControllerSection(rawValue: 5)
    static let vgHide = SGControllerSection(rawValue: 6)
    static let vgMedia = SGControllerSection(rawValue: 7)
    static let vgAI = SGControllerSection(rawValue: 8)
    static let vgSecurity = SGControllerSection(rawValue: 9)
    static let vgNotifications = SGControllerSection(rawValue: 10)
    static let vgViPN = SGControllerSection(rawValue: 11)
    static let vgBackup = SGControllerSection(rawValue: 12)
    static let trending = SGControllerSection(rawValue: 13)
    static let content = SGControllerSection(rawValue: 14)
    static let tabs = SGControllerSection(rawValue: 15)
    static let folders = SGControllerSection(rawValue: 16)
    static let chatList = SGControllerSection(rawValue: 17)
    static let profiles = SGControllerSection(rawValue: 18)
    static let stories = SGControllerSection(rawValue: 19)
    static let translation = SGControllerSection(rawValue: 20)
    static let voiceMessages = SGControllerSection(rawValue: 21)
    static let calls = SGControllerSection(rawValue: 22)
    static let photo = SGControllerSection(rawValue: 23)
    static let stickers = SGControllerSection(rawValue: 24)
    static let videoNotes = SGControllerSection(rawValue: 25)
    static let contextMenu = SGControllerSection(rawValue: 26)
    static let accountColors = SGControllerSection(rawValue: 27)
    static let other = SGControllerSection(rawValue: 28)
    static let mod = SGControllerSection(rawValue: 29)
    static func block(_ index: Int) -> SGControllerSection {
        return SGControllerSection(rawValue: 1000 + Int32(index))
    }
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
    case vgAllowScreenshots // MARK: VGram
    case vgGhostButton
    case vgOfflineAfterSending
    case vgReadOnSend
    case vgReadOnReaction
    case vgDimDeleted
    case vgConfirmStickers
    case vgConfirmGifs
    case vgRepeatMenu
    case vgHideGreeting
    case vgNoLinkWarning
    case vgNoCallRating
    case vgNoProfileMusic
    case vgHideGiftButton
    case vgConfirmUnpin
    case vgRoundFromGallery
    case vgViewOnceActions
    case vgKeepDeletedChats
    case vgWhisperSmall
    case vgBtRecordBuiltInMic
    case vgGiftsDance
    case vgMusicBeatHaptics
    case vgHiddenChatsEnabled
    case vgReactionGlow
    case vgMemberJoinDates
    case vgCleanDeleteMenu
    case vgConfirmReactionsNotJoined
    case vgKeepDeletedBots
    case vgKeepDeletedChannels
    case vgKeepDeletedGroups
    case vgKeepDeletedPrivate
    case vgWallpaperLabel
    case vgHideContactBar
    case vgHidePaymentRows
    case vgUnsendByDefault
    case vgRoundCountdown
    case vgNoSwipeReply
    case vgSpendingLock
    case vgFolderAfterJoin
    case vgCallbackData
    case vgVideoMaxQuality
    case vgMusicTab
    case vgNotesTab
    case vgRemindersTab
    case vgSpotifyTab
    case vgNewsTab
    case vgHideCommentButton
    case vgNoJsMiniApps
    case vgFpsMeter
    case vgHideModButton
    case vgHideViews
    case vgNotesMenu
    case vgHideHeaderTyping
    case vgHideAppBadge
    case vgHideOnlineDots
    case vgMusicMenu
    case vgCallRecordingsButton
    case vgBookmarksButton
    case vgVgramAfterProfile
    case vgHideAccountsBlock
    case vgBeatBubbles
    case vgSubpages
    case vgLyrics
    case vgRowIcons
    case vgHideChannelReactions
    case vgStayOnLast
    case vgFeedIncludeChats
    case vgFeedButton
    case vgRepeatRound
    case vgLongRounds
    case vgForwardSenderLink
    case vgNotesButton
    case vgCamera60
    case vgOfflineDot
    case vgTripleTapDelete
    case vgSoundInSilentMode
    case vgShowProfileActions
    case vgParticlesEverywhere
    case vgRecordVideoCalls
    case vgPinBeyondLimit
    case vgShakeToOpenMenu
    case vgKeepExpiredStories
    case vgKeepDeletedStories // MARK: VGram — item 249
    case vgKeepHiddenStories // MARK: VGRAM — item 277
    case vgKeepAvatars
    case vgKeepOwnDeleted
    case vgKeepExpiredMedia
    case vgGhostHideListened
    case vgAvatarAccentPlaceholder
    case vgAssistantButton
    case vgNotifyDeletedEdited
    case vgRespectMutedActivity
    case vgGiftOrbits
    case vgRecordCallsOwnVoice
    case vgRecordCalls
    case vgRoundInstantSwitch
    case vgBookmarksMenu
    case vgMessageShot
    case vgNewProfile // MARK: VGRAM — item 269: Telegram 13.5's new profile, or the classic one
    case vgParticlesTilt
    case vgLiveBackground
    case vgHaptics
    case vgBubbleOutline
    case vgItemGlow
    case vgActivityButton
    case vgParticlesChats
    case vgParticlesChatList
    case vgAlwaysSilentSend
    case vgHideForeignAgentLabel
    case vgBubbleGlow
    case vgBubbleGradient
    case vgIslandLabel
    case vgAvatarGlowFromPhoto
    case vgConfirmTelegramLinks
    case vgDimAdPosts
    case vgGhostSendDelay
    case vgGlassBubbles
    case vgAvatarGlow
    case vgHideReplyEmoji
    case vgHideChatListSearch
    case vgForwardCounter
    case vgDisableStoryCreation
    case vgBananaSnow
    case vgGhostSilentSend
    case vgCommaAfterMention
    case vgHideMentionBadges
    case vgGhostHideUploading
    case vgGhostHideRecording
    case vgGhostHideTyping
    case vgPlainReplies
    case vgHideVerification
    case vgNoLinkPreviews
    case vgShowOwnLastSeen
    case vgRoundTapFocus
    case vgSaveStickerMenu
    case vgWarnImpersonators
    case vgMessageIdMenu
    case vgHideStickerTime
    case vgRememberRoundCamera
    case vgStaticAvatars
    case vgHideBusinessBotPanel
    case vgStopAfterVoice
    case vgConfirmJoin
    case vgForwardDate
    case vgExactLastSeen
    case vgHideAllPhones
    case vgHideUsernamesAndIds // MARK: VGRAM — item 279
    case vgHideListTyping
    case vgHideWallet
    case vgIgnoreChatWallpapers
    case vgHidePaidReactions
    case vgAnonymousPaidReactions
    case vgHidePinBar
    case vgMediaInfoMenu
    case vgSquareAvatars
    case vgLocalEdit
    case vgHashtagInChat
    case vgPrefetchAllMedia
    case vgHideShareButton
    case vgHideTelegramAI
    case vgHideEmojiStatuses
    case vgHideConnecting
    case vgDoubleTapCopy
    case vgHideServiceMessages
    case vgHideFolderBadges
    case vgHideProxySponsor
    case vgHideArchive
    case vgCleanLinks
    case vgHideViaBot
    case vgExactCounters
    case vgRevealSpoilers
    case vgHideBirthdays
    case vgHideSimilarChannels
    case vgOpenChatAtBottom
    case vgPauseMedia
    case vgRoundVideo60FPS
    case vgRoundVideoHighQuality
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
    case vgDeletedMarkStyle // MARK: VGram
    case vgAppFont
    case vgEditedMarkStyle
    case vgGhostSendDelaySeconds
    case vgAvatarGlowColor
    case vgStoryRingColor // MARK: VGram — colour of the story rings (item 134)
    case vgDefaultTextStyle // MARK: VGram — style of messages typed without formatting
    case vgGradientTheme // MARK: VGram — classic gradient themes in one accent colour
    case vgProfileEffect // MARK: VGram — effect around the avatar in profiles
    case vgGiftStyle // MARK: VGram — how the pinned gifts move around the avatar
    case vgGiftShell // MARK: VGram — what the gifts sit in instead of the glass bubble (item 159)
    case vgIslandLabelColor
    case vgBubbleAccentColor
    case vgDeletedLogLimit
    case vgLyricsModel // MARK: VGRAM — which model recognises song words (item 210)
    case vgSendAnimation
    case vgBubbleRadius
    case vgBubbleTails
    case vgBubbleOpacity
    case vgChatTextSize
    case vgMenuTextSize
    case vgChatFont
    case vgDeletedCounter
    case vgEditedCounter
    case vgItemGlowColor
    case vgParticlesKind
    case vgParticlesDensity
    case vgParticlesSize
    case vgParticlesSpeed
    case vgParticlesColor
}

private enum SGSliderSetting: String {
    case accountColorsSaturation
    case outgoingPhotoQuality
    case stickerSize
    // MARK: VGRAM — Leadgram-style sliders with a percentage instead of short lists
    case vgParticlesDensitySlider
    case vgParticlesSizeSlider
    case vgParticlesSpeedSlider
    case vgBubbleOpacitySlider
    case vgGlassOpacitySlider // MARK: VGRAM — item 270: how see-through the interface's Liquid Glass is (from AyuGram)
}

private enum SGDisclosureLink: String {
    // MARK: VGRAM — sub-pages of a big section (like Leadgram): one row per group, tap opens just that group
    case vgSub0, vgSub1, vgSub2, vgSub3, vgSub4, vgSub5, vgSub6, vgSub7, vgSub8, vgSub9, vgSub10, vgSub11, vgSub12, vgSub13, vgSub14, vgSub15
    case contentSettings
    case languageSettings
    case deletedMessagesLog // MARK: Swiftgram Mod
    // MARK: VadoGram
    case plugins
    case assistant
    case background
    case textRules
    case stopWords // MARK: VGram
    case voiceChanger
    case backup
    case notifications
    case contactDeveloper
    case vipnTrial
    case vipnChannel
    // MARK: VGram — sub-pages, as in BananaGram
    case pageMessageSending
    case pageMessageActions
    case pageVoiceAndRound
    case vlessAdd // MARK: VGram — VLESS
    case islandLabelText // MARK: VGram — text under the Dynamic Island
    case bookmarksList // MARK: VGram — bookmarks
    case callRecordingsList // MARK: VGram — call recordings
    case vgApplyThemes // MARK: VGram — the VGram light and dark themes
    case vgThemePicker // MARK: VGRAM — theme cards
    case vgHideModExceptions
    case clearDeletedLog // MARK: VGram — clear the deleted and edited journal
    case avatarLog // MARK: VGram — item 249
    case vgReadAll // MARK: VGram — mark every chat as read (like Leadgram)
    case vgMenuEditor // MARK: VGRAM — turn long-press menu items on and off, and reorder them
    case hiddenAccounts // MARK: VGram — hidden accounts
    case ghostSchedule // MARK: VGRAM — local recurring ghost schedule
    case ghostExceptions // MARK: VGRAM — chats ghost mode leaves alone
    case vgTabOrder // MARK: VGRAM — the order of the bottom tabs
    case vgOpenPrivacy // MARK: VGRAM — shortcuts to Telegram's privacy and security screen and active sessions
    case vgOpenSessions
    case vgResetSettings // MARK: VGRAM — settings back to how they came, data stays
    case vgConnectionCheck // MARK: VGRAM — network state, data centre and the server's answer time
}

private struct PeerNameColorScreenState: Equatable {
    var updatedNameColor: PeerNameColor?
    var updatedBackgroundEmojiId: Int64?
}

// Help belongs to the displayed setting, not the recycled node or its position in search.
private struct VGSettingsDisplayEntry: ItemListNodeEntry {
    let entry: SGControllerEntry
    let helpExpanded: Bool
    let toggleHelp: (() -> Void)?
    let disclosureLabel: String
    let favorite: VGRowFavoriteAction?
    var section: ItemListSectionId { self.entry.section }
    var stableId: Int { self.entry.stableId }
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.entry < rhs.entry }
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.entry == rhs.entry && lhs.helpExpanded == rhs.helpExpanded && lhs.disclosureLabel == rhs.disclosureLabel && lhs.favorite?.id == rhs.favorite?.id
    }
    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        return self.entry.item(presentationData: presentationData, arguments: arguments, helpExpanded: self.helpExpanded, toggleHelp: self.toggleHelp, disclosureLabel: self.disclosureLabel, favorite: self.favorite)
    }
}

private struct SGSettingsControllerState: Equatable {
    var expandedHelp: VGRow?
    var searchQuery: String?
    var telegramItemsVersion: Int = 0
}

// MARK: VGRAM — Telegram's own settings, loaded once for the search page (item 186)
private var vgTelegramItemsCache: [VGTelegramSearchItem] = []

// MARK: VGRAM — search that forgives word endings, "ё" and case: «удалённые» finds «удалённое», «подарки» finds
// «подарков». Every word typed must match the start of some word of the setting (or most of it for long words).
private func vgSearchWords(_ text: String, lang: String) -> [String] {
    let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: lang)).lowercased().replacingOccurrences(of: "ё", with: "е")
    return folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
}

private func vgSearchMatches(_ words: [String], query: [String]) -> Bool {
    if query.isEmpty {
        return false
    }
    return query.allSatisfy { q in
        return words.contains { word in
            if word.hasPrefix(q) {
                return true
            }
            if q.count >= 4 {
                var common = 0
                for (a, b) in zip(word, q) {
                    if a != b {
                        break
                    }
                    common += 1
                }
                if common >= max(3, q.count - 2) {
                    return true
                }
            }
            return q.count >= 5 && word.contains(q)
        }
    }
}

// Words people type for each section, besides its name and the names of its settings
private let vgPageSynonyms: [VadoGramSettingsPage: String] = [
    .ninja: "удаленные удаленное удалил удалили антиудаление стертые сохранить сохранение журнал история правки изменения изменил отредактировал метка ниндзя deleted removed edited history log anti delete",
    .ghost: "призрак невидимка невидимый скрытность прочитано прочтение онлайн оффлайн печатает статус истории тайно ghost invisible offline typing read stories",
    .privacy: "приватность конфиденциальность скрыть спрятать номер телефон стример скриншот запись экрана аккаунт аккаунты скрытые чаты privacy hide account accounts streamer screenshot",
    .security: "безопасность защита пароль код face id замок блокировка мошенники обман ссылки security password lock scam",
    .messages: "сообщения чат реакции ответы пересылка копировать перевод messages reactions reply forward copy",
    .calls: "звонки звонок вызов запись звонков видео плеер calls record video player",
    .voiceAndRound: "голосовые кружки кружок видеосообщения музыка песни песня трек плеер текст песни слова вибрация такт загрузки скачать voice round video message music songs lyrics player vibration download",
    .messageSending: "отправка отправить задержка стиль текста жирный курсив шаблоны send sending delay text style bold",
    .messageActions: "меню сообщения действия копировать переслать сохранить удалить бесследно menu message actions copy forward save delete",
    .profile: "профиль подарки подарок аватарка аватар эффекты дата регистрации айди id дата центр profile gifts avatar effects",
    .network: "сеть интернет прокси vless впн скорость загрузка соединение подключение network proxy vpn speed download connection",
    .chatList: "список чатов папки архив шапка закрепленные вкладки chat list folders archive pinned",
    .tabBar: "вкладки нижняя панель таббар контакты tabs tab bar bottom contacts",
    .appearance: "оформление тема темы цвет цвета шрифт шрифты обои пузыри анимации иконка внешний вид appearance theme colors font wallpaper bubbles icon look",
    .ai: "ии ai нейросеть ассистент gemini groq openrouter перевод ассистент",
    .backup: "резервная копия бэкап экспорт импорт сброс восстановить backup export import reset restore"
]


// MARK: VadoGram — the mod settings are split into pages that open from the VadoGram hub
// MARK: VGram — the pages of the settings, laid out like BananaGram (Extras: Sections and Interface)
public enum VadoGramSettingsPage: Equatable, CaseIterable {
    case search
    case ninja
    case ghost
    case privacy
    case security
    case messages
    case messageSending
    case messageActions
    case calls
    case voiceAndRound
    case profile
    case network
    case chatList
    case tabBar
    case appearance
    case ai
    case backup

    public var titleKey: String {
        switch self {
        case .search: return "VGram.P.Search"
        case .ninja: return "VGram.P.Ninja"
        case .ghost: return "VGram.P.Ghost"
        case .privacy: return "VGram.P.Privacy"
        case .security: return "VGram.P.Security"
        case .messages: return "VGram.P.Messages"
        case .messageSending: return "VGram.P.MessageSending"
        case .messageActions: return "VGram.P.MessageActions"
        case .calls: return "VGram.P.Calls"
        case .voiceAndRound: return "VGram.P.VoiceAndRound"
        case .profile: return "VGram.P.Profile"
        case .network: return "VGram.P.Network"
        case .chatList: return "VGram.P.ChatList"
        case .tabBar: return "VGram.P.TabBar"
        case .appearance: return "VGram.P.Appearance"
        case .ai: return "VGram.P.AI"
        case .backup: return "VGram.P.Backup"
        }
    }
}

private typealias SGControllerEntry = SGItemListUIEntry<SGControllerSection, SGBoolSetting, SGSliderSetting, SGOneFromManySetting, SGDisclosureLink, AnyHashable>

private func SGControllerEntries(presentationData: PresentationData, callListSettings: CallListSettings, experimentalUISettings: ExperimentalUISettings, appConfiguration: AppConfiguration, nameColors: PeerNameColors, state: SGSettingsControllerState, page: VadoGramSettingsPage, subBlock: Int? = nil, raw: Bool = false) -> [SGControllerEntry] {
    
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
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .vgShowOwnLastSeen, value: VadoGramSettings.showOwnLastSeen, text: i18n("VGram.ShowOwnLastSeen", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("VGram.ShowOwnLastSeen.Notice", lang)))
    let scheduledGhost = SGSimpleSettings.shared.ghostSchedule.enabled
    func manualGhostTitle(_ title: String) -> String {
        return scheduledGhost ? title + (lang.hasPrefix("ru") ? " (вручную)" : " (manual)") : title
    }
    let sgGhostModeAll = SGSimpleSettings.shared.isGhostModeActive
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .ghostModeAll, value: sgGhostModeAll, text: i18n("Settings.Mod.Ghost.All", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: vgT("Переключает четыре функции вместе в ручном режиме. При включённом расписании этот переключатель выходит из расписания.", "Switches the four features together in manual mode. If a schedule is enabled, this switch exits scheduled mode.").string(lang)))
    entries.append(.disclosure(id: id.count, section: .vgGhost, link: .ghostSchedule, text: vgT("Расписание", "Schedule").string(lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .vgOfflineAfterSending, value: VadoGramSettings.offlineAfterSending, text: i18n("VGram.OfflineAfterSending", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("VGram.OfflineAfterSending.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .vgReadOnSend, value: VadoGramSettings.readOnSend, text: i18n("VGram.ReadOnSend", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .vgReadOnReaction, value: VadoGramSettings.readOnReaction, text: i18n("VGram.ReadOnReaction", lang), enabled: VadoGramSettings.readOnSend))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("VGram.ReadOnSend.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .vgGhostButton, value: VadoGramSettings.ghostButton, text: i18n("VGram.GhostButton", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("VGram.GhostButton.Notice", lang)))
    // MARK: VGRAM — «Не отмечать прочитанным» is no separate switch: it goes on and off with ghost mode itself
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("Settings.Mod.Ghost.ReadReceipts.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .ghostTyping, value: SGSimpleSettings.shared.isGhostManuallyEnabled(.typing), text: manualGhostTitle(i18n("Settings.Mod.Ghost.Typing", lang)), enabled: true))
    entries.append(.notice(id: id.count, section: .vgGhost, text: i18n("VadoGram.Ghost.Typing.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgGhost, settingName: .ghostOnlineStatus, value: SGSimpleSettings.shared.isGhostManuallyEnabled(.online), text: manualGhostTitle(i18n("Settings.Mod.Ghost.OnlineStatus", lang)), enabled: true))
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
    entries.append(.toggle(id: id.count, section: .vgDeleted, settingName: .vgDimDeleted, value: VadoGramSettings.dimDeletedMessages, text: i18n("VGram.DimDeleted", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgDeleted, text: i18n("VGram.DimDeleted.Notice", lang)))
    entries.append(.oneFromManySelector(id: id.count, section: .vgDeleted, settingName: .vgDeletedMarkStyle, text: i18n("VGram.DeletedMarkStyle", lang), value: i18n("VGram.MarkStyle.\(VadoGramSettings.deletedMarkStyle)", lang), enabled: SGSimpleSettings.shared.showDeletedBadge))
    entries.append(.notice(id: id.count, section: .vgDeleted, text: i18n("VadoGram.DeletedBadge.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgDeleted, settingName: .saveEditHistory, value: SGSimpleSettings.shared.saveEditHistory, text: i18n("Settings.Mod.EditHistory", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgDeleted, text: i18n("Settings.Mod.EditHistory.Notice", lang)))
    entries.append(.oneFromManySelector(id: id.count, section: .vgDeleted, settingName: .vgEditedMarkStyle, text: i18n("VGram.EditedMarkStyle", lang), value: i18n("VGram.MarkStyle.\(VadoGramSettings.editedMarkStyle)", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgDeleted, settingName: .vgKeepRemovedChats, value: VadoGramSettings.keepRemovedChats, text: i18n("VadoGram.KeepRemovedChats", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgDeleted, text: i18n("VadoGram.KeepRemovedChats.Notice", lang)))

    // Restrictions
    entries.append(.header(id: id.count, section: .vgRestrictions, text: i18n("VadoGram.Group.Restrictions", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .ignoreProtectedContent, value: SGSimpleSettings.shared.ignoreProtectedContent, text: i18n("Settings.Mod.IgnoreProtected", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("Settings.Mod.IgnoreProtected.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .vgAllowScreenshots, value: VadoGramSettings.allowScreenshots, text: i18n("VGram.AllowScreenshots", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("VGram.AllowScreenshots.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .stealthViewOnce, value: SGSimpleSettings.shared.stealthViewOnce, text: i18n("Settings.Mod.StealthViewOnce", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .vgViewOnceActions, value: VadoGramSettings.viewOnceActions, text: i18n("VGram.ViewOnce", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("VGram.ViewOnce.Notice", lang)))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("Settings.Mod.StealthViewOnce.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .bypassIOSRestrictions, value: SGSimpleSettings.shared.bypassIOSRestrictions, text: i18n("Settings.Mod.BypassRestrictions", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("Settings.Mod.BypassRestrictions.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .hideSponsoredMessages, value: SGSimpleSettings.shared.hideSponsoredMessages, text: i18n("Settings.Mod.HideSponsored", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("Settings.Mod.HideSponsored.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgRestrictions, settingName: .vgRestoreDeletedGifts, value: VadoGramSettings.restoreDeletedGifts, text: i18n("VadoGram.RestoreDeletedGifts", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgRestrictions, text: i18n("VadoGram.RestoreDeletedGifts.Notice", lang)))

    // Messages and voice
    entries.append(.header(id: id.count, section: .vgSending, text: i18n("VadoGram.Group.Sending", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgConfirmStickers, value: VadoGramSettings.confirmStickers, text: i18n("VGram.ConfirmStickers", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.ConfirmStickers.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgConfirmGifs, value: VadoGramSettings.confirmGifs, text: i18n("VGram.ConfirmGifs", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.ConfirmGifs.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRepeatMenu, value: VadoGramSettings.repeatMessageMenu, text: i18n("VGram.RepeatMenu", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.RepeatMenu.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgConfirmUnpin, value: VadoGramSettings.confirmUnpin, text: i18n("VGram.ConfirmUnpin", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgExactCounters, value: VadoGramSettings.exactCounters, text: i18n("VGram.ExactCounters", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRevealSpoilers, value: VadoGramSettings.revealSpoilers, text: i18n("VGram.RevealSpoilers", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgDoubleTapCopy, value: VadoGramSettings.doubleTapCopy, text: i18n("VGram.DoubleTapCopy", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.DoubleTapCopy.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHashtagInChat, value: VadoGramSettings.hashtagSearchInChat, text: i18n("VGram.HashtagInChat", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.HashtagInChat.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgLocalEdit, value: VadoGramSettings.localEditMenu, text: i18n("VGram.LocalEditMenu", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.LocalEditMenu.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgSquareAvatars, value: VadoGramSettings.squareAvatars, text: i18n("VGram.SquareAvatars", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.SquareAvatars.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgExactLastSeen, value: VadoGramSettings.exactLastSeen, text: i18n("VGram.ExactLastSeen", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgForwardDate, value: VadoGramSettings.forwardDate, text: i18n("VGram.ForwardDate", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgConfirmJoin, value: VadoGramSettings.confirmJoin, text: i18n("VGram.ConfirmJoin", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgMessageIdMenu, value: VadoGramSettings.messageIdMenu, text: i18n("VGram.MessageIdMenu", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgNoLinkPreviews, value: VadoGramSettings.noLinkPreviews, text: i18n("VGram.NoLinkPreviews", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideVerification, value: VadoGramSettings.hideVerification, text: i18n("VGram.HideVerification", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgPlainReplies, value: VadoGramSettings.plainReplies, text: i18n("VGram.PlainReplies", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgGhostHideTyping, value: VadoGramSettings.ghostHideTyping, text: i18n("VGram.GhostHideTyping", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgGhostHideRecording, value: VadoGramSettings.ghostHideRecording, text: i18n("VGram.GhostHideRecording", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgGhostHideUploading, value: VadoGramSettings.ghostHideUploading, text: i18n("VGram.GhostHideUploading", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideMentionBadges, value: VadoGramSettings.hideMentionBadges, text: i18n("VGram.HideMentionBadges", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.HideMentionBadges.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgCommaAfterMention, value: VadoGramSettings.commaAfterMention, text: i18n("VGram.CommaAfterMention", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgGhostSilentSend, value: VadoGramSettings.ghostSilentSend, text: i18n("VGram.GhostSilentSend", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.GhostSilentSend.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgBananaSnow, value: VadoGramSettings.bananaSnow, text: i18n("VGram.Snow", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.Snow.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgDisableStoryCreation, value: VadoGramSettings.disableStoryCreation, text: i18n("VGram.DisableStoryCreation", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgForwardCounter, value: VadoGramSettings.forwardCounter, text: i18n("VGram.ForwardCounter", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideChatListSearch, value: VadoGramSettings.hideChatListSearch, text: i18n("VGram.HideChatListSearch", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideReplyEmoji, value: VadoGramSettings.hideReplyEmoji, text: i18n("VGram.HideReplyEmoji", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgAvatarGlow, value: VadoGramSettings.avatarGlow, text: i18n("VGram.AvatarGlow", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgGhostSendDelay, value: VadoGramSettings.ghostSendDelay, text: i18n("VGram.GhostSendDelay", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.GhostSendDelay.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgDimAdPosts, value: VadoGramSettings.dimAdPosts, text: i18n("VGram.DimAdPosts", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.DimAdPosts.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgConfirmTelegramLinks, value: VadoGramSettings.confirmTelegramLinks, text: i18n("VGram.ConfirmTelegramLinks", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.ConfirmTelegramLinks.Notice", lang)))
    entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: .vgStoryRingColor, text: i18n("VGram.StoryRingColor", lang), value: vgStoryRingTitle(UserDefaults.standard.string(forKey: "vadogram.storyRingColor") ?? "", lang), enabled: true))
    entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: .vgAvatarGlowColor, text: i18n("VGram.AvatarGlowColor", lang), value: vgGlowColorTitle(UserDefaults.standard.string(forKey: "vadogram.avatarGlowColor") ?? "", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgBubbleGradient, value: VadoGramSettings.bubbleGradient, text: i18n("VGram.BubbleGradient", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.BubbleGradient.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgBubbleGlow, value: VadoGramSettings.bubbleGlow, text: i18n("VGram.BubbleGlow", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.BubbleGlow.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideForeignAgentLabel, value: VadoGramSettings.hideForeignAgentLabel, text: i18n("VGram.HideForeignAgentLabel", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.HideForeignAgentLabel.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgAlwaysSilentSend, value: VadoGramSettings.alwaysSilentSend, text: i18n("VGram.AlwaysSilentSend", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.AlwaysSilentSend.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgParticlesChatList, value: VadoGramSettings.particlesChatList, text: i18n("VGram.ParticlesChatList", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgParticlesChats, value: VadoGramSettings.particlesChats, text: i18n("VGram.ParticlesChats", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgActivityButton, value: VadoGramSettings.activityButton, text: i18n("VGram.ActivityButton", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.ActivityButton.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgItemGlow, value: VadoGramSettings.itemGlow, text: i18n("VGram.ItemGlow", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.ItemGlow.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgBubbleOutline, value: VadoGramSettings.bubbleOutline, text: i18n("VGram.BubbleOutline", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.BubbleOutline.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHaptics, value: VadoGramSettings.haptics, text: i18n("VGram.Haptics", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.Haptics.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgLiveBackground, value: VadoGramSettings.liveBackground, text: i18n("VGram.LiveBackground", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.LiveBackground.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgParticlesTilt, value: VadoGramSettings.particlesTilt, text: i18n("VGram.ParticlesTilt", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.ParticlesTilt.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgMessageShot, value: VadoGramSettings.messageShot, text: i18n("VGram.MessageShotMenu", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.MessageShotMenu.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgBookmarksMenu, value: VadoGramSettings.bookmarks, text: i18n("VGram.BookmarksMenu", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.BookmarksMenu.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRoundInstantSwitch, value: VadoGramSettings.roundInstantSwitch, text: i18n("VGram.RoundInstantSwitch", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.RoundInstantSwitch.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRecordCalls, value: VadoGramSettings.recordCalls, text: i18n("VGram.RecordCalls", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRecordCallsOwnVoice, value: VadoGramSettings.recordCallsOwnVoice, text: i18n("VGram.RecordCallsOwnVoice", lang), enabled: true))
    entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: .vgGiftShell, text: i18n("VGram.GiftShell", lang), value: vgGiftShellTitle(UserDefaults.standard.string(forKey: "vadogram.giftShell") ?? "glass", lang), enabled: true))
    entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: .vgGiftStyle, text: i18n("VGram.GiftStyle", lang), value: vgGiftStyleTitle(UserDefaults.standard.string(forKey: "vadogram.giftStyle") ?? "bubbles", lang), enabled: true))
    entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: .vgProfileEffect, text: i18n("VGram.ProfileEffect", lang), value: vgProfileEffectTitle(UserDefaults.standard.string(forKey: "vadogram.profileEffect") ?? "none", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgGiftOrbits, value: VadoGramSettings.giftOrbits, text: i18n("VGram.GiftOrbits", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgNotifyDeletedEdited, value: VadoGramSettings.notifyDeletedEdited, text: i18n("VGram.NotifyDeletedEdited", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRespectMutedActivity, value: VadoGramSettings.respectMutedActivity, text: lang.hasPrefix("ru") ? "Учитывать беззвучный режим чатов" : "Respect muted chats", enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgAssistantButton, value: VadoGramSettings.assistantButton, text: i18n("VGram.AssistantButton", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgAvatarAccentPlaceholder, value: VadoGramSettings.avatarAccentPlaceholder, text: i18n("VGram.AvatarAccentPlaceholder", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgGhostHideListened, value: VadoGramSettings.ghostHideListened, text: i18n("VGram.GhostHideListened", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepExpiredMedia, value: VadoGramSettings.keepExpiredMedia, text: i18n("VGram.KeepExpiredMedia", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.KeepExpiredMedia.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepOwnDeleted, value: VadoGramSettings.keepOwnDeleted, text: i18n("VGram.KeepOwnDeleted", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepExpiredStories, value: VadoGramSettings.keepExpiredStories, text: i18n("VGram.KeepExpiredStories", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepDeletedStories, value: VadoGramSettings.keepDeletedStories, text: lang.hasPrefix("ru") ? "Сохранять удалённые истории" : "Keep deleted stories", enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepHiddenStories, value: VadoGramSettings.keepHiddenStories, text: lang.hasPrefix("ru") ? "Сохранять истории, если заблокировали" : "Keep stories if blocked", enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepAvatars, value: VadoGramSettings.keepAvatars, text: lang.hasPrefix("ru") ? "Сохранять убранные и сменённые аватарки" : "Keep removed and changed photos", enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgShakeToOpenMenu, value: VadoGramSettings.shakeToOpenMenu, text: i18n("VGram.ShakeToOpenMenu", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgPinBeyondLimit, value: VadoGramSettings.pinBeyondLimit, text: i18n("VGram.PinBeyondLimit", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRecordVideoCalls, value: VadoGramSettings.recordVideoCalls, text: i18n("VGram.RecordVideoCalls", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgParticlesEverywhere, value: VadoGramSettings.particlesEverywhere, text: i18n("VGram.ParticlesEverywhere", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgShowProfileActions, value: VadoGramSettings.showProfileActions, text: i18n("VGram.ShowProfileActions", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgNewProfile, value: !UserDefaults.standard.bool(forKey: "vadogram.classicProfile"), text: lang == "ru" ? "Новый профиль Telegram 13.5" : "New Telegram 13.5 profile", enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgSoundInSilentMode, value: VadoGramSettings.soundInSilentMode, text: i18n("VGram.SoundInSilentMode", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgTripleTapDelete, value: VadoGramSettings.tripleTapDelete, text: i18n("VGram.TripleTapDelete", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgOfflineDot, value: VadoGramSettings.offlineDot, text: i18n("VGram.OfflineDot", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgCamera60, value: VadoGramSettings.camera60, text: i18n("VGram.Camera60", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgNotesButton, value: VadoGramSettings.notesButton, text: i18n("VGram.NotesButton", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgForwardSenderLink, value: VadoGramSettings.forwardSenderLink, text: i18n("VGram.ForwardSenderLink", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgLongRounds, value: VadoGramSettings.longRounds, text: i18n("VGram.LongRounds", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRepeatRound, value: VadoGramSettings.repeatRound, text: i18n("VGram.RepeatRound", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgStayOnLast, value: VadoGramSettings.stayOnLast, text: i18n("VGram.StayOnLast", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideChannelReactions, value: VadoGramSettings.hideChannelReactions, text: i18n("VGram.HideChannelReactions", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRowIcons, value: VadoGramSettings.rowIcons, text: i18n("VGram.RowIcons", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgLyrics, value: VadoGramSettings.lyrics, text: i18n("VGram.Lyrics", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgSubpages, value: VadoGramSettings.subpages, text: i18n("VGram.Subpages", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgBeatBubbles, value: VadoGramSettings.beatBubbles, text: i18n("VGram.BeatBubbles", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideAccountsBlock, value: VadoGramSettings.hideAccountsBlock, text: i18n("VGram.HideAccountsBlock", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgVgramAfterProfile, value: VadoGramSettings.vgramAfterProfile, text: i18n("VGram.VgramAfterProfile", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgBookmarksButton, value: VadoGramSettings.bookmarksButton, text: i18n("VGram.BookmarksButton", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgCallRecordingsButton, value: VadoGramSettings.callRecordingsButton, text: i18n("VGram.CallRecordingsButton", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgMusicMenu, value: VadoGramSettings.musicMenu, text: i18n("VGram.MusicMenu", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideOnlineDots, value: VadoGramSettings.hideOnlineDots, text: i18n("VGram.HideOnlineDots", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideAppBadge, value: VadoGramSettings.hideAppBadge, text: i18n("VGram.HideAppBadge", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideHeaderTyping, value: VadoGramSettings.hideHeaderTyping, text: i18n("VGram.HideHeaderTyping", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgNotesMenu, value: VadoGramSettings.notesMenu, text: i18n("VGram.NotesMenu", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideViews, value: VadoGramSettings.hideViews, text: i18n("VGram.HideViews", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideModButton, value: VadoGramSettings.hideModButton, text: i18n("VGram.HideModButton", lang), enabled: true))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vgHideModExceptions, text: lang.hasPrefix("ru") ? "Исключения при скрытии мода" : "Mod visibility exceptions"))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgFpsMeter, value: VadoGramSettings.fpsMeter, text: i18n("VGram.FpsMeter", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgNoJsMiniApps, value: VadoGramSettings.noJsMiniApps, text: i18n("VGram.NoJsMiniApps", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideCommentButton, value: VadoGramSettings.hideCommentButton, text: i18n("VGram.HideCommentButton", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgMusicTab, value: VadoGramSettings.musicTab, text: i18n("VGram.MusicTab", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgNotesTab, value: VadoGramSettings.notesTab, text: lang == "ru" ? "Вкладка «Заметки»" : "Notes tab", enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRemindersTab, value: VadoGramSettings.remindersTab, text: lang == "ru" ? "Вкладка «Напоминания»" : "Reminders tab", enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgSpotifyTab, value: VadoGramSettings.spotifyTab, text: lang == "ru" ? "Вкладка «Spotify»" : "Spotify tab", enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgNewsTab, value: VadoGramSettings.newsTab, text: lang == "ru" ? "Вкладка «Новости»" : "News tab", enabled: true))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vgTabOrder, text: lang == "ru" ? "Порядок вкладок" : "Tab order"))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgVideoMaxQuality, value: VadoGramSettings.videoMaxQuality, text: i18n("VGram.VideoMaxQuality", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgCallbackData, value: VadoGramSettings.callbackData, text: i18n("VGram.CallbackData", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgFolderAfterJoin, value: VadoGramSettings.folderAfterJoin, text: i18n("VGram.FolderAfterJoin", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgSpendingLock, value: VadoGramSettings.spendingLock, text: i18n("VGram.SpendingLock", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgNoSwipeReply, value: VadoGramSettings.noSwipeReply, text: i18n("VGram.NoSwipeReply", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgRoundCountdown, value: VadoGramSettings.roundCountdown, text: i18n("VGram.RoundCountdown", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgUnsendByDefault, value: VadoGramSettings.unsendByDefault, text: i18n("VGram.UnsendByDefault", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHidePaymentRows, value: VadoGramSettings.hidePaymentRows, text: i18n("VGram.HidePaymentRows", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHideContactBar, value: VadoGramSettings.hideContactBar, text: i18n("VGram.HideContactBar", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepDeletedPrivate, value: VadoGramSettings.keepDeletedPrivate, text: i18n("VGram.KeepDeletedPrivate", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepDeletedGroups, value: VadoGramSettings.keepDeletedGroups, text: i18n("VGram.KeepDeletedGroups", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepDeletedChannels, value: VadoGramSettings.keepDeletedChannels, text: i18n("VGram.KeepDeletedChannels", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepDeletedBots, value: VadoGramSettings.keepDeletedBots, text: i18n("VGram.KeepDeletedBots", lang), enabled: true))
    entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: .vgDefaultTextStyle, text: i18n("VGram.DefaultTextStyle", lang), value: i18n("VGram.TextStyle.\(UserDefaults.standard.integer(forKey: "vadogram.defaultTextStyle"))", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgConfirmReactionsNotJoined, value: VadoGramSettings.confirmReactionsNotJoined, text: i18n("VGram.ConfirmReactionsNotJoined", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgCleanDeleteMenu, value: VadoGramSettings.cleanDeleteMenu, text: i18n("VGram.CleanDeleteMenu", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgMemberJoinDates, value: VadoGramSettings.memberJoinDates, text: i18n("VGram.MemberJoinDates", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgReactionGlow, value: VadoGramSettings.reactionGlow, text: i18n("VGram.ReactionGlow", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgHiddenChatsEnabled, value: VadoGramSettings.hiddenChatsEnabled, text: i18n("VGram.HiddenChatsEnabled", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgMusicBeatHaptics, value: VadoGramSettings.musicBeatHaptics, text: i18n("VGram.MusicBeatHaptics", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgGiftsDance, value: VadoGramSettings.giftsDance, text: i18n("VGram.GiftsDance", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgBtRecordBuiltInMic, value: VadoGramSettings.btRecordBuiltInMic, text: i18n("VGram.BtRecordBuiltInMic", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgKeepDeletedChats, value: VadoGramSettings.keepDeletedChats, text: i18n("VGram.KeepDeletedChats", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgSending, settingName: .vgCleanLinks, value: VadoGramSettings.cleanLinks, text: i18n("VGram.CleanLinks", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.CleanLinks.Notice", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .stopWords, text: i18n("VGram.StopWords", lang)))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.StopWords.Notice", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vlessAdd, text: i18n("VGram.Vless.Add", lang)))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.Vless.Add.Notice", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .bookmarksList, text: i18n("VGram.Bookmarks", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .callRecordingsList, text: i18n("VGram.CallRec.List", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vgApplyThemes, text: i18n("VGram.ApplyThemes", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vgThemePicker, text: lang.hasPrefix("ru") ? "Темы VGRAM" : "VGRAM themes"))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .clearDeletedLog, text: i18n("DeletedLog.Clear", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .avatarLog, text: lang.hasPrefix("ru") ? "Журнал аватарок" : "Photo log"))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vgReadAll, text: i18n("VGram.ReadAll", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vgMenuEditor, text: i18n("VGram.MenuEditor", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vgOpenPrivacy, text: i18n("VGram.OpenPrivacy", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vgOpenSessions, text: i18n("VGram.OpenSessions", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vgResetSettings, text: i18n("VGram.ResetSettings", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .vgConnectionCheck, text: i18n("VGram.ConnectionCheck", lang)))
    entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: .vgDeletedLogLimit, text: i18n("VGram.DeletedLogLimit", lang), value: vgDeletedLogLimitTitle(UserDefaults.standard.integer(forKey: "vadogram.deletedLogLimit"), lang), enabled: true))
    for (setting, key, fallback, titleKey) in vgParticleSelectors where setting == .vgParticlesKind || setting == .vgParticlesColor {
        let current = UserDefaults.standard.string(forKey: key).flatMap { $0.isEmpty ? nil : $0 } ?? (UserDefaults.standard.object(forKey: key) as? Double).map { vgParticleNumberString($0) } ?? fallback
        entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: setting, text: i18n(titleKey, lang), value: vgParticleOptionTitle(setting, current, lang), enabled: true))
    }
    for slider in [SGSliderSetting.vgParticlesDensitySlider, .vgParticlesSizeSlider, .vgParticlesSpeedSlider, .vgBubbleOpacitySlider, .vgGlassOpacitySlider] {
        entries.append(.percentageSlider(id: id.count, section: .vgSending, settingName: slider, value: vgSliderPercent(slider)))
    }
    for setting in vgLookSelectors where setting != .vgBubbleOpacity {
        entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: setting, text: i18n("VGram.Look." + setting.rawValue, lang), value: vgLookTitle(setting, vgLookCurrent(setting, presentationData), lang), enabled: true))
    }
    for edited in [false, true] {
        let label = edited ? vgT("Изменённые сообщения", "Edited messages") : vgT("Удалённые сообщения", "Deleted messages")
        let rgb = VadoGramSettings.changeBadgeColors(edited: edited).rgb
        entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: edited ? .vgEditedCounter : .vgDeletedCounter, text: label.string(lang), value: String(format: "#%06X", rgb), enabled: true))
    }
    entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: .vgItemGlowColor, text: i18n("VGram.ItemGlowColor", lang), value: vgItemGlowColorTitle(UserDefaults.standard.string(forKey: "vadogram.itemGlowColor") ?? "theme", lang), enabled: true))
    entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: .vgBubbleAccentColor, text: i18n("VGram.BubbleAccentColor", lang), value: vgGlowColorTitle(UserDefaults.standard.string(forKey: "vadogram.bubbleAccentColor") ?? "theme", lang), enabled: true))
    entries.append(.oneFromManySelector(id: id.count, section: .vgSending, settingName: .vgIslandLabelColor, text: i18n("VGram.IslandLabel.Color", lang), value: vgIslandColorTitle(UserDefaults.standard.string(forKey: "vadogram.islandLabelColor") ?? "auto", lang), enabled: true))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .ghostExceptions, text: i18n("VGram.GhostExceptions", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .hiddenAccounts, text: i18n("VGram.Hidden.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VGram.Hidden.Notice", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .textRules, text: i18n("VadoGram.TextRules.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgSending, text: i18n("VadoGram.TextRules.Short", lang)))


    // Hide clutter
    entries.append(.header(id: id.count, section: .vgHide, text: i18n("VadoGram.Group.Hide", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideGreeting, value: VadoGramSettings.hideGreetingSticker, text: i18n("VGram.HideGreeting", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgHide, text: i18n("VGram.HideGreeting.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideGiftButton, value: VadoGramSettings.hideGiftButton, text: i18n("VGram.HideGiftButton", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideViaBot, value: VadoGramSettings.hideViaBot, text: i18n("VGram.HideViaBot", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideBirthdays, value: VadoGramSettings.hideBirthdays, text: i18n("VGram.HideBirthdays", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideSimilarChannels, value: VadoGramSettings.hideSimilarChannels, text: i18n("VGram.HideSimilarChannels", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgOpenChatAtBottom, value: VadoGramSettings.openChatAtBottom, text: i18n("VGram.OpenChatAtBottom", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideProxySponsor, value: VadoGramSettings.hideProxySponsor, text: i18n("VGram.HideProxySponsor", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideArchive, value: VadoGramSettings.hideArchive, text: i18n("VGram.HideArchive", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgHide, text: i18n("VGram.HideArchive.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideFolderBadges, value: VadoGramSettings.hideFolderBadges, text: i18n("VGram.HideFolderBadges", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideServiceMessages, value: VadoGramSettings.hideServiceMessages, text: i18n("VGram.HideServiceMessages", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideConnecting, value: VadoGramSettings.hideConnectingTitle, text: i18n("VGram.HideConnecting", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideEmojiStatuses, value: VadoGramSettings.hideEmojiStatuses, text: i18n("VGram.HideEmojiStatuses", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgHide, text: i18n("VGram.HideEmojiStatuses.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideTelegramAI, value: VadoGramSettings.hideTelegramAI, text: i18n("VGram.HideTelegramAI", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideShareButton, value: VadoGramSettings.hideShareButton, text: i18n("VGram.HideShareButton", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHidePinBar, value: VadoGramSettings.hidePinBar, text: i18n("VGram.HidePinBar", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHidePaidReactions, value: VadoGramSettings.hidePaidReactions, text: i18n("VGram.HidePaidReactions", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgAnonymousPaidReactions, value: VadoGramSettings.anonymousPaidReactions, text: vgT("Платные реакции анонимно", "Anonymous paid reactions").string(lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgIgnoreChatWallpapers, value: VadoGramSettings.ignoreChatWallpapers, text: i18n("VGram.IgnoreChatWallpapers", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideWallet, value: VadoGramSettings.hideWallet, text: i18n("VGram.HideWallet", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideListTyping, value: VadoGramSettings.hideListTyping, text: i18n("VGram.HideListTyping", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideAllPhones, value: VadoGramSettings.hideAllPhones, text: i18n("VGram.HideAllPhones", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideUsernamesAndIds, value: VadoGramSettings.hideUsernamesAndIds, text: lang.hasPrefix("ru") ? "Скрывать юзернеймы и ID" : "Hide usernames and IDs", enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideBusinessBotPanel, value: VadoGramSettings.hideBusinessBotPanel, text: i18n("VGram.HideBusinessBotPanel", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgStaticAvatars, value: VadoGramSettings.staticAvatars, text: i18n("VGram.StaticAvatars", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgHide, settingName: .vgHideStickerTime, value: VadoGramSettings.hideStickerTime, text: i18n("VGram.HideStickerTime", lang), enabled: true))

    // Media and voice
    entries.append(.header(id: id.count, section: .vgMedia, text: i18n("VadoGram.Group.Media", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .vgMedia, settingName: .vgRoundTapFocus, value: VadoGramSettings.roundTapFocus, text: i18n("VGram.RoundTapFocus", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgMedia, settingName: .vgSaveStickerMenu, value: VadoGramSettings.saveStickerMenu, text: i18n("VGram.SaveStickerMenu", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgMedia, settingName: .vgPauseMedia, value: VadoGramSettings.pauseMediaInBackground, text: i18n("VGram.PauseMedia", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgMedia, settingName: .vgPrefetchAllMedia, value: VadoGramSettings.prefetchAllMedia, text: i18n("VGram.PrefetchAllMedia", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgMedia, text: i18n("VGram.PrefetchAllMedia.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .vgMedia, settingName: .vgMediaInfoMenu, value: VadoGramSettings.mediaInfoMenu, text: i18n("VGram.MediaInfoMenu", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgMedia, settingName: .vgStopAfterVoice, value: VadoGramSettings.stopAfterVoice, text: i18n("VGram.StopAfterVoice", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .vgMedia, settingName: .vgRememberRoundCamera, value: VadoGramSettings.rememberRoundCamera, text: i18n("VGram.RememberRoundCamera", lang), enabled: true))
    entries.append(.disclosure(id: id.count, section: .vgMedia, link: .voiceChanger, text: i18n("VadoGram.Voice.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgMedia, text: i18n("VadoGram.Voice.Short", lang)))
    entries.append(.toggle(id: id.count, section: .vgMedia, settingName: .vgPreviewVoice, value: VadoGramSettings.previewVoiceBeforeSending, text: i18n("VadoGram.PreviewVoice", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgMedia, text: i18n("VadoGram.PreviewVoice.Notice", lang)))

    // AI and plugins
    entries.append(.header(id: id.count, section: .vgAI, text: i18n("VadoGram.Group.AI", lang), badge: nil))
    entries.append(.disclosure(id: id.count, section: .vgAI, link: .assistant, text: i18n("Ayu.AISection", lang)))
    entries.append(.notice(id: id.count, section: .vgAI, text: i18n("VadoGram.AI.Short", lang)))
    entries.append(.disclosure(id: id.count, section: .vgAI, link: .plugins, text: i18n("Ayu.Plugins.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgAI, text: i18n("VadoGram.Plugins.Short", lang)))

    // Account protection
    entries.append(.header(id: id.count, section: .vgSecurity, text: i18n("VadoGram.Security.Header", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .vgSecurity, settingName: .vgWarnImpersonators, value: VadoGramSettings.warnSupportImpersonators, text: i18n("VGram.WarnImpersonators", lang), enabled: true))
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
    entries.append(.toggle(id: id.count, section: .vgSecurity, settingName: .vgNoLinkWarning, value: VadoGramSettings.disableHiddenLinkWarning, text: i18n("VGram.NoLinkWarning", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .vgSecurity, text: i18n("VGram.NoLinkWarning.Notice", lang)))

    // Notifications
    entries.append(.header(id: id.count, section: .vgNotifications, text: i18n("VadoGram.Group.Notifications", lang), badge: nil))
    entries.append(.disclosure(id: id.count, section: .vgNotifications, link: .background, text: i18n("VadoGram.Background.Title", lang)))
    entries.append(.notice(id: id.count, section: .vgNotifications, text: i18n("VadoGram.Background.Short", lang)))

    // ViPN, the developer's VPN: the buttons only open its bot and channel in Telegram
    entries.append(.header(id: id.count, section: .vgViPN, text: "ViPN", badge: nil))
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
    let deleteSwipeTitle: String
    if lang.hasPrefix("ru") || lang.hasPrefix("en") {
        deleteSwipeTitle = vgT("Скрыть «Удалить» при свайпе", "Hide Delete on swipe").string(lang)
    } else {
        // Keep the existing localized swipe action name, prefixed by Telegram's localized Hide verb.
        deleteSwipeTitle = presentationData.strings.ChatList_HideAction + ": " + i18n("Settings.DeleteChatSwipeOption", lang)
    }
    entries.append(.toggle(id: id.count, section: .chatList, settingName: .disableDeleteChatSwipeOption, value: SGSimpleSettings.shared.disableDeleteChatSwipeOption, text: deleteSwipeTitle, enabled: !SGSimpleSettings.shared.disableChatSwipeOptions))
    
    entries.append(.header(id: id.count, section: .profiles, text: i18n("Settings.Profiles.Header", lang), badge: nil))
    entries.append(.toggle(id: id.count, section: .profiles, settingName: .vgNoProfileMusic, value: VadoGramSettings.disableProfileMusicAutoplay, text: i18n("VGram.NoProfileMusic", lang), enabled: true))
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
    entries.append(.toggle(id: id.count, section: .stories, settingName: .storyStealthMode, value: SGSimpleSettings.shared.isGhostManuallyEnabled(.stories), text: manualGhostTitle(vgStoryViewTitle(lang)), enabled: true))
    entries.append(.notice(id: id.count, section: .stories, text: vgT(
        "Включи до открытия истории. VGRAM скроет просмотр обычных и закреплённых историй с этого устройства. Ответы и реакции видны автору. Уже отправленные просмотры сохранятся.",
        "Turn this on before opening a story. VGRAM hides views of regular and pinned stories on this device. The author can still see replies, reactions and previous views."
    ).string(lang)))
    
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
    entries.append(.toggle(id: id.count, section: .calls, settingName: .vgNoCallRating, value: VadoGramSettings.disableCallRating, text: i18n("VGram.NoCallRating", lang), enabled: true))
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
    entries.append(.toggle(id: id.count, section: .videoNotes, settingName: .vgRoundVideo60FPS, value: VadoGramSettings.roundVideo60FPS, text: i18n("VGram.Round60FPS", lang), enabled: true))
    entries.append(.toggle(id: id.count, section: .videoNotes, settingName: .vgRoundVideoHighQuality, value: VadoGramSettings.roundVideoHighQuality, text: i18n("VGram.RoundHQ", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .videoNotes, text: i18n("VGram.Round60FPS.Notice", lang)))
    entries.append(.toggle(id: id.count, section: .videoNotes, settingName: .vgRoundFromGallery, value: VadoGramSettings.roundFromGallery, text: i18n("VGram.RoundFromGallery", lang), enabled: true))
    entries.append(.notice(id: id.count, section: .videoNotes, text: i18n("VGram.RoundFromGallery.Notice", lang)))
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
    entries.append(.oneFromManySelector(id: id.count, section: .other, settingName: .vgAppFont, text: i18n("VGram.AppFont", lang), value: vgFontTitle(VadoGramSettings.appFont), enabled: true)) // MARK: VGram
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
    
    
    // MARK: VGram — rows that open the sub-pages
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .pageMessageSending, text: i18n("VGram.P.MessageSending", lang)))
    entries.append(.disclosure(id: id.count, section: .vgSending, link: .pageMessageActions, text: i18n("VGram.P.MessageActions", lang)))
    entries.append(.disclosure(id: id.count, section: .vgMedia, link: .pageVoiceAndRound, text: i18n("VGram.P.VoiceAndRound", lang)))

    // MARK: VGram — every row is built above; the page takes its rows in BananaGram's order and blocks
    if raw {
        return entries
    }
    return vgArrangeEntries(entries, page: page, query: state.searchQuery, lang: lang, subBlock: subBlock)
}

// MARK: VadoGram — ViPN links
let vadoGramViPNBotURL = "https://t.me/V1PNBOT"
let vadoGramViPNChannelURL: String? = "https://t.me/V11PN"

public func sgSettingsController(context: AccountContext) -> ViewController {
    return vadoGramHubController(context: context) // MARK: VadoGram — the mod's main screen
}

public func sgSettingsPageController(context: AccountContext, page: VadoGramSettingsPage, subBlock: Int? = nil, focus: AnyHashable? = nil) -> ViewController {
    let favorites = VGFavoriteList()
    var vgDidScrollToFocus = false
    var vgFocusIndex: Int?
    var presentControllerImpl: ((ViewController, ViewControllerPresentationArguments?) -> Void)?
    var pushControllerImpl: ((ViewController) -> Void)?
    var openTelegramUrlImpl: ((String) -> Void)? // MARK: VadoGram
    var presentOneFromManyImpl: ((SGOneFromManySetting, [SGOneFromManyOption]) -> Void)?
//    var getRootControllerImpl: (() -> UIViewController?)?
    var getNavigationControllerImpl: (() -> NavigationController?)?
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
            SGSimpleSettings.shared.setManualGhostFeature(.stories, enabled: value)
            vadoGramNotifySettingsChanged()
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
            NotificationCenter.default.post(name: SGSimpleSettings.chatSwipeOptionsDidChange, object: nil)
            simplePromise.set(true) // Trigger update for 'enabled' field of other toggles
            askForRestart?()
        case .disableDeleteChatSwipeOption:
            SGSimpleSettings.shared.disableDeleteChatSwipeOption = value
            NotificationCenter.default.post(name: SGSimpleSettings.chatSwipeOptionsDidChange, object: nil)
            simplePromise.set(true)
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
            SGSimpleSettings.shared.setManualGhostFeature(.readReceipts, enabled: value)
            simplePromise.set(true) // Refresh the Ghost Mode master toggle
        case .ghostTyping:
            SGSimpleSettings.shared.setManualGhostFeature(.typing, enabled: value)
            simplePromise.set(true) // Refresh the Ghost Mode master toggle
        case .ghostOnlineStatus:
            SGSimpleSettings.shared.setManualGhostFeature(.online, enabled: value)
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
        case .vgAllowScreenshots:
            VadoGramSettings.allowScreenshots = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgGhostButton:
            VadoGramSettings.ghostButton = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgRoundFromGallery:
            VadoGramSettings.roundFromGallery = value
        case .vgViewOnceActions:
            VadoGramSettings.viewOnceActions = value
        case .vgHideProxySponsor:
            VadoGramSettings.hideProxySponsor = value
        case .vgHideArchive:
            VadoGramSettings.hideArchive = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHideFolderBadges:
            VadoGramSettings.hideFolderBadges = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHideServiceMessages:
            VadoGramSettings.hideServiceMessages = value
        case .vgDoubleTapCopy:
            VadoGramSettings.doubleTapCopy = value
        case .vgHideConnecting:
            VadoGramSettings.hideConnectingTitle = value
        case .vgHideEmojiStatuses:
            VadoGramSettings.hideEmojiStatuses = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHideTelegramAI:
            VadoGramSettings.hideTelegramAI = value
        case .vgHideShareButton:
            VadoGramSettings.hideShareButton = value
        case .vgPrefetchAllMedia:
            VadoGramSettings.prefetchAllMedia = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHashtagInChat:
            VadoGramSettings.hashtagSearchInChat = value
        case .vgLocalEdit:
            VadoGramSettings.localEditMenu = value
        case .vgSquareAvatars:
            VadoGramSettings.squareAvatars = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgMediaInfoMenu:
            VadoGramSettings.mediaInfoMenu = value
        case .vgHidePinBar:
            VadoGramSettings.hidePinBar = value
        case .vgHidePaidReactions:
            VadoGramSettings.hidePaidReactions = value
        case .vgAnonymousPaidReactions:
            VadoGramSettings.anonymousPaidReactions = value
        case .vgIgnoreChatWallpapers:
            VadoGramSettings.ignoreChatWallpapers = value
        case .vgHideWallet:
            VadoGramSettings.hideWallet = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHideListTyping:
            VadoGramSettings.hideListTyping = value
        case .vgHideAllPhones:
            VadoGramSettings.hideAllPhones = value
        case .vgHideUsernamesAndIds:
            VadoGramSettings.hideUsernamesAndIds = value
        case .vgExactLastSeen:
            VadoGramSettings.exactLastSeen = value
        case .vgForwardDate:
            VadoGramSettings.forwardDate = value
        case .vgConfirmJoin:
            VadoGramSettings.confirmJoin = value
        case .vgStopAfterVoice:
            VadoGramSettings.stopAfterVoice = value
        case .vgHideBusinessBotPanel:
            VadoGramSettings.hideBusinessBotPanel = value
        case .vgStaticAvatars:
            VadoGramSettings.staticAvatars = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgRememberRoundCamera:
            VadoGramSettings.rememberRoundCamera = value
        case .vgHideStickerTime:
            VadoGramSettings.hideStickerTime = value
        case .vgMessageIdMenu:
            VadoGramSettings.messageIdMenu = value
        case .vgWarnImpersonators:
            VadoGramSettings.warnSupportImpersonators = value
        case .vgSaveStickerMenu:
            VadoGramSettings.saveStickerMenu = value
        case .vgRoundTapFocus:
            VadoGramSettings.roundTapFocus = value
        case .vgShowOwnLastSeen:
            VadoGramSettings.showOwnLastSeen = value
        case .vgNoLinkPreviews:
            VadoGramSettings.noLinkPreviews = value
        case .vgHideVerification:
            VadoGramSettings.hideVerification = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgPlainReplies:
            VadoGramSettings.plainReplies = value
        case .vgGhostHideTyping:
            VadoGramSettings.ghostHideTyping = value
        case .vgGhostHideRecording:
            VadoGramSettings.ghostHideRecording = value
        case .vgGhostHideUploading:
            VadoGramSettings.ghostHideUploading = value
        case .vgHideMentionBadges:
            VadoGramSettings.hideMentionBadges = value
        case .vgCommaAfterMention:
            VadoGramSettings.commaAfterMention = value
        case .vgGhostSilentSend:
            VadoGramSettings.ghostSilentSend = value
        case .vgBananaSnow:
            VadoGramSettings.bananaSnow = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
            BananaSnowSettings.enabled = value
        case .vgDisableStoryCreation:
            VadoGramSettings.disableStoryCreation = value
        case .vgForwardCounter:
            VadoGramSettings.forwardCounter = value
        case .vgHideChatListSearch:
            VadoGramSettings.hideChatListSearch = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHideReplyEmoji:
            VadoGramSettings.hideReplyEmoji = value
        case .vgAvatarGlow:
            VadoGramSettings.avatarGlow = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
            NotificationCenter.default.post(name: Notification.Name("vadogram.avatarGlowChanged"), object: nil)
        case .vgGlassBubbles:
            VadoGramSettings.glassBubbles = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgGhostSendDelay:
            VadoGramSettings.ghostSendDelay = value
        case .vgDimAdPosts:
            VadoGramSettings.dimAdPosts = value
        case .vgConfirmTelegramLinks:
            VadoGramSettings.confirmTelegramLinks = value
        case .vgAvatarGlowFromPhoto:
            VadoGramSettings.avatarGlowFromPhoto = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
            NotificationCenter.default.post(name: Notification.Name("vadogram.avatarGlowChanged"), object: nil)
        case .vgIslandLabel:
            VadoGramSettings.islandLabel = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
            NotificationCenter.default.post(name: Notification.Name("vadogram.islandLabelChanged"), object: nil)
        case .vgBubbleGradient:
            VadoGramSettings.bubbleGradient = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgBubbleGlow:
            VadoGramSettings.bubbleGlow = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHideForeignAgentLabel:
            VadoGramSettings.hideForeignAgentLabel = value
        case .vgAlwaysSilentSend:
            VadoGramSettings.alwaysSilentSend = value
        case .vgParticlesChatList:
            VadoGramSettings.particlesChatList = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
            NotificationCenter.default.post(name: BananaSnowSettings.didChangeNotification, object: nil)
        case .vgParticlesChats:
            VadoGramSettings.particlesChats = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
            NotificationCenter.default.post(name: BananaSnowSettings.didChangeNotification, object: nil)
        case .vgActivityButton:
            VadoGramSettings.activityButton = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
            vadoGramNotifySettingsChanged()
        case .vgItemGlow:
            VadoGramSettings.itemGlow = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgBubbleOutline:
            VadoGramSettings.bubbleOutline = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHaptics:
            VadoGramSettings.haptics = value
        case .vgLiveBackground:
            VadoGramSettings.liveBackground = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgParticlesTilt:
            VadoGramSettings.particlesTilt = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
            NotificationCenter.default.post(name: BananaSnowSettings.didChangeNotification, object: nil)
        case .vgMessageShot:
            VadoGramSettings.messageShot = value
        case .vgBookmarksMenu:
            VadoGramSettings.bookmarks = value
        case .vgRoundInstantSwitch:
            VadoGramSettings.roundInstantSwitch = value
        case .vgRecordCalls:
            VadoGramSettings.recordCalls = value
        case .vgRecordCallsOwnVoice:
            VadoGramSettings.recordCallsOwnVoice = value
        case .vgGiftOrbits:
            VadoGramSettings.giftOrbits = value
        case .vgNotifyDeletedEdited:
            VadoGramSettings.notifyDeletedEdited = value
        case .vgRespectMutedActivity:
            VadoGramSettings.respectMutedActivity = value
        case .vgAssistantButton:
            VadoGramSettings.assistantButton = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgAvatarAccentPlaceholder:
            VadoGramSettings.avatarAccentPlaceholder = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgGhostHideListened:
            VadoGramSettings.ghostHideListened = value
        case .vgKeepExpiredMedia:
            VadoGramSettings.keepExpiredMedia = value
        case .vgKeepOwnDeleted:
            VadoGramSettings.keepOwnDeleted = value
        case .vgKeepExpiredStories:
            VadoGramSettings.keepExpiredStories = value
        case .vgKeepDeletedStories:
            VadoGramSettings.keepDeletedStories = value
        case .vgKeepHiddenStories:
            VadoGramSettings.keepHiddenStories = value
        case .vgKeepAvatars:
            VadoGramSettings.keepAvatars = value
        case .vgShakeToOpenMenu:
            VadoGramSettings.shakeToOpenMenu = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgPinBeyondLimit:
            VadoGramSettings.pinBeyondLimit = value
        case .vgRecordVideoCalls:
            VadoGramSettings.recordVideoCalls = value
        case .vgParticlesEverywhere:
            VadoGramSettings.particlesEverywhere = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
            NotificationCenter.default.post(name: BananaSnowSettings.didChangeNotification, object: nil)
        case .vgShowProfileActions:
            VadoGramSettings.showProfileActions = value
        case .vgNewProfile:
            UserDefaults.standard.set(!value, forKey: "vadogram.classicProfile")
        case .vgSoundInSilentMode:
            VadoGramSettings.soundInSilentMode = value
        case .vgTripleTapDelete:
            VadoGramSettings.tripleTapDelete = value
        case .vgOfflineDot:
            VadoGramSettings.offlineDot = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgCamera60:
            VadoGramSettings.camera60 = value
        case .vgNotesButton:
            VadoGramSettings.notesButton = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgForwardSenderLink:
            VadoGramSettings.forwardSenderLink = value
        case .vgLongRounds:
            VadoGramSettings.longRounds = value
        case .vgRepeatRound:
            VadoGramSettings.repeatRound = value
        case .vgFeedButton:
            VadoGramSettings.feedButton = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgFeedIncludeChats:
            VadoGramSettings.feedIncludeChats = value
        case .vgStayOnLast:
            VadoGramSettings.stayOnLast = value
        case .vgHideChannelReactions:
            VadoGramSettings.hideChannelReactions = value
        case .vgRowIcons:
            VadoGramSettings.rowIcons = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgLyrics:
            VadoGramSettings.lyrics = value
        case .vgSubpages:
            VadoGramSettings.subpages = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgBeatBubbles:
            VadoGramSettings.beatBubbles = value
        case .vgHideAccountsBlock:
            VadoGramSettings.hideAccountsBlock = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgVgramAfterProfile:
            VadoGramSettings.vgramAfterProfile = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgBookmarksButton:
            VadoGramSettings.bookmarksButton = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgCallRecordingsButton:
            VadoGramSettings.callRecordingsButton = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgMusicMenu:
            VadoGramSettings.musicMenu = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHideOnlineDots:
            VadoGramSettings.hideOnlineDots = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHideAppBadge:
            VadoGramSettings.hideAppBadge = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHideHeaderTyping:
            VadoGramSettings.hideHeaderTyping = value
        case .vgNotesMenu:
            VadoGramSettings.notesMenu = value
        case .vgHideViews:
            VadoGramSettings.hideViews = value
        case .vgHideModButton:
            VadoGramSettings.hideModButton = value
            if value {
                // MARK: VGRAM — the only way back is the hidden settings, so say how before anything is hidden
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
                presentControllerImpl?(textAlertController(context: context, title: ru ? "Функции мода скрыты" : "Mod features hidden", text: ru ? "Дополнительные элементы интерфейса скрываются, кроме выбранных исключений. Основные настройки функций не меняются.\n\nВладелец может изменить исключения или вернуть VGRAM через 10 нажатий на вкладку «Настройки»." : "Additional interface elements are hidden except selected exceptions. Feature settings are unchanged.\n\nTo change exceptions or restore VGRAM, tap the Settings tab 10 times.", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {
                    askForRestart?()
                })]), nil)
            } else {
                askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
            }
        case .vgFpsMeter:
            VadoGramSettings.fpsMeter = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgNoJsMiniApps:
            VadoGramSettings.noJsMiniApps = value
        case .vgHideCommentButton:
            VadoGramSettings.hideCommentButton = value
        case .vgMusicTab:
            VadoGramSettings.musicTab = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgNotesTab:
            VadoGramSettings.notesTab = value
        case .vgRemindersTab:
            VadoGramSettings.remindersTab = value
        case .vgSpotifyTab:
            VadoGramSettings.spotifyTab = value
        case .vgNewsTab:
            VadoGramSettings.newsTab = value
        case .vgVideoMaxQuality:
            VadoGramSettings.videoMaxQuality = value
        case .vgCallbackData:
            VadoGramSettings.callbackData = value
        case .vgFolderAfterJoin:
            VadoGramSettings.folderAfterJoin = value
        case .vgSpendingLock:
            VadoGramSettings.spendingLock = value
        case .vgNoSwipeReply:
            VadoGramSettings.noSwipeReply = value
        case .vgRoundCountdown:
            VadoGramSettings.roundCountdown = value
        case .vgUnsendByDefault:
            VadoGramSettings.unsendByDefault = value
        case .vgHidePaymentRows:
            VadoGramSettings.hidePaymentRows = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHideContactBar:
            VadoGramSettings.hideContactBar = value
        case .vgWallpaperLabel:
            VadoGramSettings.wallpaperLabel = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgKeepDeletedPrivate:
            VadoGramSettings.keepDeletedPrivate = value
        case .vgKeepDeletedGroups:
            VadoGramSettings.keepDeletedGroups = value
        case .vgKeepDeletedChannels:
            VadoGramSettings.keepDeletedChannels = value
        case .vgKeepDeletedBots:
            VadoGramSettings.keepDeletedBots = value
        case .vgConfirmReactionsNotJoined:
            VadoGramSettings.confirmReactionsNotJoined = value
        case .vgCleanDeleteMenu:
            VadoGramSettings.cleanDeleteMenu = value
        case .vgMemberJoinDates:
            VadoGramSettings.memberJoinDates = value
        case .vgReactionGlow:
            VadoGramSettings.reactionGlow = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgHiddenChatsEnabled:
            VadoGramSettings.hiddenChatsEnabled = value
        case .vgMusicBeatHaptics:
            VadoGramSettings.musicBeatHaptics = value
        case .vgGiftsDance:
            VadoGramSettings.giftsDance = value
        case .vgBtRecordBuiltInMic:
            VadoGramSettings.btRecordBuiltInMic = value
        case .vgWhisperSmall:
            VadoGramSettings.whisperSmall = value
        case .vgKeepDeletedChats:
            VadoGramSettings.keepDeletedChats = value
        case .vgCleanLinks:
            VadoGramSettings.cleanLinks = value
        case .vgHideViaBot:
            VadoGramSettings.hideViaBot = value
        case .vgExactCounters:
            VadoGramSettings.exactCounters = value
        case .vgRevealSpoilers:
            VadoGramSettings.revealSpoilers = value
        case .vgHideBirthdays:
            VadoGramSettings.hideBirthdays = value
        case .vgHideSimilarChannels:
            VadoGramSettings.hideSimilarChannels = value
        case .vgOpenChatAtBottom:
            VadoGramSettings.openChatAtBottom = value
        case .vgPauseMedia:
            VadoGramSettings.pauseMediaInBackground = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgRoundVideo60FPS:
            VadoGramSettings.roundVideo60FPS = value
        case .vgRoundVideoHighQuality:
            VadoGramSettings.roundVideoHighQuality = value
        case .vgReadOnSend:
            VadoGramSettings.readOnSend = value
            simplePromise.set(true)
        case .vgReadOnReaction:
            VadoGramSettings.readOnReaction = value
        case .vgNoCallRating:
            VadoGramSettings.disableCallRating = value
        case .vgNoProfileMusic:
            VadoGramSettings.disableProfileMusicAutoplay = value
        case .vgHideGiftButton:
            VadoGramSettings.hideGiftButton = value
        case .vgConfirmUnpin:
            VadoGramSettings.confirmUnpin = value
        case .vgOfflineAfterSending:
            VadoGramSettings.offlineAfterSending = value
        case .vgDimDeleted:
            VadoGramSettings.dimDeletedMessages = value
        case .vgConfirmStickers:
            VadoGramSettings.confirmStickers = value
        case .vgConfirmGifs:
            VadoGramSettings.confirmGifs = value
        case .vgRepeatMenu:
            VadoGramSettings.repeatMessageMenu = value
        case .vgHideGreeting:
            VadoGramSettings.hideGreetingSticker = value
        case .vgNoLinkWarning:
            VadoGramSettings.disableHiddenLinkWarning = value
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
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .vgPreviewVoice:
            VadoGramSettings.previewVoiceBeforeSending = value
        case .vgAlwaysOnline:
            VadoGramSettings.alwaysOnline = value
            askForRestart?() // MARK: VGRAM — applies after a restart (item 199)
        case .ghostModeAll:
            SGSimpleSettings.shared.setGhostMode(value)
            vadoGramNotifySettingsChanged()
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
            case .vgParticlesDensitySlider, .vgParticlesSizeSlider, .vgParticlesSpeedSlider, .vgBubbleOpacitySlider, .vgGlassOpacitySlider:
                vgApplySliderPercent(setting, value)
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
            // MARK: VGram — app font, applies after a restart
            case .vgAppFont, .vgChatFont:
                let chat = setting == .vgChatFont
                let current = chat ? (Int(vgLookCurrent(setting, presentationData)) ?? -1) : VadoGramSettings.appFont
                pushControllerImpl?(VGFontPicker(data: presentationData, chat: chat, current: current, select: { value in
                    if chat {
                        vgApplyLook(.vgChatFont, String(value), context: context)
                    } else {
                        VadoGramSettings.appFont = value
                    }
                    simplePromise.set(true)
                    askForRestart?()
                }))
                return
            // MARK: VGram — where the avatar glow takes its colour from
            case .vgGiftShell:
                let current = UserDefaults.standard.string(forKey: "vadogram.giftShell") ?? "glass"
                for value in vgGiftShellValues {
                    options.append(SGOneFromManyOption(title: vgGiftShellTitle(value, presentationData.strings.baseLanguageCode), isSelected: current == value, action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.giftShell")
                        simplePromise.set(true)
                    }))
                }
            case .vgGiftStyle:
                let current = UserDefaults.standard.string(forKey: "vadogram.giftStyle") ?? "bubbles"
                for value in vgGiftStyleValues {
                    options.append(SGOneFromManyOption(title: vgGiftStyleTitle(value, presentationData.strings.baseLanguageCode), isSelected: current == value, action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.giftStyle")
                        simplePromise.set(true)
                    }))
                }
            case .vgProfileEffect:
                let current = UserDefaults.standard.string(forKey: "vadogram.profileEffect") ?? "none"
                for value in vgProfileEffectValues {
                    options.append(SGOneFromManyOption(title: vgProfileEffectTitle(value, presentationData.strings.baseLanguageCode), isSelected: current == value, action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.profileEffect")
                        simplePromise.set(true)
                    }))
                }
            case .vgGradientTheme:
                let current = UserDefaults.standard.string(forKey: "vadogram.gradientTheme") ?? ""
                for value in [""] + PresentationThemeSettings.vgGradientColors.map({ String(format: "%08x", $0) }) {
                    options.append(SGOneFromManyOption(title: vgGradientThemeTitle(value, presentationData.strings.baseLanguageCode), isSelected: current == value, action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.gradientTheme")
                        VGQuartz.refresh()
                        let color = UInt32(value, radix: 16)
                        let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
                            return settings.withVGramGradientTheme(color: color)
                        }).start()
                        simplePromise.set(true)
                    }))
                }
            case .vgStoryRingColor:
                let lang = presentationData.strings.baseLanguageCode
                let current = UserDefaults.standard.string(forKey: "vadogram.storyRingColor") ?? ""
                for value in vgStoryRingValues {
                    options.append(SGOneFromManyOption(title: vgStoryRingTitle(value, lang), isSelected: current == value || (current.isEmpty && value == "default"), action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.storyRingColor")
                        simplePromise.set(true)
                    }))
                }
                options.append(SGOneFromManyOption(title: lang.hasPrefix("ru") ? "Свой цвет…" : "Own colour…", isSelected: !current.isEmpty && !vgStoryRingValues.contains(current), action: {
                    VGColorPickerHelper.present(initialHex: vgStoryRingValues.contains(current) ? "" : current, completion: { hex in
                        UserDefaults.standard.set(hex, forKey: "vadogram.storyRingColor")
                        simplePromise.set(true)
                    })
                }))
            case .vgAvatarGlowColor:
                let lang = presentationData.strings.baseLanguageCode
                let current = UserDefaults.standard.string(forKey: "vadogram.avatarGlowColor") ?? ""
                for value in vgGlowColorValues {
                    options.append(SGOneFromManyOption(title: vgGlowColorTitle(value, lang), isSelected: current == value || (current.isEmpty && value == "photo"), action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.avatarGlowColor")
                        NotificationCenter.default.post(name: Notification.Name("vadogram.avatarGlowChanged"), object: nil)
                        simplePromise.set(true)
                    }))
                }
                // MARK: VGRAM — any colour from the system picker
                options.append(SGOneFromManyOption(title: lang.hasPrefix("ru") ? "Свой цвет…" : "Own colour…", isSelected: !current.isEmpty && !vgGlowColorValues.contains(current), action: {
                    VGColorPickerHelper.present(initialHex: current, completion: { hex in
                        UserDefaults.standard.set(hex, forKey: "vadogram.avatarGlowColor")
                        NotificationCenter.default.post(name: Notification.Name("vadogram.avatarGlowChanged"), object: nil)
                        simplePromise.set(true)
                    })
                }))
            // MARK: VGram — seasonal effects: kind, amount, size, speed, colour
            case .vgParticlesKind, .vgParticlesDensity, .vgParticlesSize, .vgParticlesSpeed, .vgParticlesColor:
                let lang = presentationData.strings.baseLanguageCode
                if let entry = vgParticleSelectors.first(where: { $0.0 == setting }) {
                    let key = entry.1
                    let isNumber = setting != .vgParticlesKind && setting != .vgParticlesColor
                    let current = isNumber ? vgParticleNumberString((UserDefaults.standard.object(forKey: key) as? Double) ?? 1.0) : (UserDefaults.standard.string(forKey: key) ?? entry.2)
                    for value in vgParticleValues(setting) {
                        options.append(SGOneFromManyOption(title: vgParticleOptionTitle(setting, value, lang), isSelected: current == value, action: {
                            if isNumber {
                                UserDefaults.standard.set(Double(value) ?? 1.0, forKey: key)
                            } else {
                                UserDefaults.standard.set(value, forKey: key)
                            }
                            NotificationCenter.default.post(name: BananaSnowSettings.didChangeNotification, object: nil)
                            simplePromise.set(true)
                        }))
                    }
                }
            // MARK: VGRAM — which model recognises song words (item 210)
            case .vgLyricsModel:
                let lang = presentationData.strings.baseLanguageCode
                let current = VadoGramSettings.lyricsModel
                for value in VadoGramSettings.lyricsModels {
                    options.append(SGOneFromManyOption(title: vgLyricsModelTitle(value, lang, short: false), isSelected: current == value, action: {
                        VadoGramSettings.lyricsModel = value
                        simplePromise.set(true)
                    }))
                }
            // MARK: VGram — how many deleted messages the journal keeps
            case .vgDeletedLogLimit:
                let lang = presentationData.strings.baseLanguageCode
                let current = UserDefaults.standard.integer(forKey: "vadogram.deletedLogLimit")
                for value in [0, 2000, 10000, 50000] {
                    options.append(SGOneFromManyOption(title: vgDeletedLogLimitTitle(value, lang), isSelected: current == value, action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.deletedLogLimit")
                        simplePromise.set(true)
                    }))
                }
            // MARK: VGram — send animation
            case .vgSendAnimation:
                let lang = presentationData.strings.baseLanguageCode
                let current = UserDefaults.standard.string(forKey: "vadogram.sendAnimation") ?? "off"
                for value in ["off", "fly", "dissolve"] {
                    options.append(SGOneFromManyOption(title: vgSendAnimationTitle(value, lang), isSelected: current == value, action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.sendAnimation")
                        simplePromise.set(true)
                    }))
                }
            // MARK: VGram — bubble shape and text sizes
            case .vgBubbleRadius, .vgBubbleTails, .vgBubbleOpacity, .vgChatTextSize, .vgMenuTextSize:
                let lang = presentationData.strings.baseLanguageCode
                let current = vgLookCurrent(setting, presentationData)
                for value in vgLookValues(setting) {
                    options.append(SGOneFromManyOption(title: vgLookTitle(setting, value, lang), isSelected: current == value, action: {
                        vgApplyLook(setting, value, context: context)
                        simplePromise.set(true)
                    }))
                }
            // MARK: VGram — colour of the glow around interface blocks
            case .vgDeletedCounter, .vgEditedCounter:
                let edited = setting == .vgEditedCounter
                let lang = presentationData.strings.baseLanguageCode
                let current = String(format: "%06x", VadoGramSettings.changeBadgeColors(edited: edited).rgb)
                let preset = edited ? "248a3d" : "ff3b30"
                let choices = [(preset, vgT("По умолчанию", "Default")), ("ffffff", vgT("Белый", "White")), ("000000", vgT("Чёрный", "Black"))]
                for (hex, name) in choices {
                    options.append(SGOneFromManyOption(title: name.string(lang), isSelected: current == hex, action: {
                        VadoGramSettings.setChangeBadgeColor(edited: edited, hex: hex == preset ? nil : hex)
                        simplePromise.set(true)
                    }))
                }
                options.append(SGOneFromManyOption(title: vgT("Свой цвет…", "Custom color…").string(lang), isSelected: !choices.contains(where: { $0.0 == current }), action: {
                    VGColorPickerHelper.present(initialHex: current, completion: { hex in
                        VadoGramSettings.setChangeBadgeColor(edited: edited, hex: hex)
                        simplePromise.set(true)
                    })
                }))
            case .vgItemGlowColor:
                let lang = presentationData.strings.baseLanguageCode
                let current = UserDefaults.standard.string(forKey: "vadogram.itemGlowColor") ?? "theme"
                for value in ["theme", "white"] + vgGlowColorValues.filter({ $0 != "photo" && $0 != "profile" && $0 != "theme" && $0 != "ffffff" }) {
                    options.append(SGOneFromManyOption(title: vgItemGlowColorTitle(value, lang), isSelected: current == value, action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.itemGlowColor")
                        simplePromise.set(true)
                    }))
                }
                options.append(SGOneFromManyOption(title: lang.hasPrefix("ru") ? "Свой цвет…" : "Own colour…", isSelected: current != "white" && !vgGlowColorValues.contains(current), action: {
                    VGColorPickerHelper.present(initialHex: current, completion: { hex in
                        UserDefaults.standard.set(hex, forKey: "vadogram.itemGlowColor")
                        simplePromise.set(true)
                    })
                }))
            // MARK: VGram — colour of the bubble gradient and glow
            case .vgBubbleAccentColor:
                let lang = presentationData.strings.baseLanguageCode
                let current = UserDefaults.standard.string(forKey: "vadogram.bubbleAccentColor") ?? "theme"
                for value in vgGlowColorValues where value != "photo" && value != "profile" {
                    options.append(SGOneFromManyOption(title: vgGlowColorTitle(value, lang), isSelected: current == value, action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.bubbleAccentColor")
                        simplePromise.set(true)
                    }))
                }
                options.append(SGOneFromManyOption(title: lang.hasPrefix("ru") ? "Свой цвет…" : "Own colour…", isSelected: !vgGlowColorValues.contains(current), action: {
                    VGColorPickerHelper.present(initialHex: current, completion: { hex in
                        UserDefaults.standard.set(hex, forKey: "vadogram.bubbleAccentColor")
                        simplePromise.set(true)
                    })
                }))
            // MARK: VGram — colour of the app name under the Dynamic Island
            case .vgIslandLabelColor:
                let lang = presentationData.strings.baseLanguageCode
                let current = UserDefaults.standard.string(forKey: "vadogram.islandLabelColor") ?? "auto"
                for value in vgIslandColorValues {
                    options.append(SGOneFromManyOption(title: vgIslandColorTitle(value, lang), isSelected: current == value, action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.islandLabelColor")
                        NotificationCenter.default.post(name: Notification.Name("vadogram.islandLabelChanged"), object: nil)
                        simplePromise.set(true)
                    }))
                }
                // MARK: VGRAM — any colour from the system picker
                options.append(SGOneFromManyOption(title: lang.hasPrefix("ru") ? "Свой цвет…" : "Own colour…", isSelected: !vgIslandColorValues.contains(current), action: {
                    VGColorPickerHelper.present(initialHex: current, completion: { hex in
                        UserDefaults.standard.set(hex, forKey: "vadogram.islandLabelColor")
                        NotificationCenter.default.post(name: Notification.Name("vadogram.islandLabelChanged"), object: nil)
                        simplePromise.set(true)
                    })
                }))
            // MARK: VGram — how long a ghost-mode message waits on the server before it is published
            case .vgGhostSendDelaySeconds:
                for value in [5, 8, 10, 12, 15] {
                    options.append(SGOneFromManyOption(title: "\(value) " + i18n("VGram.Seconds", presentationData.strings.baseLanguageCode), isSelected: VadoGramSettings.ghostSendDelaySeconds == value, action: {
                        VadoGramSettings.ghostSendDelaySeconds = value
                        simplePromise.set(true)
                    }))
                }
            // MARK: VGram — default style of messages typed without formatting
            case .vgDefaultTextStyle:
                let current = UserDefaults.standard.integer(forKey: "vadogram.defaultTextStyle")
                for value in 0 ... 6 { // MARK: VGRAM — item 307: 6 is a spoiler
                    options.append(SGOneFromManyOption(title: i18n("VGram.TextStyle.\(value)", presentationData.strings.baseLanguageCode), isSelected: current == value, action: {
                        UserDefaults.standard.set(value, forKey: "vadogram.defaultTextStyle")
                        simplePromise.set(true)
                    }))
                }
            // MARK: VGram — marks as text, icon or both
            case .vgDeletedMarkStyle, .vgEditedMarkStyle:
                let isDeleted = setting == .vgDeletedMarkStyle
                let current = isDeleted ? VadoGramSettings.deletedMarkStyle : VadoGramSettings.editedMarkStyle
                for value in (isDeleted ? [0, 1, 2] : [0, 1, 2, 3]) {
                    options.append(SGOneFromManyOption(title: i18n("VGram.MarkStyle.\(value)", presentationData.strings.baseLanguageCode), isSelected: current == value, action: {
                        if isDeleted {
                            VadoGramSettings.deletedMarkStyle = value
                        } else {
                            VadoGramSettings.editedMarkStyle = value
                        }
                        simplePromise.set(true)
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
            case .vgSub0, .vgSub1, .vgSub2, .vgSub3, .vgSub4, .vgSub5, .vgSub6, .vgSub7, .vgSub8, .vgSub9, .vgSub10, .vgSub11, .vgSub12, .vgSub13, .vgSub14, .vgSub15:
                if let index = Int(link.rawValue.dropFirst("vgSub".count)) {
                    pushControllerImpl?(sgSettingsPageController(context: context, page: page, subBlock: index))
                }
            case .deletedMessagesLog:
                pushControllerImpl?(vgActivityLogController(context: context))
            // MARK: VadoGram
            case .plugins:
                pushControllerImpl?(ayuGramPluginsController(context: context))
            case .assistant:
                pushControllerImpl?(vadoGramAssistantSettingsController(context: context))
            case .background:
                pushControllerImpl?(vadoGramBackgroundSettingsController(context: context))
            case .textRules:
                pushControllerImpl?(vadoGramTextRulesSettingsController(context: context))
            case .pageMessageSending: // MARK: VGram — sub-pages
                pushControllerImpl?(sgSettingsPageController(context: context, page: .messageSending))
            case .pageMessageActions:
                pushControllerImpl?(sgSettingsPageController(context: context, page: .messageActions))
            case .pageVoiceAndRound:
                pushControllerImpl?(sgSettingsPageController(context: context, page: .voiceAndRound))
            case .stopWords: // MARK: VGram — stop words, one per line or comma separated
                let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
                presentControllerImpl?(promptController(context: context, text: i18n("VGram.StopWords.Prompt", lang), value: VadoGramSettings.stopWords, placeholder: i18n("VGram.StopWords.Placeholder", lang), characterLimit: 2000, apply: { value in
                    if let value {
                        VadoGramSettings.stopWords = value
                    }
                }), nil)
            case .hiddenAccounts: // MARK: VGram — hidden accounts, behind Face ID / Touch ID / device passcode
                let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let laContext = LAContext()
                var laError: NSError?
                guard laContext.canEvaluatePolicy(.deviceOwnerAuthentication, error: &laError) else {
                    presentControllerImpl?(textAlertController(context: context, title: nil, text: i18n("VGram.Hidden.NeedPasscode", lang), actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), nil)
                    return
                }
                laContext.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: i18n("VGram.Hidden.Reason", lang), reply: { success, _ in
                    Queue.mainQueue().async {
                        guard success else {
                            return
                        }
                        vgPresentHiddenAccountsSheet(context: context, present: { controller in
                            presentControllerImpl?(controller, nil)
                        })
                    }
                })
            case .bookmarksList:
                pushControllerImpl?(vgBookmarksController(context: context))
            case .callRecordingsList:
                pushControllerImpl?(vgCallRecordingsController(context: context))
            case .ghostSchedule:
                pushControllerImpl?(vgGhostScheduleController(context: context))
            case .ghostExceptions:
                pushControllerImpl?(vgGhostExceptionsController(context: context))
            case .vgTabOrder:
                vgPresentTabOrderEditor()
            case .vgApplyThemes:
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let lang = presentationData.strings.baseLanguageCode
                let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
                    // MARK: VGRAM (item 148) — turns on the colour picked in VGRAM themes, not only the black-and-white one
                    let picked = UserDefaults.standard.string(forKey: "vadogram.gradientTheme").flatMap { UInt32($0, radix: 16) }
                    return settings.withVGramGradientTheme(color: picked)
                }).start()
                presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: i18n("VGram.ApplyThemes.Done", lang), timeout: 2.5, customUndoText: nil), elevatedLayout: false, action: { _ in return false }), nil)
            case .vgThemePicker:
                vgPresentThemePicker(context: context)
            case .vgHideModExceptions:
                pushControllerImpl?(vgramHideExceptionsController(context: context))
            case .vgMenuEditor:
                pushControllerImpl?(vgMenuEditorController(context: context))
            case .vgOpenPrivacy:
                pushControllerImpl?(context.sharedContext.makePrivacyAndSecurityController(context: context))
            case .vgConnectionCheck:
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
                let _ = (combineLatest(queue: .mainQueue(), context.account.network.connectionStatus |> take(1), vgMeasureServerPing(network: context.account.network) |> timeout(10.0, queue: .mainQueue(), alternate: .single(nil)))
                |> deliverOnMainQueue).start(next: { status, ping in
                    var lines: [String] = []
                    var proxy: String?
                    switch status {
                    case .waitingForNetwork:
                        lines.append(ru ? "Сеть: нет интернета" : "Network: no internet")
                    case let .connecting(proxyAddress, issues):
                        proxy = proxyAddress
                        lines.append(ru ? (issues ? "Сеть: прокси не отвечает" : "Сеть: соединение…") : (issues ? "Network: the proxy isn't answering" : "Network: connecting…"))
                    case let .updating(proxyAddress):
                        proxy = proxyAddress
                        lines.append(ru ? "Сеть: обновление…" : "Network: updating…")
                    case let .online(proxyAddress):
                        proxy = proxyAddress
                        lines.append(ru ? "Сеть: подключено" : "Network: connected")
                    }
                    lines.append((ru ? "Дата-центр: DC" : "Data centre: DC") + "\(context.account.network.datacenterId)")
                    if let ping {
                        lines.append((ru ? "Ответ сервера: " : "Server answer: ") + "\(Int(ping)) " + (ru ? "мс" : "ms"))
                    } else {
                        lines.append(ru ? "Сервер не ответил за 10 секунд" : "The server didn't answer in 10 seconds")
                    }
                    lines.append(proxy.map { (ru ? "Прокси: " : "Proxy: ") + $0 } ?? (ru ? "Прокси: не используется" : "Proxy: not used"))
                    presentControllerImpl?(textAlertController(context: context, title: ru ? "Подключение" : "Connection", text: lines.joined(separator: "\n"), actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), nil)
                })
            case .vgResetSettings:
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
                presentControllerImpl?(textAlertController(context: context, title: ru ? "Выключить все настройки?" : "Turn every setting off?", text: ru ? "Все переключатели VGRAM и Swiftgram станут выключены, стили, цвета и числа вернутся к исходным. Заметки, плейлисты, закладки, скрытые чаты и журнал останутся. После сброса нужен перезапуск." : "Every VGRAM and Swiftgram switch will be off; styles, colours and numbers go back to the start. Notes, playlists, bookmarks, hidden chats and the journal stay. A restart is needed afterwards.", actions: [
                    TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .destructiveAction, title: ru ? "Выключить всё" : "Turn all off", action: {
                        // MARK: VGRAM — everything off, not only part of it (item 203)
                        VadoGramSettings.turnEverythingOff()
                        vadoGramNotifySettingsChanged()
                        simplePromise.set(true)
                        askForRestart?()
                    })
                ]), nil)
            case .vgOpenSessions:
                pushControllerImpl?(context.sharedContext.makeRecentSessionsController(context: context, activeSessionsContext: context.engine.privacy.activeSessions()))
            case .vgReadAll:
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
                presentControllerImpl?(textAlertController(context: context, title: nil, text: ru ? "Отметить прочитанными все чаты? Собеседники увидят, что сообщения прочитаны." : "Mark every chat as read? The senders will see that their messages were read.", actions: [
                    TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .defaultAction, title: ru ? "Прочитать всё" : "Read all", action: {
                        let _ = context.engine.messages.markAllChatsAsRead().start()
                    })
                ]), nil)
            case .avatarLog:
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                vgPresentAvatarLog(ru: presentationData.strings.baseLanguageCode.hasPrefix("ru"), dark: presentationData.theme.overallDarkAppearance)
            case .clearDeletedLog:
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let lang = presentationData.strings.baseLanguageCode
                presentControllerImpl?(textAlertController(context: context, title: nil, text: i18n("DeletedLog.Clear.Confirm", lang), actions: [
                    TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .destructiveAction, title: i18n("DeletedLog.Clear", lang), action: {
                        let _ = vgClearActivityLog(account: context.account).start()
                    })
                ]), nil)
            case .islandLabelText: // MARK: VGram — your own text under the Dynamic Island
                let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
                presentControllerImpl?(promptController(context: context, text: i18n("VGram.IslandLabel.Prompt", lang), value: vgIslandLabelTextValue(), placeholder: "VGRAM", characterLimit: 24, apply: { value in
                    guard let value else {
                        return
                    }
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        UserDefaults.standard.removeObject(forKey: "vadogram.islandLabelText")
                    } else {
                        UserDefaults.standard.set(trimmed, forKey: "vadogram.islandLabelText")
                    }
                    NotificationCenter.default.post(name: Notification.Name("vadogram.islandLabelChanged"), object: nil)
                    simplePromise.set(true)
                }), nil)
            case .vlessAdd: // MARK: VGram — add a vless:// profile, run through the built-in Xray
                let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
                var initial = ""
                if let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), pasted.hasPrefix("vless://") {
                    initial = pasted
                }
                presentControllerImpl?(promptController(context: context, text: i18n("VGram.Vless.Prompt", lang), value: initial, placeholder: "vless://", characterLimit: 4000, apply: { value in
                    guard let value, !value.isEmpty else {
                        return
                    }
                    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                    guard let server = ProxyServerSettings.vgVless(url: value) else {
                        presentControllerImpl?(textAlertController(context: context, title: nil, text: i18n("VGram.Vless.Invalid", lang), actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), nil)
                        return
                    }
                    let _ = updateProxySettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
                        var settings = settings
                        if !settings.servers.contains(server) {
                            settings.servers.append(server)
                        }
                        settings.activeServer = server
                        settings.enabled = true
                        return settings
                    }).start()
                    presentControllerImpl?(textAlertController(context: context, title: nil, text: i18n("VGram.Vless.Added", lang), actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), nil)
                }), nil)
            case .voiceChanger:
                pushControllerImpl?(vadoGramVoiceSettingsController(context: context))
            case .backup:
                pushControllerImpl?(vadoGramBackupSettingsController(context: context))
            case .notifications:
                pushControllerImpl?(vadoGramNotificationsSettingsController(context: context))
            case .contactDeveloper:
                openTelegramUrlImpl?("https://t.me/vadr0p")
            case .vipnTrial:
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
    }, action: { actionType in
        // MARK: VGRAM — a Telegram setting found by the search opens where Telegram itself opens it
        guard let value = actionType.base as? String, value.hasPrefix("tg:"), let index = Int(value.dropFirst(3)), index < vgTelegramItemsCache.count else {
            return
        }
        vgTelegramItemsCache[index].open(context, getNavigationControllerImpl?(), { controller in
            pushControllerImpl?(controller)
        }, { controller in
            presentControllerImpl?(controller, nil)
        })
    }, searchInput: { searchQuery in
        updateState { state in
            var updatedState = state
            updatedState.searchQuery = searchQuery
            return updatedState
        }
    })
    if page == .search, let provider = vgTelegramSettingsSearchProvider {
        let _ = (provider(context) |> deliverOnMainQueue).start(next: { items in
            vgTelegramItemsCache = items
            updateState { state in
                var updatedState = state
                updatedState.telegramItemsVersion += 1
                return updatedState
            }
        })
    }
    
    let sharedData = context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.callListSettings, ApplicationSpecificSharedDataKeys.experimentalUISettings])
    let preferences = context.engine.data.subscribe(TelegramEngine.EngineData.Item.Configuration.App())
    let updatedContentSettingsConfiguration = contentSettingsConfiguration(network: context.account.network)
    |> map(Optional.init)
    let contentSettingsConfiguration = Promise<ContentSettingsConfiguration?>()
    contentSettingsConfiguration.set(.single(nil)
    |> then(updatedContentSettingsConfiguration))
    
    let foldKey = "vg.folds.page.v1.\(context.account.peerId.toInt64()).\(page.titleKey).\(subBlock ?? -1)"
    let savedFolds = (UserDefaults.standard.stringArray(forKey: foldKey) ?? []).compactMap { ItemListSectionId($0) }
    let folds = Atomic<Set<ItemListSectionId>>(value: Set(savedFolds))
    arguments.toggleSection = { section in
        let closed = folds.modify { current in current.symmetricDifference([section]) }
        UserDefaults.standard.set(closed.sorted().map { String($0) }, forKey: foldKey)
        simplePromise.set(true)
    }
    let scheduleChanges = page == .ghost || page == .search ? vgGhostScheduleRefreshSignal() : Signal<Int, NoError>.single(0)
    let signal = combineLatest(simplePromise.get(), /*sliderPromise.get(),*/ statePromise.get(), context.sharedContext.presentationData, sharedData, preferences, contentSettingsConfiguration.get(),
        context.engine.accountData.observeAvailableColorOptions(scope: .replies),
        context.engine.accountData.observeAvailableColorOptions(scope: .profile), scheduleChanges
    )
    |> map { _, /*sliderValue,*/ state, presentationData, sharedData, appConfiguration, contentSettingsConfiguration, availableReplyColors, availableProfileColors, _ ->  (ItemListControllerState, (ItemListNodeState, Any)) in
        
        let callListSettings: CallListSettings = sharedData.entries[ApplicationSpecificSharedDataKeys.callListSettings]?.get(CallListSettings.self) ?? CallListSettings.defaultSettings
        let experimentalUISettings: ExperimentalUISettings = sharedData.entries[ApplicationSpecificSharedDataKeys.experimentalUISettings]?.get(ExperimentalUISettings.self) ?? ExperimentalUISettings.defaultSettings
        
        let presentationData = vadoGramMonochrome(presentationData) // MARK: VadoGram — black and white
        var entries = SGControllerEntries(presentationData: presentationData, callListSettings: callListSettings, experimentalUISettings: experimentalUISettings, appConfiguration: appConfiguration, nameColors: PeerNameColors.with(availableReplyColors: availableReplyColors, availableProfileColors: availableProfileColors), state: state, page: page, subBlock: subBlock)
        
        if page != .search && focus == nil && (state.searchQuery ?? "").isEmpty {
            let hidden = folds.with { $0 }
            var folded = false
            var previous: ItemListSectionId?
            entries = entries.compactMap { entry -> SGControllerEntry? in
                if previous != entry.section {
                    folded = false
                    previous = entry.section
                }
                if case let .header(id, section, title, nil) = entry, !title.isEmpty {
                    folded = hidden.contains(entry.section)
                    return .header(id:id, section:section, text:title, badge:folded ? "vg.closed" : "vg.open")
                }
                return folded ? nil : entry
            }
        }
        if page != .search {
            _ = favorites.update(entries.map { vgFavoriteForEntry($0, page: page, lang: presentationData.strings.baseLanguageCode) })
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(subBlock.flatMap { vgSubpageTitle(page: page, index: $0, lang: presentationData.strings.baseLanguageCode) } ?? i18n(page.titleKey, presentationData.strings.baseLanguageCode)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        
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
        
        // MARK: VGRAM — opened from the search: scroll to the setting that was found (item 186)
        var scrollToItem: ListViewScrollToItem?
        if !vgDidScrollToFocus, let focus = focus?.base as? VGRow, let index = entries.firstIndex(where: { vgRowKey($0) == focus }) {
            vgDidScrollToFocus = true
            vgFocusIndex = index
            scrollToItem = ListViewScrollToItem(index: index, position: .center(.top), animated: false, curve: .Default(duration: 0.0), directionHint: .Up)
        }
        let displayEntries = entries.map { entry -> VGSettingsDisplayEntry in
            let key = vgRowKey(entry)
            let disclosureLabel = key == .link(.ghostSchedule) ? vgGhostScheduleShortStatus(lang: presentationData.strings.baseLanguageCode) : ""
            let favorite = page == .search ? nil : vgFavoriteForEntry(entry, page: page, lang: presentationData.strings.baseLanguageCode)?.rowAction(ru: presentationData.strings.baseLanguageCode.hasPrefix("ru"))
            return VGSettingsDisplayEntry(entry: entry, helpExpanded: key != nil && state.expandedHelp == key, toggleHelp: key.map { key in
                return {
                    updateState { previous in
                        var next = previous
                        next.expandedHelp = previous.expandedHelp == key ? nil : key
                        return next
                    }
                }
            }, disclosureLabel: disclosureLabel, favorite: favorite)
        }
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: displayEntries, style: .blocks, ensureVisibleItemTag: /*focusOnItemTag*/ nil, initialScrollToItem: scrollToItem)
        
        return (controllerState, (listState, arguments))
    }
    
    let controller = ItemListController(context: context, state: signal)
    // MARK: VGRAM — the found setting flashes once so the eye lands on it
    if focus != nil {
        controller.didAppear = { [weak controller] firstTime in
            guard firstTime, let controller else {
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: {
                controller.forEachItemNode { itemNode in
                    guard let index = vgFocusIndex, itemNode.index == index else {
                        return
                    }
                    // MARK: VGram — items 251, 273: the row lights up with its own highlight, which Telegram draws
                    // exactly over the row (a separate layer could not know where the row's card sits in the node)
                    let point = CGPoint(x: itemNode.bounds.midX, y: itemNode.bounds.midY)
                    for (delay, on) in [(0.0, true), (0.35, false), (0.7, true), (1.1, false)] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: { [weak itemNode] in
                            itemNode?.setHighlighted(on, at: point, animated: true)
                        })
                    }
                }
            })
        }
    }
    // MARK: VGram — the search page opens with the keyboard up
    if page == .search {
        controller.didAppear = { [weak controller] firstTime in
            guard firstTime, let controller else {
                return
            }
            controller.forEachItemNode { itemNode in
                if let itemNode = itemNode as? ItemListSingleLineInputItemNode {
                    itemNode.focus()
                }
            }
        }
    }
    if page != .search { favorites.install(on: controller, context: context) }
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
    getNavigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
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

// MARK: - VGram — BananaGram layout
// Every page lists its rows in BananaGram's order and splits them into blocks (rounded cards) the same way: a header,
// the rows, and one explanation under the block. Rows are found among the entries built above by their setting, so a
// setting keeps a single implementation whichever page shows it. A row that no page lists is never lost: it goes to the
// last block of Appearance.

private enum VGRow: Hashable {
    case bool(SGBoolSetting)
    case many(SGOneFromManySetting)
    case slider(SGSliderSetting)
    case link(SGDisclosureLink)
    case colors
}

private struct VGText {
    let ru: String
    let en: String
    func string(_ lang: String) -> String {
        return lang.hasPrefix("ru") ? self.ru : self.en
    }
}

private struct VGBlock {
    let header: VGText?
    let rows: [VGRow]
    let footer: VGText?

    init(_ rows: [VGRow], footer: VGText? = nil) {
        self.header = nil
        self.rows = rows
        self.footer = footer
    }

    init(_ header: VGText, _ rows: [VGRow], footer: VGText? = nil) {
        self.header = header
        self.rows = rows
        self.footer = footer
    }
}

private func vgT(_ ru: String, _ en: String) -> VGText {
    return VGText(ru: ru, en: en)
}

private func vgLayout(_ page: VadoGramSettingsPage) -> [VGBlock] {
    switch page {
    case .search:
        return []
    case .ninja:
        // MARK: VGRAM — groups by meaning (item 165): everything about keeping deleted messages together, and so on
        return [
            VGBlock(vgT("Сохранять удалённое", "Keep deleted"), [.bool(.keepDeletedMessages), .bool(.saveEditHistory), .bool(.vgNotifyDeletedEdited), .bool(.vgRespectMutedActivity), .bool(.vgKeepOwnDeleted), .bool(.vgKeepRemovedChats), .bool(.vgKeepExpiredMedia), .bool(.vgKeepExpiredStories), .bool(.vgKeepDeletedStories), .bool(.vgKeepHiddenStories), .bool(.vgKeepAvatars), .bool(.vgViewOnceActions), .bool(.vgPrefetchAllMedia)]),
            VGBlock(vgT("Где сохранять удалённое", "Where to keep deleted"), [.bool(.vgKeepDeletedPrivate), .bool(.vgKeepDeletedGroups), .bool(.vgKeepDeletedChannels), .bool(.vgKeepDeletedBots), .bool(.vgKeepDeletedChats)]),
            VGBlock(vgT("Журнал удалённых", "Deleted log"), [.link(.deletedMessagesLog), .link(.avatarLog), .many(.vgDeletedLogLimit), .link(.clearDeletedLog)]),
            VGBlock(vgT("Метки удалённого и изменённого", "Deleted and edited marks"), [.bool(.showDeletedBadge), .many(.deletedBadgeText), .many(.deletedBadgeColor), .many(.vgDeletedMarkStyle), .bool(.vgDimDeleted), .many(.vgEditedMarkStyle)]),
            VGBlock(vgT("Обход защиты", "Bypass protection"), [.bool(.ignoreProtectedContent), .bool(.bypassIOSRestrictions)]),
            VGBlock(vgT("Реклама и фильтры", "Ads and filters"), [.bool(.hideSponsoredMessages), .bool(.vgDimAdPosts), .bool(.vgHideForeignAgentLabel), .bool(.hideBlockedUsers), .link(.stopWords)])
        ]
    case .ghost:
        return [
            VGBlock(vgT("Режим призрака", "Ghost mode"), [.bool(.ghostModeAll), .link(.ghostSchedule), .bool(.storyStealthMode), .bool(.ghostOnlineStatus), .bool(.ghostTyping), .bool(.vgOfflineAfterSending), .bool(.vgReadOnSend), .bool(.vgReadOnReaction), .bool(.vgGhostSendDelay), .bool(.vgGhostSilentSend), .bool(.vgGhostHideListened), .bool(.vgGhostButton), .link(.ghostExceptions)], footer: vgT("Общий переключатель переводит в ручной режим. Индивидуальные настройки сохраняются для него; расписание отдельно управляет выбранными функциями.", "The master switch returns to manual mode. Individual manual settings stay saved; the schedule controls its selected features separately.")),
            VGBlock(vgT("Призрак по отдельности", "Ghost item by item"), [.bool(.vgGhostHideTyping), .bool(.vgGhostHideRecording), .bool(.vgGhostHideUploading)], footer: vgT("Работают, когда общий пункт выключен.", "They work when the general item is off.")),
            VGBlock(vgT("Онлайн", "Online"), [.bool(.vgAlwaysOnline), .bool(.vgShowOwnLastSeen)]),
            VGBlock(vgT("Истории и медиа", "Stories and media"), [.bool(.warnOnStoriesOpen), .bool(.stealthViewOnce)])
        ]
    case .privacy:
        return [
            VGBlock(vgT("Режим стримера", "Streamer mode"), [.bool(.hidePhoneInSettings), .bool(.vgHideAllPhones), .bool(.vgHideUsernamesAndIds), .bool(.hideAccountInNotifications)], footer: vgT("Режим стримера: скрывает твой номер, юзернейм и ID (в Настройках и в твоём профиле), номера, юзернеймы и ID в чужих профилях и аккаунт в уведомлениях.", "Streamer mode: hides your number, username and ID (in Settings and your profile), numbers, usernames and IDs in other profiles, and the account in notifications.")),
            VGBlock(vgT("Скриншоты и запись экрана", "Screenshots and screen recording"), [.bool(.vgAllowScreenshots), .bool(.vgHideSecretScreenshots), .bool(.vgHideOnScreenRecording)]),
            VGBlock(vgT("Скрытые чаты и аккаунты", "Hidden chats and accounts"), [.bool(.vgHiddenChatsEnabled), .link(.hiddenAccounts), .bool(.vgHideAccountsBlock)])
        ]
    case .security:
        return [
            VGBlock(vgT("Защита от обмана", "Scam protection"), [.bool(.vgBlockQrLogin), .bool(.vgGuardLoginCodes), .bool(.vgBlockPhoneSharing), .bool(.vgWarnMiniApps), .bool(.vgConfirmWebsiteLinks), .bool(.vgNoLinkWarning), .bool(.vgWarnImpersonators), .bool(.vgCleanLinks)], footer: vgT("Telegram никогда не просит код, пароль или номер в чате, на сайте или в боте. Любая такая просьба — попытка угона.", "Telegram never asks for a code, password or number in a chat, on a website or in a bot. Any such request is an attempt to steal the account.")),
            VGBlock(vgT("Пароли и браузер", "Passwords and browser"), [.bool(.vgSpendingLock), .bool(.vgNoJsMiniApps)], footer: vgT("Перед каждой оплатой звёздами — Face ID или код телефона. Если телефон в чужих руках, звёзды не потратят.", "Face ID or the phone passcode before every payment with Stars, so nobody else can spend them.")),
            VGBlock(vgT("Аккаунт", "Account"), [.link(.vgOpenPrivacy), .link(.vgOpenSessions)], footer: vgT("Двухэтапная аутентификация, код-пароль и устройства, где открыт твой аккаунт. Чужое устройство — заверши сеанс сразу.", "Two-step verification, passcode and the devices where your account is open. A device you don't know: end its session at once."))
        ]
    case .messages:
        return [
            VGBlock([.link(.pageMessageSending), .link(.pageMessageActions)]),
            VGBlock(vgT("Отображение", "Display"), [.bool(.secondsInMessages), .bool(.vgForwardDate), .bool(.vgStayOnLast), .bool(.wideChannelPosts), .bool(.vgHashtagInChat)]),
            VGBlock(vgT("Счётчики", "Counters"), [.bool(.vgExactCounters), .bool(.vgForwardCounter), .bool(.vgHideViews)]),
            VGBlock(vgT("Реакции", "Reactions"), [.bool(.vgAnonymousPaidReactions), .bool(.vgHidePaidReactions), .bool(.hideReactions), .bool(.vgHideChannelReactions), .bool(.vgConfirmReactionsNotJoined), .bool(.vgReactionGlow)]),
            VGBlock(vgT("Вид чата", "Chat view"), [.bool(.vgPlainReplies), .bool(.vgHideHeaderTyping), .bool(.vgHideReplyEmoji), .bool(.vgIgnoreChatWallpapers), .bool(.vgHideShareButton), .bool(.hideChannelBottomButton), .bool(.vgHidePinBar), .bool(.vgHideCommentButton), .bool(.vgHideContactBar)]),
            VGBlock(vgT("Свайп к следующему", "Swipe to next"), [.bool(.disableScrollToNextChannel), .bool(.disableScrollToNextTopic)]),
            VGBlock(vgT("Боты и служебные сообщения", "Bots and service messages"), [.bool(.vgHideViaBot), .bool(.vgHideBusinessBotPanel), .bool(.vgHideGreeting), .bool(.vgCallbackData), .bool(.vgHideServiceMessages)]),
            VGBlock(vgT("Вступление и закреп", "Joining and pins"), [.bool(.vgConfirmJoin), .bool(.vgFolderAfterJoin), .bool(.vgConfirmUnpin)]),
            VGBlock(vgT("Перевод и расшифровка", "Translation and transcription"), [.many(.translationBackend), .many(.transcriptionBackend), .link(.languageSettings)]),
            VGBlock(vgT("Стикеры", "Stickers"), [.bool(.vgHideStickerTime), .bool(.stickerTimestamp), .bool(.forceEmojiTab), .bool(.defaultEmojisFirst)]),
            VGBlock(vgT("Размер стикеров", "Sticker size"), [.slider(.stickerSize)])
        ]
    case .messageSending:
        return [
            VGBlock(vgT("Панель ввода", "Input panel"), [.bool(.vgHideTelegramAI), .bool(.vgHideGiftButton), .bool(.hideRecordingButton), .bool(.disableSendAsButton), .bool(.disableGalleryCamera), .bool(.disableGalleryCameraPreview)]),
            VGBlock(vgT("Отправка", "Sending"), [.bool(.sendWithReturnKey), .bool(.vgCommaAfterMention), .many(.vgDefaultTextStyle), .bool(.vgNoLinkPreviews), .bool(.vgAlwaysSilentSend), .link(.textRules)]),
            VGBlock(vgT("Подтверждения", "Confirmations"), [.bool(.vgConfirmStickers), .bool(.vgConfirmGifs)]),
            VGBlock(vgT("Качество исходящих фото", "Outgoing photo quality"), [.slider(.outgoingPhotoQuality), .bool(.sendLargePhotos)])
        ]
    case .messageActions:
        return [
            VGBlock(vgT("Касания", "Taps"), [.bool(.vgDoubleTapCopy), .bool(.messageDoubleTapActionOutgoingEdit), .bool(.vgTripleTapDelete), .bool(.vgNoSwipeReply), .bool(.vgUnsendByDefault)]),
            VGBlock(vgT("Пункты меню VGRAM", "VGRAM menu items"), [.bool(.vgMessageIdMenu), .bool(.vgRevealSpoilers), .bool(.vgRepeatMenu), .bool(.vgCleanDeleteMenu), .bool(.vgSaveStickerMenu), .bool(.vgMediaInfoMenu), .bool(.vgLocalEdit), .bool(.vgForwardSenderLink), .bool(.vgMessageShot), .bool(.vgNotesMenu), .bool(.quickTranslateButton), .link(.vgMenuEditor)]),
            VGBlock(vgT("Закладки", "Bookmarks"), [.bool(.vgBookmarksMenu), .link(.bookmarksList)]),
            VGBlock(vgT("Пункты меню Telegram", "Telegram menu items"), [.bool(.contextShowSaveToCloud), .bool(.contextShowSelectFromUser), .bool(.contextShowHideForwardName), .bool(.contextShowReply), .bool(.contextShowPin), .bool(.contextShowSaveMedia), .bool(.contextShowMessageReplies), .bool(.contextShowRestrict), .bool(.contextShowReport), .bool(.contextShowJson)])
        ]
    case .calls:
        return [
            VGBlock([.link(.pageVoiceAndRound)]),
            VGBlock(vgT("Звонки", "Calls"), [.bool(.confirmCalls), .bool(.vgSoundInSilentMode), .bool(.forceBuiltInMic), .bool(.vgNoCallRating), .bool(.enableVoipTcp)]),
            VGBlock(vgT("Запись звонков", "Call recording"), [.bool(.vgRecordCalls), .bool(.vgRecordCallsOwnVoice), .bool(.vgRecordVideoCalls), .link(.callRecordingsList)]),
            VGBlock(vgT("Видео и плеер", "Video and player"), [.bool(.vgPauseMedia), .bool(.swipeForVideoPIP), .bool(.videoControlsInFooter), .bool(.combinedMediaViewer), .bool(.vgVideoMaxQuality)])
        ]
    case .voiceAndRound:
        return [
            VGBlock(vgT("Кружки", "Round videos"), [.bool(.vgRoundVideo60FPS), .bool(.vgRoundVideoHighQuality), .bool(.vgLongRounds), .bool(.vgCamera60), .bool(.vgRoundInstantSwitch), .bool(.vgRoundTapFocus), .bool(.vgRoundFromGallery), .bool(.vgRoundCountdown), .bool(.vgRepeatRound), .bool(.startTelescopeWithRearCam), .bool(.vgRememberRoundCamera)]),
            VGBlock(vgT("Голосовые", "Voice messages"), [.bool(.vgPreviewVoice), .bool(.vgStopAfterVoice), .bool(.vgBtRecordBuiltInMic), .link(.voiceChanger)]),
            VGBlock(vgT("Музыка", "Music"), [.bool(.vgLyrics), .bool(.vgMusicBeatHaptics), .bool(.vgMusicTab)])
        ]
    case .profile:
        return [
            VGBlock(vgT("Сведения в профиле", "Profile details"), [.bool(.showDC), .bool(.showRegDate), .bool(.showProfileId), .bool(.vgExactLastSeen), .bool(.vgMemberJoinDates)], footer: vgT("Показывает дополнительные сведения в профилях.", "Shows extra details in profiles.")),
            VGBlock(vgT("Профиль", "Profile"), [.bool(.vgNewProfile), .bool(.vgShowProfileActions), .bool(.vgHideAccountsBlock), .bool(.showCreationDate), .bool(.vgHideEmojiStatuses), .bool(.vgHideVerification), .bool(.vgNoProfileMusic), .bool(.vgStaticAvatars)]),
            VGBlock(vgT("Эффекты", "Effects"), [.bool(.vgGiftOrbits), .many(.vgGiftStyle), .many(.vgGiftShell), .bool(.vgGiftsDance), .bool(.vgRestoreDeletedGifts), .many(.vgProfileEffect), .slider(.accountColorsSaturation), .colors]),
            VGBlock(vgT("Истории", "Stories"), [.bool(.hideStories), .bool(.disableSwipeToRecordStory), .bool(.showRepostToStory)])
        ]
    case .network:
        return [
            VGBlock(vgT("Прокси и VLESS", "Proxy and VLESS"), [.link(.vlessAdd), .bool(.vgHideProxySponsor), .link(.vgConnectionCheck)]),
            VGBlock(vgT("Скорость", "Speed"), [.bool(.uploadSpeedBoost), .many(.downloadSpeedBoost)]),
            VGBlock([.link(.background)])
        ]
    case .chatList:
        return [
            VGBlock(vgT("Список чатов", "Chat list"), [.bool(.compactChatList), .bool(.compactMessagePreview), .bool(.vgPinBeyondLimit), .bool(.vgHideArchive), .bool(.vgHideBirthdays), .bool(.vgHideSimilarChannels), .bool(.vgOpenChatAtBottom), .link(.vgReadAll)]),
            VGBlock(vgT("Папки", "Folders"), [.bool(.compactFolderNames), .bool(.foldersAtBottom), .bool(.allChatsHidden), .bool(.rememberLastFolder), .many(.allChatsTitleLengthOverride)]),
            VGBlock(vgT("Шапка", "Header"), [.bool(.vgHideConnecting), .bool(.vgHideChatListSearch)]),
            VGBlock(vgT("Значки и статусы", "Badges and statuses"), [.bool(.vgHideFolderBadges), .bool(.vgHideMentionBadges), .bool(.vgHideListTyping), .bool(.vgOfflineDot), .bool(.vgHideOnlineDots), .bool(.vgHideAppBadge)]),
            VGBlock(vgT("Меню «три полоски» в шапке", "Header \"three lines\" menu"), [.bool(.vgNotesButton), .bool(.vgActivityButton), .bool(.vgBookmarksButton), .bool(.vgMusicMenu), .bool(.vgCallRecordingsButton), .bool(.vgAssistantButton), .bool(.vgDisableStoryCreation)]),
            VGBlock(vgT("Свайпы по чатам", "Chat swipes"), [.bool(.disableChatSwipeOptions), .bool(.disableDeleteChatSwipeOption)])
        ]
    case .tabBar:
        return [
            VGBlock(vgT("Вкладки", "Tabs"), [.bool(.hideTabBar), .bool(.showContactsTab), .bool(.vgMusicTab), .bool(.vgNotesTab), .bool(.vgRemindersTab), .bool(.vgSpotifyTab), .bool(.vgNewsTab), .link(.vgTabOrder), .bool(.showCallsTab), .bool(.wideTabBar), .bool(.tabBarSearchEnabled), .bool(.showTabNames), .many(.bottomTabStyle)])
        ]
    case .appearance:
        return [
            VGBlock(vgT("Меню VGRAM", "VGRAM menu"), [.bool(.vgShakeToOpenMenu), .bool(.vgHideModButton), .link(.vgHideModExceptions), .bool(.vgRowIcons), .bool(.vgSubpages)]),
            VGBlock(vgT("Тема", "Theme"), [.link(.vgThemePicker)], footer: vgT("Палитра меняет фон, сообщения, меню и вкладки.", "The palette changes backgrounds, messages, menus and tabs.")),
            VGBlock(vgT("Сезонные эффекты", "Seasonal effects"), [.bool(.vgBananaSnow), .many(.vgParticlesKind), .many(.vgParticlesColor), .bool(.vgParticlesTilt), .bool(.vgParticlesEverywhere), .bool(.vgParticlesChatList), .bool(.vgParticlesChats)]),
            VGBlock(vgT("Эффекты: сколько", "Effects: amount"), [.slider(.vgParticlesDensitySlider)]),
            VGBlock(vgT("Эффекты: размер", "Effects: size"), [.slider(.vgParticlesSizeSlider)]),
            VGBlock(vgT("Эффекты: скорость", "Effects: speed"), [.slider(.vgParticlesSpeedSlider)]),
            VGBlock(vgT("Живость", "Motion"), [.bool(.vgLiveBackground), .bool(.vgHaptics)]),
            VGBlock(vgT("Шрифт и текст", "Font and text"), [.many(.vgAppFont), .many(.vgChatFont), .many(.vgChatTextSize), .many(.vgMenuTextSize)]),
            VGBlock(vgT("Пузыри", "Bubbles"), [.bool(.vgBubbleGradient), .bool(.vgBubbleGlow), .bool(.vgBubbleOutline), .many(.vgBubbleAccentColor), .many(.vgBubbleRadius), .many(.vgBubbleTails)]),
            VGBlock(vgT("Прозрачность пузырей", "Bubble opacity"), [.slider(.vgBubbleOpacitySlider)]),
            VGBlock(vgT("Плотность стекла интерфейса", "Interface glass density"), [.slider(.vgGlassOpacitySlider)], footer: vgT("Насколько плотное стекло у нижней панели, шапки, кнопок и поля ввода: середина — как в Telegram, влево — почти прозрачное, вправо — плотное. Применяется к экранам по мере их обновления.", "How dense the glass of the tab bar, header, buttons and input field is: the middle is Telegram's look, left is almost clear, right is dense. Applies as screens refresh.")),
            VGBlock(vgT("Счётчики в списке чатов", "Chat list counters"), [.many(.vgDeletedCounter), .many(.vgEditedCounter)]),
            VGBlock(vgT("Свечение интерфейса", "Interface glow"), [.bool(.vgItemGlow), .many(.vgItemGlowColor)]),
            VGBlock(vgT("Аватарки", "Avatars"), [.bool(.vgSquareAvatars), .bool(.vgAvatarAccentPlaceholder), .bool(.vgAvatarGlow), .many(.vgAvatarGlowColor), .many(.vgStoryRingColor)]),
            VGBlock(vgT("Под Dynamic Island", "Under the Dynamic Island"), [.many(.vgIslandLabelColor)]),
            VGBlock(vgT("Анимации и скорость", "Animations and speed"), [.bool(.disableSnapDeletionEffect), .bool(.vgFpsMeter)]),
            VGBlock(vgT("Экран Настроек", "Settings screen"), [.bool(.vgHideAccountsBlock), .bool(.vgVgramAfterProfile), .bool(.vgHideWallet), .bool(.vgHidePaymentRows)]),
            VGBlock([.link(.contentSettings)])
        ]
    case .ai:
        return [
            VGBlock([.link(.assistant)]),
            VGBlock([.link(.plugins)])
        ]
    case .backup:
        return [
            VGBlock(vgT("Резервная копия и сброс", "Backup and reset"), [.link(.backup), .link(.vgResetSettings)])
        ]
    }
}

private func vgRowKey(_ entry: SGControllerEntry) -> VGRow? {
    switch entry {
    case let .toggle(_, _, setting, _, _, _):
        return .bool(setting)
    case let .oneFromManySelector(_, _, setting, _, _, _):
        return .many(setting)
    case let .percentageSlider(_, _, setting, _):
        return .slider(setting)
    case let .disclosure(_, _, link, _):
        return .link(link)
    case .peerColorDisclosurePreview:
        return .colors
    default:
        return nil
    }
}

private func vgRowTitle(_ entry: SGControllerEntry) -> String {
    switch entry {
    case let .toggle(_, _, _, _, text, _):
        return text
    case let .oneFromManySelector(_, _, _, text, value, _):
        return text + " " + value
    case let .disclosure(_, _, _, text):
        return text
    case let .action(_, _, _, text, _):
        return text
    default:
        return ""
    }
}

private func vgRelabel(_ entry: SGControllerEntry, id: Int, section: SGControllerSection) -> SGControllerEntry {
    switch entry {
    case let .header(_, _, text, badge):
        return .header(id: id, section: section, text: text, badge: badge)
    case let .toggle(_, _, setting, value, text, enabled):
        return .toggle(id: id, section: section, settingName: setting, value: value, text: text, enabled: enabled)
    case let .notice(_, _, text):
        return .notice(id: id, section: section, text: text)
    case let .percentageSlider(_, _, setting, value):
        return .percentageSlider(id: id, section: section, settingName: setting, value: value)
    case let .oneFromManySelector(_, _, setting, text, value, enabled):
        return .oneFromManySelector(id: id, section: section, settingName: setting, text: text, value: value, enabled: enabled)
    case let .disclosure(_, _, link, text):
        return .disclosure(id: id, section: section, link: link, text: text)
    case let .peerColorDisclosurePreview(_, _, name, color):
        return .peerColorDisclosurePreview(id: id, section: section, name: name, color: color)
    case let .action(_, _, actionType, text, kind):
        return .action(id: id, section: section, actionType: actionType, text: text, kind: kind)
    case let .searchInput(_, _, title, text, placeholder):
        return .searchInput(id: id, section: section, title: title, text: text, placeholder: placeholder)
    }
}

/// Rows shown on the hub itself, so they are not "left over" for Appearance.
private let vgHubOnlyRows: Set<VGRow> = [.link(.contactDeveloper), .link(.vipnTrial), .link(.vipnChannel),
    // Holiday snow comes only from BananaGram (Appearance > Holidays), so Swiftgram's New Year style is not offered.
    .many(.nyStyle), .bool(.nyStyleSnow), .bool(.nyStyleLightning)]


// MARK: VGram — short descriptions under settings that have none of their own (BananaGram layout)
private let vgRowDescriptions: [VGRow: VGText] = [
    .bool(.vgHiddenChatsEnabled): vgT("Зажми чат в списке → «Скрыть чат»: он пропадает из списка и папок, уведомления от него выключаются. Открыть скрытые: меню ≡ → Чаты → Скрытые чаты, через Face ID или код. Выключишь — скрытые чаты снова видны в списке.", "Press and hold a chat → «Hide chat»: it leaves the list and folders, its notifications go off. Open hidden ones: ≡ menu → Chats → Hidden chats, with Face ID or the passcode. Turn this off and hidden chats show in the list again."),
    .bool(.vgReactionGlow): vgT("Мягкое свечение цвета реакции вокруг её плашки под сообщением, у твоей реакции ярче. Видно в новых и заново открытых чатах.", "A soft glow of the reaction's colour round its pill under a message, brighter on yours. Shows in chats opened again."),
    .bool(.vgMemberJoinDates): vgT("В списке участников группы под именем видно, с какого дня человек в группе, вместо «был(а) в сети».", "In a group's member list, the day each person joined shows under their name instead of their last seen."),
    .bool(.vgMusicTab): vgT("Вкладка «Музыка» внизу, сразу после «Контактов»: твои плейлисты и песни из чатов. Включена сразу.", "The Music tab at the bottom, right after Contacts: your playlists and songs from chats. On from the start."),
    .many(.vgLyricsModel): vgT("Чем распознавать слова песен, для которых нет готового текста, и по чему подстраивать готовый текст под голос. Всё работает на телефоне, песня никуда не отправляется. Модель Whisper скачивается один раз: Tiny — самая быстрая, но ошибается чаще; Base — быстрая; Small — точная; Large v3 Turbo — очень точная; Large v3 — самая лучшая, слышит слова до мелочей, но весит ≈1,1 ГБ и распознаёт дольше. По умолчанию стоит самая сильная, которую тянет телефон. «iPhone» — встроенное распознавание Apple, без скачивания, но песни слышит хуже.", "What recognises the words of songs without ready lyrics, and what found lyrics are matched to the voice with. All on the phone; the song is not sent anywhere. A Whisper model is downloaded once: Tiny is the fastest but errs more; Base is fast; Small is accurate; Large v3 Turbo is very accurate; Large v3 is the best, hears every word, but weighs ≈1.1 GB and takes longer. The strongest one the phone can carry is chosen by default. \"iPhone\" is Apple's built-in recognition, no download, but it hears songs worse."),
    .bool(.vgWhisperSmall): vgT("Слова песен, которых нет ни в одной базе текстов, распознаёт нейросеть Whisper прямо на телефоне, песня никуда не отправляется. Включено: точная модель (≈190 МБ, скачивается один раз). Выключено: быстрая и лёгкая (≈60 МБ), но ошибается чаще.", "Words of songs that no lyrics library has are recognised by the Whisper neural network right on the phone; the song is not sent anywhere. On: the accurate model (≈190 MB, downloaded once). Off: the fast, light one (≈60 MB), with more mistakes."),
    .bool(.vgMusicBeatHaptics): vgT("Пока открыт плеер, телефон слегка вибрирует на сильных долях песни, а фон пульсирует в такт. Такт определяется на телефоне по самому файлу песни.", "While the player is open, the phone taps lightly on the song's strong beats and the background pulses with them. The beat is found on the phone from the song file itself."),
    .link(.vgResetSettings): vgT("Все переключатели VGRAM — как после установки. Заметки, плейлисты, закладки и журнал не трогаются.", "Every VGRAM switch back to how it came. Notes, playlists, bookmarks and the journal are not touched."),
    .bool(.vgNoJsMiniApps): vgT("Защита от дыр в движке браузера на старых iOS. Большинство мини-приложений и ботов-игр без JavaScript не работают.", "Protection from browser engine holes on an old iOS. Most mini apps and bot games don't work without JavaScript."),
    .bool(.vgFpsMeter): vgT("Маленький счётчик кадров в углу экрана: видно, где приложение тормозит.", "A small frame counter in the screen corner: you can see where the app lags."),
    .link(.ghostSchedule): vgT("Задай начало, окончание, дни недели и функции призрака по расписанию.", "Choose start and end time, weekdays and the scheduled ghost features."),
    .link(.ghostExceptions): vgT("Чаты, где режим призрака не работает: там прочтение, «печатает» и отправка как обычно.", "Chats ghost mode leaves alone: reading, typing and sending work as usual there."),
    .bool(.vgGhostHideListened): vgT("Голосовые и кружки играют у тебя, а у собеседника остаются непрослушанными.", "Voice and round messages play for you and stay unlistened for the sender."),
    .bool(.vgKeepDeletedChats): vgT("Когда ты сам удаляешь или очищаешь чат целиком, выходишь из группы или канала, доступная на устройстве переписка сначала попадает в журнал «Удалённые».", "When you delete or clear a whole chat yourself, or leave a group or channel, its locally available messages go into the Deleted journal first."),
    .bool(.vgKeepDeletedPrivate): vgT("Удалённое собеседником в личных и секретных чатах остаётся у тебя.", "What the other person deletes in private and secret chats stays with you."),
    .bool(.vgKeepDeletedGroups): vgT("Удалённое в группах остаётся у тебя. Выключи, если группы большие и журнал быстро растёт.", "What is deleted in groups stays with you. Turn it off if your groups are big and the journal grows fast."),
    .bool(.vgKeepDeletedChannels): vgT("Удалённые посты каналов остаются у тебя.", "Deleted channel posts stay with you."),
    .bool(.vgKeepDeletedBots): vgT("Сообщения, которые бот удалил или заменил, остаются у тебя.", "Messages a bot deleted or replaced stay with you."),
    .bool(.vgConfirmReactionsNotJoined): vgT("Перед реакцией в канале, на который ты не подписан, спрашивает: владелец канала её увидит.", "Asks before you react in a channel you haven't joined: its owner will see it."),
    .bool(.vgCleanDeleteMenu): vgT("Пункт в меню твоего сообщения: удаляет его у всех и не оставляет копии в журнале и в чате.", "An item in your message's menu: deletes it for everyone and keeps no copy in the journal or the chat."),
    .many(.vgDefaultTextStyle): vgT("Сообщение без своего форматирования уходит жирным, курсивом, моноширинным, подчёркнутым или зачёркнутым.", "A message with no formatting of its own goes out bold, italic, monospace, underlined or struck through."),
    .link(.vgConnectionCheck): vgT("Показывает, есть ли связь с Telegram, через какой дата-центр и прокси, и за сколько миллисекунд отвечает сервер.", "Shows whether Telegram is reachable, through which data centre and proxy, and how many milliseconds the server takes to answer."),
    .bool(.vgHideContactBar): vgT("Плашка сверху в чатах с новыми людьми и ботами больше не показывается. Заблокировать и пожаловаться можно из профиля.", "The bar at the top of chats with new people and bots is gone. Block and report from the profile."),
    .bool(.vgUnsendByDefault): vgT("Когда ты удаляешь свои сообщения в личке, переключатель «Удалить и у собеседника» уже включён.", "When you delete your messages in a private chat, the \"Also delete for\" switch is already on."),
    .bool(.vgRoundCountdown): vgT("Когда кружок записывается без удержания (замок), запись начинается после отсчёта 3, 2, 1 — можно успеть приготовиться.", "When a round video records hands-free (lock), recording starts after a 3, 2, 1 countdown, so you have time to get ready."),
    .bool(.vgNoSwipeReply): vgT("Сообщения больше не уезжают вбок при свайпе. Ответить можно через меню сообщения.", "Messages no longer slide sideways when swiped. Reply from the message menu."),
    .bool(.vgFolderAfterJoin): vgT("Сразу после вступления в канал или группу VGRAM предложит папку для этого чата.", "Right after joining a channel or group, VGRAM offers a folder for that chat."),
    .bool(.vgCallbackData): vgT("Для любопытных и разработчиков: удержание кнопки под сообщением бота копирует то, что она отправляет боту.", "For the curious and developers: holding a button under a bot message copies what it sends to the bot."),
    .bool(.vgVideoMaxQuality): vgT("Видео в просмотрщике сразу открываются в самом высоком качестве, а не «авто». Тратит больше трафика.", "Videos in the viewer open in the highest quality instead of auto. Uses more data."),
    .bool(.vgHideCommentButton): vgT("Под постами каналов не будет полоски «Комментарии».", "No Comments bar under channel posts."),
    .bool(.vgForwardSenderLink): vgT("Перед пересланными сообщениями человека уходит строка «↪ От: имя» со ссылкой на него — полезно, если он скрыл имя при пересылке.", "Before forwarded messages by a person, a line \"↪ From: name\" goes out with a link to them — useful when they hide their name in forwards."),
    .bool(.vgHideChannelReactions): vgT("Под постами каналов не показываются реакции. В чатах и группах всё как обычно.", "Reactions under channel posts are hidden. Chats and groups stay as usual."),
    .link(.vgMenuEditor): vgT("Включай и выключай пункты в меню по удержанию сообщения, чата и вкладки «Чаты» и поднимай нужные выше.", "Turn items of the long-press menus (message, chat, Chats tab) on or off and lift the ones you need higher."),
    .bool(.vgHideAccountsBlock): vgT("На экране Настроек не видно других аккаунтов и строки «Добавить аккаунт». Переключаться можно долгим нажатием на «Настройки» внизу.", "The Settings screen doesn't show your other accounts or «Add account». Switch accounts by holding «Settings» at the bottom."),
    .bool(.vgVgramAfterProfile): vgT("Строка VGRAM в Настройках стоит не первой, а сразу под «Мой профиль».", "The VGRAM row in Settings sits right under «My Profile» instead of at the top."),
    .bool(.vgBtRecordBuiltInMic): vgT("Когда подключены Bluetooth-наушники или колонка и играет музыка, голосовые и кружки записываются с микрофона телефона, а звук остаётся в наушниках. Иначе iOS переключает устройство в режим звонка, и на многих наушниках запись не начинается. Выключи, если хочешь записывать в микрофон наушников.", "With Bluetooth headphones or a speaker playing music, voice and round messages record from the phone's mic and the sound stays in the headphones. Otherwise iOS switches the device to call mode and on many headphones recording never starts. Turn off to record with the headphones' mic."),
    .bool(.vgGiftsDance): vgT("Пока играет музыка, подарки вокруг аватарки в профиле прыгают, покачиваются и кружатся в такт её громкости.", "While music plays, the gifts around the profile picture hop, sway and spin with its loudness."),
    .bool(.vgLyrics): vgT("В музыкальном плеере нажми на обложку или на кнопку с кавычками: откроются слова песни, которые подсвечиваются в такт, как в Apple Music. Нажатие на строку перематывает песню туда. Слова берутся из открытой библиотеки LRCLIB, туда уходит только название, исполнитель и длина песни. Если текста там нет, песня остаётся без слов: ничего не придумывается.", "In the music player tap the cover or the quote button: the song's words open and light up in time, like Apple Music. Tap a line to jump there. Words come from the open LRCLIB library; only the title, artist and length are sent there. If they aren't there, the song stays without words: nothing is made up."),
    .bool(.vgSubpages): vgT("Большой раздел меню открывается коротким списком групп, как в Leadgram: нажал на группу — видишь только её настройки. Выключено — всё на одном длинном экране.", "A big menu section opens as a short list of groups, like Leadgram: tap a group to see only its settings. Off: everything on one long screen."),
    .bool(.vgRowIcons): vgT("У каждого пункта меню VGRAM слева цветной значок по смыслу, как в Leadgram.", "Every row of the VGRAM menu gets a coloured icon by its meaning, like in Leadgram."),
    .bool(.vgStayOnLast): vgT("Чат открывается в самом низу, на последнем сообщении, а не на первом непрочитанном.", "A chat opens at the very bottom, at the last message, not at the first unread one."),
    .bool(.vgNotesButton): vgT("Кнопка в шапке списка чатов открывает заметки: свои разделы, сроки и напоминания. Ещё заметки есть в Настройках Telegram под «Избранным».", "A button in the chat list header opens your notes: your own sections, due dates and reminders. Notes are also in Telegram Settings under Saved Messages."),
    .bool(.vgRepeatRound): vgT("Кружок крутится по кругу, пока не остановишь. Выключено — доигрывает до конца и останавливается.", "A round video plays again and again until you stop it. Off: it plays to the end and stops."),
    .bool(.vgLongRounds): vgT("Кружок не обрывается на минуте: каждая полная минута сразу уходит отдельным кружком, а запись продолжается. Остановишь, когда сам захочешь.", "A round video doesn't stop at one minute: each full minute goes out as its own round and recording goes on until you stop it."),
    .bool(.vgCamera60): vgT("Камера Telegram для фото и видео снимает в 60 кадров в секунду, если камера айфона это умеет. Кружки — отдельным пунктом выше.", "Telegram's photo and video camera films at 60 frames per second when the iPhone's camera can. Round videos have their own switch above."),
    .bool(.vgOfflineDot): vgT("В списке чатов у людей не в сети серая точка на аватарке, там где у тех, кто в сети, зелёная.", "In the chat list, people who are offline get a grey dot on the avatar where online people have a green one."),
    .bool(.vgTripleTapDelete): vgT("Три быстрых касания по сообщению удаляют его: своё у всех, чужое у вас. Три секунды можно отменить.", "Three quick taps on a message delete it: yours for everyone, others' for you. You can undo for three seconds."),
    .many(.vgBubbleAccentColor): vgT("Цвет для градиента и свечения пузырей: под акцент темы или свой из палитры. Применяется к сообщениям, когда чат перерисуется.", "Colour for the bubble gradient and glow: the theme accent or your own from the palette. Applies to messages as the chat redraws."),
    .many(.vgIslandLabelColor): vgT("Цвет надписи под Dynamic Island.", "Colour of the label under the Dynamic Island."),
    .bool(.showDeletedBadge): vgT("Рядом со временем у сохранённого удалённого сообщения стоит пометка.", "Saved deleted messages get a mark next to their time."),
    .many(.vgEditedMarkStyle): vgT("Как помечать изменённые сообщения: текстом, значком карандаша или обоими.", "How edited messages are marked: text, a pencil icon or both."),
    .bool(.stealthViewOnce): vgT("Одноразовые фото и видео можно открыть, не запуская их таймер.", "Open view-once photos and videos without starting their timer."),
    .bool(.vgConfirmUnpin): vgT("Перед откреплением сообщения спрашивает подтверждение.", "Asks before unpinning a message."),
    .bool(.vgExactCounters): vgT("Просмотры и подписчики точным числом, а не «1,2K».", "Views and subscribers as exact numbers instead of \"1.2K\"."),
    .bool(.vgRevealSpoilers): vgT("Текст и медиа под спойлером видны сразу, без нажатия.", "Spoiler text and media show at once, without a tap."),
    .bool(.vgExactLastSeen): vgT("Показывает точное время «был(а) в сети», если человек его не скрыл.", "Shows the exact last-seen time when the person hasn't hidden it."),
    .bool(.vgForwardDate): vgT("У пересланного сообщения видна дата оригинала.", "Forwarded messages show the original's date."),
    .bool(.vgConfirmJoin): vgT("Перед вступлением в группу или канал из предпросмотра спрашивает подтверждение.", "Asks before joining a group or channel from its preview."),
    .bool(.vgMessageIdMenu): vgT("В меню сообщения появляется пункт с его ID для копирования.", "Adds the message ID to the message menu for copying."),
    .bool(.vgNoLinkPreviews): vgT("Ссылки уходят без превью.", "Links are sent without previews."),
    .bool(.vgHideVerification): vgT("Убирает галочки верификации в чатах и списке.", "Hides verification checkmarks in chats and the list."),
    .bool(.vgPlainReplies): vgT("Цитаты в ответах без цвета и узоров имени.", "Replies show without the name's colour and pattern."),
    .bool(.vgGhostHideTyping): vgT("Собеседник не видит, что ты печатаешь.", "The other person doesn't see that you are typing."),
    .bool(.vgGhostHideRecording): vgT("Собеседник не видит, что ты записываешь голосовое или кружок.", "The other person doesn't see you recording a voice or round message."),
    .bool(.vgGhostHideUploading): vgT("Собеседник не видит, что ты отправляешь файл, фото или видео.", "The other person doesn't see you sending a file, photo or video."),
    .bool(.vgCommaAfterMention): vgT("После выбора упоминания в начале сообщения ставится запятая.", "A mention picked at the start of a message gets a comma after it."),
    .bool(.vgDisableStoryCreation): vgT("Убирает кнопки и жесты создания историй.", "Removes the buttons and gestures that create stories."),
    .bool(.vgForwardCounter): vgT("Рядом с просмотрами у постов в каналах показывается, сколько раз их переслали.", "Channel posts show how many times they were forwarded, next to the views."),
    .bool(.vgHideChatListSearch): vgT("Убирает строку поиска над списком чатов.", "Removes the search bar above the chat list."),
    .bool(.vgHideReplyEmoji): vgT("Убирает узор из премиум-эмодзи на фоне цитат.", "Removes the premium emoji pattern behind replies."),
    .many(.vgGiftShell): vgT("Во что одеты подарки вокруг аватарки. Стеклянный шар: как раньше. Цветное сияние: из подарка расходится облако его цвета. Разлив цвета: цвет растекается по всей шапке профиля до краёв, соседние цвета сливаются. Ореол: тонкое светящееся кольцо. Неон: яркая неоновая трубка. Туманность: несколько мягких облаков цвета. Лучи: солнечные лучи цвета подарка. Пьедестал: подарок стоит на светящемся диске. Кристалл: гранёный шестиугольник. Карточка: плитка с градиентом, как коллекционная. Без оболочки: только подарок и мягкая цветная тень. Видно, когда снова откроешь профиль.", "What the gifts round the avatar sit in. Glass sphere as before; colour aura; colour flood across the whole header, neighbours blending; halo ring; neon tube; nebula clouds; rays; glowing pedestal; faceted crystal; gradient card; or bare with a soft coloured shadow. Shows when you open the profile again."),
    .many(.vgGiftStyle): vgT("Как закреплённые подарки в шариках двигаются вокруг аватарки. Мыльные пузыри: плавают на своих местах, их можно схватить и кинуть. Карусель: кружатся хороводом, ближние крупнее. Ёлочные игрушки: висят на ниточках и качаются. Созвездие: мерцают на месте, соединены пунктирными линиями. Всплытие: поднимаются снизу вверх, как пузырьки в лимонаде. Сердцебиение: отходят от аватарки и возвращаются в такт пульсу.", "How the pinned gifts in spheres move around the avatar. Soap bubbles float in place and can be grabbed and thrown. Carousel spins them round, nearer ones bigger. Ornaments hang on threads and swing. Constellation twinkles in place, linked by dotted lines. Rising floats them up like bubbles in soda. Heartbeat pushes them out and back in time with a pulse."),
    .many(.vgProfileEffect): vgT("Анимация вокруг аватарки в профилях: звёзды, искры, мыльные пузыри, сердечки, светящаяся орбита или пульсирующее свечение в цвете темы. Работает вместе с подарками в шарах.", "An animation around the avatar on profiles: stars, sparks, soap bubbles, hearts, a glowing orbit or a pulsing glow in the theme colour. Works together with the gifts in spheres."),
    .many(.vgGradientTheme): vgT("Классическая тема в одном цвете: сверху цвет акцента, вниз он плавно уходит в белый днём и в чёрный в тёмном режиме. «VGRAM» возвращает обычные темы мода.", "A classic theme in one colour: the accent colour at the top fades into white by day and into black in dark mode. «VGRAM» brings back the mod's usual themes."),
    .many(.vgStoryRingColor): vgT("Цвет колечек вокруг аватарок, когда у человека новая история: как в Telegram, под акцент темы, готовые градиенты или свой цвет. Новый цвет видно, когда экран перерисуется.", "Colour of the rings round avatars with new stories: Telegram's own, the theme accent, ready gradients or your own colour. It shows once the screen redraws."),
    .many(.vgAvatarGlowColor): vgT("Цвет свечения: из самой фотографии, из цвета профиля, под акцент выбранной темы или свой из палитры.", "Glow colour: from the photo itself, from the profile colour, from the current theme's accent, or your own from the palette."),
    .bool(.vgAvatarGlow): vgT("Мягкое свечение вокруг аватарок в цвет фото.", "A soft glow around avatars in the photo's colour."),
    .bool(.vgHideGiftButton): vgT("Убирает кнопку подарка из поля ввода.", "Removes the gift button from the input field."),
    .bool(.vgHideViaBot): vgT("Скрывает подпись «через @бота» у сообщений из инлайн-ботов.", "Hides \"via @bot\" on messages from inline bots."),
    .bool(.vgHideBirthdays): vgT("Убирает подсказки о днях рождения контактов.", "Removes contact birthday suggestions."),
    .bool(.vgHideSimilarChannels): vgT("Убирает блок похожих каналов.", "Removes the similar channels block."),
    .bool(.vgOpenChatAtBottom): vgT("Чат открывается на последнем сообщении, а не на первом непрочитанном.", "A chat opens at its last message, not the first unread one."),
    .bool(.vgHideProxySponsor): vgT("Убирает канал спонсора прокси из списка чатов.", "Removes the proxy sponsor's channel from the chat list."),
    .bool(.vgHideFolderBadges): vgT("Убирает счётчики непрочитанных на вкладках папок.", "Removes unread counters on folder tabs."),
    .bool(.vgHideServiceMessages): vgT("Не показывает в группах сообщения о входе и выходе участников.", "Hides join and leave messages in groups."),
    .bool(.vgHideConnecting): vgT("Не показывает «Соединение…» вместо заголовка.", "Doesn't show \"Connecting…\" in place of the title."),
    .bool(.vgHideTelegramAI): vgT("Убирает кнопку ИИ Telegram из поля ввода.", "Removes Telegram's AI button from the input field."),
    .bool(.vgHideShareButton): vgT("Убирает кнопку «Поделиться» рядом с постами каналов.", "Removes the share button next to channel posts."),
    .bool(.vgHidePinBar): vgT("Убирает плашку закреплённого сообщения вверху чата.", "Removes the pinned message bar at the top of a chat."),
    .bool(.vgHidePaidReactions): vgT("Убирает платные реакции со звёздами.", "Removes paid star reactions."),
    .bool(.vgAnonymousPaidReactions): vgT("Новые платные реакции на посты каналов по умолчанию анонимны. Выбор можно изменить перед отправкой; уже отправленные реакции сохраняют свой прежний выбор.", "New paid reactions on channel posts are anonymous by default. You can change the choice before sending; existing reactions keep their previous choice."),
    .bool(.vgIgnoreChatWallpapers): vgT("Чаты не меняют твои обои и тему на свои.", "Chats don't replace your wallpaper and theme with theirs."),
    .bool(.vgHideWallet): vgT("Убирает TON-кошелёк из настроек и профиля.", "Removes the TON wallet from settings and the profile."),
    .bool(.vgHideListTyping): vgT("В списке чатов не показывается, кто печатает.", "The chat list doesn't show who is typing."),
    .bool(.vgHideUsernamesAndIds): vgT("Юзернеймы (@…), ID, дата-центр и страна номера не видны — ни у тебя в Настройках и твоём профиле, ни в чужих профилях.", "Usernames (@…), IDs, data centre and the number's country are hidden — in your Settings and profile and in other people's profiles."),
    .bool(.vgHideAllPhones): vgT("Номера телефонов не видны в чужих профилях.", "Phone numbers are hidden in other people's profiles."),
    .bool(.vgHideBusinessBotPanel): vgT("Убирает панель бизнес-бота вверху чата.", "Removes the business bot panel at the top of a chat."),
    .bool(.vgStaticAvatars): vgT("Видеоаватарки не проигрываются, показывается кадр.", "Video avatars don't play; a still frame shows."),
    .bool(.vgHideStickerTime): vgT("У стикеров без реакций не видно времени и галочек.", "Stickers without reactions show no time or checkmarks."),
    .bool(.vgRoundTapFocus): vgT("Нажми на превью кружка, чтобы сфокусироваться.", "Tap the round video preview to focus."),
    .bool(.vgSaveStickerMenu): vgT("В меню стикера появляется «Сохранить в Фото».", "Adds \"Save to Photos\" to the sticker menu."),
    .bool(.vgPauseMedia): vgT("Музыка и видео встают на паузу, когда сворачиваешь приложение.", "Music and video pause when you leave the app."),
    .bool(.vgMediaInfoMenu): vgT("В меню медиа появляются сведения: тип, размер, разрешение, длительность.", "Adds media details to the menu: type, size, resolution, length."),
    .bool(.vgStopAfterVoice): vgT("После голосового или кружка не включается следующее.", "The next voice or round message doesn't start on its own."),
    .bool(.vgRememberRoundCamera): vgT("Кружок открывается на той камере, которой ты снимал в прошлый раз.", "Round videos open on the camera you used last time."),
    .bool(.vgWarnImpersonators): vgT("Предупреждает, если тебе пишет незнакомый аккаунт, похожий на поддержку Telegram.", "Warns when an unknown account that looks like Telegram support writes to you."),
    .bool(.hideTabBar): vgT("Нижняя панель вкладок скрыта.", "The bottom tab bar is hidden."),
    .bool(.showContactsTab): vgT("Вкладка «Контакты» на нижней панели.", "The Contacts tab on the bottom bar."),
    .bool(.showTabNames): vgT("Подписи под значками вкладок.", "Labels under the tab icons."),
    .bool(.tabBarSearchEnabled): vgT("Кнопка поиска на нижней панели.", "A search button on the bottom bar."),
    .bool(.foldersAtBottom): vgT("Вкладки папок внизу экрана, над панелью вкладок.", "Folder tabs at the bottom of the screen."),
    .bool(.compactFolderNames): vgT("Меньше отступов между названиями папок.", "Less space between folder names."),
    .many(.allChatsTitleLengthOverride): vgT("Как называется папка «Все чаты»: коротко или полностью.", "How the All Chats folder is named: short or full."),
    .bool(.compactChatList): vgT("Строки списка чатов ниже, помещается больше чатов.", "Shorter chat rows, so more chats fit."),
    .bool(.compactMessagePreview): vgT("Превью последнего сообщения в одну строку.", "The last message preview takes one line."),
    .bool(.disableChatSwipeOptions): vgT("Показывает быстрые действия при свайпе по чату.", "Shows quick actions when you swipe a chat."),
    .bool(.disableDeleteChatSwipeOption): vgT("Убирает удаление чата из свайпа.", "Removes delete from the chat swipe."),
    .bool(.vgNoProfileMusic): vgT("Музыка в чужом профиле не играет сама.", "Music in someone's profile doesn't play on its own."),
    .bool(.showProfileId): vgT("ID пользователя, группы или канала в профиле.", "The user, group or channel ID in the profile."),
    .bool(.showDC): vgT("Дата-центр аккаунта в профиле.", "The account's data centre in the profile."),
    .bool(.hideStories): vgT("Убирает ленту историй над списком чатов.", "Removes the stories row above the chat list."),
    .bool(.disableSwipeToRecordStory): vgT("Свайп вниз в списке чатов не открывает камеру историй.", "Swiping down in the chat list doesn't open the story camera."),
    .bool(.warnOnStoriesOpen): vgT("Перед открытием истории спрашивает, чтобы не засветиться в просмотрах.", "Asks before opening a story, so you don't show up in its viewers."),
    .bool(.quickTranslateButton): vgT("Кнопка перевода прямо у сообщения.", "A translate button right on the message."),
    .bool(.vgNoCallRating): vgT("После звонка не просит оценить качество.", "No call quality rating after a call."),
    .bool(.stickerTimestamp): vgT("Время рядом со стикерами.", "The time next to stickers."),
    .bool(.vgRoundVideo60FPS): vgT("Кружки снимаются с 60 кадрами в секунду, с тем же углом обзора, что и в 30.", "Round videos record at 60 frames per second, as wide as at 30."),
    .bool(.vgPinBeyondLimit): vgT("Закрепляй сколько угодно чатов. Сверх лимита Telegram чат закрепляется только на этом телефоне, под остальными закреплёнными во «Всех чатах».", "Pin as many chats as you like. Past Telegram's limit a chat is pinned on this phone only, under the other pinned chats in All Chats."),
    .bool(.vgKeepOwnDeleted): vgT("Сообщение, которое ты удалил сам, у собеседника пропадает, а у тебя остаётся в чате с пометкой «ты удалил» и попадает в корзину. Удали его ещё раз, чтобы убрать насовсем.", "A message you delete disappears for the other person but stays in your chat marked \"you deleted\" and goes to the bin. Delete it again to remove it for good."),
    .bool(.vgHideModButton): vgT("Скрывает дополнительные элементы интерфейса VGRAM, кроме выбранных в «Исключениях при скрытии мода». Основные настройки функций не меняются. Меню остаётся доступным через 10 нажатий на вкладку «Настройки».", "Hides additional VGRAM UI elements except those selected in Mod visibility exceptions. Feature settings remain unchanged. The menu is still available by tapping the Settings tab 10 times."),
    .link(.vgHideModExceptions): vgT("Выбери, что останется видно: вкладка «Музыка», удалённые сообщения и индикаторы правок. Исключения не включают сами функции.", "Choose what stays visible: Music tab, deleted messages and edit indicators. Exceptions do not turn the features on."),
    .bool(.vgShakeToOpenMenu): vgT("Встряхни телефон в любом месте VGRAM, и откроется меню VGRAM.", "Shake the phone anywhere in VGRAM to open the VGRAM menu."),
    .bool(.vgKeepHiddenStories): vgT("Если человек заблокировал тебя или скрыл от тебя истории, те его истории, которые ты уже смотрел (были на телефоне), остаются в чате с ним и в журнале удалённых. Работает для всех историй, пропавших раньше 24 часов.", "If someone blocks you or hides their stories from you, their stories you had already watched stay in your chat with them and in the deleted log. Works for any story gone before its 24 hours."),
    .bool(.vgKeepDeletedStories): vgT("Если человек удалил историю, которую ты уже успел загрузить, она остаётся в чате с ним и в журнале удалённых.", "If someone deletes a story you had already loaded, it stays in your chat with them and in the deleted log."),
    .bool(.vgKeepAvatars): vgT("Если человек убрал, скрыл или сменил фото профиля (или заблокировал тебя), фото, которое ты уже видел, сохраняется в «Журнал аватарок». Ничего не скачивается заново: только то, что уже было на телефоне.", "When someone removes, hides or changes their photo (or blocks you), the photo you had already seen is kept in the Photo log. Nothing is downloaded again: only what was already on the phone."),
    .link(.avatarLog): vgT("Аватарки, которые люди убрали, скрыли или сменили.", "Photos people removed, hid or changed."),
    .bool(.vgKeepExpiredStories): vgT("Истории других людей, которые ты успел загрузить, не пропадают через сутки: остаются в чате с человеком и в корзине «Удалённые и изменённые» как «Истекло: История».", "Other people's stories you have loaded stay after 24 hours: in your chat with them and in the Deleted and edited bin as \"Expired: Story\"."),
    .bool(.vgKeepExpiredMedia): vgT("Фото и видео с таймером или на один просмотр не пропадают, когда истекают, и попадают в корзину «Удалённые и изменённые».", "Timed and view-once photos and videos stay when they expire and go to the Deleted and edited bin."),
    .bool(.vgRespectMutedActivity): vgT("Не присылать уведомления об удалении и правках в заглушённых чатах и каналах. Записи останутся в журнале.", "Silence deletion and edit alerts for muted chats and channels. Entries stay in the journal."),
    .bool(.vgNotifyDeletedEdited): vgT("Уведомление, когда кто-то удалил или изменил сообщение: кто, в каком чате, что было и что стало. Если удалили сразу много (очистили чат), придёт одно уведомление.", "A notification when someone deletes or edits a message: who, in which chat, what it was and what it is now. Many deletions at once (a cleared chat) come as one notification."),
    .bool(.vgGiftOrbits): vgT("Закреплённые подарки в профиле сидят внутри стеклянных шариков и плавно летают вокруг аватарки по орбитам, как планеты. Анимация идёт силами системы и почти не греет телефон.", "Pinned gifts on profiles sit inside glass spheres and orbit the avatar like planets. The system runs the animation, so it barely warms the phone."),
    .bool(.vgRecordCalls): vgT("Звонки записываются целиком, обе стороны, в файл только на этом телефоне. Во время записи на экране звонка горит «● REC». Ничего никуда не отправляется. Помни, что собеседнику может быть неприятно, если его записывают без спроса.", "Calls are recorded in full, both sides, to a file on this phone only. While recording, the call screen shows \"● REC\". Nothing is sent anywhere. Keep in mind the other person may not like being recorded without asking."),
    .bool(.vgParticlesEverywhere): vgT("Снег и другие эффекты идут на всех экранах VGRAM: в настройках, профилях, меню и везде, а не только в чатах и списке чатов.", "Snow and the other effects fall on every VGRAM screen: settings, profiles, menus and everywhere else, not only in chats and the chat list."),
    .bool(.vgNewProfile): vgT("Профиль в новом виде Telegram 13.5, с пунктами мода: в «⋯» «Открыть в окне», «Локальное имя», для групп и каналов «Закреплённые», «Недавние действия», «Администраторы»; в карточке ID, DC, даты создания и регистрации, взаимный контакт (нажатие копирует). Выключено: классический профиль со всеми прежними функциями мода. Меняется сразу.", "The profile in Telegram 13.5's new look, with the mod's items: Open in window and Local name in «⋯», Pinned, Recent actions and Administrators for groups and channels; ID, DC, creation and registration dates and mutual contact in the card (a tap copies). Off: the classic profile with every earlier mod feature. Applies at once."),
    .bool(.vgShowProfileActions): vgT("Блок в Настройках под профилем: эмодзи-статус, цвет профиля, фото, имя пользователя и ID. Выключен, включи, чтобы вернуть.", "The block in Settings under your profile: emoji status, profile colour, photo, username and ID. Off, turn on to bring it back."),
    .bool(.vgSoundInSilentMode): vgT("Видео, кружки, голосовые и всё остальное в VGRAM играет со звуком, даже когда на айфоне включён беззвучный режим.", "Videos, round videos, voice messages and everything else in VGRAM play with sound even when the iPhone is set to silent."),
    .bool(.vgRecordVideoCalls): vgT("В видеозвонке запись идёт в видеофайл со звуком: собеседник на весь кадр, ты в маленьком окне в углу. Пока VGRAM свёрнут или экран заблокирован, iOS не даёт видео, и в эти минуты в записи чёрный кадр, а звук пишется дальше.", "In a video call the recording is a video file with sound: the other person fills the frame, you are in a small window in the corner. While VGRAM is in the background or the screen is locked, iOS gives no video, so those minutes are a black frame while the sound keeps recording."),
    .bool(.vgRecordCallsOwnVoice): vgT("Выключи, чтобы в записи был только собеседник.", "Turn off to record only the other person."),
    .bool(.vgRoundInstantSwitch): vgT("Обе камеры работают сразу, смена без паузы. Если телефон не тянет две камеры в 60 FPS, кружок пишется в 30 FPS.", "Both cameras run at once, switching with no pause. If the phone can't run two cameras at 60 FPS, the round records at 30 FPS."),
    .bool(.startTelescopeWithRearCam): vgT("Кружок открывается на задней камере.", "Round videos open on the rear camera."),
    .bool(.contextShowSaveToCloud): vgT("Пункт «Сохранить в Избранное» в меню сообщения.", "\"Save to Saved Messages\" in the message menu."),
    .bool(.contextShowSelectFromUser): vgT("Пункт «Выбрать от автора» в меню сообщения.", "\"Select from author\" in the message menu."),
    .many(.vgAppFont): vgT("Шрифт всего приложения.", "The font of the whole app."),
    .bool(.videoControlsInFooter): vgT("Кнопки управления видео внизу экрана.", "Video controls at the bottom of the screen."),
    .bool(.hideChannelBottomButton): vgT("Нижняя кнопка в каналах, например «Выключить звук».", "The bottom button in channels, such as Mute."),
    .bool(.wideChannelPosts): vgT("Посты в каналах на всю ширину экрана.", "Channel posts take the full screen width."),
    .bool(.secondsInMessages): vgT("Время сообщений с секундами.", "Message times with seconds."),
    .bool(.messageDoubleTapActionOutgoingEdit): vgT("Двойное касание своего сообщения открывает редактирование.", "Double-tapping your own message opens editing."),
    .bool(.hideRecordingButton): vgT("Кнопка записи голосовых и кружков в поле ввода.", "The voice and round record button in the input field."),
    .bool(.disableSnapDeletionEffect): vgT("Удалённые сообщения исчезают без эффекта рассыпания.", "Deleted messages vanish without the dust effect."),
    .bool(.disableGalleryCamera): vgT("Камера в галерее при выборе фото.", "The camera tile in the photo picker."),
    .bool(.disableGalleryCameraPreview): vgT("Живое превью камеры в галерее.", "The live camera preview in the photo picker."),
    .bool(.disableScrollToNextChannel): vgT("Свайп вверх в конце канала открывает следующий непрочитанный.", "Swiping up at the end of a channel opens the next unread one."),
    .bool(.disableScrollToNextTopic): vgT("Свайп вверх в конце темы открывает следующую.", "Swiping up at the end of a topic opens the next one."),
    .bool(.hideReactions): vgT("Убирает реакции под сообщениями.", "Removes reactions under messages."),
    .bool(.sendWithReturnKey): vgT("Кнопка «Ввод» на клавиатуре отправляет сообщение.", "The keyboard's return key sends the message."),
    .bool(.forceEmojiTab): vgT("Панель стикеров открывается на вкладке эмодзи.", "The sticker panel opens on the emoji tab."),
    .bool(.hideAccountInNotifications): vgT("В уведомлениях не видно, на какой аккаунт пришло сообщение.", "Notifications don't show which account the message is for."),
]

private func vgArrangeEntries(_ entries: [SGControllerEntry], page: VadoGramSettingsPage, query: String?, lang: String, subBlock: Int? = nil) -> [SGControllerEntry] {
    var rows: [VGRow: [SGControllerEntry]] = [:]
    var notes: [VGRow: [String]] = [:]
    var order: [VGRow] = []
    var searchEntry: SGControllerEntry?
    var lastRow: VGRow?
    for entry in entries {
        if case .searchInput = entry {
            searchEntry = entry
            lastRow = nil
            continue
        }
        if let key = vgRowKey(entry) {
            if rows[key] == nil {
                order.append(key)
            }
            rows[key, default: []].append(entry)
            lastRow = key
        } else if case let .notice(_, _, text) = entry {
            if let lastRow {
                notes[lastRow, default: []].append(text)
            }
        } else {
            lastRow = nil
        }
    }

    for (key, description) in vgRowDescriptions where rows[key] != nil && (notes[key] ?? []).isEmpty {
        notes[key] = [description.string(lang)]
    }

    // MARK: VGRAM — every row of a group takes the group's colour (item 165), on every page at once, so the search
    // shows the same colours. The colour is the group name's own (or its first row's when the group has no name).
    func vgEntryTitle(_ key: VGRow) -> String {
        guard let entry = rows[key]?.first else {
            return ""
        }
        switch entry {
        case let .toggle(_, _, _, _, text, _):
            return sgSplitRowTitle(text)
        case let .oneFromManySelector(_, _, _, text, _, _):
            return sgSplitRowTitle(text)
        case let .disclosure(_, _, _, text):
            return sgSplitRowTitle(text)
        case let .action(_, _, _, text, _):
            return sgSplitRowTitle(text)
        default:
            return ""
        }
    }
    var groupColors: [String: UInt32] = [:]
    vgRowIconColorOverrides = [:]
    for anyPage in VadoGramSettingsPage.allCases {
        for block in vgLayout(anyPage) {
            let titles = block.rows.map { vgEntryTitle($0) }.filter { !$0.isEmpty }
            guard titles.count > 1 || block.header != nil else {
                continue
            }
            let headerTitle = block.header?.string(lang) ?? ""
            let color = vgRowIconColor(for: headerTitle.isEmpty ? (titles.first ?? "") : headerTitle)
            if !headerTitle.isEmpty {
                groupColors[headerTitle.lowercased()] = color
            }
            for title in titles {
                groupColors[title.lowercased()] = color
            }
        }
    }
    vgRowIconColorOverrides = groupColors

    var result: [SGControllerEntry] = []
    var nextId = 0
    var blockIndex = 0
    // MARK: VGRAM — every block of the layout is one card group. A setting's description goes inside its own row,
    // under its bold title (toggles, links, choices); a row that can't hold one (a slider) leaves it under the block.
    func vgWithDescription(_ entry: SGControllerEntry, _ description: String) -> SGControllerEntry? {
        switch entry {
        case let .toggle(id, section, setting, value, text, enabled):
            return .toggle(id: id, section: section, settingName: setting, value: value, text: text + sgRowDescriptionSeparator + description, enabled: enabled)
        case let .disclosure(id, section, link, text):
            return .disclosure(id: id, section: section, link: link, text: text + sgRowDescriptionSeparator + description)
        case let .oneFromManySelector(id, section, setting, text, value, enabled):
            return .oneFromManySelector(id: id, section: section, settingName: setting, text: text + sgRowDescriptionSeparator + description, value: value, enabled: enabled)
        default:
            return nil
        }
    }
    // MARK: VGRAM — `into` puts the rows into a card group that is already open (no gap between them, item 136);
    // `footerAsDescription` moves a one-row block's footer into that row's "More". Returns false when it had to end the
    // group with a grey note, so the next rows start a new one.
    @discardableResult
    func emit(header: String?, keys: [VGRow], footer: String?, into existing: SGControllerSection? = nil, footerAsDescription: Bool = false) -> Bool {
        let present = keys.filter { rows[$0] != nil }
        if present.isEmpty {
            return true
        }
        let section: SGControllerSection
        if let existing {
            section = existing
        } else {
            section = SGControllerSection.block(blockIndex)
            blockIndex += 1
            if let header, !header.isEmpty {
                result.append(.header(id: nextId, section: section, text: header.uppercased(), badge: nil))
                nextId += 1
            }
        }
        // MARK: VGRAM — a block's footer goes behind the "More" of its first row that can hold one (item 164: no long
        // grey text anywhere); only a block without such a row keeps it as a note.
        _ = footerAsDescription
        var footer = footer
        var leftoverNotes: [String] = []
        for key in present {
            let ownParts = notes[key] ?? []
            var parts = ownParts
            var footerHere = false
            if let text = footer, !text.isEmpty {
                parts.append(text)
                footerHere = true
            }
            let description = parts.joined(separator: "\n\n")
            var placed = description.isEmpty
            for rawEntry in rows[key] ?? [] {
                var entry = vgRelabel(rawEntry, id: nextId, section: section)
                if !placed, let described = vgWithDescription(entry, description) {
                    entry = described
                    placed = true
                }
                result.append(entry)
                nextId += 1
            }
            if placed {
                if footerHere {
                    footer = nil
                }
            } else {
                let own = ownParts.joined(separator: "\n\n")
                if !own.isEmpty {
                    leftoverNotes.append(own)
                }
            }
        }
        if let footer, !footer.isEmpty {
            leftoverNotes.append(footer)
        }
        if !leftoverNotes.isEmpty {
            result.append(.notice(id: nextId, section: section, text: leftoverNotes.joined(separator: "\n\n")))
            nextId += 1
            return false
        }
        return true
    }

    if page == .search {
        if let searchEntry {
            result.append(vgRelabel(searchEntry, id: nextId, section: .search))
            nextId += 1
        }
        // MARK: VGRAM — item 186: the search forgives endings, "ё" and case, looks at names, descriptions, group and
        // section names and the words people use for each section, and also finds Telegram's own settings
        let rawQuery = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let queryWords = vgSearchWords(rawQuery, lang: lang)
        if queryWords.isEmpty {
            result.append(.notice(id: nextId, section: .search, text: vgT("Начни вводить: например «призрак», «удалённые», «шрифт», «подарки», «музыка» или «аккаунт». Ищутся настройки VGRAM и Telegram — по названию, пояснению и похожим словам.", "Start typing: for example \"ghost\", \"deleted\", \"font\", \"gifts\", \"music\" or \"account\". VGRAM and Telegram settings are searched by name, explanation and similar words.").string(lang)))
            nextId += 1
            return result
        }
        var found = false
        var shownKeys = Set<VGRow>()
        var pageResults: [(VadoGramSettingsPage, [VGRow])] = []
        var placedKeys = Set<VGRow>()
        for resultPage in VadoGramSettingsPage.allCases where resultPage != .search {
            var keys: [VGRow] = []
            for block in vgLayout(resultPage) {
                placedKeys.formUnion(block.rows)
                let headerWords = vgSearchWords(block.header?.string(lang) ?? "", lang: lang)
                for key in block.rows {
                    guard let list = rows[key], !shownKeys.contains(key) else {
                        continue
                    }
                    let ownWords = vgSearchWords(list.map { vgRowTitle($0) }.joined(separator: " ") + " " + (notes[key] ?? []).joined(separator: " "), lang: lang)
                    // A setting matches by its own words or its group's name (or both together, for two-word queries)
                    if vgSearchMatches(ownWords, query: queryWords) || vgSearchMatches(headerWords, query: queryWords) || (queryWords.count > 1 && vgSearchMatches(ownWords + headerWords, query: queryWords)) {
                        keys.append(key)
                        shownKeys.insert(key)
                    }
                }
            }
            pageResults.append((resultPage, keys))
        }
        // Settings that sit in no group ("Other" on the Appearance page) are searched too
        var otherKeys: [VGRow] = []
        for key in order where !placedKeys.contains(key) && !vgHubOnlyRows.contains(key) && !shownKeys.contains(key) {
            guard let list = rows[key] else {
                continue
            }
            let ownWords = vgSearchWords(list.map { vgRowTitle($0) }.joined(separator: " ") + " " + (notes[key] ?? []).joined(separator: " "), lang: lang)
            if vgSearchMatches(ownWords, query: queryWords) {
                otherKeys.append(key)
                shownKeys.insert(key)
            }
        }
        // The query names a section ("Сеть"), or nothing matched by name but the words people use for a section do
        // ("ниндзя"): that whole section
        let nothingByName = shownKeys.isEmpty
        for index in pageResults.indices {
            let resultPage = pageResults[index].0
            let titleWords = vgSearchWords(i18n(resultPage.titleKey, lang), lang: lang)
            let hubSubtitleKey = "VGram.Hub.Sub.\(resultPage)"
            let hubSubtitle = i18n(hubSubtitleKey, lang)
            let pageWords = titleWords + vgSearchWords((hubSubtitle != hubSubtitleKey ? hubSubtitle : "") + " " + (vgPageSynonyms[resultPage] ?? ""), lang: lang)
            do {
                if vgSearchMatches(titleWords, query: queryWords) || (nothingByName && vgSearchMatches(pageWords, query: queryWords)) {
                    for block in vgLayout(resultPage) {
                        for key in block.rows where rows[key] != nil && !shownKeys.contains(key) {
                            pageResults[index].1.append(key)
                            shownKeys.insert(key)
                        }
                    }
                }
            }
        }
        for (resultPage, keys) in pageResults where !keys.isEmpty {
            found = true
            emit(header: i18n(resultPage.titleKey, lang), keys: keys, footer: "")
        }
        if !otherKeys.isEmpty {
            found = true
            emit(header: vgT("Прочее", "Other").string(lang), keys: otherKeys, footer: "")
        }
        // Telegram's own settings: tap opens them where Telegram opens them
        var telegramFound = 0
        let telegramSection = SGControllerSection.block(blockIndex)
        blockIndex += 1
        for (index, item) in vgTelegramItemsCache.enumerated() {
            let words = vgSearchWords(([item.title] + item.alternate + item.breadcrumbs).joined(separator: " "), lang: lang)
            guard vgSearchMatches(words, query: queryWords) else {
                continue
            }
            if telegramFound == 0 {
                result.append(.header(id: nextId, section: telegramSection, text: "TELEGRAM", badge: nil))
                nextId += 1
            }
            let path = item.breadcrumbs.isEmpty ? "" : "  ·  " + item.breadcrumbs.joined(separator: " › ")
            result.append(.action(id: nextId, section: telegramSection, actionType: AnyHashable("tg:\(index)"), text: item.title + path, kind: .generic))
            nextId += 1
            telegramFound += 1
            found = true
            if telegramFound >= 30 {
                break
            }
        }
        if !found {
            result.append(.notice(id: nextId, section: .search, text: vgT("Ничего не найдено.", "Nothing found.").string(lang)))
        }
        return result
    }

    var blocks: [(header: String?, keys: [VGRow], footer: String?)] = vgLayout(page).map { ($0.header?.string(lang), $0.rows, $0.footer?.string(lang)) }
    if page == .appearance {
        var placed = Set<VGRow>()
        for layoutPage in VadoGramSettingsPage.allCases {
            for block in vgLayout(layoutPage) {
                placed.formUnion(block.rows)
            }
        }
        let leftover = order.filter { !placed.contains($0) && !vgHubOnlyRows.contains($0) }
        blocks.append((vgT("Прочее", "Other").string(lang), leftover, nil))
    }
    // MARK: VGRAM — rows stand together by the colour of their icon (red, then pink, orange, yellow, green, teal,
    // blue, indigo, purple), so colours don't jump around a screen; the colour follows the meaning (item 158).
    // A row with no title of its own (a slider, the colour palette) keeps the colour of the row before it.
    func vgKeyRanks(_ keys: [VGRow]) -> [VGRow: Int] {
        var ranks: [VGRow: Int] = [:]
        var previous = 9
        for key in keys {
            // Keep the exceptions link directly below its controlling switch, even when rows are sorted by icon colour.
            if key == .link(.vgHideModExceptions), let hideRank = ranks[.bool(.vgHideModButton)] {
                ranks[key] = hideRank
                continue
            }
            var title = ""
            if let entry = rows[key]?.first {
                switch entry {
                case let .toggle(_, _, _, _, text, _):
                    title = text
                case let .oneFromManySelector(_, _, _, text, _, _):
                    title = text
                case let .disclosure(_, _, _, text):
                    title = text
                case let .action(_, _, _, text, _):
                    title = text
                default:
                    break
                }
            }
            title = sgSplitRowTitle(title)
            if !title.isEmpty {
                previous = vgRowIconColorRank(for: title)
            }
            ranks[key] = previous
        }
        return ranks
    }
    func vgColorRuns(_ keys: [VGRow]) -> [[VGRow]] {
        let present = keys.filter { rows[$0] != nil }
        let ranks = vgKeyRanks(present)
        let sorted = present.enumerated().sorted { lhs, rhs in
            let l = ranks[lhs.element] ?? 9
            let r = ranks[rhs.element] ?? 9
            return l != r ? l < r : lhs.offset < rhs.offset
        }.map { $0.element }
        var runs: [[VGRow]] = []
        var lastRank: Int?
        for key in sorted {
            let rank = ranks[key] ?? 9
            if let lastRank, lastRank == rank, !runs.isEmpty {
                runs[runs.count - 1].append(key)
            } else {
                runs.append([key])
            }
            lastRank = rank
        }
        return runs
    }
    func emitByColor(header: String?, keys: [VGRow], footer: String?) {
        let runs = vgColorRuns(keys)
        for (index, run) in runs.enumerated() {
            emit(header: index == 0 ? header : nil, keys: run, footer: index == runs.count - 1 ? footer : nil)
        }
    }

    // MARK: VGRAM — a big section opens as a short list of its groups (like Leadgram); each opens on its own screen
    if let subBlock {
        if subBlock >= 0 && subBlock < blocks.count {
            let block = blocks[subBlock]
            emit(header: nil, keys: block.keys, footer: block.footer)
        }
        return result
    }
    let presentBlocks = blocks.enumerated().filter { item in item.element.keys.contains(where: { key in rows[key] != nil }) }
    // MARK: VGRAM — a setting that is a single switch stays right on the page (no extra screen to flip one switch);
    // only groups of several settings open on their own screen, and their row is just the group's name.
    if vgSubpagesEnabled() && presentBlocks.count >= 4 && blocks.count <= 16 {
        // MARK: VGRAM — one card group per colour: single switches and the rows of groups of that colour follow each
        // other without gaps (item 136); only a grey note under a row that can't hold its own "More" ends a group.
        var groupSection: SGControllerSection?
        func openSection() -> SGControllerSection {
            if let groupSection {
                return groupSection
            }
            let section = SGControllerSection.block(blockIndex)
            blockIndex += 1
            groupSection = section
            return section
        }
        // Each item is either rows shown right here or one row that opens a group on its own screen
        var items: [(rank: Int, keys: [VGRow], footer: String?, groupLink: SGDisclosureLink?, title: String)] = []
        for (index, block) in presentBlocks {
            let presentKeys = block.keys.filter { rows[$0] != nil }
            let ranks = vgKeyRanks(presentKeys)
            // MARK: VGRAM — a group of links to other screens stays on the page as those links (item 144): a screen
            // that only holds links would repeat the section it came from.
            let onlyLinks = presentKeys.allSatisfy { key in
                if case .link = key {
                    return true
                }
                return false
            }
            if presentKeys.count > 1, !onlyLinks, let link = SGDisclosureLink(rawValue: "vgSub\(index)") {
                let names = presentKeys.compactMap { rows[$0]?.first }.map { sgSplitRowTitle(vgRowTitle($0)) }.filter { !$0.isEmpty }
                var title = block.header ?? ""
                if title.isEmpty {
                    title = names.first ?? vgT("Основное", "Main").string(lang)
                }
                items.append((rank: vgRowIconColorRank(for: title), keys: [], footer: nil, groupLink: link, title: title))
            } else if presentKeys.count > 1 && onlyLinks {
                for (keyIndex, key) in presentKeys.enumerated() {
                    items.append((rank: ranks[key] ?? 9, keys: [key], footer: keyIndex == presentKeys.count - 1 ? block.footer : nil, groupLink: nil, title: ""))
                }
            } else {
                items.append((rank: presentKeys.first.flatMap { ranks[$0] } ?? 9, keys: block.keys, footer: block.footer, groupLink: nil, title: ""))
            }
        }
        let sortedItems = items.enumerated().sorted { lhs, rhs in
            return lhs.element.rank != rhs.element.rank ? lhs.element.rank < rhs.element.rank : lhs.offset < rhs.offset
        }.map { $0.element }
        var lastRank: Int?
        for item in sortedItems {
            if let lastRank, lastRank != item.rank {
                groupSection = nil
            }
            lastRank = item.rank
            if let link = item.groupLink {
                let section = openSection()
                result.append(.disclosure(id: nextId, section: section, link: link, text: item.title))
                nextId += 1
            } else {
                let section = openSection()
                if !emit(header: nil, keys: item.keys, footer: item.footer, into: section, footerAsDescription: true) {
                    groupSection = nil
                }
            }
        }
        return result
    }
    // MARK: VGRAM — groups stay whole (item 165); groups of one colour stand next to each other
    let orderedBlocks = blocks.enumerated().sorted { lhs, rhs in
        let l = vgRowIconColorRank(for: lhs.element.header ?? lhs.element.keys.first.map { vgEntryTitle($0) } ?? "")
        let r = vgRowIconColorRank(for: rhs.element.header ?? rhs.element.keys.first.map { vgEntryTitle($0) } ?? "")
        return l != r ? l < r : lhs.offset < rhs.offset
    }.map { $0.element }
    for block in orderedBlocks {
        emit(header: block.header, keys: block.keys, footer: block.footer)
    }
    return result
}

private func sgSplitRowTitle(_ text: String) -> String {
    if let range = text.range(of: sgRowDescriptionSeparator) {
        return String(text[..<range.lowerBound])
    }
    return text
}

public func vgSubpagesEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.subpages") as? Bool) ?? true
}

/// The title of a group of a section, for its own screen
private func vgSubpageTitle(page: VadoGramSettingsPage, index: Int, lang: String) -> String? {
    let layout = vgLayout(page)
    if index < layout.count {
        return layout[index].header?.string(lang)
    }
    if page == .appearance && index == layout.count {
        return vgT("Прочее", "Other").string(lang)
    }
    return nil
}


// MARK: VGram — hidden accounts sheet. Lists the other signed-in accounts; each can be hidden, shown again or
// opened. Reached only after Face ID, Touch ID or the device passcode.
private func vgPresentHiddenAccountsSheet(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    let _ = (context.sharedContext.activeAccountContexts
    |> take(1)
    |> mapToSignal { primary, accounts, _ -> Signal<[(AccountRecordId, String)], NoError> in
        let others = accounts.filter { $0.0 != primary?.account.id }
        if others.isEmpty {
            return .single([])
        }
        return combineLatest(others.map { record -> Signal<(AccountRecordId, String), NoError> in
            let accountId = record.0
            let accountContext = record.1
            return accountContext.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: accountContext.account.peerId))
            |> map { peer -> (AccountRecordId, String) in
                return (accountId, peer?.debugDisplayTitle ?? "\(accountId.int64)")
            }
        })
    }
    |> deliverOnMainQueue).start(next: { list in
        if list.isEmpty {
            present(textAlertController(context: context, title: nil, text: i18n("VGram.Hidden.NoOther", lang), actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
            return
        }
        let sheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: i18n("VGram.Hidden.Pick", lang))]
        for (accountId, name) in list {
            let isHidden = VGHiddenAccounts.isHidden(accountId.int64)
            items.append(ActionSheetButtonItem(title: (isHidden ? "\u{1F441}\u{FE0E} " : "") + name, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                let actions = ActionSheetController(presentationData: presentationData)
                actions.setItemGroups([
                    ActionSheetItemGroup(items: [
                        ActionSheetTextItem(title: name),
                        ActionSheetButtonItem(title: i18n(isHidden ? "VGram.Hidden.Show" : "VGram.Hidden.Hide", lang), color: .accent, action: { [weak actions] in
                            actions?.dismissAnimated()
                            VGHiddenAccounts.set(accountId.int64, hidden: !isHidden)
                        }),
                        ActionSheetButtonItem(title: i18n("VGram.Hidden.Open", lang), color: .accent, action: { [weak actions] in
                            actions?.dismissAnimated()
                            context.sharedContext.switchToAccount(id: accountId, fromSettingsController: nil, withChatListController: nil)
                        })
                    ]),
                    ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, action: { [weak actions] in actions?.dismissAnimated() })])
                ])
                present(actions)
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        present(sheet)
    })
}


// MARK: VGram — avatar glow colours: the photo's own colour, the profile colour, or one picked from the palette
private let vgGlowColorValues: [String] = ["photo", "profile", "theme", "ffffff", "c7c7cc", "ff3b30", "ff9500", "ffcc00", "34c759", "30d5c8", "007aff", "af52de", "ff2d92"]

private let vgStoryRingValues = ["default", "accent", "insta", "gold", "fire", "neon", "ocean", "mono"]

private func vgStoryRingTitle(_ value: String, _ lang: String) -> String {
    let ru = lang.hasPrefix("ru")
    switch value {
    case "", "default": return ru ? "Как в Telegram" : "Telegram"
    case "accent": return ru ? "Акцент темы" : "Theme accent"
    case "insta": return ru ? "Инста" : "Insta"
    case "gold": return ru ? "Золото" : "Gold"
    case "fire": return ru ? "Огонь" : "Fire"
    case "neon": return ru ? "Неон" : "Neon"
    case "ocean": return ru ? "Океан" : "Ocean"
    case "mono": return ru ? "Серый" : "Grey"
    default: return (ru ? "Свой #" : "Own #") + value
    }
}

private let vgGiftShellValues = ["glass", "aura", "flood", "halo", "neon", "nebula", "rays", "pedestal", "crystal", "frame", "bare"]

private func vgGiftShellTitle(_ value: String, _ lang: String) -> String {
    let ru = lang.hasPrefix("ru")
    switch value {
    case "aura": return ru ? "Цветное сияние" : "Colour aura"
    case "flood": return ru ? "Разлив цвета по шапке" : "Colour flood"
    case "halo": return ru ? "Ореол" : "Halo"
    case "neon": return ru ? "Неон" : "Neon"
    case "nebula": return ru ? "Туманность" : "Nebula"
    case "rays": return ru ? "Лучи" : "Rays"
    case "pedestal": return ru ? "Пьедестал" : "Pedestal"
    case "crystal": return ru ? "Кристалл" : "Crystal"
    case "frame": return ru ? "Карточка" : "Card"
    case "bare": return ru ? "Без оболочки" : "No shell"
    default: return ru ? "Стеклянный шар" : "Glass sphere"
    }
}

private let vgGiftStyleValues = ["bubbles", "carousel", "garland", "constellation", "rise", "heartbeat"]

private func vgGiftStyleTitle(_ value: String, _ lang: String) -> String {
    let ru = lang.hasPrefix("ru")
    switch value {
    case "carousel": return ru ? "Карусель" : "Carousel"
    case "garland": return ru ? "Ёлочные игрушки" : "Ornaments"
    case "constellation": return ru ? "Созвездие" : "Constellation"
    case "rise": return ru ? "Всплытие" : "Rising"
    case "heartbeat": return ru ? "Сердцебиение" : "Heartbeat"
    default: return ru ? "Мыльные пузыри" : "Soap bubbles"
    }
}

private let vgProfileEffectValues = ["none", "stars", "sparkles", "bubbles", "hearts", "orbit", "aura"]

private func vgProfileEffectTitle(_ value: String, _ lang: String) -> String {
    let ru = lang.hasPrefix("ru")
    switch value {
    case "stars": return ru ? "Звёзды" : "Stars"
    case "sparkles": return ru ? "Искры" : "Sparks"
    case "bubbles": return ru ? "Мыльные пузыри" : "Soap bubbles"
    case "hearts": return ru ? "Сердечки" : "Hearts"
    case "orbit": return ru ? "Светящаяся орбита" : "Glowing orbit"
    case "aura": return ru ? "Свечение" : "Aura"
    default: return ru ? "Нет" : "None"
    }
}

private let vgGradientThemeNames: [String: (String, String)] = [
    "ffff5a52": ("Красная", "Red"), "ffff9500": ("Оранжевая", "Orange"), "ffffcc00": ("Жёлтая", "Yellow"),
    "ff56c447": ("Зелёная", "Green"), "ff30d5c8": ("Бирюзовая", "Turquoise"), "ff2ebfd1": ("Морская", "Teal"),
    "ff4a9ff3": ("Голубая", "Light blue"), "ff007aff": ("Синяя", "Blue"), "ff5856d6": ("Индиго", "Indigo"),
    "ff9f6cf1": ("Лавандовая", "Lavender"), "ffaf52de": ("Фиолетовая", "Purple"), "ffff5294": ("Розовая", "Pink"),
    "ffff2d55": ("Малиновая", "Crimson"), "ffa2845e": ("Кофейная", "Coffee"), "ff8e8e93": ("Серая", "Grey")
]

private func vgGradientThemeTitle(_ value: String, _ lang: String) -> String {
    if let name = vgGradientThemeNames[value] {
        return lang.hasPrefix("ru") ? name.0 : name.1
    }
    return "VGRAM"
}

private func vgGlowColorTitle(_ value: String, _ lang: String) -> String {
    let ru = lang.hasPrefix("ru")
    switch value {
    case "", "photo": return ru ? "Из фото аватарки" : "From the avatar photo"
    case "profile": return ru ? "Цвет профиля" : "Profile colour"
    case "theme": return ru ? "Под тему" : "Match the theme"
    case "ffffff": return ru ? "Белый" : "White"
    case "c7c7cc": return ru ? "Серебристый" : "Silver"
    case "ff3b30": return ru ? "Красный" : "Red"
    case "ff9500": return ru ? "Оранжевый" : "Orange"
    case "ffcc00": return ru ? "Жёлтый" : "Yellow"
    case "34c759": return ru ? "Зелёный" : "Green"
    case "30d5c8": return ru ? "Бирюзовый" : "Turquoise"
    case "007aff": return ru ? "Синий" : "Blue"
    case "af52de": return ru ? "Фиолетовый" : "Purple"
    case "ff2d92": return ru ? "Розовый" : "Pink"
    default: return (ru ? "Свой #" : "Own #") + value
    }
}

// MARK: VGram — the app name under the Dynamic Island: text and colour
private func vgIslandLabelTextValue() -> String {
    let text = (UserDefaults.standard.string(forKey: "vadogram.islandLabelText") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return (text.isEmpty || text == "VGram") ? "VGRAM" : text
}

private let vgIslandColorValues: [String] = ["auto", "ffffff", "c7c7cc", "8e8e93", "000000", "ff3b30", "ff9500", "ffcc00", "34c759", "30d5c8", "007aff", "af52de", "ff2d92"]

private func vgIslandColorTitle(_ value: String, _ lang: String) -> String {
    let ru = lang.hasPrefix("ru")
    switch value {
    case "auto": return ru ? "Под тему" : "Follows the theme"
    case "8e8e93": return ru ? "Серый" : "Grey"
    case "000000": return ru ? "Чёрный" : "Black"
    default:
        if !vgIslandColorValues.contains(value) {
            return (ru ? "Свой #" : "Own #") + value
        }
        return vgGlowColorTitle(value, lang)
    }
}

// MARK: VGram — seasonal effects (BananaGram's snow grown into four seasons)
private let vgParticleSelectors: [(SGOneFromManySetting, String, String, String)] = [
    (.vgParticlesKind, "vadogram.particlesKind", "snow", "VGram.Particles.Kind"),
    (.vgParticlesDensity, "vadogram.particlesDensity", "1", "VGram.Particles.Density"),
    (.vgParticlesSize, "vadogram.particlesSize", "1", "VGram.Particles.Size"),
    (.vgParticlesSpeed, "vadogram.particlesSpeed", "1", "VGram.Particles.Speed"),
    (.vgParticlesColor, "vadogram.particlesColor", "mono", "VGram.Particles.Color")
]

private func vgParticleNumberString(_ value: Double) -> String {
    if value == value.rounded() {
        return String(Int(value))
    }
    return String(value)
}

private func vgParticleValues(_ setting: SGOneFromManySetting) -> [String] {
    switch setting {
    case .vgParticlesKind:
        return ["auto", "snow", "sakura", "summer", "leaves"]
    case .vgParticlesDensity:
        return ["0.5", "1", "1.6", "2.5"]
    case .vgParticlesSize:
        return ["0.7", "1", "1.4", "1.8"]
    case .vgParticlesSpeed:
        return ["0.5", "1", "1.6"]
    case .vgParticlesColor:
        return ["mono", "natural", "accent"] + vgGlowColorValues.filter { $0 != "photo" && $0 != "profile" && $0 != "theme" }
    default:
        return []
    }
}

private func vgParticleOptionTitle(_ setting: SGOneFromManySetting, _ value: String, _ lang: String) -> String {
    let ru = lang.hasPrefix("ru")
    switch setting {
    case .vgParticlesKind:
        switch value {
        case "auto": return ru ? "По времени года" : "By season"
        case "sakura": return ru ? "Весна: сакура" : "Spring: sakura"
        case "summer": return ru ? "Лето: пух и светлячки" : "Summer: fluff and fireflies"
        case "leaves": return ru ? "Осень: листья" : "Autumn: leaves"
        default: return ru ? "Зима: снежинки" : "Winter: snow"
        }
    case .vgParticlesDensity:
        switch value {
        case "0.5": return ru ? "Мало" : "Few"
        case "1.6": return ru ? "Много" : "Many"
        case "2.5": return ru ? "Очень много" : "Lots"
        default: return ru ? "Обычно" : "Normal"
        }
    case .vgParticlesSize:
        switch value {
        case "0.7": return ru ? "Мелкие" : "Small"
        case "1.4": return ru ? "Крупные" : "Large"
        case "1.8": return ru ? "Очень крупные" : "Extra large"
        default: return ru ? "Обычные" : "Normal"
        }
    case .vgParticlesSpeed:
        switch value {
        case "0.5": return ru ? "Медленно" : "Slow"
        case "1.6": return ru ? "Быстро" : "Fast"
        default: return ru ? "Обычно" : "Normal"
        }
    case .vgParticlesColor:
        switch value {
        case "mono": return ru ? "Чёрно-белый" : "Black and white"
        case "natural": return ru ? "Цвета сезона" : "Season colours"
        case "accent": return ru ? "Под акцент темы" : "Theme accent"
        default: return vgGlowColorTitle(value, lang)
        }
    default:
        return value
    }
}

private func vgItemGlowColorTitle(_ value: String, _ lang: String) -> String {
    if value == "white" {
        return lang.hasPrefix("ru") ? "Белый" : "White"
    }
    return vgGlowColorTitle(value, lang)
}

// MARK: VGram — bubble shape (corners, tails, opacity) and text sizes kept apart for chats and menus
private let vgLookSelectors: [SGOneFromManySetting] = [.vgBubbleRadius, .vgBubbleTails, .vgBubbleOpacity, .vgChatTextSize, .vgMenuTextSize, .vgChatFont]

private func vgLookValues(_ setting: SGOneFromManySetting) -> [String] {
    switch setting {
    case .vgBubbleRadius:
        return ["4", "10", "16", "22"]
    case .vgChatFont:
        return ([-1] + vgAvailableFonts).map { String($0) }
    case .vgBubbleTails:
        return ["0", "1"]
    case .vgBubbleOpacity:
        return ["100", "85", "70", "55"]
    case .vgChatTextSize, .vgMenuTextSize:
        return PresentationFontSize.allCases.sorted(by: { vgFontSizeOrder($0) < vgFontSizeOrder($1) }).map { String($0.rawValue) }
    default:
        return []
    }
}

private func vgFontSizeOrder(_ size: PresentationFontSize) -> Int {
    switch size {
    case .extraSmall: return 0
    case .small: return 1
    case .medium: return 2
    case .regular: return 3
    case .large: return 4
    case .extraLarge: return 5
    case .extraLargeX2: return 6
    }
}

private func vgLookCurrent(_ setting: SGOneFromManySetting, _ presentationData: PresentationData) -> String {
    switch setting {
    case .vgBubbleRadius:
        return String(Int(presentationData.chatBubbleCorners.mainRadius))
    case .vgBubbleTails:
        return presentationData.chatBubbleCorners.hasTails ? "1" : "0"
    case .vgBubbleOpacity:
        let value = UserDefaults.standard.integer(forKey: "vadogram.bubbleOpacity")
        return String(value == 0 ? 100 : value)
    case .vgChatTextSize:
        return String(presentationData.chatFontSize.rawValue)
    case .vgMenuTextSize:
        return String(presentationData.listsFontSize.rawValue)
    case .vgChatFont:
        return String(UserDefaults.standard.object(forKey: "vadogram.chatFont") as? Int ?? (presentationData.chatBubbleCorners.serifMessageText ? 2 : -1))
    default:
        return ""
    }
}

private func vgLookTitle(_ setting: SGOneFromManySetting, _ value: String, _ lang: String) -> String {
    let ru = lang.hasPrefix("ru")
    switch setting {
    case .vgBubbleRadius:
        switch value {
        case "4": return ru ? "Почти острые" : "Nearly square"
        case "10": return ru ? "Небольшое" : "Small"
        case "22": return ru ? "Круглое" : "Round"
        case "16": return ru ? "Стандартное" : "Standard"
        default: return value
        }
    case .vgBubbleTails:
        return value == "1" ? (ru ? "С хвостиком" : "With tail") : (ru ? "Без хвостика" : "No tail")
    case .vgBubbleOpacity:
        return value + "%"
    case .vgChatTextSize, .vgMenuTextSize:
        guard let raw = Int32(value), let size = PresentationFontSize(rawValue: raw) else {
            return value
        }
        switch size {
        case .extraSmall: return ru ? "Очень мелкий" : "Extra small"
        case .small: return ru ? "Мелкий" : "Small"
        case .medium: return ru ? "Чуть меньше" : "Medium"
        case .regular: return ru ? "Обычный" : "Regular"
        case .large: return ru ? "Крупный" : "Large"
        case .extraLarge: return ru ? "Очень крупный" : "Extra large"
        case .extraLargeX2: return ru ? "Огромный" : "Huge"
        }
    case .vgChatFont:
        return value == "-1" ? (ru ? "Как в меню" : "Same as menus") : vgFontTitle(Int(value) ?? 0)
    default:
        return value
    }
}

private func vgApplyLook(_ setting: SGOneFromManySetting, _ value: String, context: AccountContext) {
    let accountManager = context.sharedContext.accountManager
    switch setting {
    case .vgBubbleRadius:
        let main = Int32(value) ?? 16
        let _ = updatePresentationThemeSettingsInteractively(accountManager: accountManager, { settings in
            var settings = settings
            settings.chatBubbleSettings.mainRadius = main
            settings.chatBubbleSettings.auxiliaryRadius = max(2, main / 2)
            return settings
        }).start()
    case .vgBubbleTails:
        UserDefaults.standard.set(value == "1", forKey: "vadogram.bubbleTails")
        // The stored settings don't change, so nudge them twice to make the app rebuild its look.
        let _ = (updatePresentationThemeSettingsInteractively(accountManager: accountManager, { settings in
            var settings = settings
            settings.chatBubbleSettings.mergeBubbleCorners = !settings.chatBubbleSettings.mergeBubbleCorners
            return settings
        })
        |> then(updatePresentationThemeSettingsInteractively(accountManager: accountManager, { settings in
            var settings = settings
            settings.chatBubbleSettings.mergeBubbleCorners = !settings.chatBubbleSettings.mergeBubbleCorners
            return settings
        }))).start()
    case .vgBubbleOpacity:
        UserDefaults.standard.set(Int(value) ?? 100, forKey: "vadogram.bubbleOpacity")
    case .vgChatTextSize, .vgMenuTextSize:
        guard let raw = Int32(value), let size = PresentationFontSize(rawValue: raw) else {
            return
        }
        let isChat = setting == .vgChatTextSize
        let _ = updatePresentationThemeSettingsInteractively(accountManager: accountManager, { settings in
            var settings = settings
            settings.useSystemFont = false
            if isChat {
                settings.fontSize = size
            } else {
                settings.listsFontSize = size
            }
            return settings
        }).start()
    case .vgChatFont:
        UserDefaults.standard.set(Int(value) ?? -1, forKey: "vadogram.chatFont")
        let serif = value == "2"
        let _ = updatePresentationThemeSettingsInteractively(accountManager: accountManager, { settings in
            var settings = settings
            settings.chatBubbleSettings.serifMessageFont = serif
            return settings
        }).start()
    default:
        break
    }
}

private func vgSendAnimationTitle(_ value: String, _ lang: String) -> String {
    let ru = lang.hasPrefix("ru")
    switch value {
    case "fly": return ru ? "Улетает с хвостом" : "Flies off with a trail"
    case "dissolve": return ru ? "Растворяется" : "Dissolves"
    default: return ru ? "Как в Telegram" : "As in Telegram"
    }
}

private func vgDeletedLogLimitTitle(_ value: Int, _ lang: String) -> String {
    let ru = lang.hasPrefix("ru")
    if value <= 0 {
        return ru ? "Без ограничения" : "No limit"
    }
    return ru ? "Последние \(value)" : "Last \(value)"
}


// MARK: VGRAM — slider positions (0–100 %) for the seasonal effects and bubble opacity
private func vgSliderRange(_ setting: SGSliderSetting) -> (key: String, min: Double, max: Double, fallback: Double) {
    switch setting {
    case .vgParticlesDensitySlider:
        return ("vadogram.particlesDensity", 0.3, 3.0, 1.0)
    case .vgParticlesSizeSlider:
        return ("vadogram.particlesSize", 0.5, 2.0, 1.0)
    case .vgParticlesSpeedSlider:
        return ("vadogram.particlesSpeed", 0.3, 2.0, 1.0)
    case .vgGlassOpacitySlider:
        return ("vadogram.glassOpacity", 5.0, 100.0, 52.5)
    default:
        return ("vadogram.bubbleOpacity", 40.0, 100.0, 100.0)
    }
}

private func vgSliderPercent(_ setting: SGSliderSetting) -> Int32 {
    let range = vgSliderRange(setting)
    var value = UserDefaults.standard.double(forKey: range.key)
    if value <= 0.0 {
        value = range.fallback
    }
    let percent = (value - range.min) / (range.max - range.min) * 100.0
    return Int32(max(0.0, min(100.0, percent)).rounded())
}

private func vgApplySliderPercent(_ setting: SGSliderSetting, _ percent: Int32) {
    let range = vgSliderRange(setting)
    let value = range.min + (range.max - range.min) * Double(max(0, min(100, percent))) / 100.0
    if setting == .vgBubbleOpacitySlider {
        UserDefaults.standard.set(Int(value.rounded()), forKey: range.key)
    } else if setting == .vgGlassOpacitySlider {
        UserDefaults.standard.set(value, forKey: range.key)
        NotificationCenter.default.post(name: Notification.Name("VGGlassOpacityChanged"), object: nil)
    } else {
        UserDefaults.standard.set((value * 100.0).rounded() / 100.0, forKey: range.key)
        NotificationCenter.default.post(name: BananaSnowSettings.didChangeNotification, object: nil)
    }
}

// MARK: VGRAM — item 186, second take: the settings search as its own small screen. Typing updates a plain query
// (from the field's callback and, as a backup, from the system's "text changed" notice), every VGRAM setting is
// indexed once with its name, explanation, group and section, Telegram's own settings come from Telegram's search,
// and a tap opens the screen where the setting lives and makes it flash.
private func vgFavoriteTitle(_ entry: SGControllerEntry, lang: String) -> String {
    switch entry {
    case let .percentageSlider(_, _, setting, _):
        switch setting {
        case .stickerSize: return vgT("Размер стикеров", "Sticker size").string(lang)
        case .outgoingPhotoQuality: return vgT("Качество исходящих фото", "Outgoing photo quality").string(lang)
        case .accountColorsSaturation: return vgT("Насыщенность цветов профиля", "Profile color saturation").string(lang)
        case .vgParticlesDensitySlider: return vgT("Количество частиц", "Particle density").string(lang)
        case .vgParticlesSizeSlider: return vgT("Размер частиц", "Particle size").string(lang)
        case .vgParticlesSpeedSlider: return vgT("Скорость частиц", "Particle speed").string(lang)
        case .vgBubbleOpacitySlider: return vgT("Прозрачность пузырей", "Bubble opacity").string(lang)
        case .vgGlassOpacitySlider: return vgT("Плотность стекла", "Glass opacity").string(lang)
        }
    case .peerColorDisclosurePreview:
        return vgT("Цвет профиля", "Profile color").string(lang)
    case let .oneFromManySelector(_, _, _, text, _, _):
        return sgSplitRowTitle(text)
    default:
        return sgSplitRowTitle(vgRowTitle(entry))
    }
}

private func vgFavoriteForEntry(_ entry: SGControllerEntry, page: VadoGramSettingsPage, lang: String) -> VGFavorite? {
    guard let key = vgRowKey(entry) else { return nil }
    let title = vgFavoriteTitle(entry, lang: lang)
    guard !title.isEmpty else { return nil }
    let section = i18n(page.titleKey, lang)
    if case let .link(link) = key, link.rawValue.hasPrefix("vgSub"), let i = Int(link.rawValue.dropFirst(5)) {
        let blocks = vgLayout(page)
        let anchor = blocks.indices.contains(i) ? blocks[i].rows.first : nil
        if let anchor { return VGFavorite("group/\(page)/\(anchor)", title, section) }
    }
    if key == .link(.ghostSchedule) { return VGFavorite(vgGhostScheduleFavoriteId, title, section) }
    return VGFavorite("pin/\(page)/\(key)", title, section)
}

private struct VGSearchIndexItem {
    var pin: String { self.key == .link(.ghostSchedule) ? vgGhostScheduleFavoriteId : "pin/" + String(describing: self.page) + "/" + String(describing: self.key) }
    let key: VGRow
    let title: String
    let words: [String]
    let groupWords: [String]
    let page: VadoGramSettingsPage
    let blockIndex: Int
    let blockSize: Int
    let crumb: String
}

private func vgBuildSearchIndex(context: AccountContext, lang: String) -> [VGSearchIndexItem] {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let entries = SGControllerEntries(presentationData: presentationData, callListSettings: CallListSettings.defaultSettings, experimentalUISettings: ExperimentalUISettings.defaultSettings, appConfiguration: context.currentAppConfiguration.with { $0 }, nameColors: PeerNameColors.defaultValue, state: SGSettingsControllerState(), page: .appearance, raw: true)
    var titles: [VGRow: String] = [:]
    var notes: [VGRow: [String]] = [:]
    var lastRow: VGRow?
    for entry in entries {
        if let key = vgRowKey(entry) {
            if titles[key] == nil {
                titles[key] = vgFavoriteTitle(entry, lang: lang)
            }
            lastRow = key
        } else if case let .notice(_, _, text) = entry {
            if let lastRow {
                notes[lastRow, default: []].append(text)
            }
        } else {
            lastRow = nil
        }
    }
    for (key, description) in vgRowDescriptions where titles[key] != nil {
        notes[key, default: []].append(description.string(lang))
    }
    var result: [VGSearchIndexItem] = []
    var placed = Set<VGRow>()
    for page in VadoGramSettingsPage.allCases where page != .search {
        let pageTitle = i18n(page.titleKey, lang)
        for (blockIndex, block) in vgLayout(page).enumerated() {
            let header = block.header?.string(lang) ?? ""
            let present = block.rows.filter { titles[$0] != nil }
            for key in present {
                guard let title = titles[key], !title.isEmpty, !placed.contains(key) else {
                    continue
                }
                placed.insert(key)
                let aliases = key == .bool(.storyStealthMode) ? " тайный анонимно анонимный незаметно стелс скрыть просмотр сторис истории невидимка stealth anonymous stories" : ""
                result.append(VGSearchIndexItem(key: key, title: title, words: vgSearchWords(title + " " + (notes[key] ?? []).joined(separator: " ") + aliases, lang: lang), groupWords: vgSearchWords(header + " " + pageTitle + " " + (vgPageSynonyms[page] ?? ""), lang: lang), page: page, blockIndex: blockIndex, blockSize: present.count, crumb: header.isEmpty ? pageTitle : pageTitle + " › " + header))
            }
        }
    }
    // Settings that sit in no group live under Appearance › Other
    let otherIndex = vgLayout(.appearance).count
    for (key, title) in titles where !placed.contains(key) && !vgHubOnlyRows.contains(key) && !title.isEmpty {
        let other = vgT("Прочее", "Other").string(lang)
        result.append(VGSearchIndexItem(key: key, title: title, words: vgSearchWords(title + " " + (notes[key] ?? []).joined(separator: " "), lang: lang), groupWords: vgSearchWords(other, lang: lang), page: .appearance, blockIndex: otherIndex, blockSize: 2, crumb: i18n(VadoGramSettingsPage.appearance.titleKey, lang) + " › " + other))
    }
    return result
}

public func vgSettingsSearchController(context: AccountContext, favorites: Bool = false) -> ViewController {
    // MARK: VGRAM — the settings search is its own screen with a system search field (item 209): the field typed into
    // updates the results itself, nothing depends on the list's input row (the old screen didn't react on phones)
    let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
    let index = vgBuildSearchIndex(context: context, lang: lang)
    let telegramItems: Signal<[VGTelegramSearchItem], NoError> = vgTelegramSettingsSearchProvider?(context) ?? .single([])
    return VGSettingsSearchScreen(context: context, index: index, telegramItems: telegramItems, lang: lang, favorites: favorites)
}

private final class VGFontPicker: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let data: PresentationData
    private let choices: [Int]
    private let current: Int
    private let select: (Int) -> Void
    private let list = UITableView(frame: .zero, style: .insetGrouped)

    init(data: PresentationData, chat: Bool, current: Int, select: @escaping (Int) -> Void) {
        self.data = vadoGramMonochrome(data)
        self.choices = (chat ? [-1] : []) + vgAvailableFonts
        self.current = current
        self.select = select
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.data))
        self.title = (chat ? vgT("Шрифт чатов", "Chat font") : vgT("Шрифт приложения", "App font")).string(data.strings.baseLanguageCode)
        self.statusBar.statusBarStyle = self.data.theme.rootController.statusBarStyle.style
    }

    required init(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = self.data.theme.list.blocksBackgroundColor
        self.displayNodeDidLoad()
        self.list.backgroundColor = .clear
        self.list.tintColor = self.data.theme.list.itemAccentColor
        self.list.separatorColor = self.data.theme.list.itemBlocksSeparatorColor
        self.list.rowHeight = 74
        self.list.contentInsetAdjustmentBehavior = .never
        self.list.dataSource = self
        self.list.delegate = self
        self.displayNode.view.addSubview(self.list)
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        self.list.frame = CGRect(x: layout.safeInsets.left, y: top, width: layout.size.width - layout.safeInsets.left - layout.safeInsets.right, height: max(0, layout.size.height - top))
        self.list.contentInset.bottom = layout.intrinsicInsets.bottom + 16
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { return self.choices.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "face") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "face")
        let choice = self.choices[indexPath.row]
        let face = choice == -1 ? VadoGramSettings.appFont : choice
        let lang = self.data.strings.baseLanguageCode
        cell.backgroundColor = self.data.theme.list.itemBlocksBackgroundColor
        cell.textLabel?.textColor = self.data.theme.list.itemPrimaryTextColor
        cell.textLabel?.font = vgMakeAppFont(choice: face, size: 21, weight: .regular) ?? UIFont.systemFont(ofSize: 21)
        cell.textLabel?.adjustsFontSizeToFitWidth = true
        cell.textLabel?.minimumScaleFactor = 0.72
        cell.textLabel?.text = vgT("Привет, мир! Aa 123", "Hello, world! Aa 123").string(lang)
        cell.detailTextLabel?.textColor = self.data.theme.list.itemSecondaryTextColor
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 14)
        cell.detailTextLabel?.text = vgLookTitle(.vgChatFont, String(choice), lang)
        cell.accessoryType = choice == self.current ? .checkmark : .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let choice = self.choices[indexPath.row]
        tableView.deselectRow(at: indexPath, animated: true)
        self.navigationController?.popViewController(animated: true)
        if choice != self.current {
            let select = self.select
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { select(choice) }
        }
    }
}

private final class VGSettingsSearchScreen: ViewController, UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate {
    private struct Row {
        var pin: String? = nil
        let title: String
        let crumb: String
        let open: () -> Void
    }

    private let context: AccountContext
    private let favorites: Bool
    private var choosing = false
    private let manage = UIButton(type: .system)
    private let index: [VGSearchIndexItem]
    private let lang: String
    private var presentationData: PresentationData
    private let field = UISearchTextField()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let hintLabel = UILabel()
    private var telegram: [VGTelegramSearchItem] = []
    private var telegramDisposable: Disposable?
    private var sections: [(title: String, rows: [Row])] = []
    private var query = ""

    init(context: AccountContext, index: [VGSearchIndexItem], telegramItems: Signal<[VGTelegramSearchItem], NoError>, lang: String, favorites: Bool) {
        self.favorites = favorites
        self.context = context
        self.index = index
        self.lang = lang
        self.presentationData = vadoGramMonochrome(context.sharedContext.currentPresentationData.with { $0 })
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))
        self.title = favorites ? vgT("Избранное", "Favorites").string(lang) : i18n("VGram.P.Search", lang)
        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.navigationItem.backBarButtonItem = UIBarButtonItem(title: self.presentationData.strings.Common_Back, style: .plain, target: nil, action: nil)
        self.telegramDisposable = (telegramItems |> deliverOnMainQueue).start(next: { [weak self] items in
            guard let self else {
                return
            }
            self.telegram = items
            self.update()
        })
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.telegramDisposable?.dispose()
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let theme = self.presentationData.theme
        self.displayNode.backgroundColor = theme.list.blocksBackgroundColor
        self.displayNodeDidLoad()
        self.field.placeholder = vgT("Поиск в VGRAM и Telegram", "Search VGRAM and Telegram").string(self.lang)
        self.field.textColor = theme.list.itemPrimaryTextColor
        self.field.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.field.tintColor = theme.list.itemAccentColor
        self.field.layer.cornerCurve = .continuous
        self.field.layer.cornerRadius = 20
        self.field.clipsToBounds = true
        self.tableView.separatorColor = theme.list.itemPrimaryTextColor.withAlphaComponent(0.065)
        self.tableView.rowHeight = UITableView.automaticDimension
        self.tableView.estimatedRowHeight = 68
        self.field.returnKeyType = .search
        self.field.autocorrectionType = .no
        self.field.autocapitalizationType = .none
        self.field.clearButtonMode = .whileEditing
        self.field.delegate = self
        self.field.addTarget(self, action: #selector(self.textChanged), for: .editingChanged)
        self.displayNode.view.addSubview(self.field)
        if favorites {
            manage.tintColor = theme.list.itemAccentColor
            manage.addTarget(self, action: #selector(toggleCatalog), for: .touchUpInside)
            self.displayNode.view.addSubview(manage)
        }
        self.tableView.backgroundColor = .clear
        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.keyboardDismissMode = .onDrag
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        self.displayNode.view.addSubview(self.tableView)
        self.hintLabel.numberOfLines = 0
        self.hintLabel.font = .systemFont(ofSize: 15.0)
        self.hintLabel.textColor = theme.list.freeTextColor
        self.hintLabel.textAlignment = .center
        self.displayNode.view.addSubview(self.hintLabel)
        self.update()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.update()
        if !favorites && (self.field.text ?? "").isEmpty {
            self.field.becomeFirstResponder()
        }
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        let side = 16.0 + layout.safeInsets.left
        let width = max(1.0, layout.size.width - side - layout.safeInsets.right - 16.0)
        self.field.frame = CGRect(x: side, y: top + 8.0, width: max(1, width - (favorites ? 50 : 0)), height: 44.0)
        manage.frame = CGRect(x: side + width - 44, y: top + 8.0, width: 44, height: 44)
        let listTop = self.field.frame.maxY + 4.0
        self.tableView.frame = CGRect(x: 0.0, y: listTop, width: layout.size.width, height: max(0.0, layout.size.height - listTop))
        let bottom = max(layout.intrinsicInsets.bottom, layout.safeInsets.bottom, layout.inputHeight ?? 0.0)
        self.tableView.contentInset = UIEdgeInsets(top: 0.0, left: 0.0, bottom: bottom + 16.0, right: 0.0)
        self.tableView.verticalScrollIndicatorInsets = self.tableView.contentInset
        self.layoutSearchHint()
    }

    private func layoutSearchHint() {
        let width = self.field.bounds.width
        let size = self.hintLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        self.hintLabel.frame = CGRect(x: self.field.frame.minX, y: self.tableView.frame.minY + 24.0, width: width, height: size.height)
    }

    @objc private func textChanged() {
        self.query = self.field.text ?? ""
        self.update()
        self.tableView.setContentOffset(CGPoint(x: 0.0, y: -self.tableView.adjustedContentInset.top), animated: false)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    @objc private func toggleCatalog() {
        choosing.toggle()
        field.resignFirstResponder()
        field.text = ""
        textChanged()
    }

    private func openFavorite(_ id: String) {
        field.resignFirstResponder()
        if id == vgGhostScheduleFavoriteId {
            openScreen(vgGhostScheduleController(context: context))
            return
        }
        let parts = id.split(separator: "/", maxSplits: 2).map(String.init)
        guard parts.count == 3 else { return }
        switch parts[0] {
        case "group":
            guard let page = VadoGramSettingsPage.allCases.first(where: { String(describing: $0) == parts[1] }) else { return }
            let block = vgLayout(page).firstIndex { $0.rows.first.map { String(describing: $0) } == parts[2] }
            openScreen(sgSettingsPageController(context: context, page: page, subBlock: block))
        case "list":
            switch parts[1] {
            case "hub": vgHubTap(parts[2], context: context, controller: self)
            case "extras":
                if ["voice", "rules", "bio", "float", "location", "gradient", "gifts", "profile"].contains(parts[2]) {
                    vgExtrasTap(parts[2], context: context, controller: self)
                } else {
                    openScreen(vgMoreFeatures(context: context, favoriteFocus: id))
                }
            case "gradient": openScreen(vgGradientSettings(context: context, favoriteFocus: id))
            default: break
            }
        case "detail":
            switch parts[1] {
            case "voice": openScreen(ayuGramVoiceEffectsController(context: context, favoriteFocus: id))
            case "rules": openScreen(ayuGramNotificationRulesController(context: context, favoriteFocus: id))
            case "location": openScreen(ayuGramFakeLocationController(context: context, favoriteFocus: id))
            case "float": openScreen(ayuGramFloatingSettingsController(context: context, favoriteFocus: id))
            case "bio": openScreen(ayuGramBioNowPlayingController(context: context, favoriteFocus: id))
            case "gifts": openScreen(ayuGramFakeGiftsController(context: context, favoriteFocus: id))
            default: break
            }
        case "theme":
            if let mode = Int(parts[1]), (0...2).contains(mode) {
                vgOpenFavoriteTheme(context: context, mode: mode, id: id)
            }
        default: break
        }
    }

    private func update() {
        let lang = self.lang
        let context = self.context
        let queryWords = vgSearchWords(self.query, lang: lang)
        let all = queryWords.isEmpty
        let browsing = favorites && !choosing
        if favorites {
            manage.setImage(UIImage(systemName: choosing ? "checkmark" : "plus"), for: .normal)
            manage.accessibilityLabel = choosing ? vgT("Готово", "Done").string(lang) : vgT("Добавить в избранное", "Add to favorites").string(lang)
            field.placeholder = choosing ? vgT("Найти настройку", "Find a setting").string(lang) : vgT("Поиск в избранном", "Search favorites").string(lang)
        }
        var sections: [(title: String, rows: [Row])] = []
        func matches(_ title: String, _ crumb: String) -> Bool {
            return all || vgSearchMatches(vgSearchWords(title + " " + crumb, lang: lang), query: queryWords)
        }
        func settingRow(_ item: VGSearchIndexItem) -> Row {
            return Row(pin: item.pin, title: item.title, crumb: item.crumb, open: { [weak self] in
                if item.key == .link(.ghostSchedule) {
                    self?.openScreen(vgGhostScheduleController(context: context))
                    return
                }
                let subBlock = item.blockSize > 1 ? item.blockIndex : nil
                self?.openScreen(sgSettingsPageController(context: context, page: item.page, subBlock: subBlock, focus: AnyHashable(item.key)))
            })
        }
        func shortcut(_ item: VGFavorite) -> Row {
            return Row(pin: item.id, title: item.title, crumb: item.section, open: { [weak self] in self?.openFavorite(item.id) })
        }
        let extra = vgT("Дополнительные функции", "More features").string(lang)
        let menus = [("hub", "VGRAM", vgHubSections(lang)), ("extras", extra, vgExtrasSections(lang))]
        var links: [Row] = []
        for (scope, name, groups) in menus {
            for group in groups {
                for item in group.rows {
                    if let target = item.favorite(scope: scope, section: name, locale: lang) {
                        links.append(shortcut(target))
                    }
                }
            }
        }
        var telegramRows: [Row] = []
        if favorites || !all {
            for item in self.telegram {
                let crumb = (["Telegram"] + item.breadcrumbs).joined(separator: " › ")
                if !browsing && !matches(item.title, crumb + " " + item.alternate.joined(separator: " ")) { continue }
                let pin = "telegram/" + crumb + "/" + item.title
                telegramRows.append(Row(pin: pin, title: item.title, crumb: crumb, open: { [weak self] in
                    guard let self else { return }
                    self.field.resignFirstResponder()
                    item.open(context, self.navigationController as? NavigationController, { [weak self] controller in
                        self?.openScreen(controller)
                    }, { [weak self] controller in
                        self?.present(controller, in: .window(.root))
                    })
                }))
            }
        }
        if browsing {
            let available = self.index.map(settingRow) + links + telegramRows
            var routes: [String: Row] = [:]
            for row in available {
                if let pin = row.pin { routes[pin] = row }
            }
            var selected: [Row] = []
            for id in VGFavorite.ids {
                var row = routes[id]
                if row == nil, let saved = VGFavorite.saved(id), !id.hasPrefix("telegram/"), !id.hasPrefix("pin/") {
                    row = shortcut(saved)
                }
                if let row {
                    if matches(row.title, row.crumb) { selected.append(row) }
                } else {
                    let title = VGFavorite.saved(id)?.title ?? vgT("Недоступная настройка", "Unavailable setting").string(lang)
                    if matches(title, "") {
                        selected.append(Row(pin: id, title: title, crumb: vgT("Сейчас недоступно", "Currently unavailable").string(lang), open: {}))
                    }
                }
            }
            if !selected.isEmpty { sections.append((vgT("Избранное", "Favorites").string(lang), selected)) }
        } else if all && !choosing {
            let shortcuts: [VGRow] = [.bool(.storyStealthMode), .link(.vgThemePicker), .many(.vgAppFont), .many(.vgBubbleRadius), .bool(.vgMusicTab)]
            let rows = shortcuts.compactMap { key in
                self.index.first(where: { $0.key == key }).map(settingRow)
            }
            if !rows.isEmpty {
                sections.append((vgT("Быстрый доступ", "Quick access").string(lang), rows))
            }
        } else {
            let menuRows = links.filter { matches($0.title, $0.crumb) }
            if !menuRows.isEmpty { sections.append(("VGRAM", menuRows)) }
            var matched = all ? self.index : self.index.filter { vgSearchMatches($0.words, query: queryWords) || (queryWords.count > 1 && vgSearchMatches($0.words + $0.groupWords, query: queryWords)) }
            if matched.isEmpty {
                matched = self.index.filter { vgSearchMatches($0.groupWords, query: queryWords) }
            }
            if matched.isEmpty && menuRows.isEmpty {
                matched = AyuGramFuzzySearch.rank(self.index, query: self.query) { ($0.title, $0.words, [$0.crumb]) }
            }
            for item in matched {
                let pageTitle = i18n(item.page.titleKey, lang)
                let row = settingRow(item)
                if let last = sections.indices.last, sections[last].title == pageTitle {
                    sections[last].rows.append(row)
                } else {
                    sections.append((pageTitle, [row]))
                }
            }
            if !telegramRows.isEmpty { sections.append(("Telegram", telegramRows)) }
        }
        self.sections = sections
        if browsing && all && sections.isEmpty {
            self.hintLabel.text = vgT("Нажми «+» и выбери настройки звёздочкой. Можно также удержать нужный пункт в меню VGRAM.", "Tap + and star a setting, or hold a row in VGRAM settings.").string(lang)
        } else {
            self.hintLabel.text = sections.isEmpty && !all ? vgT("Ничего не найдено. Попробуй сократить запрос.", "No results. Try a shorter search.").string(lang) : nil
        }
        self.hintLabel.isHidden = self.hintLabel.text == nil
        if self.isViewLoaded {
            self.tableView.reloadData()
            self.layoutSearchHint()
        }
    }

    private func openScreen(_ controller: ViewController) {
        self.field.resignFirstResponder()
        (self.navigationController as? NavigationController)?.pushViewController(controller)
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return self.sections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.sections[section].rows.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return self.sections[section].title
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let theme = self.presentationData.theme
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        let row = self.sections[indexPath.section].rows[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = row.title
        content.image = vgRowIcon(for: row.title, dark: theme.overallDarkAppearance)
        content.imageProperties.tintColor = theme.list.itemAccentColor
        content.textProperties.font = .systemFont(ofSize:16,weight:.semibold)
        content.secondaryTextProperties.font = .systemFont(ofSize:13,weight:.regular)
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top:13,leading:14,bottom:13,trailing:12)
        content.secondaryText = row.crumb
        content.textToSecondaryTextVerticalPadding = 3.0
        content.textProperties.numberOfLines = 0
        content.secondaryTextProperties.numberOfLines = 0
        content.textProperties.color = theme.list.itemPrimaryTextColor
        content.secondaryTextProperties.color = theme.list.itemSecondaryTextColor
        cell.contentConfiguration = content
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.accessoryView = nil
        cell.accessoryType = .disclosureIndicator
        if let pin = row.pin {
            let active = VGFavorite.ids.contains(pin)
            let star = UIButton(type: .system)
            star.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
            star.setImage(UIImage(systemName: active ? "star.fill" : "star"), for: .normal)
            star.tintColor = active ? theme.list.itemAccentColor : theme.list.itemSecondaryTextColor
            star.accessibilityLabel = self.lang.hasPrefix("ru") ? (active ? "Убрать из избранного" : "В избранное") : (active ? "Unpin" : "Pin")
            star.addAction(UIAction { [weak self] _ in
                VGFavorite(pin, row.title, row.crumb).toggle()
                UISelectionFeedbackGenerator().selectionChanged()
                self?.update()
            }, for: .touchUpInside)
            cell.accessoryView = star
        }
        let selected = UIView()
        selected.backgroundColor = theme.list.itemHighlightedBackgroundColor
        cell.selectedBackgroundView = selected
        return cell
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = self.presentationData.theme.list.sectionHeaderTextColor
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        self.sections[indexPath.section].rows[indexPath.row].open()
    }
}

private func vgLyricsModelTitle(_ value: String, _ lang: String, short: Bool) -> String {
    switch value {
    case "tiny":
        return short ? "Whisper Tiny" : vgT("Whisper Tiny — самая быстрая (≈31 МБ)", "Whisper Tiny — fastest (≈31 MB)").string(lang)
    case "base":
        return short ? "Whisper Base" : vgT("Whisper Base — быстрая (≈60 МБ)", "Whisper Base — fast (≈60 MB)").string(lang)
    case "turbo":
        return short ? "Whisper Turbo" : vgT("Whisper Large v3 Turbo — очень точная (≈570 МБ)", "Whisper Large v3 Turbo — very accurate (≈570 MB)").string(lang)
    case "large":
        return short ? "Whisper Large v3" : vgT("Whisper Large v3 — самая лучшая (≈1,1 ГБ)", "Whisper Large v3 — the best (≈1.1 GB)").string(lang)
    case "apple":
        return short ? "iPhone" : vgT("Распознавание iPhone (Apple)", "iPhone recognition (Apple)").string(lang)
    default:
        return short ? "Whisper Small" : vgT("Whisper Small — точная (≈190 МБ)", "Whisper Small — accurate (≈190 MB)").string(lang)
    }
}
