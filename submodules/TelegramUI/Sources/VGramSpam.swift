// MARK: VGram — item 245: «Спам». Long press on Send (text) or on a sticker → «Спам» → how many times (or endlessly).
// Messages go one at a time: the next one starts only after Telegram has accepted the previous one, with a pause between them.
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
    }

    private static var active: [VGSpamJob] = [] {
        didSet {
            VGSpamState.isSending = VGSpamJob.active.contains(where: { !$0.isPaused })
        }
    }

    private let context: AccountContext
    private let peerId: EnginePeer.Id
    private let threadId: Int64?
    private let content: Content
    private let total: Int
    private let ru: Bool
    private var sent = 0
    private(set) var isPaused = false
    private var isFinished = false
    private var inFlight = false
    private var generation = 0
    private var panel: VGSpamPanelView?
    private var disposable: Disposable?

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
        self.isPaused = !self.isPaused
        self.refreshState()
        self.updatePanel(waiting: false)
        if !self.isPaused && !self.inFlight {
            self.step()
        }
    }

    private func pause(note: String) {
        self.isPaused = true
        self.refreshState()
        self.updatePanel(waiting: false, note: note)
    }

    private func finish(note: String?) {
        guard !self.isFinished else {
            return
        }
        self.isFinished = true
        self.generation += 1
        self.disposable?.dispose()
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
            subtitle = self.ru ? "На паузе" : "Paused"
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
        }
    }

    private func step() {
        guard !self.isFinished, !self.isPaused, !self.inFlight else {
            return
        }
        guard self.sent < self.total else {
            let note = self.ru ? "Спам закончен: отправлено \(self.sent)" : "Spam is done: \(self.sent) sent"
            self.finish(note: note)
            return
        }
        self.inFlight = true
        let generation = self.generation
        let correlationId = Int64.random(in: 1 ... Int64.max)
        self.disposable?.dispose()
        self.disposable = (enqueueMessages(account: self.context.account, peerId: self.peerId, messages: [self.makeMessage(correlationId: correlationId)])
        |> deliverOnMainQueue).startStrict(next: { [weak self] ids in
            guard let self, self.generation == generation, !self.isFinished else {
                return
            }
            guard let localId = ids.compactMap({ $0 }).first else {
                self.inFlight = false
                self.pause(note: self.ru ? "Не отправилось. Нажми «Возобновить»" : "Not sent. Tap Resume")
                return
            }
            self.waitSent(correlationId: correlationId, localId: localId, attempt: 0, generation: generation)
        })
    }

    /// Waits until Telegram has accepted the message, then a short pause before the next one.
    private func waitSent(correlationId: Int64, localId: EngineMessage.Id, attempt: Int, generation: Int) {
        guard self.generation == generation, !self.isFinished else {
            return
        }
        if self.context.account.pendingMessageManager.synchronouslyLookupCorrelationId(correlationId: correlationId) != nil {
            self.inFlight = false
            self.sent += 1
            self.updatePanel(waiting: false)
            Queue.mainQueue().after(1.1, { [weak self] in
                guard let self, self.generation == generation else {
                    return
                }
                self.step()
            })
            return
        }
        if attempt == 20 {
            // Over 10 seconds: most likely Telegram asked to wait (FLOOD_WAIT); the network layer waits it out
            self.updatePanel(waiting: true)
        }
        if attempt > 0 && attempt % 6 == 0 {
            // Every 3 seconds: did Telegram refuse the message (slow mode, no rights, ban)?
            let _ = (self.context.engine.data.get(TelegramEngine.EngineData.Item.Messages.Message(id: localId))
            |> deliverOnMainQueue).startStandalone(next: { [weak self] message in
                guard let self, self.generation == generation, !self.isFinished, self.inFlight else {
                    return
                }
                if let message, message.flags.contains(.Failed) {
                    self.inFlight = false
                    self.generation += 1
                    self.pause(note: self.ru ? "Telegram не дал отправить. «Возобновить» — попробовать снова" : "Telegram refused it. Resume to try again")
                }
            })
        }
        Queue.mainQueue().after(0.5, { [weak self] in
            self?.waitSent(correlationId: correlationId, localId: localId, attempt: attempt + 1, generation: generation)
        })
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

    static func show(_ panel: VGSpamPanelView) {
        let windows = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows })
        guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else {
            return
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
