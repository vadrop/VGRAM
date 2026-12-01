// MARK: VGram — warn when a chat partner poses as Telegram support (idea from mapix AyuGram)
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import PresentationDataUtils
import SGSimpleSettings
import SGStrings

private var vgWarnedPeers = Set<EnginePeer.Id>()

extension ChatControllerImpl {
    func vgCheckSupportImpersonator() {
        guard VadoGramSettings.warnSupportImpersonators, case .standard(.default) = self.mode, let peerId = self.chatLocation.peerId, peerId.namespace == Namespaces.Peer.CloudUser, !vgWarnedPeers.contains(peerId) else {
            return
        }
        // 777000 is the real Telegram service account.
        if peerId.id._internalGetInt64Value() == 777000 || peerId == self.context.account.peerId {
            return
        }
        let _ = (self.context.engine.data.get(
            TelegramEngine.EngineData.Item.Peer.Peer(id: peerId),
            TelegramEngine.EngineData.Item.Peer.IsContact(id: peerId)
        )
        |> deliverOnMainQueue).startStandalone(next: { [weak self] peer, isContact in
            guard let self, let peer, case let .user(user) = peer, !isContact, !peer.isVerified, user.botInfo == nil else {
                return
            }
            let name = ((user.firstName ?? "") + " " + (user.lastName ?? "") + " " + (peer.addressName ?? "")).lowercased()
            let markers = ["support", "telegram", "поддержк", "телеграм", "тех. под", "security", "безопасност", "служба"]
            guard markers.contains(where: { name.contains($0) }) else {
                return
            }
            vgWarnedPeers.insert(peerId)
            let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
            let lang = presentationData.strings.baseLanguageCode
            self.present(textAlertController(context: self.context, title: i18n("VGram.Impersonator.Title", lang), text: i18n("VGram.Impersonator.Text", lang), actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), in: .window(.root))
        })
    }
}
