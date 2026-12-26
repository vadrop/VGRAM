import Foundation
import UIKit
import TelegramCore
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import Display
import PeerMessagesMediaPlaylist
import UniversalMediaPlayer
import AppLock
import PromptUI
import TelegramUIPreferences
import ChatMessageItemCommon
import AlertComponent

final class VGDuet {
    static private(set) var active: VGDuet?
    static let changed = Notification.Name("VGDuet.changed")
    static func session(_ context: AccountContext) -> VGDuet? {
        guard let room = active, room.context.account.id == context.account.id else { return nil }
        return room
    }
    static func track(_ m: EngineRawMessage) -> TelegramMediaFile? {
        guard m.id.peerId.namespace != Namespaces.Peer.SecretChat, m.minAutoremoveOrClearTimeout == nil,
              !m.isCopyProtected(), m.media.count == 1, let file = m.media.first as? TelegramMediaFile,
              file.isMusic, !file.isVoice, !file.isVideo, !file.isInstantVideo, !file.isAnimated else { return nil }
        for attribute in file.attributes {
            if case let .Audio(voice, _, _, _, _) = attribute, voice { return nil }
        }
        return file
    }
    static func name(_ peer: EnginePeer?) -> String {
        guard let peer, case let .user(user) = peer else { return "VGRAM" }
        let text = [user.firstName,user.lastName].compactMap { $0 }.joined(separator:" ")
        return text.isEmpty ? "VGRAM" : text
    }
    static func known(_ context: AccountContext, _ id: EnginePeer.Id) -> Bool {
        let date = UserDefaults.standard.double(forKey:"vg.duet.contact.\(context.account.peerId.toInt64()).\(id.toInt64())")
        return date > Date().timeIntervalSince1970 - 30*86400
    }
    private static func remember(_ context: AccountContext, _ id: EnginePeer.Id) {
        UserDefaults.standard.set(Date().timeIntervalSince1970,forKey:"vg.duet.contact.\(context.account.peerId.toInt64()).\(id.toInt64())")
    }
    let context: AccountContext
    let contact: EnginePeer
    let host: Bool
    private(set) var ownPeer: EnginePeer?
    private(set) var state: VGDuetState
    private(set) var names: [Int:String] = [:]
    private(set) var accepted = false
    private(set) var error: String?
    private(set) var duration = 0.0
    private(set) var elapsed = 0.0
    private var serial = 0
    private var originals: [Int:EngineRawMessage] = [:]
    private var received: [Int:EngineRawMessage] = [:]
    var currentTrack: EngineRawMessage? {
        guard let key = state.order.current else { return nil }
        return originals[key] ?? received[key]
    }
    private var played: [VGDuetOrder.Part] = []
    private var messageID: EngineMessage.Id?
    private var mediaID: EngineMessage.Id?
    private var uploading: Int?
    private var posted: Int?
    private var pending = false
    private var writing = false
    private var writeAt = 0.0
    private var scheduled = false
    private var loaded: Int?
    private var watch = Set<EngineMessage.Id>()
    private let disposables = DisposableSet()
    private let statusEdit = MetaDisposable()
    private let mediaEdit = MetaDisposable()
    private(set) var playlist: PeerMessagesMediaPlaylist?
    private var applying = false
    private var blockedByVoice = false
    private var actualPlayback: VGDuetPanelPlaybackState = .loading
    private var confirmingEnd = false
    private weak var endAlert: UIViewController?
    var panelPlaybackState: VGDuetPanelPlaybackState {
        if error != nil { return .error }
        if !accepted { return .waiting }
        if !state.playing || blockedByVoice { return .paused }
        if loaded != state.order.current { return .loading }
        return actualPlayback
    }
    func canInstallPlaylist(_ list: SharedMediaPlaylist) -> Bool {
        guard isLive, accepted, loaded == state.order.current, owns(list) else { return false }
        if blockedByVoice {
            // The room will re-attempt a fresh install when the voice player finishes.
            loaded = nil
            playlist = nil
            actualPlayback = .loading
            syncNeeded = true
            return false
        }
        return true
    }
    private var syncNeeded = false
    private var lastSync = 0.0
    private var handoff: UIBackgroundTaskIdentifier = .invalid
    private func endHandoff() {
        guard handoff != .invalid else { return }
        let task = handoff
        handoff = .invalid
        UIApplication.shared.endBackgroundTask(task)
    }
    private func beginHandoff() {
        guard handoff == .invalid else { return }
        handoff = UIApplication.shared.beginBackgroundTask(withName:"VGRAM.Music.Next") { [weak self] in
            self?.endHandoff()
        }
        let task = handoff
        DispatchQueue.main.asyncAfter(deadline:.now()+20) { [weak self] in
            if self?.handoff == task { self?.endHandoff() }
        }
    }
    private var panel: VGDuetPanel?
    private var invitation: String { VGDuetState.prefix + VGDuetState.invite + state.code }
    private var response: String { VGDuetState.prefix + VGDuetState.accepted + state.code }
    private var audioPrefix: String { "VGRAM · Музыка №" + state.code + " · " }
    private var isLive: Bool { Self.active === self }
    private var manager: MediaManager { context.sharedContext.mediaManager }
    private let invitedAt: Double

    private init(context: AccountContext, contact: EnginePeer, host: Bool, code: String, invitedAt: Double = Date().timeIntervalSince1970) {
        self.context = context
        self.contact = contact
        self.host = host
        self.state = VGDuetState(code:code)
        self.invitedAt = invitedAt
    }
    static func start(context: AccountContext, peer: EnginePeer, songs: [EngineRawMessage], title: String, window: UIWindow) {
        guard active == nil, case .user = peer, VGRoom.allowed(peer,context:context) else { return }
        let room = VGDuet(context:context,contact:peer,host:true,code:String(Int.random(in:100000...999999)))
        guard room.add(songs,title:title,place:.end) else { return }
        active = room
        room.open(window)
        guard room.isLive else { return }
        room.send(VGDuetState.invitationText(code:room.state.code,title:title))
    }
    static func inviteCode(_ message: EngineRawMessage) -> String? {
        guard message.id.namespace == Namespaces.Message.Cloud, message.id.peerId.namespace == Namespaces.Peer.CloudUser,
              message.forwardInfo == nil, message.author?.id == message.id.peerId, message.flags.contains(.Incoming),
              abs(Date().timeIntervalSince1970-Double(message.timestamp)) < 600 else { return nil }
        return VGDuetState.invitationCode(text: message.text)
    }
    private static var inviteGate = VGDuetInviteGate()

    // Re-read the original before showing and accepting an invitation: a queued
    // notification may refer to a message that has since been edited or cancelled.
    private static func validateInvite(_ message: EngineRawMessage, code: String, context: AccountContext, completion: @escaping (Bool) -> Void) {
        let location = context.chatLocationInput(for:.peer(id:message.id.peerId),contextHolder:Atomic<ChatLocationContextHolder?>(value:nil))
        let recent = context.account.viewTracker.aroundMessageHistoryViewForLocation(location,index:.upperBound,anchorIndex:.upperBound,count:60,fixedCombinedReadStates:nil)
        let current = context.engine.data.get(TelegramEngine.EngineData.Item.Messages.Message(id:message.id))
        let locked = (context.sharedContext.appLockContext as? AppLockContextImpl)?.isCurrentlyLocked ?? .single(false)
        let _ = (combineLatest(current,recent,context.sharedContext.activeAccountContexts,locked) |> take(1) |> deliverOnMainQueue).startStandalone(next: { latest, history, accounts, isLocked in
            guard !isLocked, accounts.primary?.account.id == context.account.id, let latest, inviteCode(latest._asMessage()) == code else { completion(false); return }
            let terminal = history.0.entries.contains { entry in
                let candidate = entry.message
                return candidate.id.peerId == message.id.peerId && candidate.id.namespace == Namespaces.Message.Cloud && candidate.forwardInfo == nil &&
                    (candidate.author?.id == message.id.peerId || candidate.author?.id == context.account.peerId) && candidate.timestamp >= message.timestamp &&
                    VGDuetState.isTerminal(text:candidate.text,code:code)
            }
            completion(!terminal)
        })
    }

    static func offer(_ message: EngineRawMessage, context: AccountContext, window: UIWindow, manual: Bool = false) {
        guard let code = inviteCode(message), let author = message.author,
              VGRoom.allowed(EnginePeer(author),context:context), active == nil else { return }
        let key = "\(context.account.peerId).\(message.id).\(code)"
        guard let token = inviteGate.reserve(key, manual:manual, now:Date().timeIntervalSince1970) else { return }
        let peer = EnginePeer(author)
        let songList = message.text.components(separatedBy:"\n")[1]
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.IsContact(id:peer.id))
        |> deliverOnMainQueue).startStandalone(next: { [weak window] contact in
            guard let window, UIApplication.shared.applicationState == .active, active == nil, manual || contact, inviteGate.owns(token) else {
                inviteGate.release(token,resolved:false,now:Date().timeIntervalSince1970)
                return
            }
            validateInvite(message,code:code,context:context) { [weak window] valid in
                guard inviteGate.owns(token) else { return }
                guard valid, let window, UIApplication.shared.applicationState == .active, active == nil else {
                    inviteGate.release(token,resolved:!valid,now:Date().timeIntervalSince1970)
                    return
                }
                inviteGate.markShown(token,now:Date().timeIntervalSince1970)
                let title = name(peer) + " приглашает слушать вместе"
                let note = songList + "\nУ обоих должна быть обновлённая версия VGRAM. Пауза и очередь общие. В личном чате обновляются статус и аудио. Добавленные тобой песни передаются при воспроизведении."
                var handled = false
                let alert = textAlertController(context:context,title:title,text:note,actions:[
                    TextAlertAction(type:.genericAction,title:"Отклонить",action:{
                        handled = true
                        guard inviteGate.owns(token) else { return }
                        inviteGate.release(token,resolved:true,now:Date().timeIntervalSince1970)
                        sendText(context,peer.id,VGDuetState.prefix+VGDuetState.declined+code)
                    }),
                    TextAlertAction(type:.defaultAction,title:"Присоединиться",action:{ [weak window] in
                        handled = true
                        guard inviteGate.owns(token) else { return }
                        validateInvite(message,code:code,context:context) { [weak window] valid in
                            guard inviteGate.owns(token) else { return }
                            inviteGate.release(token,resolved:true,now:Date().timeIntervalSince1970)
                            guard valid, let window, active == nil, UIApplication.shared.applicationState == .active, inviteCode(message) != nil else { return }
                            remember(context,peer.id)
                            let room = VGDuet(context:context,contact:peer,host:false,code:code,invitedAt:Double(message.timestamp))
                            active = room
                            room.open(window)
                            guard room.isLive else { return }
                            room.send(room.response + "\nПрисоединился к прослушиванию")
                        }
                    })
                ],actionLayout:.vertical,dismissOnOutsideTap:false)
                (alert as? AlertScreen)?.dismissed = { _ in
                    if !handled { inviteGate.release(token,resolved:false,now:Date().timeIntervalSince1970) }
                }
                context.sharedContext.presentGlobalController(alert,nil)
            }
        })
    }
    private func open(_ window: UIWindow) {
        panel = VGDuetPanel(room:self,window:context.sharedContext.mainWindow?.hostView.containerView.window ?? window)
        if let lock = context.sharedContext.appLockContext as? AppLockContextImpl {
            disposables.add((combineLatest(context.sharedContext.activeAccountContexts,lock.isCurrentlyLocked)
            |> deliverOnMainQueue).start(next:{ [weak self] accounts,locked in
                guard let self, self.isLive else { return }
                if accounts.primary?.account.id != self.context.account.id { self.leave(stopPlayer:true); return }
                self.panel?.isHidden = locked
            }))
        }
        let location = context.chatLocationInput(for:.peer(id:contact.id), contextHolder:Atomic<ChatLocationContextHolder?>(value:nil))
        let signal = context.account.viewTracker.aroundMessageHistoryViewForLocation(location,index:.upperBound,anchorIndex:.upperBound,count:60,fixedCombinedReadStates:nil)
        disposables.add((signal |> deliverOnMainQueue).start(next:{ [weak self] view,_,_ in
            self?.consume(view.entries.map { $0.message })
        }))
        disposables.add((context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id:context.account.peerId)) |> deliverOnMainQueue).start(next:{ [weak self] value in
            self?.ownPeer = value
            self?.refresh()
        }))
        disposables.add((manager.globalMediaPlayerState |> deliverOnMainQueue).start(next:{ [weak self] value in
            guard let self, self.isLive else { return }
            let previous = self.panelPlaybackState
            defer {
                if previous != self.panelPlaybackState { self.refresh() } else { self.panel?.tick() }
            }
            if let (_,_,kind) = value, kind == .voice {
                self.blockedByVoice = true
                self.actualPlayback = .paused
                return
            }
            if self.blockedByVoice {
                self.blockedByVoice = false
                self.syncNeeded = true
                DispatchQueue.main.async { [weak self] in self?.apply() }
            }
            guard let (account,info,kind) = value, account.id == self.context.account.id, kind == .music,
                  case let .state(item) = info, let audio = item.item as? MessageMediaPlaylistItem,
                  let key = self.loaded, audio.message.id == self.received[key]?.id else {
                self.actualPlayback = .loading
                return
            }
            switch item.status.status {
            case .playing: self.actualPlayback = .playing
            case .paused: self.actualPlayback = .paused
            case .buffering: self.actualPlayback = .loading
            }
            self.duration = item.status.duration.isFinite ? item.status.duration : 0
            self.elapsed = item.status.timestamp.isFinite ? item.status.timestamp : 0
            if case .playing = item.status.status { self.endHandoff() }
            if case .playing = item.status.status, self.state.playing, !self.applying,
               abs(self.elapsed-self.state.position) > 1.5, CACurrentMediaTime()-self.lastSync > 5 {
                self.syncNeeded = true
                self.apply()
            }
        }))
        DispatchQueue.main.asyncAfter(deadline:.now()+600) { [weak self] in
            if let self, self.isLive, !self.accepted { self.leave() }
        }
        refresh()
    }
    func refresh() {
        guard isLive else { return }
        panel?.update()
        NotificationCenter.default.post(name:Self.changed,object:nil)
    }
    private func restoreEndConfirmation() {
        guard isLive else { return }
        confirmingEnd = false
        endAlert = nil
        panel?.alpha = 1
    }

    func requestEndConfirmation(presenter: UIViewController? = nil) {
        guard isLive, !confirmingEnd || endAlert == nil else { return }
        confirmingEnd = true
        panel?.alpha = 0
        let ru = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")
        let title = ru ? "Завершить совместное прослушивание?" : "End shared listening?"
        let text = ru ? "Сеанс завершится у обоих участников. Музыка может продолжить играть отдельно." : "The session will end for both listeners. Music can keep playing separately."
        // The full-screen lyrics player is a UIKit modal outside Display's overlay
        // stack: present the same confirmation from that controller so it stays visible.
        if let presenter, presenter.viewIfLoaded?.window != nil {
            let alert = UIAlertController(title:title,message:text,preferredStyle:.alert)
            alert.addAction(UIAlertAction(title:ru ? "Отмена" : "Cancel",style:.cancel,handler:{ [weak self] _ in self?.restoreEndConfirmation() }))
            alert.addAction(UIAlertAction(title:ru ? "Завершить" : "End",style:.destructive,handler:{ [weak self] _ in self?.leave() }))
            endAlert = alert
            presenter.present(alert,animated:true)
            return
        }
        let alert = textAlertController(context:context,title:title,text:text,actions:[
            TextAlertAction(type:.genericAction,title:ru ? "Отмена" : "Cancel",action:{}),
            TextAlertAction(type:.destructiveAction,title:ru ? "Завершить" : "End",action:{ [weak self] in self?.leave() })
        ],dismissOnOutsideTap:false)
        endAlert = alert
        (alert as? AlertScreen)?.dismissed = { [weak self] _ in self?.restoreEndConfirmation() }
        context.sharedContext.presentGlobalController(alert,nil)
    }

    func leave(notify: Bool = true, stopPlayer: Bool = false) {
        guard isLive else { return }
        Self.active = nil
        confirmingEnd = false
        if let controller = endAlert as? ViewController { controller.dismiss() }
        else { endAlert?.dismiss(animated:true) }
        endAlert = nil
        panel?.dismissPanel()
        panel = nil
        disposables.dispose()
        statusEdit.dispose()
        mediaEdit.dispose()
        endHandoff()
        if stopPlayer, let playlist, let manager = manager as? MediaManagerImpl { manager.stopDuetPlaylist(playlist) }
        if notify {
            let terminal = VGDuetState.prefix + VGDuetState.ended + state.code
            // Always send the familiar terminal control record, even before the local invite
            // has received its cloud ID, or if editing it fails/another edit is in flight.
            send(terminal)
            if let id = messageID {
                let _ = context.engine.messages.requestEditMessage(messageId:id,text:terminal,media:.keep,entities:nil,richText:nil,inlineStickers:[:],disableUrlPreview:true).startStandalone()
            }
        }
        NotificationCenter.default.post(name:Self.changed,object:nil)
    }

    private static func sendText(_ context: AccountContext, _ peer: EnginePeer.Id, _ text: String, file: TelegramMediaFile? = nil) {
        let end = (text.components(separatedBy:"\n")[0] as NSString).length
        let bold = MessageTextEntity(range:0..<end,type:.Bold)
        let message = EnqueueMessage.message(text:text,attributes:[TextEntitiesMessageAttribute(entities:[bold]),OutgoingContentInfoMessageAttribute(flags:[.disableLinkPreviews])],inlineStickers:[:],mediaReference:file.map { AnyMediaReference.standalone(media:$0) },threadId:nil,replyToMessageId:nil,replyToStoryId:nil,localGroupingKey:nil,correlationId:nil,bubbleUpEmojiOrStickersets:[])
        let _ = enqueueMessages(account:context.account,peerId:peer,messages:[message]).startStandalone()
    }
    private func send(_ text: String, file: TelegramMediaFile? = nil) {
        Self.sendText(context,contact.id,text,file:file)
    }
    private func consume(_ messages: [EngineRawMessage]) {
        guard isLive else { return }
        var changed = false
        // A terminal packet wins over any status or audio in the same history update.
        let currentMessages = messages.filter { m in
            m.id.peerId == contact.id && m.id.namespace == Namespaces.Message.Cloud && m.forwardInfo == nil && m.text.hasPrefix("VGRAM · ") && Double(m.timestamp) >= floor(invitedAt) - (host ? 30 : 0)
        }
        if currentMessages.contains(where: { $0.author?.id == contact.id && VGDuetState.isTerminal(text:$0.text,code:state.code) }) {
            leave(notify:false)
            return
        }
        for m in currentMessages {
            let mine = m.author?.id == context.account.peerId
            guard mine || m.author?.id == contact.id else { continue }
            let first = String(m.text.prefix(while:{ $0 != "\n" }))
            let isAudio = first.hasPrefix(audioPrefix)
            guard first == invitation || first == response || isAudio else { continue }
            if watch.count < 12, watch.insert(m.id).inserted {
                let updates = context.engine.data.subscribe(TelegramEngine.EngineData.Item.Messages.Message(id:m.id))
                disposables.add((updates |> deliverOnMainQueue).start(next:{ [weak self] value in
                    if let value { self?.consume([value._asMessage()]) }
                }))
            }
            if isAudio {
                guard let key = Int(first.dropFirst(audioPrefix.count)), key != 0, (key > 0) == (mine == host),
                      Self.track(m) != nil else { continue }
                if mine { mediaID = m.id; if uploading == key { uploading = nil; posted = key } }
                if received[key]?.stableVersion != m.stableVersion || received[key]?.id != m.id {
                    received[key] = m
                    names[key] = vgTrackTitle(m).0
                    changed = true
                }
                continue
            }
            if mine {
                if messageID == nil { messageID = m.id; flush() }
                continue
            }
            guard first == response else { continue }
            if host && !accepted && m.text == response+"\nПрисоединился к прослушиванию" {
                accepted = true
                Self.remember(context,contact.id)
                state.set(true,at:0,host:host)
                publish()
                changed = true
            }
            guard !host || accepted else { continue }
            guard let next = VGDuetState(text:m.text,code:state.code,fromHost:!host,names:&names),
                  next.stamp > state.stamp || (next.stamp == state.stamp && next.authorA && !state.authorA) else { continue }
            guard next.order.keys.allSatisfy({ ($0 > 0) != host || originals[$0] != nil }) else { continue }
            accepted = true
            if state.order.current != next.order.current { rememberCurrent() }
            state = next
            pending = false
            syncNeeded = true
            changed = true
        }
        if changed { apply(); refresh() }
    }
    private func publish() {
        pending = true
        flush()
    }
    private func flush() {
        guard isLive, pending, !writing, !scheduled, let id = messageID, state.order.current != nil else { return }
        let delay = writeAt - CACurrentMediaTime()
        if delay > 0 {
            scheduled = true
            DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
                self?.scheduled = false
                self?.flush()
            }
            return
        }
        pending = false
        writing = true
        writeAt = CACurrentMediaTime()+0.9
        let text = state.status(names)
        let start = text.components(separatedBy:"\n").prefix(2).joined(separator:"\n").utf16.count+1
        let attributes = TextEntitiesMessageAttribute(entities:[
            MessageTextEntity(range:0..<response.utf16.count,type:.Bold),
            MessageTextEntity(range:start..<text.utf16.count,type:.BlockQuote(isCollapsed:true))
        ])
        let edit = context.engine.messages.requestEditMessage(messageId:id,text:text,media:.keep,entities:attributes,richText:nil,inlineStickers:[:],disableUrlPreview:true)
        statusEdit.set((edit |> deliverOnMainQueue).start(error:{ [weak self] _ in
            guard let self, self.isLive else { return }
            self.writing = false
            self.error = "Не удалось синхронизировать"
            self.refresh()
            self.flush()
        },completed:{ [weak self] in
            self?.writing = false
            self?.flush()
        }))
    }

    private func share(_ key: Int) {
        guard accepted, (key > 0) == host, let source = originals[key], let file = Self.track(source),
              uploading == nil, posted != key else { return }
        uploading = key
        let caption = audioPrefix+String(key)
        if let id = mediaID {
            let edit = context.engine.messages.requestEditMessage(messageId:id,text:caption,media:.update(.standalone(media:file)),entities:nil,richText:nil,inlineStickers:[:],disableUrlPreview:true)
            mediaEdit.set((edit |> deliverOnMainQueue).start(error:{ [weak self] _ in
                guard let self, self.isLive, self.uploading == key else { return }
                self.uploading = nil
                self.error = "Трек не отправлен · повторить"
                self.refresh()
            }))
        } else {
            send(caption,file:file)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+60) { [weak self] in
            guard let self, self.isLive, self.uploading == key else { return }
            self.uploading = nil
            self.error = "Нет ответа · повторить"
            self.refresh()
        }
    }
    var waiting: Bool { loaded != state.order.current }
    private func apply() {
        guard isLive, accepted, let key = state.order.current else { return }
        if !state.playing { endHandoff() }
        if loaded != key {
            actualPlayback = .loading
            if state.playing { beginHandoff() }
            if loaded != nil {
                applying = true
                manager.playlistControl(.playback(.pause),type:.music)
                applying = false
                loaded = nil
                duration = 0
                elapsed = 0
            }
            if received[key] == nil { if state.playing { share(key) }; return }
        }
        guard !blockedByVoice, !applying, let song = received[key], Self.track(song) != nil else { return }
        applying = true
        defer { applying = false }
        if loaded != key {
            guard state.playing else { return }
            if (key > 0) == host && state.offset == 0 && state.position > 0.35 {
                state.set(true,at:0,host:host)
                publish()
            }
            loaded = key
            let list = PeerMessagesMediaPlaylist(context:context,location:.custom(messages:.single(([song],1,false)),canReorder:false,at:song.id,loadMore:nil,hidePanel:false),chatLocationContextHolder:nil)
            playlist = list
            lastSync = CACurrentMediaTime()
            syncNeeded = false
            manager.setPlaylist((context,list),type:.music,control:.seek(state.position))
        } else if syncNeeded {
            syncNeeded = false
            lastSync = CACurrentMediaTime()
            if !state.playing { manager.playlistControl(.playback(.pause),type:.music) }
            if abs(elapsed-state.position) > 0.25 { manager.playlistControl(.seek(state.position),type:.music) }
            if state.playing { manager.playlistControl(.playback(.play),type:.music) }
        }
    }
    func owns(_ list: SharedMediaPlaylist) -> Bool {
        guard let playlist else { return false }
        return (list as? PeerMessagesMediaPlaylist) === playlist
    }
    func control(_ action: SharedMediaPlayerControlAction, list: SharedMediaPlaylist) -> Bool {
        guard isLive, owns(list), !applying, !blockedByVoice else { return false }
        switch action {
        case .next: advance()
        case .previous: previous()
        case .playback(.togglePlayPause): toggle()
        case .playback(.pause): set(false,elapsed)
        case .playback(.play): set(true,elapsed)
        case let .seek(seconds): set(state.playing,seconds)
        default: return false
        }
        return true
    }
    func finished(_ list: SharedMediaPlaylist) -> Bool {
        guard owns(list) else { return false }
        if loaded == state.order.current && state.playing {
            if state.order.count > 1 { beginHandoff() }
            if host { advance() }
        }
        return true
    }
    private func set(_ play: Bool, _ seconds: Double) {
        guard accepted, isLive else { return }
        state.set(play,at:seconds,host:host)
        syncNeeded = true
        publish()
        apply()
        refresh()
    }
    func toggle() {
        if error != nil {
            error = nil
            publish()
            apply()
            refresh()
            return
        }
        set(!state.playing,elapsed)
    }
    func seek(_ ratio: Double) { if duration > 0 { set(state.playing,duration*ratio) } }
    private func rememberCurrent() {
        guard let p = state.order.parts.first else { return }
        played.append(.init(first:p.first,last:p.first,name:p.name,group:p.group))
        if played.count > 50 { played.removeFirst() }
    }
    func advance() {
        guard accepted, let current = state.order.current else { return }
        if state.order.count == 1 { set(false,0); return }
        rememberCurrent()
        state.order.remove(current)
        set(true,0)
    }
    func previous() {
        guard elapsed < 4, let part = played.last, !state.order.keys.contains(part.first),
              state.order.insert(part,.now) else { set(state.playing,0); return }
        played.removeLast()
        set(true,0)
    }
    func select(_ key: Int, place: VGDuetOrder.Placement?) {
        guard accepted, let p = state.order.parts.first(where:{ ($0.first ... $0.last).contains(key) }) else { return }
        if key == state.order.current { toggle(); return }
        var order = state.order
        order.remove(key)
        guard !order.keys.contains(key) else { return }
        if let place, !order.insert(.init(first:key,last:key,name:p.name),place) { return }
        state.order = order
        if place == .now { set(true,0) }
        else { commitOrder() }
    }
    private func commitOrder() {
        state.set(state.playing,at:state.position,host:host)
        publish()
        apply()
        refresh()
    }
    @discardableResult func add(_ songs: [EngineRawMessage], title: String, place: VGDuetOrder.Placement) -> Bool {
        let valid = songs.filter { Self.track($0) != nil }
        guard !valid.isEmpty, serial + valid.count <= 1000000 else { return false }
        let first = host ? serial+1 : -serial-valid.count
        let part = VGDuetOrder.Part(first:first,last:first+valid.count-1,name:VGDuetOrder.clean(title))
        guard state.order.insert(part,place) else { return false }
        serial += valid.count
        for (i,song) in valid.enumerated() {
            originals[first+i] = song
            names[first+i] = vgTrackTitle(song).0
        }
        if accepted {
            if place == .now { set(true,0) } else { commitOrder() }
        }
        return true
    }
    func presentPanel() { guard isLive else { return }; panel?.alpha = 1; panel?.expand() }
    func openPicker(playlists: Bool) {
        guard isLive else { return }
        panel?.alpha = 0
        vgDuetPick(self, playlists:playlists)
    }
}
