// MARK: VadoGram — features ported from other open-source Telegram iOS forks.
// Each ported file names its source; all of them are GPL, like Telegram for iOS.
import Foundation
import AccountContext
import TelegramPresentationData
import UIKit
import Display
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
    // MARK: VGRAM — face down and back blurs messages (a switch in the menu, off by default)
    // MARK: VGRAM — frame rate counter in the corner (a switch in the menu, off by default)
    VGFpsMeter.shared.start(window: context.sharedContext.mainWindow)
    // MARK: VGRAM — what changed in this build, shown once after an update
    vgShowWhatsNewIfNeeded(context: context)
    // MARK: VGRAM — item 289: Telegram's hidden settings open the mod's menu
    VGUIHooks.makeModHub = { context in
        return vadoGramHubController(context: context)
    }
    VGUIHooks.makeModVisibilityExceptions = { context in
        return vgramHideExceptionsController(context: context)
    }
    // MARK: VGram — shake the phone to open the VGram menu (a switch in the menu, off by default)
    if let window = context.sharedContext.mainWindow {
        window.motionShake = { [weak context] in
            // MARK: VGRAM — item 289: a hidden mod never opens by a shake, only from Telegram's hidden settings
            guard VadoGramSettings.shakeToOpenMenu, !VadoGramSettings.hideModButton, let context, UIApplication.shared.applicationState == .active else {
                return
            }
            let now = CFAbsoluteTimeGetCurrent()
            if now - vgLastShakeOpen < 1.5 {
                return
            }
            vgLastShakeOpen = now
            guard let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController else {
                return
            }
            // MARK: VGRAM — inside the mod (its menu or any of its pages) a shake closes it, back to where you were
            let stack = navigationController.viewControllers
            if let hubIndex = stack.firstIndex(where: { vgOpenHubControllers.contains($0 as? ViewController) }) {
                if hubIndex > 0 {
                    let _ = navigationController.popToViewController(stack[hubIndex - 1], animated: true)
                }
                return
            }
            let controller = vadoGramHubController(context: context)
            navigationController.pushViewController(controller)
        }
    }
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
private var vgLastShakeOpen: CFAbsoluteTime = 0.0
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
