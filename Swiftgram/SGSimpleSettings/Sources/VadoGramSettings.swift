// MARK: VadoGram — settings for the features ported from other open-source Telegram iOS forks.
import Foundation

/// Stand-in for AyuGram's settings store: the ported AyuGram code posts this notification when a
/// setting changes. VadoGram keeps the settings themselves in `VadoGramSettings` and UserDefaults.
public enum AyuGramSettings {
    public static let didChange = Notification.Name("VadoGram.Settings.didChange")
}

public enum VadoGramSettings {
    private static func bool(_ key: String, _ defaultValue: Bool) -> Bool {
        return UserDefaults.standard.object(forKey: key) as? Bool ?? defaultValue
    }
    private static func set(_ key: String, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: key)
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }

    /// Don't tell the other side about screenshots in secret chats and of their timed media (idea from ViboGram). Off by default.
    public static var hideSecretScreenshots: Bool {
        get { return bool("vadogram.hideSecretScreenshots", false) }
        set { set("vadogram.hideSecretScreenshots", newValue) }
    }

    /// MARK: VGram — features from AyuGram (mapix). Each off by default unless noted.
    public static var dimDeletedMessages: Bool {
        get { return bool("vadogram.dimDeleted", false) }
        set { set("vadogram.dimDeleted", newValue) }
    }
    public static var hideGreetingSticker: Bool {
        get { return bool("vadogram.hideGreetingSticker", false) }
        set { set("vadogram.hideGreetingSticker", newValue) }
    }
    public static var disableHiddenLinkWarning: Bool {
        get { return bool("vadogram.disableHiddenLinkWarning", false) }
        set { set("vadogram.disableHiddenLinkWarning", newValue) }
    }
    public static var confirmStickers: Bool {
        get { return bool("vadogram.confirmStickers", false) }
        set { set("vadogram.confirmStickers", newValue) }
    }
    public static var confirmGifs: Bool {
        get { return bool("vadogram.confirmGifs", false) }
        set { set("vadogram.confirmGifs", newValue) }
    }
    public static var readOnSend: Bool {
        get { return bool("vadogram.readOnSend", false) }
        set { set("vadogram.readOnSend", newValue) }
    }
    /// MARK: VGRAM — part of «Читать чат при ответе»: a reaction you put also marks the chat read
    public static var readOnReaction: Bool {
        get { return bool("vadogram.readOnReaction", false) }
        set { set("vadogram.readOnReaction", newValue) }
    }
    public static var offlineAfterSending: Bool {
        get { return bool("vadogram.offlineAfterSending", true) }
        set { set("vadogram.offlineAfterSending", newValue) }
    }
    /// MARK: VGram — features from BananaGram (decoder-dev). Off by default.
    public static var disableCallRating: Bool {
        get { return bool("vadogram.disableCallRating", false) }
        set { set("vadogram.disableCallRating", newValue) }
    }
    public static var disableProfileMusicAutoplay: Bool {
        get { return bool("vadogram.disableProfileMusicAutoplay", false) }
        set { set("vadogram.disableProfileMusicAutoplay", newValue) }
    }
    public static var hideGiftButton: Bool {
        get { return bool("vadogram.hideGiftButton", false) }
        set { set("vadogram.hideGiftButton", newValue) }
    }
    public static var confirmUnpin: Bool {
        get { return bool("vadogram.confirmUnpin", false) }
        set { set("vadogram.confirmUnpin", newValue) }
    }
    /// MARK: VGram — stop words (AorusGram idea, own code): incoming messages holding one of them are dimmed.
    public static var stopWords: String {
        get { return UserDefaults.standard.string(forKey: "vadogram.stopWords") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "vadogram.stopWords"); NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil) }
    }
    public static var stopWordList: [String] {
        return stopWords.components(separatedBy: CharacterSet(charactersIn: ",\n")).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
    }
    /// MARK: VGram — send a gallery video as a round video (from AyuGram by mapix). On by default.
    public static var roundFromGallery: Bool {
        get { return bool("vadogram.roundFromGallery", true) }
        set { set("vadogram.roundFromGallery", newValue) }
    }

    public static var hideViaBot: Bool {
        get { return bool("vadogram.hideViaBot", false) }
        set { set("vadogram.hideViaBot", newValue) }
    }

    public static var exactCounters: Bool {
        get { return bool("vadogram.exactCounters", false) }
        set { set("vadogram.exactCounters", newValue) }
    }

    public static var revealSpoilers: Bool {
        get { return bool("vadogram.revealSpoilers", false) }
        set { set("vadogram.revealSpoilers", newValue) }
    }

    public static var hideBirthdays: Bool {
        get { return bool("vadogram.hideBirthdays", false) }
        set { set("vadogram.hideBirthdays", newValue) }
    }

    /// MARK: VGRAM — a chat opens at its last message instead of the first unread one (item 235)
    public static var openChatAtBottom: Bool {
        get { return bool("vadogram.openChatAtBottom", false) }
        set { set("vadogram.openChatAtBottom", newValue) }
    }

    public static var hideSimilarChannels: Bool {
        get { return bool("vadogram.hideSimilarChannels", false) }
        set { set("vadogram.hideSimilarChannels", newValue) }
    }

    public static var pauseMediaInBackground: Bool {
        get { return bool("vadogram.pauseMediaInBackground", false) }
        set { set("vadogram.pauseMediaInBackground", newValue) }
    }

    public static var cleanLinks: Bool {
        get { return bool("vadogram.cleanLinks", false) }
        set { set("vadogram.cleanLinks", newValue) }
    }

    public static var hideProxySponsor: Bool {
        get { return bool("vadogram.hideProxySponsor", false) }
        set { set("vadogram.hideProxySponsor", newValue) }
    }

    public static var hideArchive: Bool {
        get { return bool("vadogram.hideArchive", false) }
        set { set("vadogram.hideArchive", newValue) }
    }

    public static var hideFolderBadges: Bool {
        get { return bool("vadogram.hideFolderBadges", false) }
        set { set("vadogram.hideFolderBadges", newValue) }
    }

    public static var hideServiceMessages: Bool {
        get { return bool("vadogram.hideServiceMessages", false) }
        set { set("vadogram.hideServiceMessages", newValue) }
    }

    public static var doubleTapCopy: Bool {
        get { return bool("vadogram.doubleTapCopy", false) }
        set { set("vadogram.doubleTapCopy", newValue) }
    }

    public static var hideConnectingTitle: Bool {
        get { return bool("vadogram.hideConnectingTitle", false) }
        set { set("vadogram.hideConnectingTitle", newValue) }
    }

    public static var hideEmojiStatuses: Bool {
        get { return bool("vadogram.hideEmojiStatuses", false) }
        set { set("vadogram.hideEmojiStatuses", newValue) }
    }

    public static var hideTelegramAI: Bool {
        get { return bool("vadogram.hideTelegramAI", false) }
        set { set("vadogram.hideTelegramAI", newValue) }
    }

    public static var hideShareButton: Bool {
        get { return bool("vadogram.hideShareButton", false) }
        set { set("vadogram.hideShareButton", newValue) }
    }

    public static var prefetchAllMedia: Bool {
        get { return bool("vadogram.prefetchAllMedia", true) }
        set { set("vadogram.prefetchAllMedia", newValue) }
    }

    public static var hashtagSearchInChat: Bool {
        get { return bool("vadogram.hashtagSearchInChat", false) }
        set { set("vadogram.hashtagSearchInChat", newValue) }
    }

    public static var localEditMenu: Bool {
        get { return bool("vadogram.localEditMenu", false) }
        set { set("vadogram.localEditMenu", newValue) }
    }

    public static var squareAvatars: Bool {
        get { return bool("vadogram.squareAvatars", false) }
        set { set("vadogram.squareAvatars", newValue) }
    }

    public static var mediaInfoMenu: Bool {
        get { return bool("vadogram.mediaInfoMenu", true) }
        set { set("vadogram.mediaInfoMenu", newValue) }
    }

    public static var hidePinBar: Bool {
        get { return bool("vadogram.hidePinBar", false) }
        set { set("vadogram.hidePinBar", newValue) }
    }

    public static var hidePaidReactions: Bool {
        get { return bool("vadogram.hidePaidReactions", false) }
        set { set("vadogram.hidePaidReactions", newValue) }
    }

    /// Default privacy for new paid reactions on channel posts; does not send anything.
    public static var anonymousPaidReactions: Bool {
        get { return bool("vadogram.anonymousPaidReactions", false) }
        set { set("vadogram.anonymousPaidReactions", newValue) }
    }

    public static var ignoreChatWallpapers: Bool {
        get { return bool("vadogram.ignoreChatWallpapers", false) }
        set { set("vadogram.ignoreChatWallpapers", newValue) }
    }

    public static var hideWallet: Bool {
        get { return bool("vadogram.hideWallet", false) }
        set { set("vadogram.hideWallet", newValue) }
    }

    public static var hideListTyping: Bool {
        get { return bool("vadogram.hideListTyping", false) }
        set { set("vadogram.hideListTyping", newValue) }
    }

    /// MARK: VGRAM — item 279: streamer mode also hides usernames, IDs, data centre and country — yours and everyone's
    public static var hideUsernamesAndIds: Bool {
        get { return bool("vadogram.hideUsernamesAndIds", false) }
        set { set("vadogram.hideUsernamesAndIds", newValue) }
    }

    public static var hideAllPhones: Bool {
        get { return bool("vadogram.hideAllPhones", false) }
        set { set("vadogram.hideAllPhones", newValue) }
    }

    public static var exactLastSeen: Bool {
        get { return bool("vadogram.exactLastSeen", false) }
        set { set("vadogram.exactLastSeen", newValue) }
    }

    public static var forwardDate: Bool {
        get { return bool("vadogram.forwardDate", false) }
        set { set("vadogram.forwardDate", newValue) }
    }

    public static var confirmJoin: Bool {
        get { return bool("vadogram.confirmJoin", false) }
        set { set("vadogram.confirmJoin", newValue) }
    }

    public static var stopAfterVoice: Bool {
        get { return bool("vadogram.stopAfterVoice", false) }
        set { set("vadogram.stopAfterVoice", newValue) }
    }

    public static var hideBusinessBotPanel: Bool {
        get { return bool("vadogram.hideBusinessBotPanel", false) }
        set { set("vadogram.hideBusinessBotPanel", newValue) }
    }

    public static var staticAvatars: Bool {
        get { return bool("vadogram.staticAvatars", false) }
        set { set("vadogram.staticAvatars", newValue) }
    }

    public static var rememberRoundCamera: Bool {
        get { return bool("vadogram.rememberRoundCamera", false) }
        set { set("vadogram.rememberRoundCamera", newValue) }
    }

    public static var hideStickerTime: Bool {
        get { return bool("vadogram.hideStickerTime", false) }
        set { set("vadogram.hideStickerTime", newValue) }
    }

    public static var messageIdMenu: Bool {
        get { return bool("vadogram.messageIdMenu", false) }
        set { set("vadogram.messageIdMenu", newValue) }
    }

    public static var warnSupportImpersonators: Bool {
        get { return bool("vadogram.warnSupportImpersonators", true) }
        set { set("vadogram.warnSupportImpersonators", newValue) }
    }

    public static var saveStickerMenu: Bool {
        get { return bool("vadogram.saveStickerMenu", true) }
        set { set("vadogram.saveStickerMenu", newValue) }
    }

    public static var roundTapFocus: Bool {
        get { return bool("vadogram.roundTapFocus", true) }
        set { set("vadogram.roundTapFocus", newValue) }
    }

    public static var showOwnLastSeen: Bool {
        get { return bool("vadogram.showOwnLastSeen", true) }
        set { set("vadogram.showOwnLastSeen", newValue) }
    }

    public static var noLinkPreviews: Bool {
        get { return bool("vadogram.noLinkPreviews", false) }
        set { set("vadogram.noLinkPreviews", newValue) }
    }

    public static var hideVerification: Bool {
        get { return bool("vadogram.hideVerification", false) }
        set { set("vadogram.hideVerification", newValue) }
    }

    public static var plainReplies: Bool {
        get { return bool("vadogram.plainReplies", false) }
        set { set("vadogram.plainReplies", newValue) }
    }

    public static var ghostHideTyping: Bool {
        get { return bool("vadogram.ghostHideTyping", false) }
        set { set("vadogram.ghostHideTyping", newValue) }
    }

    public static var ghostHideRecording: Bool {
        get { return bool("vadogram.ghostHideRecording", false) }
        set { set("vadogram.ghostHideRecording", newValue) }
    }

    public static var ghostHideUploading: Bool {
        get { return bool("vadogram.ghostHideUploading", false) }
        set { set("vadogram.ghostHideUploading", newValue) }
    }

    public static var hideMentionBadges: Bool {
        get { return bool("vadogram.hideMentionBadges", false) }
        set { set("vadogram.hideMentionBadges", newValue) }
    }

    public static var commaAfterMention: Bool {
        get { return bool("vadogram.commaAfterMention", false) }
        set { set("vadogram.commaAfterMention", newValue) }
    }

    public static var ghostSilentSend: Bool {
        get { return bool("vadogram.ghostSilentSend", false) }
        set { set("vadogram.ghostSilentSend", newValue) }
    }

    public static var bananaSnow: Bool {
        get { return bool("vadogram.bananaSnow", false) }
        set { set("vadogram.bananaSnow", newValue) }
    }

    public static var disableStoryCreation: Bool {
        get { return bool("vadogram.disableStoryCreation", false) }
        set { set("vadogram.disableStoryCreation", newValue) }
    }

    public static var forwardCounter: Bool {
        get { return bool("vadogram.forwardCounter", false) }
        set { set("vadogram.forwardCounter", newValue) }
    }

    public static var hideChatListSearch: Bool {
        get { return bool("vadogram.hideChatListSearch", false) }
        set { set("vadogram.hideChatListSearch", newValue) }
    }

    public static var hideReplyEmoji: Bool {
        get { return bool("vadogram.hideReplyEmoji", false) }
        set { set("vadogram.hideReplyEmoji", newValue) }
    }

    public static var avatarGlow: Bool {
        get { return bool("vadogram.avatarGlow", false) }
        set { set("vadogram.avatarGlow", newValue) }
    }

    public static var glassBubbles: Bool {
        get { return bool("vadogram.glassBubbles", false) }
        set { set("vadogram.glassBubbles", newValue) }
    }

    public static var ghostSendDelay: Bool {
        get { return bool("vadogram.ghostSendDelay", false) }
        set { set("vadogram.ghostSendDelay", newValue) }
    }

    public static var dimAdPosts: Bool {
        get { return bool("vadogram.dimAdPosts", false) }
        set { set("vadogram.dimAdPosts", newValue) }
    }

    public static var confirmTelegramLinks: Bool {
        get { return bool("vadogram.confirmTelegramLinks", false) }
        set { set("vadogram.confirmTelegramLinks", newValue) }
    }

    public static var avatarGlowFromPhoto: Bool {
        get { return bool("vadogram.avatarGlowFromPhoto", true) }
        set { set("vadogram.avatarGlowFromPhoto", newValue) }
    }

    /// Seconds a ghost-mode message is scheduled ahead (VGram). Automatic, as in AyuGram (12 s): the user asked for no
    /// manual choice, so an older stored value is ignored.
    public static var ghostSendDelaySeconds: Int {
        get {
            return 12
        }
        set { UserDefaults.standard.set(newValue, forKey: "vadogram.ghostSendDelaySeconds") }
    }

    public static var islandLabel: Bool {
        get { return bool("vadogram.islandLabel", true) }
        set { set("vadogram.islandLabel", newValue) }
    }

    public static var bubbleGradient: Bool {
        get { return bool("vadogram.bubbleGradient", false) }
        set { set("vadogram.bubbleGradient", newValue) }
    }

    public static var bubbleGlow: Bool {
        get { return bool("vadogram.bubbleGlow", false) }
        set { set("vadogram.bubbleGlow", newValue) }
    }

    public static var hideForeignAgentLabel: Bool {
        get { return bool("vadogram.hideForeignAgentLabel", false) }
        set { set("vadogram.hideForeignAgentLabel", newValue) }
    }

    public static var alwaysSilentSend: Bool {
        get { return bool("vadogram.alwaysSilentSend", false) }
        set { set("vadogram.alwaysSilentSend", newValue) }
    }

    public static let updateCheck = true

    public static var particlesChatList: Bool {
        get { return bool("vadogram.particlesChatList", true) }
        set { set("vadogram.particlesChatList", newValue) }
    }

    public static var particlesChats: Bool {
        get { return bool("vadogram.particlesChats", true) }
        set { set("vadogram.particlesChats", newValue) }
    }

    public static var activityButton: Bool {
        get { return bool("vadogram.activityButton", true) }
        set { set("vadogram.activityButton", newValue) }
    }

    public static var itemGlow: Bool {
        get { return bool("vadogram.itemGlow", false) }
        set { set("vadogram.itemGlow", newValue) }
    }

    public static var bubbleOutline: Bool {
        get { return bool("vadogram.bubbleOutline", false) }
        set { set("vadogram.bubbleOutline", newValue) }
    }

    public static var haptics: Bool {
        get { return bool("vadogram.haptics", false) }
        set { set("vadogram.haptics", newValue) }
    }

    public static var liveBackground: Bool {
        get { return bool("vadogram.liveBackground", false) }
        set { set("vadogram.liveBackground", newValue) }
    }

    public static var particlesTilt: Bool {
        get { return bool("vadogram.particlesTilt", false) }
        set { set("vadogram.particlesTilt", newValue) }
    }

    public static var messageShot: Bool {
        get { return bool("vadogram.messageShot", true) }
        set { set("vadogram.messageShot", newValue) }
    }

    public static var bookmarks: Bool {
        get { return bool("vadogram.bookmarksMenuEnabled", true) }
        set { set("vadogram.bookmarksMenuEnabled", newValue) }
    }

    public static var roundInstantSwitch: Bool {
        get { return bool("vadogram.roundInstantSwitch", false) }
        set { set("vadogram.roundInstantSwitch", newValue) }
    }

    public static var recordCalls: Bool {
        get { return bool("vadogram.recordCalls", false) }
        set { set("vadogram.recordCalls", newValue) }
    }

    public static var recordCallsOwnVoice: Bool {
        get { return bool("vadogram.recordCallsOwnVoice", true) }
        set { set("vadogram.recordCallsOwnVoice", newValue) }
    }

    public static var giftOrbits: Bool {
        get { return bool("vadogram.giftOrbits", true) }
        set { set("vadogram.giftOrbits", newValue) }
    }

    public static var respectMutedActivity: Bool {
        get { return bool("vadogram.respectMutedActivity", true) }
        set { set("vadogram.respectMutedActivity", newValue) }
    }

    public static var notifyDeletedEdited: Bool {
        get { return bool("vadogram.notifyDeletedEdited", true) }
        set { set("vadogram.notifyDeletedEdited", newValue) }
    }

    public static var assistantButton: Bool {
        get { return bool("vadogram.assistantButton", true) }
        set { set("vadogram.assistantButton", newValue) }
    }

    public static var avatarAccentPlaceholder: Bool {
        get { return bool("vadogram.avatarAccentPlaceholder", true) }
        set { set("vadogram.avatarAccentPlaceholder", newValue) }
    }

    public static var ghostHideListened: Bool {
        get { return bool("vadogram.ghostHideListened", false) }
        set { set("vadogram.ghostHideListened", newValue) }
    }

    public static var keepExpiredMedia: Bool {
        get { return bool("vadogram.keepExpiredMedia", true) }
        set { set("vadogram.keepExpiredMedia", newValue) }
    }

    public static var keepOwnDeleted: Bool {
        get { return bool("vadogram.keepOwnDeleted", true) }
        set { set("vadogram.keepOwnDeleted", newValue) }
    }

    public static var keepExpiredStories: Bool {
        get { return bool("vadogram.keepExpiredStories", true) }
        set { set("vadogram.keepExpiredStories", newValue) }
    }

    /// MARK: VGram — item 249: a story that its author deleted (one this phone had already loaded) stays in their chat
    /// and in the deleted log as «Удалено: История». Off by default.
    /// item 277: stories that vanish before 24 hours (blocked, hidden, deleted); on by default
    public static var keepHiddenStories: Bool {
        get { return bool("vadogram.keepHiddenStories", true) }
        set { set("vadogram.keepHiddenStories", newValue) }
    }

    public static var keepDeletedStories: Bool {
        get { return bool("vadogram.keepDeletedStories", true) }
        set { set("vadogram.keepDeletedStories", newValue) }
    }

    /// MARK: VGram — item 249: when someone removes, hides or changes their photo (blocking hides it too), the photo this
    /// phone had already loaded goes into the deleted log under «Аватарки». Off by default.
    public static var keepAvatars: Bool {
        get { return bool("vadogram.keepAvatars", false) }
        set { set("vadogram.keepAvatars", newValue) }
    }

    public static var shakeToOpenMenu: Bool {
        get { return bool("vadogram.shakeToOpenMenu", false) }
        set { set("vadogram.shakeToOpenMenu", newValue) }
    }

    public static var pinBeyondLimit: Bool {
        get { return bool("vadogram.pinBeyondLimit", true) }
        set { set("vadogram.pinBeyondLimit", newValue) }
    }

    public static var recordVideoCalls: Bool {
        get { return bool("vadogram.recordVideoCalls", true) }
        set { set("vadogram.recordVideoCalls", newValue) }
    }

    public static var particlesEverywhere: Bool {
        get { return bool("vadogram.particlesEverywhere", false) }
        set { set("vadogram.particlesEverywhere", newValue) }
    }

    public static var showProfileActions: Bool {
        get { return bool("vadogram.showProfileActions", false) }
        set { set("vadogram.showProfileActions", newValue) }
    }

    public static var soundInSilentMode: Bool {
        get { return bool("vadogram.soundInSilentMode", true) }
        set { set("vadogram.soundInSilentMode", newValue) }
    }

    public static var tripleTapDelete: Bool {
        get { return bool("vadogram.tripleTapDelete", false) }
        set { set("vadogram.tripleTapDelete", newValue) }
    }

    public static var offlineDot: Bool {
        get { return bool("vadogram.offlineDot", false) }
        set { set("vadogram.offlineDot", newValue) }
    }

    public static var camera60: Bool {
        get { return bool("vadogram.camera60", true) }
        set { set("vadogram.camera60", newValue) }
    }

    public static var notesButton: Bool {
        get { return bool("vadogram.notesButton", true) }
        set { set("vadogram.notesButton", newValue) }
    }

    public static var forwardSenderLink: Bool {
        get { return bool("vadogram.forwardSenderLink", false) }
        set { set("vadogram.forwardSenderLink", newValue) }
    }

    public static var longRounds: Bool {
        get { return bool("vadogram.longRounds", false) }
        set { set("vadogram.longRounds", newValue) }
    }

    public static var repeatRound: Bool {
        get { return bool("vadogram.repeatRound", false) }
        set { set("vadogram.repeatRound", newValue) }
    }

    public static var feedButton: Bool {
        get { return bool("vadogram.feedButton", true) }
        set { set("vadogram.feedButton", newValue) }
    }

    public static var feedIncludeChats: Bool {
        get { return bool("vadogram.feedIncludeChats", false) }
        set { set("vadogram.feedIncludeChats", newValue) }
    }

    public static var stayOnLast: Bool {
        get { return bool("vadogram.stayOnLast", false) }
        set { set("vadogram.stayOnLast", newValue) }
    }

    public static var hideChannelReactions: Bool {
        get { return bool("vadogram.hideChannelReactions", false) }
        set { set("vadogram.hideChannelReactions", newValue) }
    }

    public static var rowIcons: Bool {
        get { return bool("vadogram.rowIcons", true) }
        set { set("vadogram.rowIcons", newValue) }
    }

    public static var lyrics: Bool {
        get { return bool("vadogram.lyrics", true) }
        set { set("vadogram.lyrics", newValue) }
    }

    public static var subpages: Bool {
        get { return bool("vadogram.subpages", true) }
        set { set("vadogram.subpages", newValue) }
    }

    public static var beatBubbles: Bool {
        get { return bool("vadogram.beatBubbles", false) }
        set { set("vadogram.beatBubbles", newValue) }
    }

    public static var hideAccountsBlock: Bool {
        get { return bool("vadogram.hideAccountsBlock", false) }
        set { set("vadogram.hideAccountsBlock", newValue) }
    }

    public static var vgramAfterProfile: Bool {
        get { return bool("vadogram.vgramAfterProfile", false) }
        set { set("vadogram.vgramAfterProfile", newValue) }
    }

    public static var vkStyle: Bool {
        get { return bool("vadogram.vkStyle", false) }
        set { set("vadogram.vkStyle", newValue) }
    }

    public static var bookmarksButton: Bool {
        get { return bool("vadogram.bookmarksButton", true) }
        set { set("vadogram.bookmarksButton", newValue) }
    }

    public static var callRecordingsButton: Bool {
        get { return bool("vadogram.callRecordingsButton", false) }
        set { set("vadogram.callRecordingsButton", newValue) }
    }

    public static var musicMenu: Bool {
        get { return bool("vadogram.musicMenu", true) }
        set { set("vadogram.musicMenu", newValue) }
    }

    public static var hideOnlineDots: Bool {
        get { return bool("vadogram.hideOnlineDots", false) }
        set { set("vadogram.hideOnlineDots", newValue) }
    }

    public static var hideAppBadge: Bool {
        get { return bool("vadogram.hideAppBadge", false) }
        set { set("vadogram.hideAppBadge", newValue) }
    }

    public static var hideHeaderTyping: Bool {
        get { return bool("vadogram.hideHeaderTyping", false) }
        set { set("vadogram.hideHeaderTyping", newValue) }
    }

    public static var notesMenu: Bool {
        get { return bool("vadogram.notesMenu", false) }
        set { set("vadogram.notesMenu", newValue) }
    }

    public static var hideViews: Bool {
        get { return bool("vadogram.hideViews", false) }
        set { set("vadogram.hideViews", newValue) }
    }

    public static var hideModButton: Bool {
        get { return bool("vadogram.hideModButton", false) }
        set {
            set("vadogram.hideModButton", newValue)
            NotificationCenter.default.post(name: Notification.Name("vadogram.islandLabelChanged"), object: nil)
        }
    }

    // UI-only exceptions: they do not enable the original feature or change archival settings.
    public static var keepNotesTabWhenHidden: Bool {
        get { return VGRAMHiddenModPresentation.notesTab.isKept() }
        set { set(VGRAMHiddenModPresentation.notesTab.rawValue, newValue) }
    }
    public static var visibleNotesTab: Bool {
        return VGRAMHiddenModPresentation.notesTab.isVisible(ifPreviouslyVisible: notesTab, whenHidden: hideModButton)
    }
    public static var keepRemindersTabWhenHidden: Bool {
        get { return VGRAMHiddenModPresentation.remindersTab.isKept() }
        set { set(VGRAMHiddenModPresentation.remindersTab.rawValue, newValue) }
    }
    public static var visibleRemindersTab: Bool {
        return VGRAMHiddenModPresentation.remindersTab.isVisible(ifPreviouslyVisible: remindersTab, whenHidden: hideModButton)
    }
    public static var keepSpotifyTabWhenHidden: Bool {
        get { return VGRAMHiddenModPresentation.spotifyTab.isKept() }
        set { set(VGRAMHiddenModPresentation.spotifyTab.rawValue, newValue) }
    }
    public static var visibleSpotifyTab: Bool {
        return VGRAMHiddenModPresentation.spotifyTab.isVisible(ifPreviouslyVisible: spotifyTab, whenHidden: hideModButton)
    }
    public static var keepNewsTabWhenHidden: Bool {
        get { return VGRAMHiddenModPresentation.newsTab.isKept() }
        set { set(VGRAMHiddenModPresentation.newsTab.rawValue, newValue) }
    }
    public static var visibleNewsTab: Bool {
        return VGRAMHiddenModPresentation.newsTab.isVisible(ifPreviouslyVisible: newsTab, whenHidden: hideModButton)
    }
    public static var keepMusicTabWhenHidden: Bool {
        get { return VGRAMHiddenModPresentation.musicTab.isKept() }
        set { set(VGRAMHiddenModPresentation.musicTab.rawValue, newValue) }
    }
    public static var keepDeletedMessagesWhenHidden: Bool {
        get { return VGRAMHiddenModPresentation.deletedMessages.isKept() }
        set { set(VGRAMHiddenModPresentation.deletedMessages.rawValue, newValue) }
    }
    public static var keepEditIndicatorsWhenHidden: Bool {
        get { return VGRAMHiddenModPresentation.editIndicators.isKept() }
        set { set(VGRAMHiddenModPresentation.editIndicators.rawValue, newValue) }
    }
    public static var musicTabVisible: Bool {
        return VGRAMHiddenModPresentation.musicTab.isVisible(ifPreviouslyVisible: musicTab, whenHidden: hideModButton)
    }
    public static var allowsDeletedMessagePresentation: Bool {
        return VGRAMHiddenModPresentation.deletedMessages.allowsPresentation(whenHidden: hideModButton)
    }
    public static var allowsEditIndicatorPresentation: Bool {
        return VGRAMHiddenModPresentation.editIndicators.allowsPresentation(whenHidden: hideModButton)
    }

    public static var fpsMeter: Bool {
        get { return bool("vadogram.fpsMeter", false) }
        set { set("vadogram.fpsMeter", newValue) }
    }

    public static var noJsMiniApps: Bool {
        get { return bool("vadogram.noJsMiniApps", false) }
        set { set("vadogram.noJsMiniApps", newValue) }
    }

    public static var hideCommentButton: Bool {
        get { return bool("vadogram.hideCommentButton", false) }
        set { set("vadogram.hideCommentButton", newValue) }
    }

    /// MARK: VGRAM — extra tabs of the bottom bar, each added or removed in the tab settings
    public static var notesTab: Bool {
        get { return bool("vadogram.notesTab", false) }
        set { set("vadogram.notesTab", newValue) }
    }
    public static var remindersTab: Bool {
        get { return bool("vadogram.remindersTab", false) }
        set { set("vadogram.remindersTab", newValue) }
    }
    public static var spotifyTab: Bool {
        get { return bool("vadogram.spotifyTab", false) }
        set { set("vadogram.spotifyTab", newValue) }
    }
    /// Telegram's own «Новости» tab, when Telegram offers it
    public static var newsTab: Bool {
        get { return bool("vadogram.newsTab", true) }
        set { set("vadogram.newsTab", newValue) }
    }
    /// The order of the tabs by id (contacts, music, calls, news, notes, reminders, spotify, chats, settings)
    public static var tabOrder: [String] {
        get { return UserDefaults.standard.stringArray(forKey: "vadogram.tabOrder") ?? [] }
        set {
            UserDefaults.standard.set(newValue, forKey: "vadogram.tabOrder")
            NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
        }
    }

    public static var musicTab: Bool {
        get { return bool("vadogram.musicTab", true) }
        set { set("vadogram.musicTab", newValue) }
    }

    public static var videoMaxQuality: Bool {
        get { return bool("vadogram.videoMaxQuality", false) }
        set { set("vadogram.videoMaxQuality", newValue) }
    }

    public static var callbackData: Bool {
        get { return bool("vadogram.callbackData", false) }
        set { set("vadogram.callbackData", newValue) }
    }

    public static var folderAfterJoin: Bool {
        get { return bool("vadogram.folderAfterJoin", false) }
        set { set("vadogram.folderAfterJoin", newValue) }
    }

    public static var spendingLock: Bool {
        get { return bool("vadogram.spendingLock", false) }
        set { set("vadogram.spendingLock", newValue) }
    }

    public static var noSwipeReply: Bool {
        get { return bool("vadogram.noSwipeReply", false) }
        set { set("vadogram.noSwipeReply", newValue) }
    }

    public static var roundCountdown: Bool {
        get { return bool("vadogram.roundCountdown", false) }
        set { set("vadogram.roundCountdown", newValue) }
    }

    public static var unsendByDefault: Bool {
        get { return bool("vadogram.unsendByDefault", false) }
        set { set("vadogram.unsendByDefault", newValue) }
    }

    public static var hidePaymentRows: Bool {
        get { return bool("vadogram.hidePaymentRows", false) }
        set { set("vadogram.hidePaymentRows", newValue) }
    }

    public static var hideContactBar: Bool {
        get { return bool("vadogram.hideContactBar", false) }
        set { set("vadogram.hideContactBar", newValue) }
    }

    public static var wallpaperLabel: Bool {
        get { return bool("vadogram.wallpaperLabel", true) }
        set { set("vadogram.wallpaperLabel", newValue) }
    }

    public static var keepDeletedPrivate: Bool {
        get { return bool("vadogram.keepDeletedPrivate", true) }
        set { set("vadogram.keepDeletedPrivate", newValue) }
    }

    public static var keepDeletedGroups: Bool {
        get { return bool("vadogram.keepDeletedGroups", true) }
        set { set("vadogram.keepDeletedGroups", newValue) }
    }

    public static var keepDeletedChannels: Bool {
        get { return bool("vadogram.keepDeletedChannels", true) }
        set { set("vadogram.keepDeletedChannels", newValue) }
    }

    public static var keepDeletedBots: Bool {
        get { return bool("vadogram.keepDeletedBots", true) }
        set { set("vadogram.keepDeletedBots", newValue) }
    }

    public static var confirmReactionsNotJoined: Bool {
        get { return bool("vadogram.confirmReactionsNotJoined", false) }
        set { set("vadogram.confirmReactionsNotJoined", newValue) }
    }

    public static var cleanDeleteMenu: Bool {
        get { return bool("vadogram.cleanDeleteMenu", true) }
        set { set("vadogram.cleanDeleteMenu", newValue) }
    }

    public static var memberJoinDates: Bool {
        get { return bool("vadogram.memberJoinDates", false) }
        set { set("vadogram.memberJoinDates", newValue) }
    }

    public static var reactionGlow: Bool {
        get { return bool("vadogram.reactionGlow", false) }
        set { set("vadogram.reactionGlow", newValue) }
    }

    public static var hiddenChatsEnabled: Bool {
        get { return bool("vadogram.hiddenChatsEnabled", true) }
        set { set("vadogram.hiddenChatsEnabled", newValue) }
    }

    // MARK: VGRAM — hidden chats (item 168): per account, the chats taken out of the chat list. They open from
    // ≡ → Chats → Hidden chats after Face ID or the passcode.
    public static func hiddenChats(accountPeerId: Int64) -> Set<Int64> {
        let values = UserDefaults.standard.array(forKey: "vadogram.hiddenChats.\(accountPeerId)") as? [NSNumber] ?? []
        return Set(values.map { $0.int64Value })
    }

    public static func setChatHidden(accountPeerId: Int64, peerId: Int64, hidden: Bool) {
        var values = self.hiddenChats(accountPeerId: accountPeerId)
        if hidden {
            values.insert(peerId)
        } else {
            values.remove(peerId)
        }
        UserDefaults.standard.set(values.map { NSNumber(value: $0) }, forKey: "vadogram.hiddenChats.\(accountPeerId)")
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }

    public static var musicBeatHaptics: Bool {
        get { return bool("vadogram.musicBeatHaptics", true) }
        set { set("vadogram.musicBeatHaptics", newValue) }
    }

    public static var giftsDance: Bool {
        get { return bool("vadogram.giftsDance", true) }
        set { set("vadogram.giftsDance", newValue) }
    }

    public static var btRecordBuiltInMic: Bool {
        get { return bool("vadogram.btRecordBuiltInMic", true) }
        set { set("vadogram.btRecordBuiltInMic", newValue) }
    }

    /// MARK: VGRAM — the model that hears song words (items 210, 215): the strongest one the phone can carry unless
    /// chosen otherwise: Large v3 with 8 GB of memory, Large v3 Turbo with 6 GB, Small below that.
    public static let lyricsModels: [String] = ["tiny", "base", "small", "turbo", "large", "apple"]

    public static var lyricsModel: String {
        get {
            if let value = UserDefaults.standard.string(forKey: "vadogram.lyricsModel"), lyricsModels.contains(value) {
                return value
            }
            if let legacy = UserDefaults.standard.object(forKey: "vadogram.whisperSmall") as? Bool, !legacy {
                return "base"
            }
            let gigabyte: UInt64 = 1 << 30
            let memory = ProcessInfo.processInfo.physicalMemory
            if memory >= 7 * gigabyte {
                return "large"
            } else if memory >= 5 * gigabyte {
                return "turbo"
            }
            return "small"
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "vadogram.lyricsModel")
        }
    }

    public static var whisperSmall: Bool {
        get { return bool("vadogram.whisperSmall", true) }
        set { set("vadogram.whisperSmall", newValue) }
    }

    public static var keepDeletedChats: Bool {
        get { return bool("vadogram.keepDeletedChats", true) }
        set { set("vadogram.keepDeletedChats", newValue) }
    }

    public static var viewOnceActions: Bool {
        get { return bool("vadogram.viewOnceActions", true) }
        set { set("vadogram.viewOnceActions", newValue) }
    }

    public static var roundVideo60FPS: Bool {
        get { return bool("vadogram.roundVideo60FPS", true) }
        set { set("vadogram.roundVideo60FPS", newValue) }
    }

    public static var roundVideoHighQuality: Bool {
        get { return bool("vadogram.roundVideoHighQuality", false) }
        set { set("vadogram.roundVideoHighQuality", newValue) }
    }
    public static var repeatMessageMenu: Bool {
        get { return bool("vadogram.repeatMessageMenu", true) }
        set { set("vadogram.repeatMessageMenu", newValue) }
    }

    /// MARK: VGram — ghost-mode button at the top of the chat list. On by default (the user asked for it).
    public static var ghostButton: Bool {
        get { return bool("vadogram.ghostButton", true) }
        set { set("vadogram.ghostButton", newValue) }
    }

    /// MARK: VGram — how kept deleted messages are marked: 0 text, 1 trash icon, 2 icon and text.
    public static var deletedMarkStyle: Int {
        get { return UserDefaults.standard.object(forKey: "vadogram.deletedMarkStyle") as? Int ?? 2 }
        set { UserDefaults.standard.set(newValue, forKey: "vadogram.deletedMarkStyle"); NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil) }
    }
    /// MARK: VGram — how edited messages are marked: 0 text, 1 pencil icon, 2 icon and text.
    public static func changeBadgeColors(edited: Bool) -> (rgb: UInt32, darkText: Bool) {
        let key = edited ? "vadogram.editedCounter" : "vadogram.deletedCounter"
        let hex = UserDefaults.standard.string(forKey: key) ?? ""
        let fallback: UInt32 = edited ? 0x248a3d : 0xff3b30
        let rgb = hex.count == 6 ? (UInt32(hex, radix: 16) ?? fallback) : fallback
        func linear(_ value: UInt32) -> Double {
            let c = Double(value & 255) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let light = 0.2126 * linear(rgb >> 16) + 0.7152 * linear(rgb >> 8) + 0.0722 * linear(rgb)
        return (rgb, (light + 0.05) / 0.05 >= 1.05 / (light + 0.05))
    }

    public static func setChangeBadgeColor(edited: Bool, hex: String?) {
        UserDefaults.standard.set(hex, forKey: edited ? "vadogram.editedCounter" : "vadogram.deletedCounter")
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }

    public static var appFont: Int {
        get { return UserDefaults.standard.integer(forKey: "vadogram.appFont") }
        set { UserDefaults.standard.set(newValue, forKey: "vadogram.appFont"); NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil) }
    }

    public static var editedMarkStyle: Int {
        get { return UserDefaults.standard.object(forKey: "vadogram.editedMarkStyle") as? Int ?? 2 }
        set { UserDefaults.standard.set(newValue, forKey: "vadogram.editedMarkStyle"); NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil) }
    }

    /// MARK: VGram — screenshots and screen recordings of protected chats and secret chats are not blacked out. On by default (the user asked for it).
    public static var allowScreenshots: Bool {
        get { return bool("vadogram.allowScreenshots", true) }
        set { set("vadogram.allowScreenshots", newValue) }
    }

    /// Keep a group or channel in the chat list after you were removed or banned from it (from ViboGram). Off by default.
    public static var keepRemovedChats: Bool {
        get { return bool("vadogram.keepRemovedChats", false) }
        set { set("vadogram.keepRemovedChats", newValue) }
    }

    /// Open the send screen of limited gifts that left the catalog (from ViboGram). Telegram still checks on send. Off by default.
    public static var restoreDeletedGifts: Bool {
        get { return bool("vadogram.restoreDeletedGifts", false) }
        set { set("vadogram.restoreDeletedGifts", newValue) }
    }

    // Security, from BananaGram (decoder-dev). The first four are on by default: they only stop what steals accounts.
    /// The in-app QR scanner never signs another device in.
    public static var blockQrLogin: Bool {
        get { return bool("vadogram.security.blockQrLogin", true) }
        set { set("vadogram.security.blockQrLogin", newValue) }
    }
    /// A message holding a login code Telegram sent in the last 15 minutes is not sent.
    public static var guardLoginCodes: Bool {
        get { return bool("vadogram.security.guardLoginCodes", true) }
        set { set("vadogram.security.guardLoginCodes", newValue) }
    }
    /// Your own phone number is not sent to bots, mini apps or chats by a button.
    public static var blockPhoneSharing: Bool {
        get { return bool("vadogram.security.blockPhoneSharing", true) }
        set { set("vadogram.security.blockPhoneSharing", newValue) }
    }
    /// The first time a mini app opens, a warning says never to enter a code, password or number there.
    public static var warnMiniApps: Bool {
        get { return bool("vadogram.security.warnMiniApps", true) }
        set { set("vadogram.security.warnMiniApps", newValue) }
    }
    /// Every website link opened from a message asks first and shows its real address. Off by default.
    public static var confirmWebsiteLinks: Bool {
        get { return bool("vadogram.security.confirmWebsiteLinks", false) }
        set { set("vadogram.security.confirmWebsiteLinks", newValue) }
    }

    // Text rules for outgoing messages, from BananaGram (Ghostgram). Bots get exactly what was typed.
    /// ALL CAPS becomes sentence case. Off by default.
    public static var antiCaps: Bool {
        get { return bool("vadogram.text.antiCaps", false) }
        set { set("vadogram.text.antiCaps", newValue) }
    }
    /// One `word = replacement` rule per line, whole words, any case.
    public static var textReplacementRules: String {
        get { return UserDefaults.standard.string(forKey: "vadogram.text.rules") ?? "" }
        set {
            UserDefaults.standard.set(newValue, forKey: "vadogram.text.rules")
            NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
        }
    }

    // Voice changer for voice messages, from BananaGram (Ghostgram). Off by default.
    public static var voiceChangerEnabled: Bool {
        get { return bool("vadogram.voice.enabled", false) }
        set { set("vadogram.voice.enabled", newValue) }
    }
    /// 0 anonymous, 1 female, 2 male, 3 child, 4 robot, 5 custom, 6 Doctor Livesey.
    public static var voiceChangerPreset: Int {
        get { return UserDefaults.standard.object(forKey: "vadogram.voice.preset") as? Int ?? 0 }
        set { UserDefaults.standard.set(newValue, forKey: "vadogram.voice.preset"); NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil) }
    }
    /// Custom preset: semitones −12…12.
    public static var voiceChangerPitch: Int {
        get { return UserDefaults.standard.object(forKey: "vadogram.voice.pitch") as? Int ?? 0 }
        set { UserDefaults.standard.set(max(-12, min(12, newValue)), forKey: "vadogram.voice.pitch"); NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil) }
    }
    /// Custom preset: 0…100.
    public static var voiceChangerReverb: Int {
        get { return UserDefaults.standard.object(forKey: "vadogram.voice.reverb") as? Int ?? 0 }
        set { UserDefaults.standard.set(max(0, min(100, newValue)), forKey: "vadogram.voice.reverb"); NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil) }
    }
    /// Custom preset: 0…100.
    public static var voiceChangerEcho: Int {
        get { return UserDefaults.standard.object(forKey: "vadogram.voice.echo") as? Int ?? 0 }
        set { UserDefaults.standard.set(max(0, min(100, newValue)), forKey: "vadogram.voice.echo"); NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil) }
    }

    /// The app shows a black screen while the screen is recorded or mirrored (idea from AorusGram). Off by default.
    public static var hideOnScreenRecording: Bool {
        get { return bool("vadogram.hideOnScreenRecording", false) }
        set { set("vadogram.hideOnScreenRecording", newValue) }
    }

    /// Keep a voice or video message as a preview after you let go, so you can listen before sending. Off by default.
    public static var previewVoiceBeforeSending: Bool {
        get { return bool("vadogram.previewVoiceBeforeSending", false) }
        set { set("vadogram.previewVoiceBeforeSending", newValue) }
    }

    /// Stay "online" while VadoGram keeps running in the background. Off by default: Telegram may treat it as unusual activity.
    public static var alwaysOnline: Bool {
        get { return bool("vadogram.alwaysOnline", false) }
        set { set("vadogram.alwaysOnline", newValue) }
    }

    /// AI suggestions button in chats (AyuGram Copilot). Off by default.
    public static var chatCopilot: Bool {
        get { return bool("vadogram.chatCopilot", true) }
        set { set("vadogram.chatCopilot", newValue) }
    }
}

// From AyuGram iOS by mapix (GPL-2.0): pauses decorative animations while the app runs lean in the background.
public enum AyuGramBackgroundLean {
    public static let didChange = Notification.Name("AyuGram.BackgroundLean.didChange")

    private static let lock = NSLock()
    private static var value = false

    public static var isActive: Bool {
        AyuGramBackgroundLean.lock.lock()
        defer {
            AyuGramBackgroundLean.lock.unlock()
        }
        return AyuGramBackgroundLean.value
    }

    public static func update(isActive: Bool) {
        AyuGramBackgroundLean.lock.lock()
        let changed = AyuGramBackgroundLean.value != isActive
        AyuGramBackgroundLean.value = isActive
        AyuGramBackgroundLean.lock.unlock()
        if changed {
            NotificationCenter.default.post(name: AyuGramBackgroundLean.didChange, object: nil)
        }
    }

    public static func observe(_ f: @escaping (Bool) -> Void) -> NSObjectProtocol {
        return NotificationCenter.default.addObserver(forName: AyuGramBackgroundLean.didChange, object: nil, queue: .main, using: { _ in
            f(AyuGramBackgroundLean.isActive)
        })
    }
}

// From AyuGram iOS by mapix (GPL-2.0): how the app stays alive in the background to show notifications.
// VGram default: audio, as in AyuGram (user 2026-11-30: messages, photos and videos must be kept while the app is closed).
// A sideloaded build gets no Telegram pushes, so staying alive in the background is the only way to receive them.
public enum AyuGramBackgroundMode: String, CaseIterable {
    case audio
    case location
    case audioAndLocation
    case off

    public static let didChange = Notification.Name("AyuGram.BackgroundMode.didChange")
    private static let key = "vadogram.backgroundMode"

    public static var current: AyuGramBackgroundMode {
        get {
            if let raw = UserDefaults.standard.string(forKey: AyuGramBackgroundMode.key), let value = AyuGramBackgroundMode(rawValue: raw) {
                return value
            }
            return .audio
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: AyuGramBackgroundMode.key)
            NotificationCenter.default.post(name: AyuGramBackgroundMode.didChange, object: nil)
            NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
        }
    }

    public var usesAudio: Bool {
        switch self {
        case .audio, .audioAndLocation:
            return true
        case .location, .off:
            return false
        }
    }

    public var usesLocation: Bool {
        switch self {
        case .location, .audioAndLocation:
            return true
        case .audio, .off:
            return false
        }
    }

    public var titleKey: String {
        switch self {
        case .audio:
            return "Ayu.BackgroundMode.Audio"
        case .location:
            return "Ayu.BackgroundMode.Location"
        case .audioAndLocation:
            return "Ayu.BackgroundMode.AudioLocation"
        case .off:
            return "Ayu.BackgroundMode.Off"
        }
    }
}

// From AyuGram iOS by mapix (GPL-2.0): whether the signing profile allows communication notifications
// (sender avatars). Sideloading with a free or third-party certificate usually doesn't.
public enum AyuGramSecurity {
    public static let allowsCommunicationNotifications: Bool = {
        guard let path = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision"), let data = FileManager.default.contents(atPath: path), let start = data.range(of: Data("<?xml".utf8)), let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound ..< data.endIndex) else {
            return true
        }
        let slice = data.subdata(in: start.lowerBound ..< end.upperBound)
        guard let plist = (try? PropertyListSerialization.propertyList(from: slice, options: [], format: nil)) as? [String: Any], let entitlements = plist["Entitlements"] as? [String: Any] else {
            return true
        }
        return (entitlements["com.apple.developer.usernotifications.communication"] as? Bool) == true
    }()
}

// MARK: VGram — hidden accounts. Stored as AccountRecordId raw values. A hidden account is left out of
// every account list and the account switcher, and sends no banners while another account is open.
// It opens from VGram → Приватность → Скрытые аккаунты, behind Face ID, Touch ID or the device passcode.
public enum VGHiddenAccounts {
    public static let key = "vadogram.hiddenAccounts"
    public static let changedNotification = Notification.Name("vadogram.hiddenAccountsChanged")

    public static var ids: Set<Int64> {
        let values = (UserDefaults.standard.array(forKey: VGHiddenAccounts.key) as? [NSNumber]) ?? []
        return Set(values.map { $0.int64Value })
    }

    public static func isHidden(_ accountId: Int64) -> Bool {
        return VGHiddenAccounts.ids.contains(accountId)
    }

    public static func set(_ accountId: Int64, hidden: Bool) {
        var ids = VGHiddenAccounts.ids
        if hidden {
            ids.insert(accountId)
        } else {
            ids.remove(accountId)
        }
        UserDefaults.standard.set(ids.sorted().map { NSNumber(value: $0) }, forKey: VGHiddenAccounts.key)
        NotificationCenter.default.post(name: VGHiddenAccounts.changedNotification, object: nil)
    }
}

// MARK: VGRAM — chats ghost mode leaves alone: read receipts, typing, "listened" and sending work as usual there,
// and while such a chat is open you show online as you normally would (Telegram has one online status for
// everyone, so it can't be shown to these people only). Stored as peer ids for all accounts.
public enum VGGhostExceptions {
    public static let changedNotification = Notification.Name("vadogram.ghostExceptionsChanged")
    public static let openChatChangedNotification = Notification.Name("vadogram.ghostExceptionOpenChatChanged")
    private static let key = "vadogram.ghostExceptions"
    private static let lock = NSLock()
    private static var openExceptedChats: [Int64: Int] = [:]

    public static var peerIds: [Int64] {
        return (UserDefaults.standard.array(forKey: key) as? [NSNumber] ?? []).map { $0.int64Value }
    }

    public static func contains(_ peerId: Int64) -> Bool {
        return peerIds.contains(peerId)
    }

    public static func set(_ peerId: Int64, excepted: Bool) {
        var values = peerIds.filter { $0 != peerId }
        if excepted {
            values.append(peerId)
        }
        UserDefaults.standard.set(values.map { NSNumber(value: $0) }, forKey: key)
        NotificationCenter.default.post(name: changedNotification, object: nil)
        NotificationCenter.default.post(name: openChatChangedNotification, object: nil)
    }

    /// A chat with this peer is on screen now (`open` true) or has left it (false).
    public static func setChatOpen(_ peerId: Int64, open: Bool) {
        lock.lock()
        let count = (openExceptedChats[peerId] ?? 0) + (open ? 1 : -1)
        openExceptedChats[peerId] = count > 0 ? count : nil
        lock.unlock()
        NotificationCenter.default.post(name: openChatChangedNotification, object: nil)
    }

    /// An excepted chat is on screen now, so online may be shown.
    public static var isExceptedChatOpen: Bool {
        lock.lock()
        let open = Array(openExceptedChats.keys)
        lock.unlock()
        let excepted = Set(peerIds)
        return open.contains(where: { excepted.contains($0) })
    }
}

// MARK: VGRAM — "Сбросить настройки" turns everything off (item 203): every VGRAM and Swiftgram switch becomes off,
// styles, colours and numbers go back to how they were after install. Notes, playlists, bookmarks, hidden chats
// and the journal are data and stay.
public extension VadoGramSettings {
    static let vgAllSwitchKeys: [String] = [
        "vadogram.activityButton",
        "vadogram.allowScreenshots",
        "vadogram.alwaysOnline",
        "vadogram.alwaysSilentSend",
        "vadogram.assistantButton",
        "vadogram.avatarAccentPlaceholder",
        "vadogram.avatarGlow",
        "vadogram.avatarGlowFromPhoto",
        "vadogram.bananaSnow",
        "vadogram.beatBubbles",
        "vadogram.bookmarksMenuEnabled",
        "vadogram.bookmarksButton",
        "vadogram.btRecordBuiltInMic",
        "vadogram.bubbleGlow",
        "vadogram.bubbleGradient",
        "vadogram.bubbleOutline",
        "vadogram.bubbleTails",
        "vadogram.callRecordingsButton",
        "vadogram.callbackData",
        "vadogram.camera60",
        "vadogram.chatCopilot",
        "vadogram.cleanDeleteMenu",
        "vadogram.cleanLinks",
        "vadogram.commaAfterMention",
        "vadogram.confirmGifs",
        "vadogram.confirmJoin",
        "vadogram.confirmReactionsNotJoined",
        "vadogram.confirmStickers",
        "vadogram.confirmTelegramLinks",
        "vadogram.confirmUnpin",
        "vadogram.dimAdPosts",
        "vadogram.dimDeleted",
        "vadogram.disableCallRating",
        "vadogram.disableHiddenLinkWarning",
        "vadogram.disableProfileMusicAutoplay",
        "vadogram.disableStoryCreation",
        "vadogram.doubleTapCopy",
        "vadogram.exactCounters",
        "vadogram.exactLastSeen",
        "vadogram.feedButton",
        "vadogram.feedIncludeChats",
        "vadogram.folderAfterJoin",
        "vadogram.forwardCounter",
        "vadogram.forwardDate",
        "vadogram.forwardSenderLink",
        "vadogram.fpsMeter",
        "vadogram.ghostButton",
        "vadogram.ghostHideListened",
        "vadogram.ghostHideRecording",
        "vadogram.ghostHideTyping",
        "vadogram.ghostHideUploading",
        "vadogram.ghostSendDelay",
        "vadogram.ghostSilentSend",
        "vadogram.giftOrbits",
        "vadogram.giftsDance",
        "vadogram.glassBubbles",
        "vadogram.haptics",
        "vadogram.hashtagSearchInChat",
        "vadogram.hiddenChatsEnabled",
        "vadogram.hideAccountsBlock",
        "vadogram.hideAllPhones",
        "vadogram.hideUsernamesAndIds",
        "vadogram.hideAppBadge",
        "vadogram.hideArchive",
        "vadogram.hideBirthdays",
        "vadogram.hideBusinessBotPanel",
        "vadogram.hideChannelReactions",
        "vadogram.hideChatListSearch",
        "vadogram.hideCommentButton",
        "vadogram.hideConnectingTitle",
        "vadogram.hideContactBar",
        "vadogram.hideEmojiStatuses",
        "vadogram.hideFolderBadges",
        "vadogram.hideForeignAgentLabel",
        "vadogram.hideGiftButton",
        "vadogram.hideGreetingSticker",
        "vadogram.hideHeaderTyping",
        "vadogram.hideListTyping",
        "vadogram.hideMentionBadges",
        "vadogram.hideModButton",
        "vadogram.keepMusicTabWhenHidden",
        "vadogram.keepDeletedMessagesWhenHidden",
        "vadogram.keepEditIndicatorsWhenHidden",
        "vadogram.keepNewsTabWhenHidden",
        "vadogram.keepSpotifyTabWhenHidden",
        "vadogram.keepRemindersTabWhenHidden",
        "vadogram.keepNotesTabWhenHidden",
        "vadogram.hideOnScreenRecording",
        "vadogram.hideOnlineDots",
        "vadogram.hidePaidReactions",
        "vadogram.anonymousPaidReactions",
        "vadogram.hidePaymentRows",
        "vadogram.hidePinBar",
        "vadogram.hideProxySponsor",
        "vadogram.hideReplyEmoji",
        "vadogram.hideSecretScreenshots",
        "vadogram.hideServiceMessages",
        "vadogram.hideShareButton",
        "vadogram.hideSimilarChannels",
        "vadogram.openChatAtBottom",
        "vadogram.hideStickerTime",
        "vadogram.hideTelegramAI",
        "vadogram.hideVerification",
        "vadogram.hideViaBot",
        "vadogram.hideViews",
        "vadogram.hideWallet",
        "vadogram.ignoreChatWallpapers",
        "vadogram.islandLabel",
        "vadogram.itemGlow",
        "vadogram.keepDeletedBots",
        "vadogram.keepDeletedChannels",
        "vadogram.keepDeletedChats",
        "vadogram.keepDeletedGroups",
        "vadogram.keepDeletedPrivate",
        "vadogram.keepExpiredMedia",
        "vadogram.keepExpiredStories",
        "vadogram.keepDeletedStories",
        "vadogram.keepHiddenStories",
        "vadogram.keepAvatars",
        "vadogram.keepOwnDeleted",
        "vadogram.keepRemovedChats",
        "vadogram.liveBackground",
        "vadogram.localEditMenu",
        "vadogram.longRounds",
        "vadogram.lyrics",
        "vadogram.mediaInfoMenu",
        "vadogram.memberJoinDates",
        "vadogram.messageIdMenu",
        "vadogram.messageShot",
        "vadogram.musicBeatHaptics",
        "vadogram.musicMenu",
        "vadogram.musicTab",
        "vadogram.notesTab",
        "vadogram.remindersTab",
        "vadogram.spotifyTab",
        "vadogram.noJsMiniApps",
        "vadogram.noLinkPreviews",
        "vadogram.noSwipeReply",
        "vadogram.notesButton",
        "vadogram.notesMenu",
        "vadogram.notifyDeletedEdited",
        "vadogram.respectMutedActivity",
        "vadogram.offlineAfterSending",
        "vadogram.offlineDot",
        "vadogram.particlesChatList",
        "vadogram.particlesChats",
        "vadogram.particlesEverywhere",
        "vadogram.particlesTilt",
        "vadogram.pauseMediaInBackground",
        "vadogram.pinBeyondLimit",
        "vadogram.plainReplies",
        "vadogram.prefetchAllMedia",
        "vadogram.previewVoiceBeforeSending",
        "vadogram.reactionGlow",
        "vadogram.readOnReaction",
        "vadogram.readOnSend",
        "vadogram.recordCalls",
        "vadogram.recordCallsOwnVoice",
        "vadogram.recordVideoCalls",
        "vadogram.rememberRoundCamera",
        "vadogram.repeatMessageMenu",
        "vadogram.repeatRound",
        "vadogram.restoreDeletedGifts",
        "vadogram.revealSpoilers",
        "vadogram.roundCountdown",
        "vadogram.roundFromGallery",
        "vadogram.roundInstantSwitch",
        "vadogram.roundTapFocus",
        "vadogram.roundVideo60FPS",
        "vadogram.roundVideoHighQuality",
        "vadogram.rowIcons",
        "vadogram.saveStickerMenu",
        "vadogram.security.blockPhoneSharing",
        "vadogram.security.blockQrLogin",
        "vadogram.security.confirmWebsiteLinks",
        "vadogram.security.guardLoginCodes",
        "vadogram.security.warnMiniApps",
        "vadogram.shakeToOpenMenu",
        "vadogram.showOwnLastSeen",
        "vadogram.showProfileActions",
        "vadogram.soundInSilentMode",
        "vadogram.spendingLock",
        "vadogram.squareAvatars",
        "vadogram.staticAvatars",
        "vadogram.stayOnLast",
        "vadogram.stopAfterVoice",
        "vadogram.subpages",
        "vadogram.text.antiCaps",
        "vadogram.tripleTapDelete",
        "vadogram.unsendByDefault",
        "vadogram.updateCheck",
        "vadogram.vgramAfterProfile",
        "vadogram.videoMaxQuality",
        "vadogram.viewOnceActions",
        "vadogram.vkStyle",
        "vadogram.voice.enabled",
        "vadogram.wallpaperLabel",
        "vadogram.warnSupportImpersonators",
        "vadogram.whisperSmall",
    ]

    static let vgAllChoiceKeys: [String] = [
        "vadogram.lyricsModel",
        "vadogram.storyRingColor",
        "vadogram.itemGlowColor",
        "vadogram.editedCounter",
        "vadogram.deletedCounter",
        "vadogram.islandLabelColor",
        "vadogram.giftStyle",
        "vadogram.giftShell",
        "vadogram.bubbleAccentColor",
        "vadogram.avatarGlowColor",
        "vadogram.sendAnimation",
        "vadogram.profileEffect",
        "vadogram.gradientTheme",
        "vadogram.islandLabelText",
        "vadogram.editedMarkStyle",
        "vadogram.deletedMarkStyle",
        "vadogram.voice.reverb",
        "vadogram.voice.preset",
        "vadogram.voice.pitch",
        "vadogram.voice.echo",
        "vadogram.defaultTextStyle",
        "vadogram.bubbleOpacity",
        "vadogram.appFont",
        "vadogram.chatFont",
        "vadogram.deletedLogLimit",
        "vadogram.beatBubblesStrength",
        "vadogram.musicBot",
    ]

    static func turnEverythingOff() {
        let defaults = UserDefaults.standard
        for key in vgAllSwitchKeys {
            defaults.set(false, forKey: key)
        }
        for key in vgAllChoiceKeys {
            defaults.removeObject(forKey: key)
        }
        // Other VGRAM switches stored as yes/no and numeric settings
        let bookkeeping: Set<String> = ["vadogram.updateLatestBuild", "vadogram.updateLastCheck", "vadogram.serverOwnPresenceUntil", "vadogram.lastOnlineAt", "vadogram.activitySeenAt", "vadogram.activityLastAt", "vadogram.musicAllCollapsed", "vadogram.notes.showCompleted"]
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix("vadogram.") && !bookkeeping.contains(key) {
            if let number = value as? NSNumber {
                if CFGetTypeID(number) == CFBooleanGetTypeID() {
                    defaults.set(false, forKey: key)
                } else if !key.contains(".lists.") {
                    defaults.removeObject(forKey: key)
                }
            }
        }
        // Swiftgram's own switches: off; its other settings back to their defaults
        let group = UserDefaults(suiteName: APP_GROUP_IDENTIFIER)
        var all = SGSimpleSettings.defaultValues
        for (key, value) in SGSimpleSettings.groupDefaultValues {
            all[key] = value
        }
        for (key, value) in all {
            if value is Bool {
                defaults.set(false, forKey: key)
                if SGSimpleSettings.groupDefaultValues[key] != nil {
                    group?.set(false, forKey: key)
                }
            } else if value is String || value is Int || value is Int32 || value is Int64 || value is Double {
                defaults.removeObject(forKey: key)
                if SGSimpleSettings.groupDefaultValues[key] != nil {
                    group?.removeObject(forKey: key)
                }
            }
        }
        // Explicit reset must not leave an active schedule overriding reset manual flags.
        // Clear only schedule preferences so the next new schedule can initialize from manual choices.
        for key in VGRAMGhostSchedule.preferenceKeys + ["vg.pauseUntil"] {
            defaults.removeObject(forKey: key)
            group?.removeObject(forKey: key)
        }
        SGSimpleSettings.shared.synchronizeShared()
        defaults.synchronize()
        group?.synchronize()
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
    }
}

// MARK: VGram — item 245: while «Спам» is sending, the app stays alive in the background (silent audio), so sending goes on after leaving the app.
public enum VGSpamState {
    public static var isSending: Bool = false {
        didSet {
            if isSending != oldValue {
                NotificationCenter.default.post(name: AyuGramBackgroundMode.didChange, object: nil)
            }
        }
    }
}

// MARK: VGram — item 247: equalizer for music (every player except voice and round messages) and for recorded voice
// messages. Music: 5 bands, applied live by each audio renderer. Voice: bass / middle / treble added to the voice
// changer's chain, so the sent voice message already has them.
public enum VGEqualizer {
    public static let didChange = Notification.Name("VGram.Equalizer.didChange")
    public static let musicFrequencies: [Float] = [60.0, 230.0, 910.0, 3600.0, 14000.0]
    public static let musicBandTitles: [String] = ["60", "230", "910", "3.6k", "14k"]

    public struct Preset {
        public let ru: String
        public let en: String
        public let gains: [Float]
    }

    public static let musicPresets: [Preset] = [
        Preset(ru: "Ровно", en: "Flat", gains: [0, 0, 0, 0, 0]),
        Preset(ru: "Бас", en: "Bass", gains: [8, 5, 0, 0, 1]),
        Preset(ru: "Ещё больше баса", en: "Bass boost", gains: [12, 8, 1, -1, 0]),
        Preset(ru: "Вокал", en: "Vocal", gains: [-2, 0, 4, 4, 1]),
        Preset(ru: "Поп", en: "Pop", gains: [-1, 3, 5, 3, -1]),
        Preset(ru: "Рок", en: "Rock", gains: [6, 3, -2, 3, 6]),
        Preset(ru: "Электроника", en: "Electronic", gains: [6, 3, 0, 3, 7]),
        Preset(ru: "Хип-хоп", en: "Hip-hop", gains: [7, 4, 0, 2, 3]),
        Preset(ru: "Высокие", en: "Treble", gains: [0, 0, 0, 5, 9]),
        Preset(ru: "Тише басы", en: "Less bass", gains: [-8, -4, 0, 0, 0])
    ]

    public static let voiceBandTitles: [(ru: String, en: String)] = [("Бас", "Bass"), ("Середина", "Middle"), ("Верх", "Treble")]

    public static let voicePresets: [Preset] = [
        Preset(ru: "Ровно", en: "Flat", gains: [0, 0, 0]),
        Preset(ru: "Глубже", en: "Deeper", gains: [6, 0, -2]),
        Preset(ru: "Чётче", en: "Clearer", gains: [-3, 2, 5]),
        Preset(ru: "Радио", en: "Radio", gains: [-12, 6, -6]),
        Preset(ru: "Тёплый", en: "Warm", gains: [4, 2, -3])
    ]

    private static func gains(forKey key: String, count: Int) -> [Float] {
        let raw = (UserDefaults.standard.array(forKey: key) as? [NSNumber])?.map { $0.floatValue } ?? []
        var result = [Float](repeating: 0.0, count: count)
        for i in 0 ..< min(count, raw.count) {
            result[i] = max(-12.0, min(12.0, raw[i]))
        }
        return result
    }

    private static func store(_ gains: [Float], key: String) {
        UserDefaults.standard.set(gains.map { NSNumber(value: max(-12.0, min(12.0, $0))) }, forKey: key)
        NotificationCenter.default.post(name: VGEqualizer.didChange, object: nil)
    }

    public static var musicEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "vgram.eq.music.enabled") }
        set {
            UserDefaults.standard.set(newValue, forKey: "vgram.eq.music.enabled")
            NotificationCenter.default.post(name: VGEqualizer.didChange, object: nil)
        }
    }

    public static var musicGains: [Float] {
        get { self.gains(forKey: "vgram.eq.music.gains", count: 5) }
        set { self.store(newValue, key: "vgram.eq.music.gains") }
    }

    /// What the players apply right now: all zeros when the equalizer is off.
    public static var activeMusicGains: [Float] {
        return self.musicEnabled ? self.musicGains : [0, 0, 0, 0, 0]
    }

    public static var voiceEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "vgram.eq.voice.enabled") }
        set {
            UserDefaults.standard.set(newValue, forKey: "vgram.eq.voice.enabled")
            NotificationCenter.default.post(name: VGEqualizer.didChange, object: nil)
        }
    }

    public static var voiceGains: [Float] {
        get { self.gains(forKey: "vgram.eq.voice.gains", count: 3) }
        set { self.store(newValue, key: "vgram.eq.voice.gains") }
    }

    /// Bass, middle and treble in dB that a voice recording gets, or nil when the voice equalizer changes nothing.
    public static var activeVoiceGains: [Float]? {
        guard self.voiceEnabled else {
            return nil
        }
        let gains = self.voiceGains
        return gains.contains(where: { $0 != 0.0 }) ? gains : nil
    }

    /// Set by TelegramUI: records a few seconds from the microphone, changes the voice the way a voice message would be
    /// changed now (voice changer + voice equalizer) and plays it back. The argument gets a status line and whether it ended.
    public static var voicePreview: ((@escaping (String, Bool) -> Void) -> Void)?
}
