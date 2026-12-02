import Foundation
import UIKit
import Display
import AccountContext
import PresentationDataUtils
import SGStrings

// MARK: VGRAM — "What's new": after VGRAM is updated, the first launch of the new build shows what changed in it, once.
// A fresh install shows nothing; opening the same build again shows nothing.
private let vgWhatsNewBuildKey = "vadogram.whatsNew.lastBuild"

func vgShowWhatsNewIfNeeded(context: AccountContext) {
    let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
    if build.isEmpty {
        return
    }
    let defaults = UserDefaults.standard
    let previous = defaults.string(forKey: vgWhatsNewBuildKey)
    // Saved before anything is shown, so a crash or a quick close can't bring the window back next time.
    defaults.set(build, forKey: vgWhatsNewBuildKey)
    guard let previous, previous != build else {
        return
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    let text = i18n("VGram.WhatsNew.Text", lang)
    if text == "VGram.WhatsNew.Text" || text.isEmpty {
        return
    }
    let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    let title = (lang == "ru" ? "Что нового в VGRAM " : "What's new in VGRAM ") + version + " (" + build + ")"
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        guard let window = context.sharedContext.mainWindow else {
            return
        }
        let controller = textAlertController(context: context, title: title, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})], actionLayout: .vertical)
        window.present(controller, on: .root)
    }
}
