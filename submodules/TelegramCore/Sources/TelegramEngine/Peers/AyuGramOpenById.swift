import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi

private func ayuOpenByIdStore(account: Account, users: [Api.User]) -> Signal<Void, NoError> {
    if users.isEmpty {
        return .single(Void())
    }
    return account.postbox.transaction { transaction -> Void in
        updatePeers(transaction: transaction, accountPeerId: account.peerId, peers: AccumulatedPeers(users: users))
    }
}

private func ayuOpenByIdGetUsers(account: Account, peerId: PeerId, input: Api.InputUser) -> Signal<Void, NoError> {
    return account.network.request(Api.functions.users.getUsers(id: [input]))
    |> map(Optional.init)
    |> `catch` { _ -> Signal<[Api.User]?, NoError> in
        return .single(nil)
    }
    |> mapToSignal { users -> Signal<Void, NoError> in
        return ayuOpenByIdStore(account: account, users: (users ?? []).filter { $0.peerId == peerId })
    }
}

private func ayuOpenByIdDirect(account: Account, peerId: PeerId) -> Signal<Void, NoError> {
    return account.postbox.transaction { transaction -> Int64 in
        if let user = transaction.getPeer(peerId) as? TelegramUser, let accessHash = user.accessHash, case let .personal(value) = accessHash {
            return value
        }
        return 0
    }
    |> mapToSignal { accessHash -> Signal<Void, NoError> in
        return ayuOpenByIdGetUsers(account: account, peerId: peerId, input: .inputUser(.init(userId: peerId.id._internalGetInt64Value(), accessHash: accessHash)))
    }
}


extension TelegramEngine {
    public func vgProfileById(_ id: Int64) -> Signal<EnginePeer?, NoError> {
        guard id > 0, id < (1 << 56) else { return .single(nil) }
        let peerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(id))
        return ayuOpenByIdDirect(account: self.account, peerId: peerId)
        |> mapToSignal { _ -> Signal<EnginePeer?, NoError> in
            self.account.postbox.transaction { transaction -> EnginePeer? in
                guard let user = transaction.getPeer(peerId) as? TelegramUser else { return nil }
                return EnginePeer(user)
            }
        }
    }
}
