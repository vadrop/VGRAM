import Foundation
import UIKit
import AVFoundation
import SwiftSignalKit
import Display
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import PromptUI
import ChatPresentationInterfaceState
import ChatControllerInteraction
import ChatMessageItemCommon
import ChatMessageItemView

// Sessions stay inside one ordinary Telegram conversation. No server, external URL, or background listener.
final class VGRoom: NSObject {
    static private(set) var current: VGRoom?
    private weak var host: ChatControllerImpl?
    private let context: AccountContext
    private let peer: EnginePeer.Id
    private var me: Int64 { context.account.peerId.toInt64() }
    private let ru: Bool
    private let panel: VGRoomPanel
    private let player = AVPlayer()
    private var state: VGRoomState
    private var library: [Int64: EngineRawMessage] = [:]
    private var accountStatus: EngineMessage.Id?
    private let history = MetaDisposable()
    private let download = MetaDisposable()
    private let edits = MetaDisposable()
    private let search = MetaDisposable()
    private let updates = DisposableSet()
    private var watched = Set<EngineMessage.Id>()
    private var prepared: Int64?
    private var pending: VGRoomState?
    private var lastWrite: TimeInterval = 0
    private var writing = false
    private var statusSent = false
    private var scheduled = false
    private var clock: Any?
    private var observation: NSKeyValueObservation?
    private var tmpURL: URL?
    private var ready = false
    private var failed = false
    private var statusError = false
    private var lastLookup: Int64?
    private var prefetched = Set<Int64>()
    private var endObserver: NSObjectProtocol?
    private var waitUntil: TimeInterval = 0
    private var mediaGeneration = 0

    static func file(_ item: EngineRawMessage) -> TelegramMediaFile? {
        guard item.id.namespace == Namespaces.Message.Cloud, item.id.peerId.namespace != Namespaces.Peer.SecretChat,
              item.minAutoremoveOrClearTimeout == nil, !item.isCopyProtected(),
              let file = item.media.first(where: { $0 is TelegramMediaFile }) as? TelegramMediaFile,
              file.fileId.id != 0, !file.isVoice, !file.isInstantVideo, !file.isAnimated,
              file.isVideo || file.isMusic else { return nil }
        return file
    }

    static func allowed(_ peer: EnginePeer, context: AccountContext) -> Bool {
        guard peer.id != context.account.peerId else { return false }
        switch peer {
        case let .user(user): return user.botInfo == nil && !peer.isDeleted
        case .legacyGroup: return true
        case let .channel(channel):
            if case .broadcast = channel.info { return false }
            return !channel.isForumOrMonoForum
        default: return false
        }
    }

    static func snapshot(_ message: EngineRawMessage) -> VGRoomState? {
        guard message.id.namespace == Namespaces.Message.Cloud, message.forwardInfo == nil,
              let author = message.author?.id, author.namespace == Namespaces.Peer.CloudUser else { return nil }
        return VGRoomState(text: message.text, author: author.toInt64())
    }

    static func action(host: ChatControllerImpl, item: EngineRawMessage) -> (String, () -> Void)? {
        guard host.chatLocation.peerId == item.id.peerId, host.chatLocation.threadId == nil,
              !host.presentationInterfaceState.copyProtectionEnabled, !host.presentationInterfaceState.myCopyProtectionEnabled,
              let raw = host.presentationInterfaceState.renderedPeer?.peer, allowed(EnginePeer(raw), context: host.context),
              canSendMessagesToChat(host.presentationInterfaceState) else { return nil }
        let ru = host.presentationData.strings.baseLanguageCode.hasPrefix("ru")
        if VGDuet.inviteCode(item) != nil {
            return (ru ? "Присоединиться" : "Join", { [weak host] in
                guard let host, let window = host.view.window else { return }
                VGDuet.offer(item,context:host.context,window:window,manual:true)
            })
        }
        if let invite = snapshot(item) {
            return (ru ? "Присоединиться" : "Join", { [weak host] in
                guard let host else { return }
                confirm(host: host, initial: invite, source: nil, joining: true)
            })
        }
        guard let media = file(item) else { return nil }
        if let active = current, active.host === host, active.state.video == media.isVideo {
            guard media.fileId.id != active.state.files.first else { return nil }
            return (ru ? (media.isVideo ? "Смотреть следующим" : "Играть следующую") : "Play next", { [weak active] in
                active?.queue(item)
            })
        }
        if !media.isVideo, case .user = EnginePeer(raw) {
            return (ru ? "Слушать вместе" : "Listen together", { [weak host] in
                guard let host, let window = host.view.window else { return }
                if let active = VGDuet.session(host.context) { active.presentPanel(); return }
                VGDuet.start(context:host.context,peer:EnginePeer(raw),songs:[item],title:vgTrackTitle(item).0,window:window)
            })
        }
        let title = media.isVideo ? (ru ? "Смотреть вместе" : "Watch together") : (ru ? "Слушать вместе" : "Listen together")
        return (title, { [weak host] in
            guard let host else { return }
            invite(host: host, source: item)
        })
    }

    static func invite(host: ChatControllerImpl, source: EngineRawMessage) {
        guard let media = file(source), let peer = host.chatLocation.peerId,
              peer.namespace != Namespaces.Peer.SecretChat, host.chatLocation.threadId == nil,
              !host.presentationInterfaceState.copyProtectionEnabled, canSendMessagesToChat(host.presentationInterfaceState) else { return }
        let initial = VGRoomState(file: media.fileId.id, video: media.isVideo, author: host.context.account.peerId.toInt64())
        confirm(host: host, initial: initial, source: source, joining: false)
    }

    private static func confirm(host: ChatControllerImpl, initial: VGRoomState, source: EngineRawMessage?, joining: Bool) {
        guard let peer = host.chatLocation.peerId else { return }
        let context = host.context
        let ru = host.presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let forward = source.map { $0.id.peerId != peer } ?? false
        let title = initial.video ? (ru ? "Смотреть вместе" : "Watch together") : (ru ? "Слушать вместе" : "Listen together")
        let intro = joining ? "" : (forward ? (ru ? "В этот чат уйдут файл и приглашение. " : "The file and invite will be sent here. ") : (ru ? "В этот чат уйдёт приглашение. " : "An invite will be sent here. "))
        let note = ru ? "Все в чате могут управлять сеансом. Команды обновляют одно видимое сообщение от каждого участника. Файлы загружаются на телефон." : "Everyone in this chat can control playback. Controls update one visible message per participant. Files download to this device."
        let button = joining ? (ru ? "Присоединиться" : "Join") : (ru ? "Отправить" : "Send")
        host.present(textAlertController(context: context, title: title, text: intro + note, actions: [
            TextAlertAction(type: .genericAction, title: host.presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: button, action: { [weak host] in
                guard let host, host.view.window != nil, host.chatLocation.peerId == peer else { return }
                current?.leave()
                let room = VGRoom(host: host, peer: peer, initial: initial, ru: ru)
                current = room
                room.open(source: source, joining: joining)
            })
        ]), in: .window(.root))
    }

    private init(host: ChatControllerImpl, peer: EnginePeer.Id, initial: VGRoomState, ru: Bool) {
        self.host = host
        self.context = host.context
        self.peer = peer
        self.state = initial
        self.ru = ru
        self.panel = VGRoomPanel(video: initial.video, ru: ru)
        super.init()
    }

    private func open(source: EngineRawMessage?, joining: Bool) {
        guard let host else { leave(); return }
        context.sharedContext.mediaManager.playlistControl(.playback(.pause), type: nil)
        panel.detached = { [weak self] in self?.leave() }
        panel.videoLayer.player = player
        panel.play.addTarget(self, action: #selector(toggle), for: .touchUpInside)
        panel.close.addTarget(self, action: #selector(leave), for: .touchUpInside)
        panel.nextButton.addTarget(self, action: #selector(nextTrack), for: .touchUpInside)
        panel.progress.addTarget(self, action: #selector(seek), for: [.touchUpInside, .touchUpOutside])
        panel.add.addTarget(self, action: #selector(choose), for: .touchUpInside)
        panel.title.text = state.video ? (ru ? "Смотрим вместе" : "Watch together") : (ru ? "Слушаем вместе" : "Listen together")
        host.view.addSubview(panel)
        panel.position()
        NotificationCenter.default.addObserver(self, selector: #selector(resize), name: UIDevice.orientationDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(recover), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
        clock = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] _ in self?.displayTime() }
        if let source, let file = Self.file(source) { library[file.fileId.id] = source }
        let location = context.chatLocationInput(for: .peer(id: peer), contextHolder: Atomic<ChatLocationContextHolder?>(value: nil))
        let signal = context.account.viewTracker.aroundMessageHistoryViewForLocation(location, index: .upperBound, anchorIndex: .upperBound, count: 140, fixedCombinedReadStates: nil)
        history.set((signal |> deliverOnMainQueue).start(next: { [weak self] view, _, _ in
            self?.consume(view.entries.map { $0.message })
        }))
        if !joining {
            state.set(false, seconds: 0, by: me)
            publish(forward: source.flatMap { $0.id.peerId == peer ? nil : $0.id })
        }
        prepare()
    }

    @objc private func leave() {
        guard VGRoom.current === self else { return }
        panel.detached = nil
        panel.removeFromSuperview()
        history.dispose()
        download.dispose()
        search.dispose()
        edits.dispose()
        updates.dispose()
        player.pause()
        if let clock { player.removeTimeObserver(clock) }
        releaseItem()
        NotificationCenter.default.removeObserver(self)
        VGRoom.current = nil
    }

    private func consume(_ batch: [EngineRawMessage]) {
        var latest = state
        for item in batch where item.id.peerId == peer {
            if let file = Self.file(item), file.isVideo == state.video {
                library[file.fileId.id] = item
            }
            guard let update = Self.snapshot(item), update.room == state.room, update.video == state.video else { continue }
            if update.author == me {
                if accountStatus == nil { statusError = false }
                statusSent = true
                accountStatus = item.id
                flush()
            }
            if update.supersedes(latest) { latest = update }
            // Continue observing edits even after a busy group has pushed the invite out of the tail.
            if watched.count < 64, watched.insert(item.id).inserted {
                let signal = context.engine.data.subscribe(TelegramEngine.EngineData.Item.Messages.Message(id: item.id))
                updates.add((signal |> deliverOnMainQueue).start(next: { [weak self] value in
                    if let value { self?.consume([value._asMessage()]) }
                }))
            }
        }
        if latest.supersedes(state) {
            state = latest
            pending = nil
            statusError = false
            prepare()
            synchronize()
        } else if prepared == nil { prepare() }
        prefetch()
    }

    private func publish(forward: EngineMessage.Id? = nil) {
        if !statusSent {
            statusSent = true
            var messages: [EnqueueMessage] = []
            if let forward { messages.append(.forward(source: forward, threadId: nil, grouping: .none, attributes: [], correlationId: nil)) }
            messages.append(.message(text: state.text(ru: ru), attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: []))
            let _ = enqueueMessages(account: context.account, peerId: peer, messages: messages).startStandalone()
            DispatchQueue.main.asyncAfter(deadline: .now()+10) { [weak self] in
                guard let self, self.accountStatus == nil else { return }
                self.statusError = true
                self.displayTime()
            }
        } else {
            pending = state
            flush()
        }
    }

    private func flush() {
        guard let id = accountStatus, !writing, !scheduled, let outgoing = pending else { return }
        let delay = lastWrite + 0.65 - CACurrentMediaTime()
        if delay > 0 {
            scheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now()+delay) { [weak self] in
                self?.scheduled = false
                self?.flush()
            }
            return
        }
        pending = nil
        writing = true
        lastWrite = CACurrentMediaTime()
        let edit = context.engine.messages.requestEditMessage(messageId: id, text: outgoing.text(ru: ru), media: .keep, entities: nil, richText: nil, inlineStickers: [:], disableUrlPreview: true)
        edits.set((edit |> deliverOnMainQueue).start(error: { [weak self] _ in
            self?.writing = false
            self?.statusError = true
            self?.displayTime()
            self?.flush()
        }, completed: { [weak self] in
            self?.writing = false
            self?.statusError = false
            self?.flush()
        }))
    }

    private func releaseItem() {
        mediaGeneration += 1
        observation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        player.replaceCurrentItem(with: nil)
        if let tmpURL { try? FileManager.default.removeItem(at: tmpURL) }
        tmpURL = nil
        ready = false
    }

    private func loadChatMedia(_ completion: @escaping () -> Void) {
        let location = SearchMessagesLocation.peer(peerId: peer, fromId: nil, tags: state.video ? .photoOrVideo : .music, reactions: nil, threadId: nil, minDate: nil, maxDate: nil)
        search.set((context.engine.messages.searchMessages(location: location, query: "", state: nil, limit: 300)
            |> take(1) |> deliverOnMainQueue).start(next: { [weak self] result, _ in
                guard let self else { return }
                for message in result.messages where message.id.peerId == self.peer {
                    if let file = Self.file(message), file.isVideo == self.state.video {
                        self.library[file.fileId.id] = message
                    }
                }
                completion()
            }))
    }

    private func prepare() {
        guard let id = state.files.first else { return }
        panel.nextButton.isEnabled = state.files.count > 1
        if prepared == id { return }
        download.set(nil)
        releaseItem()
        prepared = nil
        failed = false
        panel.play.isEnabled = false
        panel.progress.isEnabled = false
        panel.progress.value = 0
        panel.detail.text = ru ? "Загрузка на устройство…" : "Downloading…"
        guard let message = library[id], let file = Self.file(message) else {
            if lastLookup != id {
                lastLookup = id
                loadChatMedia { [weak self] in
                    guard let self, self.state.files.first == id, self.prepared == nil else { return }
                    if self.library[id] != nil { self.prepare() } else { self.problem() }
                }
            }
            return
        }
        prepared = id
        panel.title.text = vgTrackTitle(message).0
        if !state.video, let url = VGDownloads.localURL(id, me) { install(url, temporary: false); return }
        let reference = FileMediaReference.message(message: MessageReference(message), media: file)
        let resources = DisposableSet()
        download.set(resources)
        let token = mediaGeneration
        resources.add(freeMediaFileInteractiveFetched(account: context.account, userLocation: .other, fileReference: reference).start(error: { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.mediaGeneration == token, !self.ready else { return }
                self.problem()
            }
        }))
        let suffix = ((file.fileName ?? "") as NSString).pathExtension.lowercased()
        let ext = ["mp4","m4v","mov","mp3","m4a","aac","wav","flac","aiff","caf"].contains(suffix) ? suffix : (state.video ? "mp4" : (file.mimeType.contains("mpeg") ? "mp3" : "m4a"))
        let signal = context.engine.resources.data(resource: EngineMediaResource(file.resource)) |> filter { $0.isComplete } |> take(1)
        resources.add((signal |> deliverOnMainQueue).start(next: { [weak self] data in
            guard let self, self.mediaGeneration == token else { return }
            if !self.state.video { self.save(message, file.fileId.id) }
            let path = data.path
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
                do {
                    do { try FileManager.default.linkItem(atPath: path, toPath: target.path) }
                    catch { try FileManager.default.copyItem(atPath: path, toPath: target.path) }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.mediaGeneration == token else {
                            try? FileManager.default.removeItem(at: target)
                            return
                        }
                        self.install(target, temporary: true)
                    }
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        if self?.mediaGeneration == token { self?.problem() }
                    }
                }
            }
        }))
    }

    private func save(_ message: EngineRawMessage, _ id: Int64) {
        guard prefetched.insert(id).inserted, VGDownloads.localURL(id, me) == nil else { return }
        VGDownloads.download(context: context, message: message, completion: { [weak self] ok in
            if !ok { self?.prefetched.remove(id) }
        })
    }

    private func prefetch() {
        guard !state.video else { return }
        for id in state.files.dropFirst().prefix(2) {
            if let message = library[id] { save(message, id) }
        }
    }

    private func install(_ url: URL, temporary: Bool) {
        tmpURL = temporary ? url : nil
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self, weak item] _ in
            guard let self, self.player.currentItem === item, self.state.playing else { return }
            self.nextTrack()
        }
        observation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self, item === self.player.currentItem else { return }
                if item.status == .failed { self.problem(); return }
                guard item.status == .readyToPlay else { return }
                self.failed = false
                self.ready = true
                self.panel.progress.isEnabled = true
                self.panel.play.isEnabled = true
                self.synchronize()
            }
        }
    }

    private func problem() {
        failed = true
        panel.play.isEnabled = true
        panel.play.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        panel.detail.text = ru ? "Файл недоступен · повторить" : "File unavailable · retry"
    }

    private var length: Double {
        let value = player.currentItem?.duration.seconds ?? 0
        return value.isFinite ? max(0,value) : 0
    }

    @objc private func resize() {
        DispatchQueue.main.asyncAfter(deadline: .now()+0.35) { [weak self] in self?.panel.position() }
    }
    @objc private func recover() { panel.position(); synchronize() }
    @objc private func interrupted(_ event: Notification) {
        guard let raw = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              raw == AVAudioSession.InterruptionType.ended.rawValue else { return }
        DispatchQueue.main.async { [weak self] in self?.synchronize() }
    }

    private func synchronize() {
        guard ready, prepared == state.files.first, !failed else { return }
        let target = state.position()
        if length > 0, target >= length, state.playing {
            // Don't send a command just because an old invitation was opened.
            player.pause()
            panel.play.setImage(UIImage(systemName:"play.fill"), for: .normal)
            panel.detail.text = ru ? "Воспроизвести заново" : "Play again"
            return
        }
        if !state.playing { player.pause() }
        let current = player.currentTime().seconds
        if !current.isFinite || abs(current-target) > (state.playing ? 0.18 : 0.025) {
            let time = CMTime(seconds: target, preferredTimescale: 600)
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        if state.playing && player.rate == 0 {
            let audio = AVAudioSession.sharedInstance()
            try? audio.setCategory(.playback, mode: state.video ? .moviePlayback : .default)
            try? audio.setActive(true)
            player.play()
        }
        panel.play.setImage(UIImage(systemName: state.playing ? "pause.fill" : "play.fill"), for: .normal)
        displayTime()
    }

    private func displayTime() {
        guard ready, !failed else { return }
        let p = player.currentTime().seconds
        let duration = length
        guard p.isFinite, duration > 0 else { return }
        if !panel.progress.isTracking { panel.progress.value = Float(min(1, p / duration)) }
        func format(_ value: Double) -> String {
            let t = Int(max(0,min(864000,value)))
            return String(format: "%d:%02d", t/60, t%60)
        }
        if statusError { panel.detail.text = ru ? "Команда не доставлена" : "Sync failed"; return }
        let count = state.files.count - 1
        panel.detail.text = format(p) + " / " + format(duration) + (count > 0 ? "  ·  +\(count)" : "")
        // Correct actual stalls, not ordinary packet jitter. Never emit network traffic from the clock.
        if state.playing && player.rate > 0 && !panel.progress.isTracking && abs(p-state.position()) > 0.75 && CACurrentMediaTime() > waitUntil {
            waitUntil = CACurrentMediaTime()+3
            synchronize()
        }
    }

    @objc private func toggle() {
        if failed { prepared = nil; lastLookup = nil; prepare(); return }
        guard ready else { return }
        let ended = length > 0 && state.position() >= length
        state.set(ended || !state.playing, seconds: ended ? 0 : player.currentTime().seconds, by: me)
        publish()
        synchronize()
    }

    @objc private func nextTrack() {
        state.advance(by: me)
        publish()
        prepare()
        synchronize()
        prefetch()
    }

    @objc private func seek() {
        guard ready, length > 0 else { return }
        state.set(state.playing, seconds: Double(panel.progress.value) * max(0, length - 0.05), by: me)
        publish()
        synchronize()
    }

    private func queue(_ message: EngineRawMessage) {
        guard let file = Self.file(message), file.isVideo == state.video, message.id.peerId == peer else { return }
        guard state.enqueue(file.fileId.id, by: me) else {
            panel.detail.text = ru ? "Очередь заполнена" : "Queue full"
            return
        }
        library[file.fileId.id] = message
        publish()
        panel.nextButton.isEnabled = true
        prefetch()
        displayTime()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    @objc private func choose() {
        loadChatMedia { [weak self] in self?.showSelection() }
    }

    private func showSelection() {
        guard let host else { return }
        let sheet = ActionSheetController(presentationData: host.presentationData)
        let options = library.filter { $0.key != state.files.first && $0.value.id.peerId == peer }
            .sorted { $0.value.timestamp > $1.value.timestamp }
        var items: [ActionSheetItem] = []
        if options.isEmpty {
            items.append(ActionSheetTextItem(title: ru ? "Отправь в чат ещё один файл и зажми его, чтобы добавить в очередь." : "Send another file to the chat and hold it to queue it."))
        } else {
            items.append(ActionSheetTextItem(title: state.video ? (ru ? "Смотреть следующим" : "Watch next") : (ru ? "Играть следующую" : "Play next")))
            for (id, message) in options.prefix(24) {
                let number = state.files.firstIndex(of: id).map { "\($0). " } ?? ""
                items.append(ActionSheetButtonItem(title: number + vgTrackTitle(message).0, action: { [weak self, weak sheet] in
                    sheet?.dismissAnimated()
                    self?.queue(message)
                }))
            }
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items),ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: host.presentationData.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        host.present(sheet, in: .window(.root))
    }
}
