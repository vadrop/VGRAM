// MARK: VadoGram — features ported from other open-source Telegram iOS forks.
// Each ported file names its source; all of them are GPL, like Telegram for iOS.
import Foundation
import AccountContext
import TelegramPresentationData
import UIKit
import SGSimpleSettings

/// Called once the main interface is ready (AppDelegate).
public func vadoGramStartFeatures(context: AccountContext) {
    // JS plugins (AyuGram iOS by mapix)
    AyuGramPluginManager.shared.start(context: context)
    // Screen shield while recording (idea from AorusGram)
    VadoGramScreenShield.shared.start(locale: context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode)
    // Notifications through Bark: keeps the Telegram web push subscription registered (off by default)
    VadoGramPushRelay.renew(context: context)
    vgStartLastOnlineTracking()
    // MARK: VGram — pause music and voice messages when the app goes to the background (idea from BananaGram)
    if vgPauseObserver == nil {
        vgPauseObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main, using: { [weak sharedContext = context.sharedContext] _ in
            guard VadoGramSettings.pauseMediaInBackground, let sharedContext else {
                return
            }
            sharedContext.mediaManager.playlistControl(.playback(.pause), type: nil)
        })
    }
}

private var vgPauseObserver: NSObjectProtocol?
private var vgLastOnlineObserver: NSObjectProtocol?

// MARK: VGram — remembers when the app was last left, for "last seen" in your own profile (visible only to you)
public func vgStartLastOnlineTracking() {
    if vgLastOnlineObserver == nil {
        vgLastOnlineObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main, using: { _ in
            // In ghost mode Telegram never saw you come online, so leaving the app changes nothing.
            if !SGSimpleSettings.shared.ghostOnlineStatus {
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "vadogram.lastOnlineAt")
            }
        })
    }
}
