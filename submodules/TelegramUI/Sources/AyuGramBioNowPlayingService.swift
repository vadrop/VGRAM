import Foundation
import MediaPlayer
import SwiftSignalKit
import TelegramCore
import AccountContext
import UniversalMediaPlayer
import SGSimpleSettings

private func vgSystemMusicSignal(accountId: Int64) -> Signal<AyuGramBioNowPlayingTrack?, NoError> {
    return Signal { subscriber in
        let store = AyuGramBioNowPlayingStore.shared
        var timer: SwiftSignalKit.Timer?
        func readTrack() {
            let config = store.config(accountId: accountId)
            guard config.enabled, config.appleMusic, MPMediaLibrary.authorizationStatus() == .authorized else {
                subscriber.putNext(nil)
                return
            }
            let player = MPMusicPlayerController.systemMusicPlayer
            guard player.playbackState == .playing, let item = player.nowPlayingItem, let title = item.title, !title.isEmpty else {
                subscriber.putNext(nil)
                return
            }
            subscriber.putNext(AyuGramBioNowPlayingTrack(title: title, artist: item.artist ?? ""))
        }
        func refresh() {
            timer?.invalidate()
            timer = nil
            let config = store.config(accountId: accountId)
            if config.enabled && config.appleMusic {
                timer = SwiftSignalKit.Timer(timeout: 10, repeat: true, completion: readTrack, queue: .mainQueue())
                timer?.start()
            }
            readTrack()
        }
        let observer = NotificationCenter.default.addObserver(forName: AyuGramBioNowPlayingStore.didChange, object: nil, queue: .main) { _ in
            refresh()
        }
        refresh()
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
            timer?.invalidate()
        }
    }
}

final class AyuGramBioNowPlayingService {
    static let shared = AyuGramBioNowPlayingService()

    private let minimumInterval: Double = 45.0
    private let failureInterval: Double = 300.0

    private var engine: TelegramEngine?
    private var accountId: Int64?
    private var attachment: UInt64 = 0
    private var trackDisposable: Disposable?
    private var aboutDisposable: Disposable?
    private var limitDisposable: Disposable?
    private var settingsObserver: NSObjectProtocol?
    private var track: AyuGramBioNowPlayingTrack?
    private var trackSince: Double = 0.0
    private var about: String?
    private var aboutKnown = false
    private var limit = 70
    private var inFlight = false
    private var lastSentAt: Double = 0.0
    private var blockedUntil: Double = 0.0
    private var recentSent: [String] = []
    private var timer: SwiftSignalKit.Timer?
    private var timerFireAt: Double = 0.0

    private init() {}

    func attach(context: AccountContext) {
        let accountId = context.account.peerId.id._internalGetInt64Value()
        if self.accountId == accountId, self.trackDisposable != nil {
            return
        }
        self.attachment &+= 1
        let attachment = self.attachment
        self.trackDisposable?.dispose()
        self.aboutDisposable?.dispose()
        self.limitDisposable?.dispose()
        self.timer?.invalidate()
        self.timer = nil
        self.timerFireAt = 0.0
        self.engine = context.engine
        self.accountId = accountId
        self.track = nil
        self.trackSince = 0.0
        self.about = nil
        self.aboutKnown = false
        self.limit = Int(context.userLimits.maxAboutLength)
        self.inFlight = false
        self.recentSent = []

        let peerId = context.account.peerId
        let telegram: Signal<AyuGramBioNowPlayingTrack?, NoError> = context.sharedContext.mediaManager.globalMediaPlayerState
        |> map { value -> AyuGramBioNowPlayingTrack? in
            guard let (owner, stateOrLoading, _) = value, owner.peerId.id._internalGetInt64Value() == accountId, case let .state(state) = stateOrLoading else {
                return nil
            }
            guard case .playing = state.status.status else {
                return nil
            }
            guard let displayData = state.item.displayData, case let .music(title, performer, _, _, _) = displayData else {
                return nil
            }
            let cleanTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if cleanTitle.isEmpty {
                return nil
            }
            return AyuGramBioNowPlayingTrack(title: cleanTitle, artist: (performer ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let external = vgBioSpotifySignal(accountId: accountId)
        let music = vgSystemMusicSignal(accountId: accountId)
        self.trackDisposable = (combineLatest(telegram, music, external)
        |> map { telegram, music, external -> AyuGramBioNowPlayingTrack? in
            return telegram ?? music ?? external
        }
        |> distinctUntilChanged
        |> deliverOnMainQueue).start(next: { [weak self] track in
            guard let self, self.attachment == attachment else {
                return
            }
            if self.track != track {
                self.track = track
                self.trackSince = CFAbsoluteTimeGetCurrent()
            }
            AyuGramBioNowPlayingStore.shared.setCurrentTrack(accountId: accountId, track: track)
            self.evaluate()
        })

        self.aboutDisposable = (context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.AboutText(id: peerId))
        |> deliverOnMainQueue).start(next: { [weak self] value in
            guard let self, self.attachment == attachment else {
                return
            }
            switch value {
            case let .known(text):
                self.about = text ?? ""
                self.aboutKnown = true
            case .unknown:
                self.aboutKnown = false
            }
            self.evaluate()
        })

        self.limitDisposable = (context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        |> mapToSignal { peer -> Signal<Int, NoError> in
            let isPremium = peer?.isPremium ?? false
            return context.engine.data.subscribe(TelegramEngine.EngineData.Item.Configuration.UserLimits(isPremium: isPremium))
            |> map { limits -> Int in
                return Int(limits.maxAboutLength)
            }
        }
        |> distinctUntilChanged
        |> deliverOnMainQueue).start(next: { [weak self] limit in
            guard let self, self.attachment == attachment else {
                return
            }
            self.limit = max(1, limit)
            self.evaluate()
        })

        let _ = context.engine.peers.fetchAndUpdateCachedPeerData(peerId: peerId).start()

        if self.settingsObserver == nil {
            self.settingsObserver = NotificationCenter.default.addObserver(forName: AyuGramBioNowPlayingStore.didChange, object: nil, queue: .main, using: { [weak self] notification in
                guard let self, let changed = notification.userInfo?["accountId"] as? Int64, changed == self.accountId else {
                    return
                }
                self.evaluate()
            })
        }
    }

    private func isOwn(_ text: String) -> Bool {
        return self.recentSent.contains(text)
    }

    private func remember(_ text: String) {
        self.recentSent.removeAll { $0 == text }
        self.recentSent.append(text)
        if self.recentSent.count > 4 {
            self.recentSent.removeFirst(self.recentSent.count - 4)
        }
    }

    private func desiredBio(config: AyuGramBioNowPlayingConfig, now: Double) -> (String?, Double?) {
        guard let original = config.originalBio else {
            return (nil, nil)
        }
        guard config.enabled, let track = self.track else {
            return (original, nil)
        }
        if config.timeoutMinutes > 0 {
            let expiresAt = self.trackSince + Double(config.timeoutMinutes) * 60.0
            if now >= expiresAt {
                return (original, nil)
            }
            return (AyuGramBioNowPlayingRender.render(template: config.effectiveTemplate, track: track, limit: self.limit), expiresAt)
        }
        return (AyuGramBioNowPlayingRender.render(template: config.effectiveTemplate, track: track, limit: self.limit), nil)
    }

    private func evaluate() {
        guard let accountId = self.accountId, let engine = self.engine, self.aboutKnown, let about = self.about else {
            return
        }
        if self.inFlight {
            return
        }
        let store = AyuGramBioNowPlayingStore.shared
        var config = store.config(accountId: accountId)

        if config.originalBio == nil {
            if !config.enabled {
                return
            }
            store.update(accountId: accountId) { value in
                value.originalBio = about
                value.appliedBio = nil
            }
            config = store.config(accountId: accountId)
        } else if about != config.originalBio, about != config.appliedBio, !self.isOwn(about) {
            store.update(accountId: accountId) { value in
                value.originalBio = about
                value.appliedBio = nil
            }
            config = store.config(accountId: accountId)
        }

        let now = CFAbsoluteTimeGetCurrent()
        let (desired, expiresAt) = self.desiredBio(config: config, now: now)
        guard let target = desired else {
            return
        }

        if target == about {
            if !config.enabled {
                store.update(accountId: accountId) { value in
                    value.originalBio = nil
                    value.appliedBio = nil
                }
            } else if target != config.appliedBio {
                store.update(accountId: accountId) { value in
                    value.appliedBio = target == value.originalBio ? nil : target
                }
            }
            self.schedule(at: expiresAt)
            return
        }

        let readyAt = max(self.lastSentAt + self.minimumInterval, self.blockedUntil)
        if now < readyAt {
            self.schedule(at: expiresAt.map { min($0, readyAt) } ?? readyAt)
            return
        }

        self.inFlight = true
        self.lastSentAt = now
        self.remember(target)
        if config.enabled, target != config.originalBio {
            store.update(accountId: accountId) { value in
                value.appliedBio = target
            }
        }
        let attachment = self.attachment
        let _ = (engine.accountData.updateAbout(about: target)
        |> deliverOnMainQueue).start(error: { [weak self] _ in
            guard let self, self.attachment == attachment else {
                return
            }
            self.inFlight = false
            self.blockedUntil = CFAbsoluteTimeGetCurrent() + self.failureInterval
            self.schedule(at: self.blockedUntil)
        }, completed: { [weak self] in
            guard let self, self.attachment == attachment else {
                return
            }
            self.inFlight = false
            self.about = target
            store.update(accountId: accountId) { value in
                if value.enabled {
                    value.appliedBio = target == value.originalBio ? nil : target
                } else if target == value.originalBio {
                    value.originalBio = nil
                    value.appliedBio = nil
                }
            }
            self.evaluate()
        })
        self.schedule(at: expiresAt)
    }

    private func schedule(at date: Double?) {
        guard let date else {
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        if self.timer != nil, self.timerFireAt > now, self.timerFireAt <= date {
            return
        }
        self.timer?.invalidate()
        self.timerFireAt = date
        let attachment = self.attachment
        let timer = SwiftSignalKit.Timer(timeout: max(1.0, date - now + 0.5), repeat: false, completion: { [weak self] in
            guard let self, self.attachment == attachment else {
                return
            }
            self.timer = nil
            self.timerFireAt = 0.0
            self.evaluate()
        }, queue: Queue.mainQueue())
        self.timer = timer
        timer.start()
    }
}
