// MARK: VadoGram — a passcode or Face ID on chosen chats (idea from Ghostgram and AorusGram, own code).
// The chat's screen is covered until the device owner is confirmed; leaving the chat locks it again.
// The peek preview of a locked chat (long press in the chat list) is covered too. Notifications are not hidden.
import Foundation
import UIKit
import LocalAuthentication
import Display
import TelegramCore
import AccountContext
import SGSimpleSettings
import SGStrings

enum VadoGramChatLock {
    private static func key(_ context: AccountContext) -> String {
        return "vadogram.chatLock.\(context.account.peerId.toInt64())"
    }

    static func lockedPeers(context: AccountContext) -> Set<Int64> {
        let values = UserDefaults.standard.array(forKey: self.key(context)) as? [NSNumber] ?? []
        return Set(values.map { $0.int64Value })
    }

    static func isLocked(context: AccountContext, peerId: EnginePeer.Id) -> Bool {
        return self.lockedPeers(context: context).contains(peerId.toInt64())
    }

    static func setLocked(context: AccountContext, peerId: EnginePeer.Id, locked: Bool) {
        var peers = self.lockedPeers(context: context)
        if locked {
            peers.insert(peerId.toInt64())
        } else {
            peers.remove(peerId.toInt64())
        }
        UserDefaults.standard.set(peers.map { NSNumber(value: $0) }, forKey: self.key(context))
        vadoGramPostSettingsChanged()
    }

    static func authenticate(reason: String, completion: @escaping (Bool) -> Void) {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode on the device: nothing to check against.
            completion(true)
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason, reply: { success, _ in
            DispatchQueue.main.async {
                completion(success)
            }
        })
    }
}

private func vadoGramPostSettingsChanged() {
    NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
}

final class VadoGramChatLockCover: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        self.backgroundColor = .black
        let icon = UIImageView(image: UIImage(systemName: "lock.fill"))
        icon.tintColor = UIColor(white: 1.0, alpha: 0.8)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.contentMode = .scaleAspectFit
        self.addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: self.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 44.0),
            icon.heightAnchor.constraint(equalToConstant: 44.0)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

extension ChatControllerImpl {
    /// Called when the chat screen appears: covers it and asks for Face ID or the passcode if the chat is locked.
    func vadoGramCheckChatLock() {
        guard let peerId = self.chatLocation.peerId, VadoGramChatLock.isLocked(context: self.context, peerId: peerId) else {
            return
        }
        if self.vgChatLockUnlocked {
            return
        }
        let cover: VadoGramChatLockCover
        if let current = self.vgChatLockCover {
            cover = current
        } else {
            cover = VadoGramChatLockCover(frame: self.view.bounds)
            cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            self.view.addSubview(cover)
            self.vgChatLockCover = cover
        }
        self.view.bringSubviewToFront(cover)
        if self.vgChatLockAsking {
            return
        }
        self.vgChatLockAsking = true
        let locale = self.presentationData.strings.baseLanguageCode
        VadoGramChatLock.authenticate(reason: i18n("VadoGram.ChatLock.Reason", locale), completion: { [weak self] success in
            guard let self else {
                return
            }
            self.vgChatLockAsking = false
            if success {
                self.vgChatLockUnlocked = true
                self.vgChatLockCover?.removeFromSuperview()
                self.vgChatLockCover = nil
            } else {
                (self.navigationController as? NavigationController)?.filterController(self, animated: true)
            }
        })
    }
}

extension ChatControllerImpl {
    /// A peek preview (long press on a chat) can't ask for Face ID, so a locked chat's preview stays covered.
    func vadoGramCoverLockedPreview() {
        guard case .standard(.previewing) = self.mode, let peerId = self.chatLocation.peerId, VadoGramChatLock.isLocked(context: self.context, peerId: peerId) else {
            return
        }
        if let subject = self.subject {
            switch subject {
            case .messageOptions, .pinnedMessages:
                // Reply, forward and pinned previews open from inside the chat, which is already unlocked.
                return
            default:
                break
            }
        }
        guard self.vgChatLockCover == nil else {
            return
        }
        let cover = VadoGramChatLockCover(frame: self.view.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(cover)
        self.vgChatLockCover = cover
    }
}
