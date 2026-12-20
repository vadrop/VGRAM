import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AsyncDisplayKit
import Display
import ContextUI
import UndoUI
import AccountContext
import ChatControllerInteraction

struct AyuTelegramLinkPeekTarget {
    enum Peer {
        case username(String)
        case channel(Int64)
    }

    let peer: Peer
    let messageId: Int32?
}

func ayuTelegramLinkPeekTarget(url: String) -> AyuTelegramLinkPeekTarget? {
    var string = url.trimmingCharacters(in: .whitespacesAndNewlines)
    if !string.contains("://") {
        string = "https://" + string
    }
    guard let parsed = URL(string: string), let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
        return nil
    }
    guard var host = parsed.host?.lowercased() else {
        return nil
    }
    if host.hasPrefix("www.") {
        host = String(host.dropFirst(4))
    }
    guard host == "t.me" || host == "telegram.me" || host == "telegram.dog" else {
        return nil
    }
    let components = parsed.path.split(separator: "/").map(String.init)
    guard let first = components.first else {
        return nil
    }
    if first == "c" {
        guard components.count >= 2, let channelId = Int64(components[1]), channelId > 0 else {
            return nil
        }
        var messageId: Int32?
        if let last = components.dropFirst(2).last, let value = Int32(last), value > 0 {
            messageId = value
        }
        return AyuTelegramLinkPeekTarget(peer: .channel(channelId), messageId: messageId)
    }
    let reserved: Set<String> = ["joinchat", "addstickers", "addemoji", "share", "proxy", "socks", "login", "invoice", "setlanguage", "addtheme", "bg", "confirmphone", "boost", "giftcode", "addlist", "m", "nft", "contact", "iv", "stars", "msg", "msg_url", "start", "startgroup", "auth"]
    let lowercasedFirst = first.lowercased()
    if reserved.contains(lowercasedFirst) || first.hasPrefix("+") || first.hasPrefix("$") {
        return nil
    }
    let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
    guard first.count >= 4, first.count <= 32, first.unicodeScalars.allSatisfy({ allowed.contains($0) }), let firstScalar = first.unicodeScalars.first, CharacterSet.letters.contains(firstScalar) else {
        return nil
    }
    var messageId: Int32?
    if components.count >= 2 {
        if components[1] == "s" {
            return nil
        }
        if let last = components.dropFirst().last, let value = Int32(last), value > 0 {
            messageId = value
        }
    }
    return AyuTelegramLinkPeekTarget(peer: .username(first), messageId: messageId)
}

extension ChatControllerImpl {
    var ayuCanPeek: Bool {
        guard case .standard(.default) = self.mode else {
            return false
        }
        return self.presentationInterfaceState.interfaceState.selectionState == nil
    }

    func ayuMakePeekController(peerId: EnginePeer.Id, messageId: EngineMessage.Id?, quote: ChatControllerSubject.MessageHighlight.Quote?) -> ViewController {
        var subject: ChatControllerSubject?
        if let messageId {
            subject = .message(id: .id(messageId), highlight: ChatControllerSubject.MessageHighlight(quote: quote), timecode: nil, setupReply: false)
        }
        let chatController = self.context.sharedContext.makeChatController(context: self.context, chatLocation: .peer(id: peerId), subject: subject, botStart: nil, mode: .standard(.previewing), params: nil)
        chatController.canReadHistory.set(false)
        return chatController
    }

    func ayuPeekSource(peerId: EnginePeer.Id, messageId: EngineMessage.Id?, quote: ChatControllerSubject.MessageHighlight.Quote?, sourceView: UIView, sourceRect: CGRect? = nil) -> ContextContentSource {
        let controller = self.ayuMakePeekController(peerId: peerId, messageId: messageId, quote: quote)
        return .controller(ChatContextControllerContentSourceImpl(controller: controller, sourceView: sourceView, sourceRect: sourceRect, passthroughTouches: true))
    }

    func ayuPresentPeek(source: ContextContentSource, items: [ContextMenuItem]) {
        self.dismissAllTooltips()
        self.chatDisplayNode.dismissInput()
        self.chatDisplayNode.messageTransitionNode.dismissMessageReactionContexts()
        self.canReadHistory.set(false)
        let contextController = makeContextController(presentationData: self.presentationData, source: source, items: .single(ContextController.Items(content: .list(items))), recognizer: nil, gesture: nil)
        contextController.dismissed = { [weak self] in
            self?.canReadHistory.set(true)
        }
        self.presentInGlobalOverlay(contextController)
    }

    func ayuPeekMessage(fromId: EngineMessage.Id?, messageId: EngineMessage.Id, quote: ChatControllerSubject.MessageHighlight.Quote?, sourceView: UIView) {
        guard self.ayuCanPeek else {
            return
        }
        let strings = self.presentationData.strings
        let items: [ContextMenuItem] = [
            .action(ContextMenuActionItem(text: strings.SharedMedia_ViewInChat, icon: { theme in return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/GoToMessage"), color: theme.contextMenu.primaryColor) }, action: { [weak self] _, f in
                f(.dismissWithoutContent)
                guard let self else {
                    return
                }
                if let fromId {
                    self.navigateToMessage(fromId: fromId, id: messageId, params: NavigateToMessageParams(timestamp: nil, quote: quote.flatMap { NavigateToMessageParams.Quote(string: $0.string, offset: $0.offset) }))
                } else {
                    self.navigateToMessage(from: nil, to: .id(messageId, NavigateToMessageParams(timestamp: nil, quote: nil)), forceInCurrentChat: false)
                }
            }))
        ]
        self.ayuPresentPeek(source: self.ayuPeekSource(peerId: messageId.peerId, messageId: messageId, quote: quote, sourceView: sourceView), items: items)
    }

    func ayuPeekPeer(peerId: EnginePeer.Id, sourceView: UIView) {
        guard self.ayuCanPeek else {
            return
        }
        let _ = (self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        |> deliverOnMainQueue).startStandalone(next: { [weak self, weak sourceView] peer in
            guard let self, let sourceView, let peer, self.ayuCanPeek else {
                return
            }
            self.ayuPresentPeek(source: self.ayuPeekSource(peerId: peer.id, messageId: nil, quote: nil, sourceView: sourceView), items: self.ayuPeerPeekItems(peer: peer, messageId: nil, copyText: nil))
        })
    }

    func ayuPeerPeekItems(peer: EnginePeer, messageId: EngineMessage.Id?, copyText: String?) -> [ContextMenuItem] {
        let strings = self.presentationData.strings
        var items: [ContextMenuItem] = []
        let openTitle: String
        let openIcon: String
        if messageId != nil {
            openTitle = strings.SharedMedia_ViewInChat
            openIcon = "Chat/Context Menu/GoToMessage"
        } else if case .user = peer {
            openTitle = strings.Chat_Context_Username_SendMessage
            openIcon = "Chat/Context Menu/MessageBubble"
        } else if case let .channel(channel) = peer, case .broadcast = channel.info {
            openTitle = strings.Chat_Context_Username_OpenChannel
            openIcon = "Chat/Context Menu/Channels"
        } else {
            openTitle = strings.Chat_Context_Username_OpenGroup
            openIcon = "Chat/Context Menu/Groups"
        }
        items.append(.action(ContextMenuActionItem(text: openTitle, icon: { theme in return generateTintedImage(image: UIImage(bundleImageName: openIcon), color: theme.contextMenu.primaryColor) }, action: { [weak self] _, f in
            f(.dismissWithoutContent)
            guard let self else {
                return
            }
            if let messageId {
                self.navigateToMessage(from: nil, to: .id(messageId, NavigateToMessageParams(timestamp: nil, quote: nil)), forceInCurrentChat: false)
            } else {
                self.openPeer(peer: peer, navigation: .chat(textInputState: nil, subject: nil, peekData: nil), fromMessage: nil)
            }
        })))
        items.append(.action(ContextMenuActionItem(text: strings.Chat_Context_Phone_ViewProfile, icon: { theme in return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/User"), color: theme.contextMenu.primaryColor) }, action: { [weak self] _, f in
            f(.dismissWithoutContent)
            self?.openPeer(peer: peer, navigation: .info(ChatControllerInteractionNavigateToPeer.InfoParams(ignoreInSavedMessages: true)), fromMessage: nil)
        })))
        if let copyText {
            items.append(.action(ContextMenuActionItem(text: strings.Conversation_ContextMenuCopyLink, icon: { theme in return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Copy"), color: theme.contextMenu.primaryColor) }, action: { [weak self] _, f in
                f(.default)
                guard let self else {
                    return
                }
                UIPasteboard.general.string = copyText
                self.present(UndoOverlayController(presentationData: self.presentationData, content: .linkCopied(title: nil, text: self.presentationData.strings.Conversation_LinkCopied), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }), in: .current)
            })))
        }
        return items
    }

    func ayuPeekTelegramLink(url: String, params: ChatControllerInteraction.LongTapParams) -> Bool {
        guard self.ayuCanPeek, let target = ayuTelegramLinkPeekTarget(url: url) else {
            return false
        }
        guard let sourceView = params.messageNode?.view ?? params.contentNode?.view else {
            return false
        }
        let peerSignal: Signal<EnginePeer?, NoError>
        switch target.peer {
        case let .username(username):
            peerSignal = self.context.engine.peers.resolvePeerByName(name: username, referrer: nil)
            |> mapToSignal { value -> Signal<EnginePeer?, NoError> in
                switch value {
                case .progress:
                    return .complete()
                case let .result(result):
                    return .single(result)
                }
            }
        case let .channel(channelId):
            let peerId = EnginePeer.Id(namespace: Namespaces.Peer.CloudChannel, id: EnginePeer.Id.Id._internalFromInt64Value(channelId))
            peerSignal = self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        }
        params.progress?.set(.single(true))
        let _ = (peerSignal
        |> take(1)
        |> deliverOnMainQueue).startStandalone(next: { [weak self, weak sourceView] peer in
            params.progress?.set(.single(false))
            guard let self else {
                return
            }
            guard let peer, let sourceView, self.ayuCanPeek else {
                self.openLinkContextMenu(url: url, params: params, ayuSkipPeek: true)
                return
            }
            let messageId = target.messageId.flatMap { EngineMessage.Id(peerId: peer.id, namespace: Namespaces.Message.Cloud, id: $0) }
            let source = self.ayuPeekSource(peerId: peer.id, messageId: messageId, quote: nil, sourceView: sourceView)
            self.ayuPresentPeek(source: source, items: self.ayuPeerPeekItems(peer: peer, messageId: messageId, copyText: url))
        })
        return true
    }
}
