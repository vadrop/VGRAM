// MARK: VGram — item 245: «Спам». Long press on Send (text), on a sticker or GIF, or on any message in the chat (photo, video,
// round, GIF, item 278) → «Спам» → how many times (or endlessly).
// Up to 5 messages wait in Telegram's queue at once, so they go as fast as Telegram takes them; «Стоп» takes back the
// ones still waiting (item 276).
// If Telegram asks to wait (FLOOD_WAIT), the network layer waits it out by itself and sending goes on after that.
// A small panel shows the count and has «Стоп» / «Возобновить» and ✕. While sending, the app stays alive in the background.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TextFormat
import PromptUI
import UndoUI
import SGSimpleSettings

private func vgSpamIsRu(_ context: AccountContext) -> Bool {
    return context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")
}

extension ChatControllerImpl {
    /// The «Спам» row for the Send button's long-press menu, for a text that is about to be sent.
    func vgSpamMenuItem(hasMediaPreview: Bool) -> (title: String, action: () -> Void)? {
        if hasMediaPreview {
            return nil
        }
        if case .scheduledMessages = self.presentationInterfaceState.subject {
            return nil
        }
        if case .customChatContents = self.presentationInterfaceState.subject {
            return nil
        }
        // Never in a chat where each message costs Stars
        if self.presentationInterfaceState.sendPaidMessageStars != nil {
            return nil
        }
        if self.presentationInterfaceState.interfaceState.editMessage != nil {
            return nil
        }
        guard let peerId = self.chatLocation.peerId else {
            return nil
        }
        let inputText = self.presentationInterfaceState.interfaceState.composeInputState.inputText
        let text = inputText.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            return nil
        }
        let threadId = self.chatLocation.threadId
        let ru = vgSpamIsRu(self.context)
        return (ru ? "Спам" : "Spam", { [weak self] in
            guard let self else {
                return
            }
            let entities = generateChatInputTextEntities(inputText)
            let content = VGSpamJob.Content.text(inputText.string, entities)
            vgSpamAskCount(context: self.context, present: { [weak self] controller in
                self?.present(controller, in: .window(.root))
            }, start: { [weak self] count in
                guard let self else {
                    return
                }
                // The text goes out from here, so the input field is cleared
                self.updateChatPresentationInterfaceState(animated: true, interactive: false, {
                    $0.updatedInterfaceState { $0.withUpdatedComposeInputState(ChatTextInputState(inputText: NSAttributedString(string: ""))) }
                })
                VGSpamJob(context: self.context, peerId: peerId, threadId: threadId, content: content, total: count).start()
            })
        })
    }
}

/// Called once when the app starts (from AccountContextImpl): lets the sticker menu start «Спам».
func vgSpamRegisterHooks() {
    if VGSpamHook.startSticker != nil {
        return
    }
    VGSpamHook.startSticker = { context, peerId, threadId, file in
        vgSpamAskCount(context: context, present: { controller in
            context.sharedContext.mainWindow?.present(controller, on: .root)
        }, start: { count in
            VGSpamJob(context: context, peerId: peerId, threadId: threadId, content: .sticker(file), total: count).start()
        })
    }
    VGSpamHook.startMessage = { context, peerId, threadId, messageId in
        vgSpamAskCount(context: context, present: { controller in
            context.sharedContext.mainWindow?.present(controller, on: .root)
        }, start: { count in
            VGSpamJob(context: context, peerId: peerId, threadId: threadId, content: .copy(messageId), total: count).start()
        })
    }
}

/// Asks how many times. An empty field means «без конца» (until ✕).
private func vgSpamAskCount(context: AccountContext, present: @escaping (ViewController) -> Void, start: @escaping (Int) -> Void) {
    let ru = vgSpamIsRu(context)
    let controller = promptController(
        context: context,
        text: ru ? "Сколько раз отправить?" : "How many times?",
        subtitle: ru ? "Любое число. Пусто — без конца, пока не нажмёшь ✕." : "Any number. Leave empty to send until you tap ✕.",
        value: "10",
        placeholder: ru ? "Без конца" : "Endless",
        characterLimit: 12,
        apply: { value in
            guard let value else {
                return
            }
            let digits = value.filter { $0.isNumber }
            if digits.isEmpty {
                start(Int.max)
                return
            }
            guard let count = Int(digits), count > 0 else {
                return
            }
            start(count)
        }
    )
    present(controller)
}

final class VGSpamJob {
    enum Content {
        case text(String, [MessageTextEntity])
        case sticker(FileMediaReference)
        /// item 278: a message (any media) sent again as a copy, without «Переслано»
        case copy(EngineMessage.Id)
    }

    private struct Pending {
        let correlationId: Int64
        var localId: EngineMessage.Id?
        let startedAt: Double
    }

    private static var active: [VGSpamJob] = [] {
        didSet {
            VGSpamState.isSending = VGSpamJob.active.contains(where: { !$0.isPaused })
        }
    }

    /// MARK: VGRAM — item 276: several messages are in Telegram's queue at once (not one by one with a pause), so sending
    /// goes as fast as Telegram takes it; «Стоп» takes back what is still waiting in the queue at once.
    private static let maxQueued = 5
    private static let tick = 0.2

    private let context: AccountContext
    private let peerId: EnginePeer.Id
    private let threadId: Int64?
    private let content: Content
    private let total: Int
    private let ru: Bool
    private var sent = 0
    private var queued = 0
    private var pending: [Pending] = []
    private(set) var isPaused = false
    private var isFinished = false
    private var panel: VGSpamPanelView?
    private var timer: SwiftSignalKit.Timer?
    private var ticks = 0
    private var lastShownWaiting = false
    private var checkingLocal = false
    private var confirmedLocalIds = Set<EngineMessage.Id>()

    init(context: AccountContext, peerId: EnginePeer.Id, threadId: Int64?, content: Content, total: Int) {
        self.context = context
        self.peerId = peerId
        self.threadId = threadId
        self.content = content
        self.total = total
        self.ru = vgSpamIsRu(context)
    }

    func start() {
        VGSpamJob.active.append(self)
        let panel = VGSpamPanelView(ru: self.ru)
        panel.onPauseResume = { [weak self] in
            self?.togglePause()
        }
        panel.onClose = { [weak self] in
            self?.finish(note: nil)
        }
        self.panel = panel
        VGSpamPanelView.show(panel)
        self.updatePanel(waiting: false)
        let timer = SwiftSignalKit.Timer(timeout: VGSpamJob.tick, repeat: true, completion: { [weak self] in
            self?.step()
        }, queue: Queue.mainQueue())
        self.timer = timer
        timer.start()
        self.step()
    }

    private func refreshState() {
        let current = VGSpamJob.active
        VGSpamJob.active = current
    }

    private func togglePause() {
        guard !self.isFinished else {
            return
        }
        if self.isPaused {
            self.isPaused = false
            self.refreshState()
            self.updatePanel(waiting: false)
            self.step()
        } else {
            self.pause(note: nil)
        }
    }

    /// Stops at once: nothing new is queued and what still waits in Telegram's queue is taken back.
    private func pause(note: String?) {
        self.isPaused = true
        self.cancelQueued()
        self.refreshState()
        self.updatePanel(waiting: false, note: note)
    }

    private func cancelQueued() {
        var toDelete: [EngineMessage.Id] = []
        for item in self.pending {
            if self.context.account.pendingMessageManager.synchronouslyLookupCorrelationId(correlationId: item.correlationId) != nil {
                self.sent += 1
                continue
            }
            // Not in the queue yet (no local id): dropped here, taken back when it lands
            if let localId = item.localId {
                toDelete.append(localId)
            }
            self.queued -= 1
        }
        self.pending = []
        if !toDelete.isEmpty {
            let _ = self.context.engine.messages.deleteMessagesInteractively(messageIds: toDelete, type: .forLocalPeer).startStandalone()
        }
    }

    private func finish(note: String?) {
        guard !self.isFinished else {
            return
        }
        self.cancelQueued()
        self.isFinished = true
        self.timer?.invalidate()
        self.timer = nil
        VGSpamJob.active.removeAll(where: { $0 === self })
        self.panel?.dismiss()
        self.panel = nil
        if let note {
            let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
            self.context.sharedContext.presentGlobalController(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: note, timeout: nil, customUndoText: nil), action: { _ in return false }), nil)
        }
    }

    private func countText() -> String {
        if self.total == Int.max {
            return self.ru ? "Спам: \(self.sent)" : "Spam: \(self.sent)"
        }
        return self.ru ? "Спам: \(self.sent) из \(self.total)" : "Spam: \(self.sent) of \(self.total)"
    }

    private func updatePanel(waiting: Bool, note: String? = nil) {
        var subtitle: String?
        if let note {
            subtitle = note
        } else if self.isPaused {
            subtitle = self.ru ? "Остановлено" : "Stopped"
        } else if waiting {
            subtitle = self.ru ? "Telegram просит подождать, ждём" : "Telegram asks to wait, waiting"
        }
        self.panel?.update(title: self.countText(), subtitle: subtitle, isPaused: self.isPaused)
    }

    private func makeMessage(correlationId: Int64) -> EnqueueMessage {
        switch self.content {
        case let .text(text, entities):
            var attributes: [EngineMessage.Attribute] = []
            if !entities.isEmpty {
                attributes.append(TextEntitiesMessageAttribute(entities: entities))
            }
            return .message(text: text, attributes: attributes, inlineStickers: [:], mediaReference: nil, threadId: self.threadId, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: correlationId, bubbleUpEmojiOrStickersets: [])
        case let .sticker(file):
            return .message(text: "", attributes: [], inlineStickers: [:], mediaReference: file.abstract, threadId: self.threadId, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: correlationId, bubbleUpEmojiOrStickersets: [])
        case let .copy(messageId):
            return .forward(source: messageId, threadId: self.threadId, grouping: .none, attributes: [ForwardOptionsMessageAttribute(hideNames: true, hideCaptions: false)], correlationId: correlationId)
        }
    }

    private func step() {
        guard !self.isFinished else {
            return
        }
        self.ticks += 1
        let now = CFAbsoluteTimeGetCurrent()

        // What Telegram has accepted
        let before = self.sent
        var stillPending: [Pending] = []
        for item in self.pending {
            if self.context.account.pendingMessageManager.synchronouslyLookupCorrelationId(correlationId: item.correlationId) != nil || item.localId.flatMap({ self.confirmedLocalIds.contains($0) }) == true {
                self.sent += 1
                if let localId = item.localId {
                    self.confirmedLocalIds.remove(localId)
                }
            } else {
                stillPending.append(item)
            }
        }
        self.pending = stillPending

        // MARK: VGRAM — item 287: the queued copy itself tells whether it went (it leaves the «sending» state or is
        // replaced by the sent one), so sending never stalls after the first few even when the lookup above misses
        let waitingIds = self.pending.compactMap { $0.localId }
        if !self.checkingLocal && !waitingIds.isEmpty && self.ticks % 2 == 0 {
            self.checkingLocal = true
            let _ = (self.context.engine.data.get(EngineDataMap(waitingIds.map(TelegramEngine.EngineData.Item.Messages.Message.init)))
            |> map { messages -> [EngineMessage.Id] in
                return waitingIds.filter { id in
                    guard let found = messages[id], let message = found else {
                        return true
                    }
                    return !message.flags.contains(.Unsent) && !message.flags.contains(.Failed)
                }
            }
            |> deliverOnMainQueue).startStandalone(next: { [weak self] done in
                guard let self else {
                    return
                }
                self.checkingLocal = false
                for id in done {
                    self.confirmedLocalIds.insert(id)
                }
            })
        }

        // Every 1.5 s: did Telegram refuse the oldest one (slow mode, no rights, ban)?
        if self.ticks % 8 == 0, let oldest = self.pending.first, let localId = oldest.localId {
            let _ = (self.context.engine.data.get(TelegramEngine.EngineData.Item.Messages.Message(id: localId))
            |> deliverOnMainQueue).startStandalone(next: { [weak self] message in
                guard let self, !self.isFinished, !self.isPaused else {
                    return
                }
                if let message, message.flags.contains(.Failed) {
                    self.pause(note: self.ru ? "Telegram не дал отправить. «Возобновить» — попробовать снова" : "Telegram refused it. Resume to try again")
                }
            })
        }

        if !self.isPaused {
            if self.queued >= self.total {
                if self.pending.isEmpty {
                    self.finish(note: self.ru ? "Спам закончен: отправлено \(self.sent)" : "Spam is done: \(self.sent) sent")
                    return
                }
            } else if self.pending.count < VGSpamJob.maxQueued {
                let correlationId = Int64.random(in: 1 ... Int64.max)
                self.pending.append(Pending(correlationId: correlationId, localId: nil, startedAt: now))
                self.queued += 1
                let _ = (enqueueMessages(account: self.context.account, peerId: self.peerId, messages: [self.makeMessage(correlationId: correlationId)])
                |> deliverOnMainQueue).startStandalone(next: { [weak self] ids in
                    guard let self else {
                        return
                    }
                    guard let localId = ids.compactMap({ $0 }).first else {
                        if let i = self.pending.firstIndex(where: { $0.correlationId == correlationId }) {
                            self.pending.remove(at: i)
                            self.queued -= 1
                        }
                        if !self.isFinished && !self.isPaused {
                            self.pause(note: self.ru ? "Не отправилось. Нажми «Возобновить»" : "Not sent. Tap Resume")
                        }
                        return
                    }
                    if let i = self.pending.firstIndex(where: { $0.correlationId == correlationId }) {
                        self.pending[i].localId = localId
                    } else if self.context.account.pendingMessageManager.synchronouslyLookupCorrelationId(correlationId: correlationId) == nil {
                        // Stopped before it was queued: take it back too
                        let _ = self.context.engine.messages.deleteMessagesInteractively(messageIds: [localId], type: .forLocalPeer).startStandalone()
                    }
                })
            }
        }

        // Over 10 s without Telegram taking the oldest one: most likely it asked to wait (FLOOD_WAIT)
        let waiting = !self.isPaused && (self.pending.first.map { now - $0.startedAt > 10.0 } ?? false)
        if self.sent != before || waiting != self.lastShownWaiting {
            self.lastShownWaiting = waiting
            self.updatePanel(waiting: waiting)
        }
    }
}

/// MARK: VGRAM — item 276: the panel lives in its own small window above the app, so «Стоп» and ✕ always get the touch
/// (in the app's own window the touches went to the screen below).
private final class VGSpamWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        if view === self || view === self.rootViewController?.view {
            return nil
        }
        return view
    }
}

/// The small floating panel: count, «Стоп» / «Возобновить», ✕. It can be dragged up and down.
private final class VGSpamPanelView: UIView {
    private static var shown: [VGSpamPanelView] = []

    var onPauseResume: (() -> Void)?
    var onClose: (() -> Void)?

    private let ru: Bool
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterialDark))
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let pauseButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private var dragOffset: CGFloat = 0.0

    init(ru: Bool) {
        self.ru = ru
        super.init(frame: CGRect(x: 0.0, y: 0.0, width: 300.0, height: 54.0))
        self.layer.cornerRadius = 27.0
        self.clipsToBounds = true
        self.blur.frame = self.bounds
        self.blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.addSubview(self.blur)

        self.titleLabel.font = UIFont.systemFont(ofSize: 15.0, weight: .semibold)
        self.titleLabel.textColor = .white
        self.subtitleLabel.font = UIFont.systemFont(ofSize: 12.0)
        self.subtitleLabel.textColor = UIColor(white: 1.0, alpha: 0.7)
        self.addSubview(self.titleLabel)
        self.addSubview(self.subtitleLabel)

        self.pauseButton.titleLabel?.font = UIFont.systemFont(ofSize: 15.0, weight: .semibold)
        self.pauseButton.setTitleColor(.white, for: .normal)
        self.pauseButton.backgroundColor = UIColor(white: 1.0, alpha: 0.16)
        self.pauseButton.layer.cornerRadius = 16.0
        self.pauseButton.addTarget(self, action: #selector(self.pausePressed), for: .touchUpInside)
        self.addSubview(self.pauseButton)

        self.closeButton.setTitle("✕", for: .normal)
        self.closeButton.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.closeButton.setTitleColor(.white, for: .normal)
        self.closeButton.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)
        self.addSubview(self.closeButton)

        self.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(self.panned(_:))))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static var hostWindow: VGSpamWindow?

    static func show(_ panel: VGSpamPanelView) {
        let window: VGSpamWindow
        if let current = self.hostWindow {
            window = current
        } else {
            let scenes = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
                return
            }
            window = VGSpamWindow(windowScene: scene)
            window.windowLevel = UIWindow.Level.alert + 1.0
            window.backgroundColor = .clear
            let root = UIViewController()
            root.view.backgroundColor = .clear
            window.rootViewController = root
            window.isHidden = false
            self.hostWindow = window
        }
        self.shown.append(panel)
        window.addSubview(panel)
        panel.alpha = 0.0
        self.layoutAll(in: window)
        UIView.animate(withDuration: 0.25, animations: {
            panel.alpha = 1.0
        })
    }

    private static func layoutAll(in window: UIWindow) {
        let width = min(window.bounds.width - 24.0, 360.0)
        var y = window.safeAreaInsets.top + 52.0
        for panel in self.shown {
            panel.frame = CGRect(x: floor((window.bounds.width - width) / 2.0), y: y + panel.dragOffset, width: width, height: 54.0)
            y += 62.0
        }
    }

    func dismiss() {
        VGSpamPanelView.shown.removeAll(where: { $0 === self })
        let window = self.window
        UIView.animate(withDuration: 0.2, animations: {
            self.alpha = 0.0
        }, completion: { _ in
            self.removeFromSuperview()
            if let window {
                VGSpamPanelView.layoutAll(in: window)
            }
            if VGSpamPanelView.shown.isEmpty, let host = VGSpamPanelView.hostWindow {
                host.isHidden = true
                VGSpamPanelView.hostWindow = nil
            }
        })
    }

    func update(title: String, subtitle: String?, isPaused: Bool) {
        self.titleLabel.text = title
        self.subtitleLabel.text = subtitle
        self.subtitleLabel.isHidden = subtitle == nil
        let pauseTitle = isPaused ? (self.ru ? "Возобновить" : "Resume") : (self.ru ? "Стоп" : "Stop")
        self.pauseButton.setTitle(pauseTitle, for: .normal)
        self.setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = self.bounds.size
        self.closeButton.frame = CGRect(x: size.width - 44.0, y: 0.0, width: 40.0, height: size.height)
        let pauseWidth = (self.pauseButton.titleLabel?.sizeThatFits(CGSize(width: 200.0, height: 30.0)).width ?? 60.0) + 24.0
        self.pauseButton.frame = CGRect(x: size.width - 44.0 - pauseWidth - 4.0, y: floor((size.height - 32.0) / 2.0), width: pauseWidth, height: 32.0)
        let textWidth = max(10.0, self.pauseButton.frame.minX - 18.0 - 8.0)
        if self.subtitleLabel.isHidden {
            self.titleLabel.frame = CGRect(x: 18.0, y: 0.0, width: textWidth, height: size.height)
        } else {
            self.titleLabel.frame = CGRect(x: 18.0, y: 9.0, width: textWidth, height: 20.0)
            self.subtitleLabel.frame = CGRect(x: 18.0, y: 29.0, width: textWidth, height: 16.0)
        }
    }

    @objc private func pausePressed() {
        self.onPauseResume?()
    }

    @objc private func closePressed() {
        self.onClose?()
    }

    @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
        guard let window = self.window else {
            return
        }
        let translation = recognizer.translation(in: window)
        recognizer.setTranslation(.zero, in: window)
        let limit = window.bounds.height - window.safeAreaInsets.top - 52.0 - 54.0 - window.safeAreaInsets.bottom
        self.dragOffset = max(-(window.safeAreaInsets.top + 52.0) + window.safeAreaInsets.top, min(limit, self.dragOffset + translation.y))
        VGSpamPanelView.layoutAll(in: window)
    }
}
