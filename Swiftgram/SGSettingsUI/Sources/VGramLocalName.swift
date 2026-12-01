// MARK: VGram — set a local name for a person, group or channel (idea from BananaGram and mad, own code).
import Foundation
import Display
import AccountContext
import TelegramCore
import LocalizedPeerData
import PromptUI
import SGStrings

public func vgLocalNameController(context: AccountContext, peer: EnginePeer) -> ViewController {
    let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
    return promptController(context: context, text: i18n("VGram.LocalName.Prompt", lang), value: VGramLocalNames.name(for: peer.id) ?? "", placeholder: peer.compactDisplayTitle, characterLimit: 64, apply: { value in
        if let value {
            VGramLocalNames.set(value, for: peer.id)
        }
    })
}
