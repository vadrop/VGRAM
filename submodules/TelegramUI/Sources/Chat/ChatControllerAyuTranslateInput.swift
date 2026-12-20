import Foundation
import UIKit
import SwiftSignalKit
import Display
import TelegramCore
import AccountContext
import TextFormat
import ChatInterfaceState
import ChatPresentationInterfaceState
import UndoUI
import SGStrings
import SGSimpleSettings

extension ChatControllerImpl {
    func ayuTranslateInput(pickLanguage: Bool) {
        guard let peerId = self.chatLocation.peerId else {
            return
        }
        let key = SGSimpleSettings.makeOutgoingLanguageTranslationKey(accountId: self.context.account.peerId.id._internalGetInt64Value(), peerId: peerId.id._internalGetInt64Value())
        let language = SGSimpleSettings.shared.outgoingLanguageTranslation[key] ?? self.contentData?.state.predictedChatLanguage
        guard !pickLanguage, let language else {
            let controller = sgOutgoingTranslationLanguageSelectionController(context: self.context, selectedLanguage: language, completion: { [weak self] toLang in
                var langCode = toLang
                if langCode == "nb" {
                    langCode = "no"
                } else if langCode == "pt-br" {
                    langCode = "pt"
                }
                SGSimpleSettings.shared.outgoingLanguageTranslation[key] = langCode
                if !pickLanguage {
                    Queue.mainQueue().after(0.35) {
                        self?.ayuTranslateInput(pickLanguage: false)
                    }
                }
            })
            self.push(controller)
            return
        }
        let inputText = self.presentationInterfaceState.interfaceState.effectiveInputState.inputText
        guard !inputText.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        let entities = self.presentationInterfaceState.interfaceState.synchronizeableInputState?.entities ?? []
        let _ = (self.context.engine.messages.translate(text: inputText.string, toLang: language, entities: entities)
        |> deliverOnMainQueue).startStandalone(next: { [weak self] result in
            guard let self else {
                return
            }
            guard let result else {
                self.ayuPresentTranslateInputFailure()
                return
            }
            guard self.presentationInterfaceState.interfaceState.effectiveInputState.inputText.isEqual(to: inputText) else { return }
            let newInputText = chatInputStateStringWithAppliedEntities(result.0, entities: result.1)
            let newInputState = ChatTextInputState(inputText: newInputText, selectionRange: newInputText.length ..< newInputText.length)
            self.updateChatPresentationInterfaceState(interactive: true, { state in
                return state.updatedInterfaceState { interfaceState in
                    return interfaceState.withUpdatedEffectiveInputState(newInputState)
                }
            })
        }, error: { [weak self] _ in
            self?.ayuPresentTranslateInputFailure()
        })
    }

    private func ayuPresentTranslateInputFailure() {
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        let text = i18n("Ayu.TranslateInputFailed", presentationData.strings.baseLanguageCode)
        self.present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }), in: .current)
    }
}
