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
        get { return bool("vadogram.chatCopilot", false) }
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
// VadoGram default: off (it uses battery); turn it on in VadoGram settings.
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
            return .off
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
