// MARK: VadoGram — account-theft guards, from BananaGram by decoder-dev (BananaGram → Security).
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import PresentationDataUtils
import SGSimpleSettings
import SGStrings

/// The login codes in a message from Telegram's service account ("Login code: 12345").
func vadoGramLoginCodes(inServiceText text: String) -> Set<String> {
    var result = Set<String>()
    var current = ""
    for character in text + " " {
        if character.isASCII && character.isNumber {
            current.append(character)
        } else {
            if current.count == 5 || current.count == 6 {
                result.insert(current)
            }
            current = ""
        }
    }
    return result
}

/// A text holding one of `codes`, typed as is or with spaces or dashes between the digits.
func vadoGramTextContainsLoginCode(_ text: String, codes: Set<String>) -> Bool {
    if codes.isEmpty {
        return false
    }
    let digitsOnly = text.filter { $0.isNumber }
    for code in codes where text.contains(code) || digitsOnly.contains(code) {
        return true
    }
    return false
}

extension ChatControllerImpl {
    /// When the messages may hold a login code Telegram sent in the last 15 minutes, checks them against the service
    /// account's latest message and calls `send` only if they don't. Returns true when it took the send over.
    func vadoGramGuardLoginCode(peerId: EnginePeer.Id, messages: [EnqueueMessage], send: @escaping () -> Void) -> Bool {
        guard VadoGramSettings.guardLoginCodes else {
            return false
        }
        let serviceId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(777000))
        if peerId == serviceId {
            return false
        }
        var texts: [String] = []
        var forwardsServiceMessage = false
        for message in messages {
            switch message {
            case let .message(text, _, _, _, _, _, _, _, _, _):
                if !text.isEmpty {
                    texts.append(text)
                }
            case let .forward(source, _, _, _, _):
                if source.peerId == serviceId {
                    forwardsServiceMessage = true
                }
            }
        }
        let mayHoldCode = forwardsServiceMessage || texts.contains(where: { $0.filter({ $0.isNumber }).count >= 5 })
        if !mayHoldCode {
            return false
        }
        let _ = (self.context.engine.data.get(TelegramEngine.EngineData.Item.Messages.TopMessage(id: serviceId))
        |> deliverOnMainQueue).startStandalone(next: { [weak self] topMessage in
            guard let self else {
                return
            }
            var codes = Set<String>()
            if let topMessage, Int32(Date().timeIntervalSince1970) - topMessage.timestamp < 15 * 60 {
                codes = vadoGramLoginCodes(inServiceText: topMessage.text)
            }
            let holdsCode = !codes.isEmpty && (forwardsServiceMessage || texts.contains(where: { vadoGramTextContainsLoginCode($0, codes: codes) }))
            if holdsCode {
                let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
                let locale = presentationData.strings.baseLanguageCode
                self.present(textAlertController(context: self.context, title: i18n("VadoGram.Security.Blocked.Title", locale), text: i18n("VadoGram.Security.LoginCode.Text", locale), actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), in: .window(.root))
                return
            }
            send()
        })
        return true
    }

    func vadoGramPresentPhoneSharingBlocked() {
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        let locale = presentationData.strings.baseLanguageCode
        self.present(textAlertController(context: self.context, title: i18n("VadoGram.Security.Blocked.Title", locale), text: i18n("VadoGram.Security.Phone.Text", locale), actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), in: .window(.root))
    }
}
