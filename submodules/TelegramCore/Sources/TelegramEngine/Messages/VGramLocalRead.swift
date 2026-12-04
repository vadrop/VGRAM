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
    /// Marks these chats as read on this device without sending read receipts (item 234, the chat's menu).
    func vgMarkChatsAsReadLocally(peerIds: [EnginePeer.Id]) -> Signal<Never, NoError> {
        let account = self.account
        return account.postbox.transaction { transaction -> Void in
            let ids = peerIds.filter { $0.namespace != Namespaces.Peer.SecretChat }
            VGLocalRead.mark(ids)
            for peerId in ids {
                _internal_togglePeerUnreadMarkInteractively(transaction: transaction, network: account.network, viewTracker: account.viewTracker, peerId: peerId, setToValue: false)
                VGKeptReads.recordLocal(transaction: transaction, peerId: peerId)
            }
        }
        |> ignoreValues
    }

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
                VGKeptReads.recordLocal(transaction: transaction, peerId: peerId)
            }
        }
        |> ignoreValues
    }
}

// MARK: VGRAM — reads kept on this phone (item 233): a chat read in ghost mode or with "Read locally" stays read
// here even when the chat list is reloaded from the server, which still counts those messages as unread. The kept
// mark goes away by itself once the server has caught up (the chat was read normally or on another device).
enum VGKeptReads {
    private static let key = "vadogram.keptReadPeers"
    private static let lock = NSLock()

    static func record(_ peerId: PeerId, maxIncomingReadId: Int32) {
        lock.lock()
        defer { lock.unlock() }
        var stored = (UserDefaults.standard.dictionary(forKey: key) as? [String: Int]) ?? [:]
        let k = "\(peerId.toInt64())"
        stored[k] = max(stored[k] ?? 0, Int(maxIncomingReadId))
        UserDefaults.standard.set(stored, forKey: key)
    }

    static func value(_ peerId: PeerId) -> Int32? {
        lock.lock()
        defer { lock.unlock() }
        guard let stored = UserDefaults.standard.dictionary(forKey: key) as? [String: Int], let value = stored["\(peerId.toInt64())"] else {
            return nil
        }
        return Int32(clamping: value)
    }

    static func remove(_ peerId: PeerId) {
        lock.lock()
        defer { lock.unlock() }
        var stored = (UserDefaults.standard.dictionary(forKey: key) as? [String: Int]) ?? [:]
        if stored.removeValue(forKey: "\(peerId.toInt64())") != nil {
            UserDefaults.standard.set(stored, forKey: key)
        }
    }

    /// Remembers how far the chat is read here, when its read is not sent.
    static func recordLocal(transaction: Transaction, peerId: PeerId) {
        guard let states = transaction.getPeerReadStates(peerId) else {
            return
        }
        for (namespace, state) in states where namespace == Namespaces.Message.Cloud {
            if case let .idBased(maxIncomingReadId, _, _, _, _) = state, maxIncomingReadId > 0 {
                record(peerId, maxIncomingReadId: maxIncomingReadId)
            }
        }
    }
}

/// VGRAM (item 237): the read states the server sends, with this phone's own reads kept (`VGKeptReads`, a chat read
/// in ghost mode or with "Read locally") wherever the server isn't ahead of them. The server can't know about those
/// reads, so it keeps counting the messages as unread: with a count that was wrong on the server (a "1" left over
/// after a deleted message), the badge came back after every chat list update and could not be removed at all, as
/// the regular rule keeps a local read only when it is further than the server's. Returns the states to write and
/// the chats whose read is kept, for which nothing is sent to the server.
func vgKeepLocalReads(transaction: Transaction, _ states: [PeerId: [MessageId.Namespace: PeerReadState]]) -> (states: [PeerId: [MessageId.Namespace: PeerReadState]], kept: Set<PeerId>) {
    var result = states
    var kept = Set<PeerId>()
    for (peerId, namespaces) in states {
        guard let keptId = VGKeptReads.value(peerId), let server = namespaces[Namespaces.Message.Cloud], case let .idBased(serverMaxIncomingReadId, serverMaxOutgoingReadId, serverMaxKnownId, serverCount, serverMarkedUnread) = server else {
            continue
        }
        if serverMaxIncomingReadId > keptId || (serverMaxIncomingReadId >= keptId && serverCount == 0 && !serverMarkedUnread) {
            // Read further on another device, or read normally: the server has caught up
            VGKeptReads.remove(peerId)
            continue
        }
        guard let local = transaction.getPeerReadStates(peerId)?.first(where: { $0.0 == Namespaces.Message.Cloud })?.1, case let .idBased(localMaxIncomingReadId, _, localMaxKnownId, localCount, localMarkedUnread) = local else {
            continue
        }
        if serverCount == 0 && !serverMarkedUnread && localCount == 0 && !localMarkedUnread {
            continue
        }
        var updated = namespaces
        updated[Namespaces.Message.Cloud] = .idBased(maxIncomingReadId: max(localMaxIncomingReadId, keptId, serverMaxIncomingReadId), maxOutgoingReadId: serverMaxOutgoingReadId, maxKnownId: max(serverMaxKnownId, localMaxKnownId), count: localCount, markedUnread: localMarkedUnread)
        result[peerId] = updated
        kept.insert(peerId)
    }
    return (result, kept)
}

/// `transaction.resetIncomingReadStates`, keeping this phone's own reads (`vgKeepLocalReads`).
func vgResetIncomingReadStates(transaction: Transaction, _ states: [PeerId: [MessageId.Namespace: PeerReadState]]) {
    transaction.resetIncomingReadStates(vgKeepLocalReads(transaction: transaction, states).states)
}


/// VGRAM (item 250): messages that exist on this phone only (a kept expired or deleted story) are incoming messages in
/// the Local namespace, which has a read state of its own. Reading a chat moves only the Cloud one, so they stayed
/// unread for good and the chat kept its badge whatever was done. This reads everything outside Cloud.
func vgClearLocalNamespaceUnread(transaction: Transaction, peerId: PeerId) {
    guard let states = transaction.getPeerReadStates(peerId) else {
        return
    }
    var updated: [MessageId.Namespace: PeerReadState] = [:]
    for (namespace, state) in states where namespace != Namespaces.Message.Cloud {
        switch state {
        case let .idBased(maxIncomingReadId, maxOutgoingReadId, maxKnownId, count, markedUnread):
            if count > 0 || markedUnread {
                let top = transaction.getTopPeerMessageId(peerId: peerId, namespace: namespace)?.id ?? maxIncomingReadId
                updated[namespace] = .idBased(maxIncomingReadId: max(maxIncomingReadId, top), maxOutgoingReadId: maxOutgoingReadId, maxKnownId: max(maxKnownId, top), count: 0, markedUnread: false)
            }
        case let .indexBased(maxIncomingReadIndex, maxOutgoingReadIndex, count, markedUnread):
            if count > 0 || markedUnread {
                let top = transaction.getTopPeerMessageIndex(peerId: peerId, namespace: namespace) ?? maxIncomingReadIndex
                updated[namespace] = .indexBased(maxIncomingReadIndex: max(maxIncomingReadIndex, top), maxOutgoingReadIndex: maxOutgoingReadIndex, count: 0, markedUnread: false)
            }
        }
    }
    if !updated.isEmpty {
        // Writing read states drops a pending sync of the chat: it is put back, so a read that is about to go to the
        // server still goes there
        let pending = transaction.getIncomingReadStateSynchronizationOperation(peerId)
        transaction.resetIncomingReadStates([peerId: updated])
        if let pending {
            switch pending {
            case let .Push(_, thenSync):
                transaction.setNeedsIncomingReadStatePush(peerId, thenSync: thenSync)
            case .Validate:
                transaction.setNeedsIncomingReadStateSynchronization(peerId)
            }
        }
    }
}
