import Foundation
internal import TelegramApi
import Postbox
import SwiftSignalKit
import MtProtoKit
import SGSimpleSettings

private typealias SignalKitTimer = SwiftSignalKit.Timer


private final class AccountPresenceManagerImpl {
    private let queue: Queue
    private let network: Network
    let isPerformingUpdate = ValuePromise<Bool>(false, ignoreRepeated: true)
    
    private var shouldKeepOnlinePresenceDisposable: Disposable?
    private let currentRequestDisposable = MetaDisposable()
    private var onlineTimer: SignalKitTimer?
    
    private var wasOnline: Bool = false
    private var vgExceptionObserver: NSObjectProtocol?
    private var vgSettingsObserver: NSObjectProtocol?
    private var scheduleTimer: SignalKitTimer?
    private var vgLastGhostOnline: Bool = SGSimpleSettings.shared.ghostOnlineStatus
    
    init(queue: Queue, shouldKeepOnlinePresence: Signal<Bool, NoError>, network: Network) {
        self.queue = queue
        self.network = network
        
        // MARK: VGRAM — opening or leaving a ghost-mode exception's chat re-sends the presence
        self.vgExceptionObserver = NotificationCenter.default.addObserver(forName: VGGhostExceptions.openChatChangedNotification, object: nil, queue: nil, using: { [weak self] _ in
            queue.async {
                guard let self, SGSimpleSettings.shared.ghostOnlineStatus else {
                    return
                }
                self.updatePresence(self.wasOnline)
            }
        })
        // MARK: VGRAM — turning ghost mode's "hide online" on or off applies at once: the server is told right away,
        // without waiting for the next online refresh or a restart
        self.vgSettingsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil, using: { [weak self] _ in
            queue.async {
                guard let self else {
                    return
                }
                let ghostOnline = SGSimpleSettings.shared.ghostOnlineStatus
                if ghostOnline != self.vgLastGhostOnline {
                    self.vgLastGhostOnline = ghostOnline
                    self.updatePresence(self.wasOnline)
                }
            }
        })
        // Time crossing a schedule boundary does not post a defaults change.
        self.scheduleTimer = SignalKitTimer(timeout: 5, repeat: true, completion: { [weak self] in
            guard let self, self.wasOnline else { return }
            let hidden = SGSimpleSettings.shared.ghostOnlineStatus
            if hidden != self.vgLastGhostOnline {
                self.updatePresence(true)
            }
        }, queue: queue)
        self.scheduleTimer?.start()
        self.shouldKeepOnlinePresenceDisposable = (shouldKeepOnlinePresence
        |> distinctUntilChanged
        |> deliverOn(self.queue)).start(next: { [weak self] value in
            guard let `self` = self else {
                return
            }
            if self.wasOnline != value {
                self.wasOnline = value
                self.updatePresence(value)
            }
        })
    }
    
    deinit {
        self.scheduleTimer?.invalidate()
        assert(self.queue.isCurrent())
        if let vgExceptionObserver = self.vgExceptionObserver {
            NotificationCenter.default.removeObserver(vgExceptionObserver)
        }
        if let vgSettingsObserver = self.vgSettingsObserver {
            NotificationCenter.default.removeObserver(vgSettingsObserver)
        }
        self.shouldKeepOnlinePresenceDisposable?.dispose()
        self.currentRequestDisposable.dispose()
        self.onlineTimer?.invalidate()
    }
    
    private func updatePresence(_ isOnline: Bool) {
        let request: Signal<Api.Bool, MTRpcError>
        // MARK: Swiftgram Mod — Ghost Mode: never report online. Transitions still send
        // an explicit offline ping so any previous online state is cleared, and the online
        // refresh timer is not started.
        // MARK: VGRAM — while a chat ghost mode leaves alone is open, online shows as usual
        self.vgLastGhostOnline = SGSimpleSettings.shared.ghostOnlineStatus
        let isOnline = isOnline && (!self.vgLastGhostOnline || VGGhostExceptions.isExceptedChatOpen)
        self.onlineTimer?.invalidate()
        // MARK: VGram — remember when Telegram last saw you online, for your own "last seen" (only you see it)
        if isOnline || self.onlineTimer != nil {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "vadogram.lastOnlineAt")
        }
        if isOnline {
            let timer = SignalKitTimer(timeout: 30.0, repeat: false, completion: { [weak self] in
                guard let strongSelf = self else {
                    return
                }
                strongSelf.updatePresence(strongSelf.wasOnline)
            }, queue: self.queue)
            self.onlineTimer = timer
            timer.start()
            request = self.network.request(Api.functions.account.updateStatus(offline: .boolFalse))
        } else {
            self.onlineTimer?.invalidate()
            self.onlineTimer = nil
            request = self.network.request(Api.functions.account.updateStatus(offline: .boolTrue))
        }
        self.isPerformingUpdate.set(true)
        self.currentRequestDisposable.set((request
        |> `catch` { _ -> Signal<Api.Bool, NoError> in
            return .single(.boolFalse)
        }
        |> deliverOn(self.queue)).start(completed: { [weak self] in
            guard let strongSelf = self else {
                return
            }
            strongSelf.isPerformingUpdate.set(false)
        }))
    }
}

final class AccountPresenceManager {
    private let queue = Queue()
    private let impl: QueueLocalObject<AccountPresenceManagerImpl>
    
    init(shouldKeepOnlinePresence: Signal<Bool, NoError>, network: Network) {
        let queue = self.queue
        self.impl = QueueLocalObject(queue: self.queue, generate: {
            return AccountPresenceManagerImpl(queue: queue, shouldKeepOnlinePresence: shouldKeepOnlinePresence, network: network)
        })
    }
    
    func isPerformingUpdate() -> Signal<Bool, NoError> {
        return Signal { subscriber in
            let disposable = MetaDisposable()
            self.impl.with { impl in
                disposable.set(impl.isPerformingUpdate.get().start(next: { value in
                    subscriber.putNext(value)
                }))
            }
            return disposable
        }
    }
}
