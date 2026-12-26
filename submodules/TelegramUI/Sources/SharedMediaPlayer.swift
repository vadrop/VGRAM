import Foundation
import QuartzCore
import UIKit
import SwiftSignalKit
import TelegramCore
import TelegramUIPreferences
import UniversalMediaPlayer
import AudioFeatureExtraction
import TelegramAudio
import AccountContext
import TelegramUniversalVideoContent
import DeviceProximity
import PeerMessagesMediaPlaylist
import SGSimpleSettings

private enum SharedMediaPlaybackItem: Equatable {
    case audio(MediaPlayer)
    case instantVideo(OverlayInstantVideoNode)
    
    var playbackStatus: Signal<MediaPlayerStatus, NoError> {
        switch self {
            case let .audio(player):
                return player.status
            case let .instantVideo(node):
                return node.status |> map { status in
                    if let status = status {
                        return status
                    } else {
                        return MediaPlayerStatus(generationTimestamp: 0.0, duration: 0.0, dimensions: CGSize(), timestamp: 0.0, baseRate: 1.0, seekId: 0, status: .paused, soundEnabled: true)
                    }
                }
        }
    }
    
    static func ==(lhs: SharedMediaPlaybackItem, rhs: SharedMediaPlaybackItem) -> Bool {
        switch lhs {
            case let .audio(lhsPlayer):
                if case let .audio(rhsPlayer) = rhs, lhsPlayer === rhsPlayer {
                    return true
                } else {
                    return false
                }
            case let .instantVideo(lhsNode):
                if case let .instantVideo(rhsNode) = rhs, lhsNode === rhsNode {
                    return true
                } else {
                    return false
                }
        }
    }
    
    func setActionAtEnd(_ f: @escaping () -> Void) {
        switch self {
            case let .audio(player):
                player.actionAtEnd = .action(f)
            case let .instantVideo(node):
                node.playbackEnded = f
        }
    }
    
    func play() {
        switch self {
            case let .audio(player):
                player.play()
            case let .instantVideo(node):
                node.play()
        }
    }
    
    func pause() {
        switch self {
            case let .audio(player):
                player.pause()
            case let .instantVideo(node):
                node.pause()
        }
    }
    
    func togglePlayPause() {
        switch self {
            case let .audio(player):
                player.togglePlayPause(faded: true)
            case let .instantVideo(node):
                node.togglePlayPause()
        }
    }
    
    func seek(_ timestamp: Double) {
        switch self {
            case let .audio(player):
                player.seek(timestamp: timestamp)
            case let .instantVideo(node):
                node.seek(timestamp)
        }
    }
    
    func setSoundEnabled(_ value: Bool) {
        switch self {
            case .audio:
                break
            case let .instantVideo(node):
                node.setSoundEnabled(value)
        }
    }
    
    func setForceAudioToSpeaker(_ value: Bool) {
        switch self {
            case let .audio(player):
                player.setForceAudioToSpeaker(value)
            case let .instantVideo(node):
                node.setForceAudioToSpeaker(value)
        }
    }
}

final class SharedMediaPlayer {
    static let ayuMusicRateKey = "ayuGram.musicPlaybackRate"

    private weak var context: AccountContext?
    private weak var mediaManager: MediaManager?
    let engine: TelegramEngine
    private let audioSession: ManagedAudioSession
    private let overlayMediaManager: OverlayMediaManager
    private let playerIndex: Int32
    let playlist: SharedMediaPlaylist
    
    private var playbackRate: AudioPlaybackRate
    
    private var proximityManagerIndex: Int?
    private let controlPlaybackWithProximity: Bool
    private var forceAudioToSpeaker = false
    
    private var stateDisposable: Disposable?
    
    private var stateValue: SharedMediaPlaylistState? {
        didSet {
            if self.stateValue != oldValue {
                self.state.set(.single(self.stateValue))
            }
        }
    }
    private let state = Promise<SharedMediaPlaylistState?>(nil)
    
    private var playbackStateValueDisposable: Disposable?
    private var _playbackStateValue: SharedMediaPlayerState?
    private let playbackStateValue = Promise<SharedMediaPlayerState?>()
    var playbackState: Signal<SharedMediaPlayerState?, NoError> {
        return self.playbackStateValue.get()
    }
    
    private let audioLevelPipe = ValuePipe<Float>()
    var audioLevel: Signal<Float, NoError> {
        return self.audioLevelPipe.signal()
    }
    private let audioLevelDisposable = MetaDisposable()
    /// The item's audio player: its analysis frames are subscribed to on demand only (`audioFeatures`).
    private let audioPlayerValue = Promise<MediaPlayer?>(nil)
    var audioFeatures: Signal<[AudioFeatureFrame], NoError> {
        return self.audioPlayerValue.get()
        |> mapToSignal { player -> Signal<[AudioFeatureFrame], NoError> in
            return player?.audioFeatureEvents ?? .never()
        }
    }
    
    private var playbackItem: SharedMediaPlaybackItem? {
        didSet {
            if playbackItem != oldValue {
                switch playbackItem {
                case let .audio(player):
                    self.audioPlayerValue.set(.single(player))
                    let audioLevelPipe = self.audioLevelPipe
                    self.audioLevelDisposable.set((player.audioLevelEvents.startStrict(next: { [weak audioLevelPipe] value in
                        audioLevelPipe?.putNext(value)
                    })))
                default:
                    self.audioPlayerValue.set(.single(nil))
                    self.audioLevelDisposable.set(nil)
                }
            }
        }
    }
    let vgLiveLyricsOwner = UUID()
    private var vgLiveLyricsHadItem = false
    private var vgLiveLyricsTitleKey = ""
    private var vgLiveLyricsTitle = ""
    private var vgLiveLyricsTitleRefresh = -Double.infinity
    private var vgClock: Foundation.Timer?
    private var vgLastTick = 0.0
    private var vgSeconds = 0.0
    private var vgTail: MediaPlayer?
    private var vgStart = 0.0
    private var vgAdvancing = false

    private func vgFinishFade() {
        self.vgTail?.pause()
        self.vgTail = nil
        self.vgAdvancing = false
        if case let .audio(player)? = self.playbackItem { player.vgMixGain(1) }
    }
    private func vgUpdateLiveLyrics(now: Double) {
        guard case .music = self.type, let manager = self.mediaManager as? MediaManagerImpl, manager.vgOwnsLiveLyricsPlayer(self) else { return }
        guard UserDefaults.standard.bool(forKey: "vg.island") else { vgStopLyricsActivity(owner: self.vgLiveLyricsOwner); return }
        let fallback = self.context?.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru") == true ? "Музыка" : "Music"
        guard let value = self._playbackStateValue else {
            if self.vgLiveLyricsHadItem { vgStopLyricsActivity(owner: self.vgLiveLyricsOwner) }
            else { VGRAMLiveLyricsRuntime.shared.loading(owner: self.vgLiveLyricsOwner, fallback: fallback, now: now) }
            return
        }
        guard case let .item(item) = value else {
            VGRAMLiveLyricsRuntime.shared.loading(owner: self.vgLiveLyricsOwner, fallback: fallback, now: now)
            return
        }
        self.vgLiveLyricsHadItem = true
        guard case let .music(title, _, _, _, _) = item.item.displayData else {
            vgStopLyricsActivity(owner: self.vgLiveLyricsOwner)
            return
        }
        var fileId: Int64?
        var displayTitle = title ?? ""
        if case let .telegramFile(reference, _, _) = item.item.playbackData?.source {
            fileId = reference.media.fileId.id
            if displayTitle.isEmpty { displayTitle = reference.media.fileName ?? "" }
        }
        let titleKey = "\(fileId ?? 0)|\(displayTitle)"
        if titleKey != self.vgLiveLyricsTitleKey || now - self.vgLiveLyricsTitleRefresh >= 3 {
            self.vgLiveLyricsTitleKey = titleKey
            self.vgLiveLyricsTitleRefresh = now
            if let fileId, let tag = VGSongTags.get(fileId: fileId), !tag.title.isEmpty { self.vgLiveLyricsTitle = tag.title }
            else { self.vgLiveLyricsTitle = displayTitle }
        }
        VGRAMLiveLyricsRuntime.shared.update(owner: self.vgLiveLyricsOwner, accountId: self.engine.account.peerId.toInt64(), fileId: fileId, title: self.vgLiveLyricsTitle, fallback: fallback, status: item.status, now: now)
    }

    private func vgMusicTick() {
        let now = CACurrentMediaTime()
        let delta = now - self.vgLastTick
        self.vgLastTick = now
        let prefs = UserDefaults.standard
        let deadline = prefs.double(forKey:"vg.sleepUntil")
        if deadline > 0, Date().timeIntervalSince1970 >= deadline {
            prefs.removeObject(forKey:"vg.sleepUntil")
            self.control(.playback(.pause))
            vgStopLyricsActivity(owner: self.vgLiveLyricsOwner)
            return
        }
        self.vgUpdateLiveLyrics(now: now)
        guard let value = self._playbackStateValue, case let .item(item) = value,
              case let .audio(current)? = self.playbackItem else { return }
        if let tail = self.vgTail, tail !== current {
            let f = min(1.0,max(0.0,(now-self.vgStart)/3.0))
            tail.vgMixGain(cos(f * Double.pi / 2))
            current.vgMixGain(sin(f * Double.pi / 2))
            if f >= 1 { self.vgFinishFade() }
        }
        guard case .playing = item.status.status else { return }
        if delta > 0, delta < 2 { self.vgSeconds += delta }
        if self.vgSeconds >= 1.0 {
            let date = Date()
            let key = "vg.listen.\(self.engine.account.peerId.toInt64())"
            var log = prefs.dictionary(forKey:key) as? [String:Int] ?? [:]
            let day = String(Int(Calendar.current.startOfDay(for:date).timeIntervalSince1970))
            log[day,default:0] += Int(self.vgSeconds)
            self.vgSeconds.formTruncatingRemainder(dividingBy:1)
            if log.count > 367 { log = log.filter { (Double($0.key) ?? 0) > date.timeIntervalSince1970 - 366*86400 } }
            prefs.set(log,forKey:key)
        }
        guard prefs.bool(forKey:"vg.fade"), self.vgTail == nil, !self.vgAdvancing, item.status.duration > 12 else { return }
        if case .item = self.playlist.looping { return }
        if (self.playlist as? PeerMessagesMediaPlaylist)?.vgRepeatsSingleSong == true { return }
        let remaining = item.status.duration - item.status.timestamp
        guard remaining > 0.6, remaining <= 3 else { return }
        switch item.order {
        case .regular: guard item.previousItem != nil else { return }
        case .reversed: guard item.nextItem != nil else { return }
        case .random: return
        }
        self.vgAdvancing = true
        self.vgStart = now
        self.scheduledPlaybackAction = .play
        self.playlist.control(.next)
    }
    private var currentPlayedToEnd = false
    private var scheduledPlaybackAction: SharedMediaPlayerPlaybackControlAction?
    private var scheduledStartTime: Double?
    
    private let markItemAsPlayedDisposable = MetaDisposable()
    
    var playedToEnd: (() -> Void)?
    var cancelled: (() -> Void)?
    
    private var inForegroundDisposable: Disposable?
    
    private var currentPrefetchItems: (SharedMediaPlaybackDataSource, SharedMediaPlaybackDataSource)?
    private let prefetchDisposable = MetaDisposable()
    
    let type: MediaManagerPlayerType
    
    init(context: AccountContext, mediaManager: MediaManager, inForeground: Signal<Bool, NoError>, engine: TelegramEngine, audioSession: ManagedAudioSession, overlayMediaManager: OverlayMediaManager, playlist: SharedMediaPlaylist, initialOrder: MusicPlaybackSettingsOrder, initialLooping: MusicPlaybackSettingsLooping, initialPlaybackRate: AudioPlaybackRate, playerIndex: Int32, controlPlaybackWithProximity: Bool, type: MediaManagerPlayerType, continueInstantVideoLoopAfterFinish: Bool) {
        self.context = context
        self.mediaManager = mediaManager
        self.engine = engine
        self.audioSession = audioSession
        self.overlayMediaManager = overlayMediaManager
        playlist.setOrder(initialOrder)
        playlist.setLooping(initialLooping)
        self.playlist = playlist
        self.playerIndex = playerIndex
        if type == .music, AyuGramSettings.shared.extra.rememberPlaybackSpeed, let storedRate = UserDefaults.standard.object(forKey: SharedMediaPlayer.ayuMusicRateKey) as? Int32 {
            self.playbackRate = AudioPlaybackRate(rawValue: storedRate)
        } else {
            self.playbackRate = initialPlaybackRate
        }
        self.controlPlaybackWithProximity = controlPlaybackWithProximity
        self.type = type
        
        if controlPlaybackWithProximity {
            self.forceAudioToSpeaker = !DeviceProximityManager.shared().currentValue()
        } else {
            self.forceAudioToSpeaker = true
        }
        
        playlist.currentItemDisappeared = { [weak self] in
            self?.cancelled?()
        }
        
        self.stateDisposable = (playlist.state
        |> deliverOnMainQueue).startStrict(next: { [weak self] state in
            if let strongSelf = self {
                let previousPlaybackItem = strongSelf.playbackItem
                strongSelf.updatePrefetchItems(item: state.item, previousItem: state.previousItem, nextItem: state.nextItem, ordering: state.order)
                if state.item?.playbackData != strongSelf.stateValue?.item?.playbackData {
                    if let playbackItem = strongSelf.playbackItem {
                        switch playbackItem {
                            case let .audio(outgoing):
                                if strongSelf.vgAdvancing, strongSelf.vgTail == nil, state.item != nil {
                                    strongSelf.vgTail = outgoing
                                    outgoing.actionAtEnd = .action({})
                                    strongSelf.vgAdvancing = false
                                } else {
                                    playbackItem.pause()
                                }
                            case let .instantVideo(node):
                               node.setSoundEnabled(false)
                               strongSelf.overlayMediaManager.controller?.removeNode(node, customTransition: false)
                        }
                    }
                    strongSelf.playbackItem = nil
                    if let item = state.item, let playbackData = item.playbackData {
                        let rateValue: Double
                        if case .music = playbackData.type, !AyuGramSettings.shared.extra.rememberPlaybackSpeed {
                            rateValue = 1.0
                        } else {
                            rateValue = strongSelf.playbackRate.doubleValue
                        }
                        
                        switch playbackData.type {
                            case .voice, .music:
                                switch playbackData.source {
                                    case let .telegramFile(fileReference, _, _):
                                    strongSelf.playbackItem = .audio(MediaPlayer(audioSessionManager: strongSelf.audioSession, postbox: strongSelf.engine.account.postbox, userLocation: .other,  userContentType: .audio, resourceReference: fileReference.resourceReference(fileReference.media.resource), streamable: playbackData.type == .music ? .conservative : .none, video: false, preferSoftwareDecoding: false, enableSound: true, baseRate: rateValue, fetchAutomatically: true, playAndRecord: controlPlaybackWithProximity, isAudioVideoMessage: playbackData.type == .voice))
                                }
                            case .instantVideo:
                                if let mediaManager = strongSelf.mediaManager, let context = strongSelf.context, let item = item as? MessageMediaPlaylistItem {
                                    switch playbackData.source {
                                        case let .telegramFile(fileReference, _, _):
                                        let videoNode = OverlayInstantVideoNode(context: context, audioSession: strongSelf.audioSession, manager: mediaManager.universalVideoManager, content: NativeVideoContent(id: .message(item.message.stableId, fileReference.media.fileId), userLocation: .peer(item.message.id.peerId), fileReference: fileReference, enableSound: false, baseRate: rateValue, isAudioVideoMessage: true, captureProtected: item.message.isCopyProtected(), storeAfterDownload: nil), close: { [weak mediaManager] in
                                                mediaManager?.setPlaylist(nil, type: .voice, control: .playback(.pause))
                                            })
                                            strongSelf.playbackItem = .instantVideo(videoNode)
                                            videoNode.setSoundEnabled(true)
                                        videoNode.setBaseRate(rateValue)
                                    }
                                }
                        }
                    }
                    if let playbackItem = strongSelf.playbackItem {
                        playbackItem.setForceAudioToSpeaker(strongSelf.forceAudioToSpeaker)
                        playbackItem.setActionAtEnd({
                            Queue.mainQueue().async {
                                if let strongSelf = self {
                                    // MARK: VGRAM — item 292: a voice message or round never repeats by the music player's
                                    // «repeat one»; only the «Повторять кружок» switch repeats a round
                                    if strongSelf.type == .music, VGDuet.active?.finished(strongSelf.playlist) == true { return }
                                    var vgLooping = strongSelf.playlist.looping
                                    if (strongSelf.playlist as? PeerMessagesMediaPlaylist)?.vgRepeatsSingleSong == true {
                                        vgLooping = .item
                                    }
                                    if case .voice = strongSelf.type {
                                        vgLooping = .none
                                    }
                                    switch vgLooping {
                                        case .item:
                                            strongSelf.playbackItem?.seek(0.0)
                                            strongSelf.playbackItem?.play()
                                        default:
                                            // MARK: VGram — "Repeat round videos": a round starts again from the beginning
                                            if case .voice = strongSelf.type, case .instantVideo? = strongSelf.playbackItem, UserDefaults.standard.bool(forKey: "vadogram.repeatRound") {
                                                strongSelf.playbackItem?.seek(0.0)
                                                strongSelf.playbackItem?.play()
                                                return
                                            }
                                            // MARK: VGRAM — a voice message or a round that played to its end stops (and a round
                                            // closes): it doesn't start again and the next one doesn't start by itself
                                            if case .voice = strongSelf.type {
                                                strongSelf.stop()
                                                if case .instantVideo? = strongSelf.playbackItem {
                                                    strongSelf.mediaManager?.setPlaylist(nil, type: .voice, control: .playback(.pause))
                                                }
                                                return
                                            }
                                            if strongSelf.type == .voice, AyuGramSettings.shared.extra.noVoiceAutoplay {
                                                strongSelf.playbackItem?.pause()
                                                strongSelf.playedToEnd?()
                                            } else {
                                                strongSelf.scheduledPlaybackAction = .play
                                                strongSelf.control(.next)
                                            }
                                    }
                                }
                            }
                        })
                        switch playbackItem {
                            case .audio:
                                break
                            case let .instantVideo(node):
                                strongSelf.overlayMediaManager.controller?.addNode(node, customTransition: false)
                        }
                        
                        if let scheduledPlaybackAction = strongSelf.scheduledPlaybackAction {
                            strongSelf.scheduledPlaybackAction = nil
                            let scheduledStartTime = strongSelf.scheduledStartTime
                            strongSelf.scheduledStartTime = nil
                            
                            switch scheduledPlaybackAction {
                                case .play:
                                    switch playbackItem {
                                        case let .audio(player):
                                            if let scheduledStartTime = scheduledStartTime {
                                                player.seek(timestamp: scheduledStartTime)
                                                player.play()
                                            } else {
                                                player.play()
                                            }
                                        case let .instantVideo(node):
                                            if let scheduledStartTime = scheduledStartTime {
                                                node.seek(scheduledStartTime)
                                                node.playOnceWithSound(playAndRecord: controlPlaybackWithProximity)
                                            } else {
                                                node.playOnceWithSound(playAndRecord: controlPlaybackWithProximity)
                                            }
                                    }
                                case .pause:
                                    playbackItem.pause()
                                case .togglePlayPause:
                                    playbackItem.togglePlayPause()
                            }
                        }
                    }
                }
                
                if strongSelf.currentPlayedToEnd != state.playedToEnd {
                    strongSelf.currentPlayedToEnd = state.playedToEnd
                    if state.playedToEnd {
                        if let playbackItem = strongSelf.playbackItem {
                            switch playbackItem {
                                case let .audio(player):
                                    player.pause()
                                case let .instantVideo(node):
                                    if continueInstantVideoLoopAfterFinish {
                                        node.setSoundEnabled(false)
                                    } else {
                                        node.pause()
                                    }
                            }
                        }
                        strongSelf.playedToEnd?()
                    }
                }
                
                let updatePlaybackState = strongSelf.stateValue != state || strongSelf.playbackItem != previousPlaybackItem
                strongSelf.stateValue = state
                
                if updatePlaybackState {
                    let playlistId = strongSelf.playlist.id
                    let playlistLocation = strongSelf.playlist.location
                    let playerIndex = strongSelf.playerIndex
                    if let playbackItem = strongSelf.playbackItem, let item = state.item {
                        strongSelf.playbackStateValue.set(playbackItem.playbackStatus
                        |> map { itemStatus in
                            return .item(SharedMediaPlayerItemPlaybackState(playlistId: playlistId, playlistLocation: playlistLocation, item: item, previousItem: state.previousItem, nextItem: state.nextItem, status: itemStatus, order: state.order, looping: state.looping, playerIndex: playerIndex))
                        })
                    strongSelf.markItemAsPlayedDisposable.set((playbackItem.playbackStatus
                        |> filter { status in
                            if case .playing = status.status {
                                return true
                            } else {
                                return false
                            }
                        }
                        |> take(1)
                        |> deliverOnMainQueue).startStrict(next: { next in
                            if let strongSelf = self {
                                strongSelf.playlist.onItemPlaybackStarted(item)
                            }
                        }))
                    } else {
                        if state.item != nil || state.loading {
                            strongSelf.playbackStateValue.set(.single(.loading))
                        } else {
                            strongSelf.playbackStateValue.set(.single(nil))
                            if !state.loading {
                                if let proximityManagerIndex = strongSelf.proximityManagerIndex {
                                    DeviceProximityManager.shared().remove(proximityManagerIndex)
                                }
                            }
                        }
                    }
                }
            }
        })
        
        if case .music = type {
            let clock = Foundation.Timer(timeInterval:0.15,repeats:true) { [weak self] _ in self?.vgMusicTick() }
            self.vgClock = clock
            RunLoop.main.add(clock, forMode: .common)
        }
        self.playbackStateValueDisposable = (self.playbackState
        |> deliverOnMainQueue).startStrict(next: { [weak self] value in
            self?._playbackStateValue = value
            self?.vgUpdateLiveLyrics(now: CACurrentMediaTime())
        })
        
        if controlPlaybackWithProximity {
            self.proximityManagerIndex = DeviceProximityManager.shared().add { [weak self] value in
                let forceAudioToSpeaker = !value
                if let strongSelf = self, strongSelf.forceAudioToSpeaker != forceAudioToSpeaker {
                    strongSelf.forceAudioToSpeaker = forceAudioToSpeaker
                    strongSelf.playbackItem?.setForceAudioToSpeaker(forceAudioToSpeaker)
                    if !forceAudioToSpeaker {
                        // A voice or video message is being recorded: the sensor is covered by the user's face
                        // while speaking, not to ask for playback on the ear speaker. Resuming would push a
                        // playback audio session on top of the recorder's, and the recorder stops as soon as
                        // its session is deactivated.
                        //
                        // Only the resume is skipped, and the state above is tracked either way. This block is
                        // edge-triggered on forceAudioToSpeaker, so returning before the assignment would
                        // strand it at its old value for good: the sensor and the stored value would disagree
                        // from then on, and the next playback would take the wrong route - the ear speaker
                        // with the phone in hand, i.e. inaudible. The assignment is safe here because the
                        // playback holder is inactive while a recorder holds the session, so setOutputMode
                        // only records the intended mode instead of touching the live session.
                        if strongSelf.audioSession.getIsRecordingActive() {
                            return
                        }
                        if let playbackStateValue = strongSelf._playbackStateValue, case let .item(item) = playbackStateValue, item.status.timestamp < 1.5 {
                            strongSelf.control(.seek(0.0))
                        }
                        strongSelf.control(.playback(.play))
                    } else {
                        strongSelf.control(.playback(.pause))
                    }
                }
            }
        }
    }
    
    deinit {
        self.vgClock?.invalidate()
        self.vgTail?.pause()
        if case .music = self.type { vgStopLyricsActivity(owner: self.vgLiveLyricsOwner) }
        self.stateDisposable?.dispose()
        self.markItemAsPlayedDisposable.dispose()
        self.inForegroundDisposable?.dispose()
        self.playbackStateValueDisposable?.dispose()
        self.prefetchDisposable.dispose()
        self.audioLevelDisposable.dispose()
        
        if let proximityManagerIndex = self.proximityManagerIndex {
            DeviceProximityManager.shared().remove(proximityManagerIndex)
        }
        
        if let playbackItem = self.playbackItem {
            switch playbackItem {
                case .audio:
                    playbackItem.pause()
                case let .instantVideo(node):
                    node.setSoundEnabled(false)
                    self.overlayMediaManager.controller?.removeNode(node, customTransition: false)
            }
        }
    }
    
    func control(_ action: SharedMediaPlayerControlAction) {
        if self.vgTail != nil || self.vgAdvancing { self.vgFinishFade() }
        switch action {
            case .next:
                self.scheduledPlaybackAction = .play
                self.playlist.control(.next)
            case .previous:
                let threshold: Double = 5.0
                if let playbackStateValue = self._playbackStateValue, case let .item(item) = playbackStateValue, item.status.duration > threshold, item.status.timestamp > threshold {
                    self.control(.seek(0.0))
                } else {
                    self.scheduledPlaybackAction = .play
                    self.playlist.control(.previous)
                }
            case let .playback(action):
                if let playbackItem = self.playbackItem {
                    switch action {
                        case .play:
                            playbackItem.play()
                        case .pause:
                            playbackItem.pause()
                        case .togglePlayPause:
                            playbackItem.togglePlayPause()
                    }
                } else {
                    self.scheduledPlaybackAction = action
                }
            case let .seek(timestamp):
                if let playbackItem = self.playbackItem {
                    playbackItem.seek(timestamp)
                } else {
                    self.scheduledPlaybackAction = .play
                    self.scheduledStartTime = timestamp
                }
            case let .setOrder(order):
                self.playlist.setOrder(order)
            case let .setLooping(looping):
                self.playlist.setLooping(looping)
            case let .setBaseRate(baseRate):
                self.playbackRate = baseRate
                if self.type == .music, AyuGramSettings.shared.extra.rememberPlaybackSpeed, baseRate.doubleValue < 4.0 {
                    UserDefaults.standard.set(baseRate.rawValue, forKey: SharedMediaPlayer.ayuMusicRateKey)
                }
                if let playbackItem = self.playbackItem {
                    let rateValue: Double = baseRate.doubleValue
                    switch playbackItem {
                        case let .audio(player):
                            player.setBaseRate(rateValue)
                        case let .instantVideo(node):
                            node.setBaseRate(rateValue)
                    }
                }
        }
    }
    
    func stop() {
        self.vgFinishFade()
        if let playbackItem = self.playbackItem {
            switch playbackItem {
                case let .audio(player):
                    player.pause()
                case let .instantVideo(node):
                    node.setSoundEnabled(false)
            }
        }
    }
    
    private func updatePrefetchItems(item: SharedMediaPlaylistItem?, previousItem: SharedMediaPlaylistItem?, nextItem: SharedMediaPlaylistItem?, ordering: MusicPlaybackSettingsOrder) {
        var prefetchItems: (SharedMediaPlaybackDataSource, SharedMediaPlaybackDataSource)?
        if let playbackData = item?.playbackData {
            switch ordering {
                case .regular:
                    if let previousItem = previousItem?.playbackData {
                        prefetchItems = (playbackData.source, previousItem.source)
                    }
                case .reversed:
                    if let nextItem = nextItem?.playbackData {
                        prefetchItems = (playbackData.source, nextItem.source)
                    }
                case .random:
                    break
            }
        }
        if self.currentPrefetchItems?.0 != prefetchItems?.0 || self.currentPrefetchItems?.1 != prefetchItems?.1 {
            self.currentPrefetchItems = prefetchItems
            if let (current, next) = prefetchItems {
                let fetchedCurrentSignal: Signal<Never, NoError>
                let fetchedNextSignal: Signal<Never, NoError>
                switch current {
                    case let .telegramFile(file, _, _):
                        fetchedCurrentSignal = self.engine.resources.data(resource: EngineMediaResource(file.media.resource))
                        |> mapToSignal { data -> Signal<Void, NoError> in
                            if data.isComplete {
                                return .single(Void())
                            } else {
                                return .complete()
                            }
                        }
                        |> take(1)
                        |> ignoreValues
                }
                switch next {
                    case let .telegramFile(file, _, _):
                        fetchedNextSignal = self.engine.resources.fetch(reference: file.resourceReference(file.media.resource), userLocation: .other, userContentType: .audio)
                        |> ignoreValues
                        |> `catch` { _ -> Signal<Never, NoError> in
                            return .complete()
                        }
                }
                self.prefetchDisposable.set((fetchedCurrentSignal |> then(fetchedNextSignal)).startStrict())
            } else {
                self.prefetchDisposable.set(nil)
            }
        }
    }
}
