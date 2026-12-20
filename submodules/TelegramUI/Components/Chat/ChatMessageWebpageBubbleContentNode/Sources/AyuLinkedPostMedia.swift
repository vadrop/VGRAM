import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext

struct AyuLinkedPostTarget: Hashable {
    enum Peer: Hashable {
        case username(String)
        case channel(Int64)
    }

    let peer: Peer
    let messageId: Int32?

    init?(url: String, allowChannel: Bool = false) {
        var string = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !string.contains("://") {
            string = "https://" + string
        }
        guard let parsed = URL(string: string), let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https", var host = parsed.host?.lowercased() else {
            return nil
        }
        if host.hasPrefix("www.") {
            host = String(host.dropFirst(4))
        }
        guard host == "t.me" || host == "telegram.me" || host == "telegram.dog" else {
            return nil
        }
        let components = parsed.path.split(separator: "/").map(String.init)
        guard let first = components.first, components.count >= 2 || allowChannel else {
            return nil
        }
        if first == "c" {
            guard components.count >= 3, let channelId = Int64(components[1]), channelId > 0, let last = components.last, let value = Int32(last), value > 0 else {
                return nil
            }
            self.peer = .channel(channelId)
            self.messageId = value
            return
        }
        if components.count >= 2 && components[1] == "s" {
            return nil
        }
        let reserved: Set<String> = ["joinchat", "addstickers", "addemoji", "share", "proxy", "socks", "login", "invoice", "setlanguage", "addtheme", "bg", "confirmphone", "boost", "giftcode", "addlist", "m", "nft", "contact", "iv", "stars", "msg", "msg_url", "start", "startgroup", "auth"]
        if reserved.contains(first.lowercased()) || first.hasPrefix("+") || first.hasPrefix("$") {
            return nil
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
        guard first.count >= 4, first.count <= 32, first.unicodeScalars.allSatisfy({ allowed.contains($0) }), let firstScalar = first.unicodeScalars.first, CharacterSet.letters.contains(firstScalar) else {
            return nil
        }
        if components.count == 1 {
            self.peer = .username(first.lowercased())
            self.messageId = nil
            return
        }
        guard let last = components.last, let value = Int32(last), value > 0 else {
            return nil
        }
        self.peer = .username(first.lowercased())
        self.messageId = value
    }
}

final class AyuLinkedPostMediaStore {
    static let shared = AyuLinkedPostMediaStore()

    private enum State {
        case loading
        case loaded(EngineRawMedia)
        case failed
    }

    private struct Key: Hashable {
        let accountPeerId: Int64
        let target: AyuLinkedPostTarget
    }

    private let lock = NSLock()
    private var states: [Key: State] = [:]
    private var waiters: [Key: [() -> Void]] = [:]

    private init() {
    }

    static func isAllowed(_ media: EngineRawMedia) -> Bool {
        if media is TelegramMediaImage {
            return true
        }
        if let file = media as? TelegramMediaFile {
            return file.isVideo && !file.isInstantVideo && !file.isVideoSticker && !file.isSticker
        }
        return false
    }

    func media(context: AccountContext, target: AyuLinkedPostTarget) -> EngineRawMedia? {
        let key = Key(accountPeerId: context.account.peerId.toInt64(), target: target)
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        if let state = self.states[key], case let .loaded(media) = state {
            return media
        }
        return nil
    }

    func isFailed(context: AccountContext, target: AyuLinkedPostTarget) -> Bool {
        let key = Key(accountPeerId: context.account.peerId.toInt64(), target: target)
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        if let state = self.states[key], case .failed = state {
            return true
        }
        return false
    }

    func load(context: AccountContext, target: AyuLinkedPostTarget, completion: @escaping () -> Void) {
        let key = Key(accountPeerId: context.account.peerId.toInt64(), target: target)
        self.lock.lock()
        if let state = self.states[key] {
            if case .loading = state {
                self.waiters[key, default: []].append(completion)
            }
            self.lock.unlock()
            return
        }
        self.states[key] = .loading
        self.waiters[key] = [completion]
        self.lock.unlock()

        let peerSignal: Signal<EnginePeer?, NoError>
        switch target.peer {
        case let .username(username):
            peerSignal = context.engine.peers.resolvePeerByName(name: username, referrer: nil)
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
            peerSignal = context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        }

        let mediaSignal: Signal<EngineRawMedia?, NoError> = peerSignal
        |> take(1)
        |> mapToSignal { peer -> Signal<EngineRawMedia?, NoError> in
            guard let peer else {
                return .single(nil)
            }
            guard let targetMessageId = target.messageId else {
                guard case let .channel(channel) = peer, case .broadcast = channel.info else {
                    return .single(nil)
                }
                return context.engine.ayuGramRecentMessages(peerId: peer.id, limit: 10)
                |> take(1)
                |> map { result -> EngineRawMedia? in
                    for message in result.reversed() {
                        if let media = message.media.first(where: { AyuLinkedPostMediaStore.isAllowed($0) }) {
                            return media
                        }
                    }
                    return nil
                }
            }
            let messageId = EngineMessage.Id(peerId: peer.id, namespace: Namespaces.Message.Cloud, id: targetMessageId)
            return context.engine.messages.downloadMessage(messageId: messageId)
            |> take(1)
            |> map { message -> EngineRawMedia? in
                guard let message else {
                    return nil
                }
                return message.media.first(where: { AyuLinkedPostMediaStore.isAllowed($0) })
            }
        }
        |> timeout(20.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(nil))

        let _ = (mediaSignal
        |> deliverOnMainQueue).startStandalone(next: { [weak self] media in
            self?.finish(key: key, media: media)
        }, completed: { [weak self] in
            self?.finish(key: key, media: nil)
        })
    }

    private func finish(key: Key, media: EngineRawMedia?) {
        self.lock.lock()
        guard let state = self.states[key], case .loading = state else {
            self.lock.unlock()
            return
        }
        if let media {
            self.states[key] = .loaded(media)
        } else {
            self.states[key] = .failed
        }
        let callbacks = self.waiters.removeValue(forKey: key) ?? []
        self.lock.unlock()
        if media != nil {
            for callback in callbacks {
                callback()
            }
        }
    }
}
