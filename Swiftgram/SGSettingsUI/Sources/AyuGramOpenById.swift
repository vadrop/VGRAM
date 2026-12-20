import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import PromptUI
import OverlayStatusController
import SGStrings

public enum AyuGramOpenById {
    public static func parse(_ input: String) -> Int64? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["tg://user?id=", "tg://openmessage?user_id=", "id:", "id", "ID:", "ID"] where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
        guard !text.isEmpty, text.count <= 19, text.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int64(text), value > 0 else {
            return nil
        }
        return value
    }

}
public func ayuGramOpenProfileById(context: AccountContext, id: Int64, push: @escaping (ViewController) -> Void, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let _ = (context.engine.vgProfileById(id) |> deliverOnMainQueue).startStandalone(next: { peer in
        guard let peer else {
            present(textAlertController(context: context, title: nil, text: i18n("Ayu.OpenById.NotFound", data.strings.baseLanguageCode, String(id)), actions: [
                TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
            ]))
            return
        }
        Task { @MainActor in
            if let controller = await context.sharedContext.makePeerInfoController(context: context, updatedPresentationData: nil, peer: peer, mode: .generic, avatarInitiallyExpanded: false, fromChat: false, requestsContext: nil) {
                push(controller)
            }
        }
    })
}

public func ayuGramOpenByIdPrompt(context: AccountContext, push: @escaping (ViewController) -> Void, present: @escaping (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let locale = data.strings.baseLanguageCode
    present(promptController(context: context, text: i18n("Ayu.OpenById.Prompt", locale), value: "", placeholder: "123456789", characterLimit: 40, apply: { value in
        guard let value else {
            return
        }
        guard let id = AyuGramOpenById.parse(value) else {
            present(textAlertController(context: context, title: nil, text: i18n("Ayu.OpenById.Invalid", locale), actions: [
                TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
            ]))
            return
        }
        ayuGramOpenProfileById(context: context, id: id, push: push, present: present)
    }))
}
