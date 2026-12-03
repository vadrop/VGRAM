import Foundation
import Postbox
import SwiftSignalKit

// MARK: VGRAM — "Read locally" (item 145): every chat loses its unread counter on this phone only. The chats are
// marked read here as usual, but for a few minutes their read state is not sent, so nobody gets read receipts —
// the same way ghost mode keeps reads to itself. A chat stays read here until the next sync from the server.
public enum VGLocalRead {
    private static let key = "vadogram.localReadPeers"
    private static let window: TimeInterval = 300.0

    static func mark(_ peerIds: [PeerId]) {
        let now = Date().timeIntervalSince1970
        var stored = (UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:]
        stored = stored.filter { now - $0.value < window }
        for peerId in peerIds {
            stored["\(peerId.toInt64())"] = now
        }
        UserDefaults.standard.set(stored, forKey: key)
    }

    static func contains(_ peerId: PeerId) -> Bool {
        guard let stored = UserDefaults.standard.dictionary(forKey: key) as? [String: Double], let time = stored["\(peerId.toInt64())"] else {
            return false
        }
        return Date().timeIntervalSince1970 - time < window
    }
}

public extension TelegramEngine.Messages {
    /// Marks every chat (main list and archive) as read on this device without sending read receipts.
    func vgMarkAllChatsAsReadLocally() -> Signal<Never, NoError> {
        let account = self.account
        return account.postbox.transaction { transaction -> Void in
            var peerIds: [PeerId] = []
            for groupId in [PeerGroupId.root, PeerGroupId.group(1)] {
                peerIds.append(contentsOf: transaction.getUnreadChatListPeerIds(groupId: groupId, filterPredicate: nil, additionalFilter: nil, stopOnFirstMatch: false))
            }
            // Secret chats report reads by their own protocol: they are left as they are.
            peerIds = peerIds.filter { $0.namespace != Namespaces.Peer.SecretChat }
            VGLocalRead.mark(peerIds)
            for peerId in peerIds {
                _internal_togglePeerUnreadMarkInteractively(transaction: transaction, network: account.network, viewTracker: account.viewTracker, peerId: peerId, setToValue: false)
            }
        }
        |> ignoreValues
    }
}
