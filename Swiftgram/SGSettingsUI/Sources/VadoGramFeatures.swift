// MARK: VadoGram — features ported from other open-source Telegram iOS forks.
// Each ported file names its source; all of them are GPL, like Telegram for iOS.
import Foundation
import AccountContext
import TelegramPresentationData

/// Called once the main interface is ready (AppDelegate).
public func vadoGramStartFeatures(context: AccountContext) {
    // JS plugins (AyuGram iOS by mapix)
    AyuGramPluginManager.shared.start(context: context)
    // Screen shield while recording (idea from AorusGram)
    VadoGramScreenShield.shared.start(locale: context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode)
    // Notifications through Bark: keeps the Telegram web push subscription registered (off by default)
    VadoGramPushRelay.renew(context: context)
}
