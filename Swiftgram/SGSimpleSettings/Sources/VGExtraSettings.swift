import Foundation

// Adapter for imported screens. All opt-ins belong to VGRAM on this device.
extension AyuGramSettings {
    public static let shared = VGExtraSettings()
}

public final class VGExtraSettings {
    public var extra: VGExtraSettings { self }

    public func value(_ name: String) -> Bool {
        UserDefaults.standard.bool(forKey: "vadogram.extra." + name)
    }

    public func set(_ name: String, _ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: "vadogram.extra." + name)
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }

    public var virtualKeyboard: Bool { value("virtualKeyboard") }
    public var linkedPostMedia: Bool { value("linkedPostMedia") }
    public var stripMediaMetadata: Bool { value("stripMediaMetadata") }
    public var randomFileNames: Bool { value("randomFileNames") }
    public var cleanTrackingLinks: Bool { value("cleanTrackingLinks") }
    public var blurAppSwitcher: Bool { value("blurAppSwitcher") }
    public var noVoiceAutoplay: Bool { value("noVoiceAutoplay") }
    public var rememberPlaybackSpeed: Bool { value("rememberPlaybackSpeed") }
    public var playerKeepScreenOn: Bool { value("playerKeepScreenOn") }
    public var disableHaptics: Bool { value("disableHaptics") }
    public var accentPerAccount: Bool { value("accentPerAccount") }
    public var hidePaidReactionGlow: Bool { value("hidePaidReactionGlow") }
    public var translateInputButton: Bool { value("translateInputButton") }
}
