import Foundation
import SGAppGroupIdentifier
import SGLogging

let APP_GROUP_IDENTIFIER = sgAppGroupIdentifier()

// A suite may be constructible but not writable after sideloading.
private let vgSettingsSuite:UserDefaults? = {
    guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:APP_GROUP_IDENTIFIER) != nil else { return .standard }
    return UserDefaults(suiteName:APP_GROUP_IDENTIFIER) ?? .standard
}()

public class SGSimpleSettings {
    public static let chatSwipeOptionsDidChange = Notification.Name("VGRAM.chatSwipeOptionsDidChange")
    
    public static let shared = SGSimpleSettings()
    private var ghostScheduleTimer: Timer?
    private var ghostScheduleObservers: [NSObjectProtocol] = []
    private var ghostNextBoundary: Date?
    private var ghostLastSchedule: VGRAMGhostSchedule?
    private var ghostLastManual: Set<VGRAMGhostSchedule.Feature>?
    private var ghostLastEffective: Set<VGRAMGhostSchedule.Feature>?

    private init() {
        bridgeGroupPreferences()
        setDefaultValues()
        migrate()
        migrateGhostSchedule()
        preCacheValues()
        if !Bundle.main.bundlePath.hasSuffix(".appex") {
            DispatchQueue.main.async { [weak self] in self?.observeGhostSchedule() }
        }
    }
    
    // Only explicit mod preferences are migrated. Never copy sessions or
    // database/keychain contents, or overwrite newer values in the destination.
    private func bridgeGroupPreferences() {
        guard !Bundle.main.bundlePath.hasSuffix(".appex"), let appId = Bundle.main.bundleIdentifier, let suite = vgSettingsSuite else { return }
        let prefs = UserDefaults.standard
        let destination = suite === prefs ? appId : APP_GROUP_IDENTIFIER
        let key = "vg.preferenceDomain.v1"
        let old = prefs.string(forKey:key) ?? APP_GROUP_IDENTIFIER
        guard old != destination else { prefs.set(destination,forKey:key); return }
        let current = suite.persistentDomain(forName:destination) ?? [:]
        let source = prefs.persistentDomain(forName:old) ?? [:]
        for name in SGSimpleSettings.groupDefaultValues.keys where current[name] == nil {
            if let value = source[name] { suite.set(value,forKey:name) }
        }
        prefs.set(destination,forKey:key)
    }

    private func setDefaultValues() {
        UserDefaults.standard.register(defaults: SGSimpleSettings.defaultValues)
        // Just in case group defaults will be nil
        UserDefaults.standard.register(defaults: SGSimpleSettings.groupDefaultValues)
        if let groupUserDefaults = vgSettingsSuite {
            groupUserDefaults.register(defaults: SGSimpleSettings.groupDefaultValues)
        }
    }
    
    private func migrate() {
        if !Bundle.main.bundlePath.hasSuffix(".appex"), let defaults = vgSettingsSuite {
            defaults.set(self.sendLargePhotos, forKey: Keys.sendLargePhotos.rawValue)
            defaults.set(self.outgoingPhotoQuality, forKey: Keys.outgoingPhotoQuality.rawValue)
        }
        let showRepostToStoryMigrationKey = "migrated_\(Keys.showRepostToStory.rawValue)"
        if let groupUserDefaults = vgSettingsSuite {
            if !groupUserDefaults.bool(forKey: showRepostToStoryMigrationKey) {
                self.showRepostToStoryV2 = self.showRepostToStory
                groupUserDefaults.set(true, forKey: showRepostToStoryMigrationKey)
                SGLogger.shared.log("SGSimpleSettings", "Migrated showRepostToStory. \(self.showRepostToStory) -> \(self.showRepostToStoryV2)")
            }
        } else {
            SGLogger.shared.log("SGSimpleSettings", "Unable to migrate showRepostToStory. Shared UserDefaults suite is not available for '\(APP_GROUP_IDENTIFIER)'.")
        }

        let chatListLinesMigrationKey = "migrated_\(Keys.chatListLines.rawValue)"
        if !UserDefaults.standard.bool(forKey: chatListLinesMigrationKey) {
            let legacyCompactMessagePreviewKey = "compactMessagePreview"
            if UserDefaults.standard.object(forKey: legacyCompactMessagePreviewKey) != nil {
                if UserDefaults.standard.bool(forKey: legacyCompactMessagePreviewKey) {
                    self.chatListLines = ChatListLines.one.rawValue
                }
                UserDefaults.standard.removeObject(forKey: legacyCompactMessagePreviewKey)
                SGLogger.shared.log("SGSimpleSettings", "Migrated compactMessagePreview -> chatListLines. \(self.chatListLines)")
            }
            UserDefaults.standard.set(true, forKey: chatListLinesMigrationKey)
        }
    }
    
    private func preCacheValues() {
        // let dispatchGroup = DispatchGroup()

        let tasks = [
//            { let _ = self.allChatsFolderPositionOverride },
            { let _ = self.tabBarSearchEnabled },
            { let _ = self.allChatsHidden },
            { let _ = self.hideTabBar },
            { let _ = self.bottomTabStyle },
            { let _ = self.compactChatList },
            { let _ = self.chatListLines },
            { let _ = self.compactFolderNames },
            { let _ = self.disableSwipeToRecordStory },
            { let _ = self.rememberLastFolder },
            { let _ = self.quickTranslateButton },
            { let _ = self.stickerSize },
            { let _ = self.stickerTimestamp },
            { let _ = self.hideReactions },
            { let _ = self.disableGalleryCamera },
            { let _ = self.disableSendAsButton },
            { let _ = self.disableSnapDeletionEffect },
            { let _ = self.startTelescopeWithRearCam },
            { let _ = self.hideRecordingButton },
            { let _ = self.inputToolbar },
            { let _ = self.dismissedSGSuggestions },
            { let _ = self.customAppBadge }
        ]

        tasks.forEach { task in
            DispatchQueue.global(qos: .background).async(/*group: dispatchGroup*/) {
                task()
            }
        }

        // dispatchGroup.notify(queue: DispatchQueue.main) {}
    }
    
    public func synchronizeShared() {
        if let groupUserDefaults = vgSettingsSuite {
            if !Bundle.main.bundlePath.hasSuffix(".appex"), groupUserDefaults !== UserDefaults.standard {
                for key in VGRAMGhostSchedule.preferenceKeys + ["vg.pauseUntil", Keys.storyStealthMode.rawValue] {
                    groupUserDefaults.set(UserDefaults.standard.object(forKey: key), forKey: key)
                }
            }
            groupUserDefaults.synchronize()
        }
        // Avoid publishing from inside shared's initialization/migration.
        if !Bundle.main.bundlePath.hasSuffix(".appex") {
            DispatchQueue.main.async { [weak self] in self?.refreshGhostSchedule() }
        }
    }
    
    public enum Keys: String, CaseIterable {
        case hidePhoneInSettings
        case showTabNames
        case startTelescopeWithRearCam
        case accountColorsSaturation
        case uploadSpeedBoost
        case downloadSpeedBoost
        case bottomTabStyle
        case rememberLastFolder
        case lastAccountFolders
        case localDNSForProxyHost
        case sendLargePhotos
        case outgoingPhotoQuality
        case storyStealthMode
        case canUseStealthMode
        case disableSwipeToRecordStory
        case quickTranslateButton
        case outgoingLanguageTranslation
        case hideReactions
        case showRepostToStory
        case showRepostToStoryV2
        case contextShowSelectFromUser
        case contextShowSaveToCloud
        case contextShowRestrict
        // case contextShowBan
        case contextShowHideForwardName
        case contextShowReport
        case contextShowReply
        case contextShowPin
        case contextShowSaveMedia
        case contextShowMessageReplies
        case contextShowJson
        case disableScrollToNextChannel
        case disableScrollToNextTopic
        case disableChatSwipeOptions
        case disableDeleteChatSwipeOption
        case disableGalleryCamera
        case disableGalleryCameraPreview
        case disableSendAsButton
        case disableSnapDeletionEffect
        case stickerSize
        case stickerTimestamp
        case hideRecordingButton
        case hideTabBar
        case showDC
        case showCreationDate
        case showRegDate
        case regDateCache
        case compactChatList
        case chatListLines
        case compactFolderNames
        case allChatsTitleLengthOverride
//        case allChatsFolderPositionOverride
        case allChatsHidden
        case defaultEmojisFirst
        case messageDoubleTapActionOutgoing
        case wideChannelPosts
        case forceEmojiTab
        case forceBuiltInMic
        case secondsInMessages
        case hideChannelBottomButton
        case forceSystemSharing
        case confirmCalls
        case videoPIPSwipeDirection
        case legacyNotificationsFix
        case messageFilterKeywords
        case inputToolbar
        case pinnedMessageNotifications
        case mentionsAndRepliesNotifications
        case primaryUserId
        case status
        case dismissedSGSuggestions
        case duckyAppIconAvailable
        case transcriptionBackend
        case translationBackend
        case translatorLogsExpiration
        case customAppBadge
        case canUseNY
        case nyStyle
        case wideTabBar
        case tabBarSearchEnabled
        case hideStories
        case warnOnStoriesOpen
        case showProfileId
        case sendWithReturnKey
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
        case deletedBadgeText
        case deletedBadgeColor
        case saveEditHistory
        case bypassIOSRestrictions
        case hideSponsoredMessages
        case hideBlockedUsers
    }
    
    public enum DownloadSpeedBoostValues: String, CaseIterable {
        case none
        case medium
        case maximum
    }
    
    public enum BottomTabStyleValues: String, CaseIterable {
        case telegram
        case ios
    }
    
    public enum AllChatsTitleLengthOverride: String, CaseIterable {
        case none
        case short
        case long
    }
    
    public enum AllChatsFolderPositionOverride: String, CaseIterable {
        case none
        case last
        case hidden
    }

    public enum ChatListLines: String, CaseIterable {
        case three = "3"
        case two = "2"
        case one = "1"

        public static let defaultValue: ChatListLines = .three
    }
    
    public enum MessageDoubleTapAction: String, CaseIterable {
        case `default`
        case none
        case edit
    }
    
    public enum VideoPIPSwipeDirection: String, CaseIterable {
        case up
        case down
        case none
    }

    public enum TranscriptionBackend: String, CaseIterable {
        case `default`
        case apple
    }

    public enum TranslationBackend: String, CaseIterable {
        case `default`
        case gtranslate
        case system
        // Make sure to update TranslationConfiguration
    }
        
    public enum PinnedMessageNotificationsSettings: String, CaseIterable {
        case `default`
        case silenced
        case disabled
    }
    
    public enum MentionsAndRepliesNotificationsSettings: String, CaseIterable {
        case `default`
        case silenced
        case disabled
    }

    public enum NYStyle: String, CaseIterable {
        case `default`
        case snow
        case lightning
    }
    
    public static let defaultValues: [String: Any] = [
        Keys.hidePhoneInSettings.rawValue: true,
        Keys.showTabNames.rawValue: true,
        Keys.startTelescopeWithRearCam.rawValue: false,
        Keys.accountColorsSaturation.rawValue: 100,
        Keys.uploadSpeedBoost.rawValue: false,
        Keys.downloadSpeedBoost.rawValue: DownloadSpeedBoostValues.none.rawValue,
        Keys.rememberLastFolder.rawValue: false,
        Keys.bottomTabStyle.rawValue: BottomTabStyleValues.telegram.rawValue,
        Keys.lastAccountFolders.rawValue: [:],
        Keys.localDNSForProxyHost.rawValue: false,
        Keys.sendLargePhotos.rawValue: false,
        Keys.outgoingPhotoQuality.rawValue: 70,
        Keys.storyStealthMode.rawValue: false,
        Keys.canUseStealthMode.rawValue: true,
        Keys.disableSwipeToRecordStory.rawValue: false,
        Keys.quickTranslateButton.rawValue: false,
        Keys.outgoingLanguageTranslation.rawValue: [:],
        Keys.hideReactions.rawValue: false,
        Keys.showRepostToStory.rawValue: true,
        Keys.contextShowSelectFromUser.rawValue: true,
        Keys.contextShowSaveToCloud.rawValue: true,
        Keys.contextShowRestrict.rawValue: true,
        // Keys.contextShowBan.rawValue: true,
        Keys.contextShowHideForwardName.rawValue: true,
        Keys.contextShowReport.rawValue: true,
        Keys.contextShowReply.rawValue: true,
        Keys.contextShowPin.rawValue: true,
        Keys.contextShowSaveMedia.rawValue: true,
        Keys.contextShowMessageReplies.rawValue: true,
        Keys.contextShowJson.rawValue: false,
        Keys.disableScrollToNextChannel.rawValue: false,
        Keys.disableScrollToNextTopic.rawValue: false,
        Keys.disableChatSwipeOptions.rawValue: false,
        Keys.disableDeleteChatSwipeOption.rawValue: false,
        Keys.disableGalleryCamera.rawValue: false,
        Keys.disableGalleryCameraPreview.rawValue: false,
        Keys.disableSendAsButton.rawValue: false,
        Keys.disableSnapDeletionEffect.rawValue: false,
        Keys.stickerSize.rawValue: 100,
        Keys.stickerTimestamp.rawValue: true,
        Keys.hideRecordingButton.rawValue: false,
        Keys.hideTabBar.rawValue: false,
        Keys.showDC.rawValue: false,
        Keys.showCreationDate.rawValue: true,
        Keys.showRegDate.rawValue: true,
        Keys.regDateCache.rawValue: [:],
        Keys.compactChatList.rawValue: false,
        Keys.chatListLines.rawValue: ChatListLines.defaultValue.rawValue,
        Keys.compactFolderNames.rawValue: false,
        Keys.allChatsTitleLengthOverride.rawValue: AllChatsTitleLengthOverride.none.rawValue,
//        Keys.allChatsFolderPositionOverride.rawValue: AllChatsFolderPositionOverride.none.rawValue
        Keys.allChatsHidden.rawValue: false,
        Keys.defaultEmojisFirst.rawValue: false,
        Keys.messageDoubleTapActionOutgoing.rawValue: MessageDoubleTapAction.default.rawValue,
        Keys.wideChannelPosts.rawValue: false,
        Keys.forceEmojiTab.rawValue: false,
        Keys.hideChannelBottomButton.rawValue: false,
        Keys.secondsInMessages.rawValue: false,
        Keys.forceSystemSharing.rawValue: false,
        Keys.confirmCalls.rawValue: true,
        Keys.videoPIPSwipeDirection.rawValue: VideoPIPSwipeDirection.up.rawValue,
        Keys.messageFilterKeywords.rawValue: [],
        Keys.inputToolbar.rawValue: false,
        Keys.primaryUserId.rawValue: "",
        Keys.dismissedSGSuggestions.rawValue: [],
        Keys.duckyAppIconAvailable.rawValue: true,
        Keys.transcriptionBackend.rawValue: TranscriptionBackend.default.rawValue,
        Keys.translationBackend.rawValue: TranslationBackend.default.rawValue,
        Keys.translatorLogsExpiration.rawValue: 0.0,
        Keys.customAppBadge.rawValue: "",
        Keys.canUseNY.rawValue: false,
        Keys.nyStyle.rawValue: NYStyle.default.rawValue,
        Keys.wideTabBar.rawValue: false,
        Keys.tabBarSearchEnabled.rawValue: true,
        Keys.hideStories.rawValue: false,
        Keys.warnOnStoriesOpen.rawValue: false,
        Keys.showProfileId.rawValue: true,
        Keys.sendWithReturnKey.rawValue: false,
        Keys.videoControlsInFooter.rawValue: false,
        Keys.combinedMediaViewer.rawValue: false,
    ]
    
    public static let groupDefaultValues: [String: Any] = [
        Keys.legacyNotificationsFix.rawValue: false,
        Keys.pinnedMessageNotifications.rawValue: PinnedMessageNotificationsSettings.default.rawValue,
        Keys.mentionsAndRepliesNotifications.rawValue: MentionsAndRepliesNotificationsSettings.default.rawValue,
        // MARK: Swiftgram Mod — Pro unlocked
        Keys.status.rawValue: 2,
        // MARK: Swiftgram Mod — anti-revoke + unrestricted saving on by default
        Keys.keepDeletedMessages.rawValue: true,
        Keys.ignoreProtectedContent.rawValue: true,
        Keys.ghostReadReceipts.rawValue: false,
        Keys.ghostTyping.rawValue: false,
        Keys.ghostOnlineStatus.rawValue: false,
        Keys.stealthViewOnce.rawValue: true,
        Keys.showDeletedBadge.rawValue: true,
        Keys.deletedBadgeText.rawValue: "deleted",
        Keys.deletedBadgeColor.rawValue: "red",
        Keys.saveEditHistory.rawValue: true,
        Keys.bypassIOSRestrictions.rawValue: false,
        Keys.hideSponsoredMessages.rawValue: false,
        Keys.hideBlockedUsers.rawValue: true,
        Keys.showRepostToStoryV2.rawValue: true,
        Keys.hideAccountInNotifications.rawValue: false,
    ]
    
    @UserDefault(key: Keys.hidePhoneInSettings.rawValue)
    public var hidePhoneInSettings: Bool
    
    @UserDefault(key: Keys.showTabNames.rawValue)
    public var showTabNames: Bool
    
    @UserDefault(key: Keys.startTelescopeWithRearCam.rawValue)
    public var startTelescopeWithRearCam: Bool
    
    @UserDefault(key: Keys.accountColorsSaturation.rawValue)
    public var accountColorsSaturation: Int32
    
    @UserDefault(key: Keys.uploadSpeedBoost.rawValue)
    public var uploadSpeedBoost: Bool
    
    @UserDefault(key: Keys.downloadSpeedBoost.rawValue)
    public var downloadSpeedBoost: String
    
    @UserDefault(key: Keys.rememberLastFolder.rawValue)
    public var rememberLastFolder: Bool
    
    // Disabled while Telegram is migrating to Glass
    // @UserDefault(key: Keys.bottomTabStyle.rawValue)
    public var bottomTabStyle: String {
        set {}
        get {
            return BottomTabStyleValues.ios.rawValue
        }
    }
    
    public var lastAccountFolders = UserDefaultsBackedDictionary<String, Int32>(userDefaultsKey: Keys.lastAccountFolders.rawValue, threadSafe: false)
    
    @UserDefault(key: Keys.localDNSForProxyHost.rawValue)
    public var localDNSForProxyHost: Bool
    
    @UserDefault(key: Keys.sendLargePhotos.rawValue)
    public var sendLargePhotos: Bool {
        didSet { vgSettingsSuite?.set(self.sendLargePhotos, forKey: Keys.sendLargePhotos.rawValue) }
    }
    
    @UserDefault(key: Keys.outgoingPhotoQuality.rawValue)
    public var outgoingPhotoQuality: Int32 {
        didSet { vgSettingsSuite?.set(self.outgoingPhotoQuality, forKey: Keys.outgoingPhotoQuality.rawValue) }
    }

    // Read fresh values across processes; extension-local defaults do not contain the app's preferences.
    public var sharePhotoSettings: (sendLargePhotos: Bool, quality: Double) {
        let defaults = vgSettingsSuite
        let large = defaults?.object(forKey: Keys.sendLargePhotos.rawValue) as? Bool ?? false
        let quality = defaults?.object(forKey: Keys.outgoingPhotoQuality.rawValue) as? NSNumber
        return (large, Double(min(100, max(0, quality?.intValue ?? 70))) / 100.0)
    }

    @UserDefault(key: Keys.hideStories.rawValue)
    public var hideStories: Bool

    @UserDefault(key: Keys.warnOnStoriesOpen.rawValue)
    public var warnOnStoriesOpen: Bool
    
    // Read at the point of use. Import and reset also write this key directly.
    public var storyStealthMode: Bool {
        get { self.ghostPreferences.bool(forKey: Keys.storyStealthMode.rawValue) }
        set { self.setManualGhostFeature(.stories, enabled: newValue) }
    }
    
    @UserDefault(key: Keys.canUseStealthMode.rawValue)
    public var canUseStealthMode: Bool    
    
    @UserDefault(key: Keys.disableSwipeToRecordStory.rawValue)
    public var disableSwipeToRecordStory: Bool   
    
    @UserDefault(key: Keys.quickTranslateButton.rawValue)
    public var quickTranslateButton: Bool
    
    public var outgoingLanguageTranslation = UserDefaultsBackedDictionary<String, String>(userDefaultsKey: Keys.outgoingLanguageTranslation.rawValue, threadSafe: false)
    
    @UserDefault(key: Keys.hideReactions.rawValue)
    public var hideReactions: Bool

    // @available(*, deprecated, message: "Use showRepostToStoryV2 instead")
    @UserDefault(key: Keys.showRepostToStory.rawValue)
    public var showRepostToStory: Bool

    @UserDefault(key: Keys.showRepostToStoryV2.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var showRepostToStoryV2: Bool

    @UserDefault(key: Keys.contextShowRestrict.rawValue)
    public var contextShowRestrict: Bool

    /*@UserDefault(key: Keys.contextShowBan.rawValue)
    public var contextShowBan: Bool*/

    @UserDefault(key: Keys.contextShowSelectFromUser.rawValue)
    public var contextShowSelectFromUser: Bool

    @UserDefault(key: Keys.contextShowSaveToCloud.rawValue)
    public var contextShowSaveToCloud: Bool

    @UserDefault(key: Keys.contextShowHideForwardName.rawValue)
    public var contextShowHideForwardName: Bool

    @UserDefault(key: Keys.contextShowReport.rawValue)
    public var contextShowReport: Bool

    @UserDefault(key: Keys.contextShowReply.rawValue)
    public var contextShowReply: Bool

    @UserDefault(key: Keys.contextShowPin.rawValue)
    public var contextShowPin: Bool

    @UserDefault(key: Keys.contextShowSaveMedia.rawValue)
    public var contextShowSaveMedia: Bool

    @UserDefault(key: Keys.contextShowMessageReplies.rawValue)
    public var contextShowMessageReplies: Bool
    
    @UserDefault(key: Keys.contextShowJson.rawValue)
    public var contextShowJson: Bool
    
    @UserDefault(key: Keys.disableScrollToNextChannel.rawValue)
    public var disableScrollToNextChannel: Bool

    @UserDefault(key: Keys.disableScrollToNextTopic.rawValue)
    public var disableScrollToNextTopic: Bool

    @UserDefault(key: Keys.disableChatSwipeOptions.rawValue)
    public var disableChatSwipeOptions: Bool

    @UserDefault(key: Keys.disableDeleteChatSwipeOption.rawValue)
    public var disableDeleteChatSwipeOption: Bool

    @UserDefault(key: Keys.disableGalleryCamera.rawValue)
    public var disableGalleryCamera: Bool

    @UserDefault(key: Keys.disableGalleryCameraPreview.rawValue)
    public var disableGalleryCameraPreview: Bool

    @UserDefault(key: Keys.disableSendAsButton.rawValue)
    public var disableSendAsButton: Bool

    @UserDefault(key: Keys.disableSnapDeletionEffect.rawValue)
    public var disableSnapDeletionEffect: Bool
    
    @UserDefault(key: Keys.stickerSize.rawValue)
    public var stickerSize: Int32
    
    @UserDefault(key: Keys.stickerTimestamp.rawValue)
    public var stickerTimestamp: Bool    

    @UserDefault(key: Keys.hideRecordingButton.rawValue)
    public var hideRecordingButton: Bool
    
    @UserDefault(key: Keys.hideTabBar.rawValue)
    public var hideTabBar: Bool

    @UserDefault(key: Keys.showProfileId.rawValue)
    public var showProfileId: Bool
    
    @UserDefault(key: Keys.showDC.rawValue)
    public var showDC: Bool
    
    @UserDefault(key: Keys.showCreationDate.rawValue)
    public var showCreationDate: Bool

    @UserDefault(key: Keys.showRegDate.rawValue)
    public var showRegDate: Bool

    public var regDateCache = UserDefaultsBackedDictionary<String, Data>(userDefaultsKey: Keys.regDateCache.rawValue, threadSafe: false)
    
    @UserDefault(key: Keys.compactChatList.rawValue)
    public var compactChatList: Bool

    @UserDefault(key: Keys.chatListLines.rawValue)
    public var chatListLines: String

    @UserDefault(key: Keys.compactFolderNames.rawValue)
    public var compactFolderNames: Bool
    
    @UserDefault(key: Keys.allChatsTitleLengthOverride.rawValue)
    public var allChatsTitleLengthOverride: String
//    
//    @UserDefault(key: Keys.allChatsFolderPositionOverride.rawValue)
//    public var allChatsFolderPositionOverride: String
    @UserDefault(key: Keys.allChatsHidden.rawValue)
    public var allChatsHidden: Bool

    @UserDefault(key: Keys.defaultEmojisFirst.rawValue)
    public var defaultEmojisFirst: Bool
    
    @UserDefault(key: Keys.messageDoubleTapActionOutgoing.rawValue)
    public var messageDoubleTapActionOutgoing: String
    
    @UserDefault(key: Keys.wideChannelPosts.rawValue)
    public var wideChannelPosts: Bool

    @UserDefault(key: Keys.forceEmojiTab.rawValue)
    public var forceEmojiTab: Bool
    
    @UserDefault(key: Keys.forceBuiltInMic.rawValue)
    public var forceBuiltInMic: Bool
    
    @UserDefault(key: Keys.secondsInMessages.rawValue)
    public var secondsInMessages: Bool
    
    @UserDefault(key: Keys.hideChannelBottomButton.rawValue)
    public var hideChannelBottomButton: Bool

    @UserDefault(key: Keys.forceSystemSharing.rawValue)
    public var forceSystemSharing: Bool

    @UserDefault(key: Keys.confirmCalls.rawValue)
    public var confirmCalls: Bool
    
    @UserDefault(key: Keys.videoPIPSwipeDirection.rawValue)
    public var videoPIPSwipeDirection: String

    @UserDefault(key: Keys.legacyNotificationsFix.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var legacyNotificationsFix: Bool
    
    @UserDefault(key: Keys.status.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var status: Int64

    public var ephemeralStatus: Int64 = 2 // MARK: Swiftgram Mod — Pro unlocked

    // MARK: Swiftgram Mod
    @UserDefault(key: Keys.keepDeletedMessages.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var keepDeletedMessages: Bool

    @UserDefault(key: Keys.ignoreProtectedContent.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var ignoreProtectedContent: Bool

    // These four controls have retained manual values. The enabled schedule
    // decides their effective values without changing those preferences.
    public var ghostReadReceipts: Bool {
        get { self.isGhostEffectivelyEnabled(.readReceipts) }
        set { self.setManualGhostFeature(.readReceipts, enabled: newValue) }
    }
    public var ghostTyping: Bool {
        get { self.isGhostEffectivelyEnabled(.typing) }
        set { self.setManualGhostFeature(.typing, enabled: newValue) }
    }
    public var ghostOnlineStatus: Bool {
        get { self.isGhostEffectivelyEnabled(.online) }
        set { self.setManualGhostFeature(.online, enabled: newValue) }
    }

    @UserDefault(key: Keys.stealthViewOnce.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var stealthViewOnce: Bool

    @UserDefault(key: Keys.showDeletedBadge.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var showDeletedBadge: Bool

    @UserDefault(key: Keys.deletedBadgeText.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var deletedBadgeText: String

    @UserDefault(key: Keys.deletedBadgeColor.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var deletedBadgeColor: String

    @UserDefault(key: Keys.saveEditHistory.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var saveEditHistory: Bool

    @UserDefault(key: Keys.bypassIOSRestrictions.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var bypassIOSRestrictions: Bool

    @UserDefault(key: Keys.hideSponsoredMessages.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var hideSponsoredMessages: Bool

    @UserDefault(key: Keys.hideBlockedUsers.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var hideBlockedUsers: Bool
    
    @UserDefault(key: Keys.messageFilterKeywords.rawValue)
    public var messageFilterKeywords: [String]
    
    @UserDefault(key: Keys.inputToolbar.rawValue)
    public var inputToolbar: Bool

    @UserDefault(key: Keys.sendWithReturnKey.rawValue)
    public var sendWithReturnKey: Bool
    
    @UserDefault(key: Keys.pinnedMessageNotifications.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var pinnedMessageNotifications: String
    
    @UserDefault(key: Keys.mentionsAndRepliesNotifications.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var mentionsAndRepliesNotifications: String
    
    @UserDefault(key: Keys.primaryUserId.rawValue)
    public var primaryUserId: String

    @UserDefault(key: Keys.dismissedSGSuggestions.rawValue)
    public var dismissedSGSuggestions: [String]

    @UserDefault(key: Keys.duckyAppIconAvailable.rawValue)
    public var duckyAppIconAvailable: Bool

    @UserDefault(key: Keys.transcriptionBackend.rawValue)
    public var transcriptionBackend: String

    @UserDefault(key: Keys.translationBackend.rawValue)
    public var translationBackend: String

    @UserDefault(key: Keys.translatorLogsExpiration.rawValue)
    private var translatorLogsExpiration: Double

    public var translatorLogsEnabled: Bool {
        if self.translatorLogsExpiration > Date().timeIntervalSince1970 {
            return true
        }
        if self.translatorLogsExpiration != 0.0 {
            self.translatorLogsExpiration = 0.0
        }
        return false
    }

    public func setTranslatorLogsEnabled(_ enabled: Bool) {
        self.translatorLogsExpiration = enabled ? Date().addingTimeInterval(24.0 * 60.0 * 60.0).timeIntervalSince1970 : 0.0
    }

    @UserDefault(key: Keys.customAppBadge.rawValue)
    public var customAppBadge: String

    @UserDefault(key: Keys.canUseNY.rawValue)
    public var canUseNY: Bool

    @UserDefault(key: Keys.nyStyle.rawValue)
    public var nyStyle: String

    @UserDefault(key: Keys.wideTabBar.rawValue)
    public var wideTabBar: Bool
    
    @UserDefault(key: Keys.tabBarSearchEnabled.rawValue)
    public var tabBarSearchEnabled: Bool

    @UserDefault(key: Keys.videoControlsInFooter.rawValue)
    public var videoControlsInFooter: Bool

    @UserDefault(key: Keys.combinedMediaViewer.rawValue)
    public var combinedMediaViewer: Bool

    @UserDefault(key: Keys.hideAccountInNotifications.rawValue, userDefaults: vgSettingsSuite ?? .standard)
    public var hideAccountInNotifications: Bool
}

extension SGSimpleSettings {
    private var ghostPreferences: UserDefaults {
        return Bundle.main.bundlePath.hasSuffix(".appex") ? (vgSettingsSuite ?? .standard) : .standard
    }

    private func key(for feature: VGRAMGhostSchedule.Feature) -> String {
        switch feature {
        case .readReceipts: return Keys.ghostReadReceipts.rawValue
        case .typing: return Keys.ghostTyping.rawValue
        case .online: return Keys.ghostOnlineStatus.rawValue
        case .stories: return Keys.storyStealthMode.rawValue
        }
    }

    public func isGhostManuallyEnabled(_ feature: VGRAMGhostSchedule.Feature) -> Bool {
        let defaults = feature == .stories ? self.ghostPreferences : (vgSettingsSuite ?? .standard)
        return defaults.bool(forKey: self.key(for: feature))
    }

    public var manualGhostFeatures: Set<VGRAMGhostSchedule.Feature> {
        return Set(VGRAMGhostSchedule.Feature.allCases.filter { self.isGhostManuallyEnabled($0) })
    }

    private func writeManualGhostFeature(_ feature: VGRAMGhostSchedule.Feature, enabled: Bool) {
        let defaults = feature == .stories ? self.ghostPreferences : (vgSettingsSuite ?? .standard)
        defaults.set(enabled, forKey: self.key(for: feature))
    }

    public func setManualGhostFeature(_ feature: VGRAMGhostSchedule.Feature, enabled: Bool) {
        self.writeManualGhostFeature(feature, enabled: enabled)
        self.synchronizeShared()
    }

    public var ghostSchedule: VGRAMGhostSchedule {
        get { return VGRAMGhostSchedule.load(defaults: self.ghostPreferences, manualFeatures: self.manualGhostFeatures) }
        set {
            var schedule = newValue
            schedule.pausedUntil = nil
            schedule.save(defaults: self.ghostPreferences)
            self.synchronizeShared()
        }
    }

    private func isGhostEffectivelyEnabled(_ feature: VGRAMGhostSchedule.Feature) -> Bool {
        let prefs = self.ghostPreferences
        // This path is used by read/typing/presence controls frequently. Avoid
        // allocating a schedule or querying Calendar at all in manual mode.
        guard prefs.string(forKey: "vg.schedule") == "on" else { return self.isGhostManuallyEnabled(feature) }
        let schedule = VGRAMGhostSchedule.load(defaults: prefs)
        return schedule.features.contains(feature) && schedule.isActive()
    }

    public var effectiveGhostFeatures: Set<VGRAMGhostSchedule.Feature> {
        let prefs = self.ghostPreferences
        guard prefs.string(forKey: "vg.schedule") == "on" else { return self.manualGhostFeatures }
        let schedule = VGRAMGhostSchedule.load(defaults: prefs)
        return schedule.isActive() ? schedule.features : []
    }

    public var isGhostModeActive: Bool {
        let schedule = self.ghostSchedule
        if schedule.enabled { return schedule.isActive() && !schedule.features.isEmpty }
        return self.manualGhostFeatures == VGRAMGhostSchedule.allFeatures
    }

    // Deliberately switching the master is a return to manual mode. The
    // schedule's times/days/profile remain saved for the next enable.
    public func setGhostMode(_ enabled: Bool) {
        var schedule = self.ghostSchedule
        if schedule.enabled || schedule.pausedUntil != nil {
            schedule.enabled = false
            schedule.pausedUntil = nil
            schedule.save(defaults: self.ghostPreferences)
        }
        for feature in VGRAMGhostSchedule.Feature.allCases {
            self.writeManualGhostFeature(feature, enabled: enabled)
        }
        self.synchronizeShared()
    }

    public var vgScheduledGhost: Bool {
        let schedule = self.ghostSchedule
        return !schedule.features.isEmpty && schedule.isActive()
    }
    public var isStealthModeEnabled: Bool {
        // This local preference is independent of Telegram's timed stealth mode.
        return self.isGhostEffectivelyEnabled(.stories)
    }

    private func migrateGhostSchedule() {
        guard !Bundle.main.bundlePath.hasSuffix(".appex") else { return }
        let defaults = self.ghostPreferences
        if defaults.string(forKey: "vg.schedule") == "on" &&
            (defaults.object(forKey: "vg.scheduleDays") == nil || defaults.object(forKey: "vg.scheduleFeatures") == nil) {
            // Existing schedules used every day and all four standard features.
            VGRAMGhostSchedule.load(defaults: defaults, manualFeatures: self.manualGhostFeatures).save(defaults: defaults)
            self.synchronizeShared()
        }
    }

    private func observeGhostSchedule() {
        guard Thread.isMainThread, self.ghostScheduleObservers.isEmpty else { return }
        let names: [Notification.Name] = [UserDefaults.didChangeNotification,
            Notification.Name("UIApplicationDidBecomeActiveNotification"),
            Notification.Name("UIApplicationSignificantTimeChangeNotification"),
            Notification.Name.NSSystemTimeZoneDidChange,
            Notification.Name("NSSystemClockDidChangeNotification"),
            Notification.Name.NSCalendarDayChanged]
        self.ghostScheduleObservers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshGhostSchedule(forceTiming: name != UserDefaults.didChangeNotification)
            }
        }
        self.refreshGhostSchedule()
    }

    /// The getters stay live even if iOS suspends the app across a boundary.
    /// This timer simply refreshes existing visible controls at that boundary.
    public func refreshGhostSchedule(forceTiming: Bool = false) {
        guard !Bundle.main.bundlePath.hasSuffix(".appex") else { return }
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.refreshGhostSchedule(forceTiming: forceTiming) }
            return
        }
        let schedule = self.ghostSchedule
        let manual = self.manualGhostFeatures
        let now = Date()
        let effective = schedule.effectiveFeatures(manual: manual, at: now)
        let configChanged = schedule != self.ghostLastSchedule
        let changed = configChanged || manual != self.ghostLastManual || effective != self.ghostLastEffective
        self.ghostLastSchedule = schedule
        self.ghostLastManual = manual
        self.ghostLastEffective = effective
        if changed || forceTiming { NotificationCenter.default.post(name: VGRAMGhostSchedule.didChange, object: nil) }
        if changed { NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil) }
        guard forceTiming || configChanged || (self.ghostNextBoundary.map({ $0 <= now }) ?? false) else { return }
        let next = schedule.nextTransition(after: now)
        if forceTiming || next != self.ghostNextBoundary || (next != nil && self.ghostScheduleTimer?.isValid != true) {
            self.ghostScheduleTimer?.invalidate()
            self.ghostScheduleTimer = nil
            self.ghostNextBoundary = next
            if let next {
                let timer = Timer(timeInterval: max(0.05, next.timeIntervalSinceNow), repeats: false) { [weak self] _ in
                    self?.ghostNextBoundary = nil
                    self?.refreshGhostSchedule(forceTiming: true)
                }
                self.ghostScheduleTimer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        }
    }

    public static func makeOutgoingLanguageTranslationKey(accountId: Int64, peerId: Int64) -> String {
        return "\(accountId):\(peerId)"
    }
}

extension SGSimpleSettings {
    public var translationBackendEnum: SGSimpleSettings.TranslationBackend {
        return TranslationBackend(rawValue: translationBackend) ?? .default
    }
    
    public var transcriptionBackendEnum: SGSimpleSettings.TranscriptionBackend {
        return TranscriptionBackend(rawValue: transcriptionBackend) ?? .default
    }
}

extension SGSimpleSettings {
    public var isNYEnabled: Bool {
        return canUseNY && NYStyle(rawValue: nyStyle) != .default
    }
}

public func getSGDownloadPartSize(_ default: Int64, fileSize: Int64?) -> Int64 {
    let currentDownloadSetting = SGSimpleSettings.shared.downloadSpeedBoost
    // Increasing chunk size for small files make it worse in terms of overall download performance
    let smallFileSizeThreshold = 1 * 1024 * 1024 // 1 MB
    switch (currentDownloadSetting) {
        case SGSimpleSettings.DownloadSpeedBoostValues.medium.rawValue:
            if let fileSize, fileSize <= smallFileSizeThreshold {
                return `default`
            }
            return 512 * 1024
        case SGSimpleSettings.DownloadSpeedBoostValues.maximum.rawValue:
            if let fileSize, fileSize <= smallFileSizeThreshold {
                return `default`
            }
            return 1024 * 1024
        default:
            return `default`
    }
}

public func getSGMaxPendingParts(_ default: Int) -> Int {
    let currentDownloadSetting = SGSimpleSettings.shared.downloadSpeedBoost
    switch (currentDownloadSetting) {
        case SGSimpleSettings.DownloadSpeedBoostValues.medium.rawValue:
            return 8
        case SGSimpleSettings.DownloadSpeedBoostValues.maximum.rawValue:
            return 12
        default:
            return `default`
    }
}

public func sgUseShortAllChatsTitle(_ default: Bool) -> Bool {
    let currentOverride = SGSimpleSettings.shared.allChatsTitleLengthOverride
    switch (currentOverride) {
        case SGSimpleSettings.AllChatsTitleLengthOverride.short.rawValue:
            return true
        case SGSimpleSettings.AllChatsTitleLengthOverride.long.rawValue:
            return false
        default:
            return `default`
    }
}
