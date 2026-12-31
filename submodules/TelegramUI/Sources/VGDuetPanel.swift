import UIKit
import SwiftSignalKit
import Display
import TelegramCore
import TelegramPresentationData
import AccountContext
import AvatarNode
import AsyncDisplayKit

final class VGDuetCell: UITableViewCell {
    let avatar = AvatarNode(font:.systemFont(ofSize:14,weight:.semibold))
    let headline = UILabel()
    let detail = UILabel()
    let options = UIButton(type:.system)
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style:style,reuseIdentifier:reuseIdentifier)
        backgroundColor = .clear
        headline.font = .systemFont(ofSize:15,weight:.medium)
        detail.font = .systemFont(ofSize:12)
        options.setImage(UIImage(systemName:"ellipsis"),for:.normal)
        options.accessibilityLabel = "Действия с песней"
        options.showsMenuAsPrimaryAction = true
        contentView.addSubview(avatar.view)
        contentView.addSubview(headline)
        contentView.addSubview(detail)
        contentView.addSubview(options)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = contentView.bounds.width
        let y = contentView.bounds.midY
        avatar.frame = CGRect(x:14,y:y-18,width:36,height:36)
        let width = max(0,w-(options.isHidden ? 76 : 110))
        headline.frame = CGRect(x:61,y:y-19,width:width,height:21)
        detail.frame = CGRect(x:61,y:y+2,width:width,height:17)
        options.frame = CGRect(x:w-47,y:y-22,width:44,height:44)
    }
    func bind(_ peer: EnginePeer?, context: AccountContext) {
        let theme = context.sharedContext.currentPresentationData.with { $0 }.theme
        avatar.setPeer(context:context,theme:theme,peer:peer,displayDimensions:CGSize(width:36,height:36))
        headline.textColor = theme.list.itemPrimaryTextColor
        detail.textColor = theme.list.itemSecondaryTextColor
        options.tintColor = theme.list.itemAccentColor
    }
}

// NativeWindow routes touches through registered presentation controllers, not
// arbitrary UIWindow subviews. Use the existing global overlay path and give the
// host NO hit area outside its visible rounded card.
private final class VGDuetOverlayHostView: UIView {
    weak var panel: VGDuetPanel?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let panel, !isHidden, alpha > 0.01, !panel.isHidden,
              panel.alpha > 0.01, panel.isUserInteractionEnabled, panel.superview === self else {
            return nil
        }
        let point = convert(point, to: panel)
        guard panel.point(inside: point, with: event) else { return nil }
        return panel.hitTest(point, with: event)
    }
}

private final class VGDuetOverlayController: ViewController {
    private weak var panel: VGDuetPanel?

    init(panel: VGDuetPanel) {
        self.panel = panel
        super.init(navigationBarPresentationData: nil)
        statusBar.statusBarStyle = .Ignore
        blocksBackgroundWhenInOverlay = false
        isOpaqueWhenInOverlay = false
        ready.set(.single(true))
    }

    required init(coder: NSCoder) { fatalError() }

    override func loadDisplayNode() {
        displayNode = ASDisplayNode(viewBlock: { VGDuetOverlayHostView() })
        displayNode.backgroundColor = .clear
        displayNode.isAccessibilityElement = false
        let host = displayNode.view as! VGDuetOverlayHostView
        host.accessibilityViewIsModal = false
        host.panel = panel
        if let panel {
            host.addSubview(panel)
        }
        displayNodeDidLoad()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        panel?.applyContainerLayout(layout)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // The existing global presenter may complete asynchronously. If the
        // session already ended, do not leave a transparent controller behind.
        guard let panel, panel.superview != nil else {
            DispatchQueue.main.async { [weak self] in self?.dismiss() }
            return
        }
        panel.refreshPlaybackIndicator()
    }

    func dismissPanel() {
        let panel = self.panel
        self.panel = nil
        if isViewLoaded, let host = view as? VGDuetOverlayHostView {
            host.panel = nil
        }
        panel?.removeFromSuperview()
        dismiss()
    }
}

final class VGDuetPanel: UIView, UITableViewDataSource, UITableViewDelegate {
    private weak var room: VGDuet?
    private let backdrop = UIImageView()
    private let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterialDark))
    private let cover = UIImageView()
    private let note = UIImageView()
    private let coverLoad = MetaDisposable()
    private var coverKey: Int64?
    private let avatar = AvatarNode(font: .systemFont(ofSize: 11, weight: .semibold))
    private let myAvatar = AvatarNode(font: .systemFont(ofSize: 11, weight: .semibold))
    private let participation = UILabel()
    private let song = UILabel()
    private let artist = UILabel()
    private let seconds = UILabel()
    private let seek = UISlider()
    private let table = UITableView(frame: .zero, style: .plain)
    private let queueTitle = UILabel()
    private let previousButton = UIButton(type: .system)
    private let play = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let fold = UIButton(type: .system)
    private let exitButton = UIButton(type: .system)
    private let addTrack = UIButton(type: .system)
    private let addPlaylist = UIButton(type: .system)
    private let dragBar = UIView()
    private let grabber = UIView()
    private let compactButton = UIButton(type: .custom)
    private let compactSymbol = UIImageView()
    private let playbackRing = CALayer()
    private var playbackSnapshot: VGDuetPanelPlaybackState?
    private weak var overlay: VGDuetOverlayController?
    private var safeRect = CGRect.zero
    private let positionKey: String
    private var anchor: CGPoint
    private var dragStartAnchor: CGPoint?
    private var keys: [Int] = []
    private var opened = true
    private var didDismiss = false
    private var expandedPresentation = false
    private var didJoin = false
    private var showJoin = false
    private let muted = UIColor.white.withAlphaComponent(0.73)

    init(room: VGDuet, window _: UIWindow) {
        let positionKey = "vg.duet.panel.position.\(room.context.account.peerId.toInt64())"
        self.room = room
        self.positionKey = positionKey
        self.anchor = VGDuetPanelLayout.loadAnchor(positionKey)
        super.init(frame: .zero)
        accessibilityIdentifier = "VGRAM.Duet.NowPlaying"
        overrideUserInterfaceStyle = .dark
        tintColor = .white
        layer.shadowOpacity = 0.26
        layer.shadowRadius = 18
        layer.shadowOffset = CGSize(width: 0, height: 7)
        backdrop.backgroundColor = UIColor(white: 0.14, alpha: 1)
        backdrop.contentMode = .scaleAspectFill
        for view in [backdrop, glass] as [UIView] {
            view.layer.cornerRadius = 24
            view.layer.cornerCurve = .continuous
            view.clipsToBounds = true
            addSubview(view)
        }
        glass.layer.borderWidth = 0.5
        glass.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        glass.contentView.backgroundColor = UIColor.black.withAlphaComponent(0.22)
        let controls: [UIView] = [dragBar, cover, note, song, artist, myAvatar.view, avatar.view, participation, seek, seconds, previousButton, play, nextButton, fold, exitButton, queueTitle, addTrack, addPlaylist, table, compactButton]
        for view in controls { glass.contentView.addSubview(view) }
        for view in [myAvatar.view, avatar.view, note, cover] { view.isUserInteractionEnabled = false }
        // Drag only the header or compact square. No parent tap recognizer
        // competes with play/seek/exit/fold, or intercepts the queue's gestures.
        grabber.backgroundColor = UIColor.white.withAlphaComponent(0.3)
        grabber.layer.cornerRadius = 1.5
        grabber.isUserInteractionEnabled = false
        dragBar.addSubview(grabber)
        let headerPan = UIPanGestureRecognizer(target: self, action: #selector(movePanel(_:)))
        headerPan.maximumNumberOfTouches = 1
        dragBar.addGestureRecognizer(headerPan)
        let compactPan = UIPanGestureRecognizer(target: self, action: #selector(movePanel(_:)))
        compactPan.maximumNumberOfTouches = 1
        compactPan.cancelsTouchesInView = true
        compactButton.addGestureRecognizer(compactPan)
        compactButton.addTarget(self, action: #selector(restorePanel), for: .touchUpInside)
        compactButton.accessibilityIdentifier = "VGRAM.Duet.Compact"
        compactButton.accessibilityLabel = "Совместное прослушивание"
        compactButton.isAccessibilityElement = true
        compactButton.accessibilityTraits = .button
        compactButton.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Переместить влево", actionHandler: { [weak self] _ in self?.moveAccessible(x: 0) ?? false }),
            UIAccessibilityCustomAction(name: "Переместить вправо", actionHandler: { [weak self] _ in self?.moveAccessible(x: 1) ?? false }),
            UIAccessibilityCustomAction(name: "Переместить вверх", actionHandler: { [weak self] _ in self?.moveAccessible(y: 0) ?? false }),
            UIAccessibilityCustomAction(name: "Переместить вниз", actionHandler: { [weak self] _ in self?.moveAccessible(y: 1) ?? false }),
            UIAccessibilityCustomAction(name: "Завершить сеанс", actionHandler: { [weak self] _ in
                guard let self else { return false }
                self.closeSession()
                return true
            })
        ]
        compactSymbol.contentMode = .scaleAspectFit
        compactSymbol.tintColor = .white
        compactSymbol.isUserInteractionEnabled = false
        compactSymbol.isAccessibilityElement = false
        compactButton.layer.addSublayer(playbackRing)
        playbackRing.borderWidth = 1.5
        playbackRing.borderColor = UIColor.white.withAlphaComponent(0.42).cgColor
        playbackRing.opacity = 0.0
        compactButton.addSubview(compactSymbol)
        cover.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        cover.layer.cornerRadius = 10
        cover.layer.cornerCurve = .continuous
        cover.clipsToBounds = true
        cover.contentMode = .scaleAspectFill
        note.contentMode = .center
        song.textColor = .white
        artist.font = .systemFont(ofSize: 14, weight: .regular)
        artist.textColor = muted
        participation.accessibilityIdentifier = "VGRAM.Duet.Participants"
        participation.textColor = muted
        queueTitle.font = .systemFont(ofSize: 18, weight: .bold)
        queueTitle.adjustsFontSizeToFitWidth = true
        queueTitle.minimumScaleFactor = 0.72
        queueTitle.textColor = .white
        seconds.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        seconds.textAlignment = .right
        seconds.textColor = muted
        seek.addTarget(self, action: #selector(scrub), for: [.touchUpInside, .touchUpOutside])
        seek.addTarget(self, action: #selector(adjustSeek), for: .valueChanged)
        seek.minimumTrackTintColor = .white
        seek.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.25)
        seek.setThumbImage(UIImage(systemName:"circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12))?.withTintColor(.white, renderingMode:.alwaysOriginal), for: .normal)
        seek.accessibilityLabel = "Перемотка"
        table.backgroundColor = .clear
        table.register(VGDuetCell.self, forCellReuseIdentifier: "track")
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 57
        table.separatorInset = UIEdgeInsets(top: 0, left: 62, bottom: 0, right: 14)
        table.separatorColor = UIColor.white.withAlphaComponent(0.12)
        table.contentInsetAdjustmentBehavior = .never
        let targets: [(UIButton, String, String, Selector)] = [
            (previousButton, "backward.fill", "Предыдущая", #selector(previous)),
            (play, "play.fill", "Играть", #selector(playPause)),
            (nextButton, "forward.fill", "Следующая", #selector(nextSong)),
            (fold, "chevron.up", "Показать очередь", #selector(togglePanel)),
            (exitButton, "xmark.circle.fill", "Выйти из сеанса", #selector(closeSession)),
            (addTrack, "plus", "Песня", #selector(addSong)),
            (addPlaylist, "plus", "Плейлист", #selector(addList))
        ]
        for (button, icon, title, action) in targets {
            button.setImage(UIImage(systemName: icon), for: .normal)
            button.accessibilityLabel = title
            button.addTarget(self, action: action, for: .touchUpInside)
        }
        for button in [addTrack, addPlaylist] {
            button.setTitle(" " + (button.accessibilityLabel ?? ""), for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
            button.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 11, weight: .bold), forImageIn: .normal)
            button.backgroundColor = UIColor.white.withAlphaComponent(0.12)
            button.layer.cornerRadius = 17
        }
        exitButton.tintColor = muted
        for (button, identifier) in [(play, "PlayPause"), (fold, "Fold"), (exitButton, "Exit")] {
            button.accessibilityIdentifier = "VGRAM.Duet." + identifier
        }
        // The native window argument only identifies an existing session. Do
        // not add the panel directly to UIWindow (its custom hit-test skips it).
        attachIfPossible()
        NotificationCenter.default.addObserver(self, selector: #selector(playbackEnvironmentChanged), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(playbackWillDeactivate), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(playbackEnvironmentChanged), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        update()
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit {
        NotificationCenter.default.removeObserver(self)
        coverLoad.dispose()
    }

    override var isHidden: Bool {
        didSet { refreshPlaybackIndicator() }
    }

    override var alpha: CGFloat {
        didSet { refreshPlaybackIndicator() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshPlaybackIndicator()
    }

    func dismissPanel() {
        guard !didDismiss else { return }
        didDismiss = true
        isHidden = true
        isUserInteractionEnabled = false
        NotificationCenter.default.removeObserver(self)
        playbackRing.removeAllAnimations()
        compactSymbol.layer.removeAllAnimations()
        coverLoad.set(nil)
        if let overlay {
            self.overlay = nil
            overlay.dismissPanel()
        } else {
            removeFromSuperview()
        }
    }

    func applyContainerLayout(_ layout: ContainerViewLayout) {
        let insets = layout.insets(options: [.statusBar, .input])
        let top = max(layout.safeInsets.top, insets.top)
        let left = max(layout.safeInsets.left, insets.left)
        let bottom = max(layout.safeInsets.bottom, insets.bottom)
        let right = max(layout.safeInsets.right, insets.right)
        safeRect = CGRect(x: left, y: top,
                          width: max(0.0, layout.size.width - left - right),
                          height: max(0.0, layout.size.height - top - bottom))
        positionPanel()
    }

    private var cornerRadius: CGFloat { expandedPresentation ? 24.0 : 22.0 }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return bounds.contains(point) && UIBezierPath(roundedRect: bounds, cornerRadius: cornerRadius).contains(point)
    }

    private func attachIfPossible() {
        guard !didDismiss, overlay == nil, let mainWindow = room?.context.sharedContext.mainWindow else { return }
        let controller = VGDuetOverlayController(panel: self)
        self.overlay = controller
        mainWindow.presentInGlobalOverlay(controller)
    }

    private func positionPanel() {
        guard superview != nil else { return }
        expandedPresentation = opened && VGDuetPanelLayout.canExpand(in: safeRect)
        frame = VGDuetPanelLayout.frame(in: safeRect, expanded: expandedPresentation, anchor: anchor)
        isUserInteractionEnabled = bounds.width >= 44.0 && bounds.height >= 44.0
        fold.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        fold.accessibilityLabel = "Свернуть"
        compactButton.accessibilityHint = VGDuetPanelLayout.canExpand(in: safeRect) ? "Открыть панель. Можно переместить по экрану." : "Закройте клавиатуру или увеличьте доступную область."
        setNeedsLayout()
        refreshPlaybackIndicator()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backdrop.frame = bounds
        glass.frame = bounds
        for view in [backdrop, glass] { view.layer.cornerRadius = cornerRadius }
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: cornerRadius).cgPath
        let w = bounds.width
        let small = bounds.height < 355
        let waiting = !didJoin
        let expanded: [UIView] = [dragBar, seek, seconds, previousButton, play, nextButton, fold, exitButton, table, addTrack, addPlaylist, queueTitle, song, participation, cover, avatar.view]
        for view in expanded { view.isHidden = !expandedPresentation }
        artist.isHidden = !expandedPresentation || small
        myAvatar.view.isHidden = !expandedPresentation || waiting
        note.isHidden = !expandedPresentation || cover.image != nil
        compactButton.isHidden = expandedPresentation

        if expandedPresentation {
            // All controls have disjoint >=44pt hit areas. The noninteractive
            // avatar/title share the draggable header, never the buttons.
            dragBar.frame = CGRect(x: 0, y: 0, width: max(0, w-96), height: 49)
            grabber.frame = CGRect(x: max(0, dragBar.bounds.midX-12), y: 3, width: 24, height: 3)
            myAvatar.frame = CGRect(x: 16, y: 14, width: 26, height: 26)
            avatar.frame = CGRect(x: waiting ? 16 : 35, y: 14, width: 26, height: 26)
            let labelX: CGFloat = waiting ? 50 : 70
            participation.frame = CGRect(x: labelX, y: 13, width: max(0, w-labelX-98), height: 28)
            fold.frame = CGRect(x: w-94, y: 4, width: 44, height: 44)
            exitButton.frame = CGRect(x: w-48, y: 4, width: 44, height: 44)
            let side: CGFloat = small ? 36 : 76
            cover.frame = CGRect(x: 16, y: 53, width: side, height: side)
            song.font = .systemFont(ofSize: small ? 15 : 19, weight: .semibold)
            song.frame = CGRect(x: 30+side, y: small ? 58 : 67, width: max(0,w-side-46), height: 26)
            artist.frame = CGRect(x: 30+side, y: 94, width: max(0,w-side-46), height: 21)
            participation.font = .systemFont(ofSize: 14, weight: .medium)
            let y = cover.frame.maxY + 4
            seek.frame = CGRect(x: 17, y: y, width: max(0,w-122), height: 34)
            seconds.frame = CGRect(x: w-102, y: y+5, width: 86, height: 24)
            play.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold), forImageIn: .normal)
            nextButton.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 21, weight: .semibold), forImageIn: .normal)
            previousButton.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 21, weight: .semibold), forImageIn: .normal)
            play.frame = CGRect(x: w/2-28, y: y+34, width: 56, height: 48)
            previousButton.frame = CGRect(x: w*0.25-23, y: y+34, width: 46, height: 48)
            nextButton.frame = CGRect(x: w*0.75-23, y: y+34, width: 46, height: 48)
            queueTitle.frame = CGRect(x: 16, y: y+87, width: max(0,w-216), height: 44)
            addTrack.frame = CGRect(x: w-192, y: y+87, width: 76, height: 44)
            addPlaylist.frame = CGRect(x: w-110, y: y+87, width: 96, height: 44)
            table.frame = CGRect(x: 0, y: y+135, width: w, height: max(0, bounds.height-y-135))
        } else {
            compactButton.frame = bounds
            let side = min(34.0, max(0, w-24))
            compactSymbol.frame = CGRect(x: (w-side)/2, y: (bounds.height-side)/2, width: side, height: side)
            let inset = min(9.0, w / 2.0, bounds.height / 2.0)
            playbackRing.frame = compactButton.bounds.insetBy(dx: inset, dy: inset)
            playbackRing.cornerRadius = min(18, playbackRing.bounds.width / 2)
        }
        note.frame = cover.frame
    }

    @objc private func movePanel(_ gesture: UIPanGestureRecognizer) {
        guard let parent = superview else { return }
        switch gesture.state {
        case .began:
            dragStartAnchor = anchor
            gesture.setTranslation(.zero, in: parent)
        case .changed, .ended:
            let translation = gesture.translation(in: parent)
            anchor = VGDuetPanelLayout.anchor(for: frame.offsetBy(dx: translation.x, dy: translation.y), in: safeRect, fallback: anchor)
            gesture.setTranslation(.zero, in: parent)
            positionPanel()
            if gesture.state == .ended {
                VGDuetPanelLayout.saveAnchor(anchor, key: positionKey)
                dragStartAnchor = nil
            }
        case .cancelled, .failed:
            if let startAnchor = dragStartAnchor {
                anchor = startAnchor
                positionPanel()
            }
            dragStartAnchor = nil
        default:
            break
        }
    }

    private func moveAccessible(x: CGFloat? = nil, y: CGFloat? = nil) -> Bool {
        if let x { anchor.x = x }
        if let y { anchor.y = y }
        VGDuetPanelLayout.saveAnchor(anchor, key: positionKey)
        positionPanel()
        return true
    }

    @objc private func restorePanel() { expand() }
    @objc private func togglePanel() { collapse() }

    private func setOpen(_ value: Bool) {
        if value && !safeRect.isEmpty && !VGDuetPanelLayout.canExpand(in: safeRect) { return }
        guard value != opened else { return }
        opened = value
        // Update hit geometry immediately, animate only decorative contents so
        // the visible button targets never lag behind an animated model frame.
        if !UIAccessibility.isReduceMotionEnabled {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = 0.18
            glass.layer.add(transition, forKey: "VGDuetFold")
        }
        positionPanel()
        refreshLabels()
        layoutIfNeeded()
        refreshPlaybackIndicator()
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .layoutChanged, argument: value ? fold : compactButton)
        }
    }

    func expand() {
        attachIfPossible()
        setOpen(true)
    }
    func collapse() { setOpen(false) }

    @objc private func playbackEnvironmentChanged() { refreshPlaybackIndicator() }
    @objc private func playbackWillDeactivate() {
        playbackRing.removeAnimation(forKey: "VGDuetPlaybackPulse")
        compactSymbol.layer.removeAnimation(forKey: "VGDuetGlyphPulse")
        playbackRing.opacity = 0.0
    }

    // This is a playback-state glyph, not a simulated amplitude or waveform.
    // The pulse is active only when the real music player is playing.
    fileprivate func refreshPlaybackIndicator() {
        guard !didDismiss, let room else { return }
        let snapshot = room.panelPlaybackState
        if playbackSnapshot != snapshot {
            playbackSnapshot = snapshot
            let icon: String
            let label: String
            switch snapshot {
            case .waiting: icon = "person.2"; label = "Ожидание участника"
            case .playing: icon = "waveform"; label = "Воспроизведение"
            case .paused: icon = "pause.fill"; label = "Пауза"
            case .loading: icon = "hourglass"; label = "Загрузка"
            case .error: icon = "exclamationmark.circle"; label = "Ошибка воспроизведения"
            }
            compactSymbol.image = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 24, weight: .medium))
            compactButton.accessibilityValue = label
        }
        let visiblyPlaying = snapshot == .playing && !expandedPresentation && !isHidden && alpha > 0.01 && window != nil && isUserInteractionEnabled && UIApplication.shared.applicationState == .active
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playbackRing.opacity = visiblyPlaying ? 0.6 : 0
        CATransaction.commit()
        if visiblyPlaying && !UIAccessibility.isReduceMotionEnabled {
            if playbackRing.animation(forKey: "VGDuetPlaybackPulse") == nil {
                let pulse = CABasicAnimation(keyPath: "opacity")
                pulse.fromValue = 0.28
                pulse.toValue = 0.85
                pulse.duration = 0.9
                pulse.autoreverses = true
                pulse.repeatCount = .infinity
                playbackRing.add(pulse, forKey: "VGDuetPlaybackPulse")
            }
            if compactSymbol.layer.animation(forKey: "VGDuetGlyphPulse") == nil {
                let pulse = CABasicAnimation(keyPath: "transform.scale")
                pulse.fromValue = 0.92
                pulse.toValue = 1.06
                pulse.duration = 0.9
                pulse.autoreverses = true
                pulse.repeatCount = .infinity
                compactSymbol.layer.add(pulse, forKey: "VGDuetGlyphPulse")
            }
        } else {
            playbackRing.removeAnimation(forKey: "VGDuetPlaybackPulse")
            compactSymbol.layer.removeAnimation(forKey: "VGDuetGlyphPulse")
        }
    }

    @objc private func scrub() { room?.seek(Double(seek.value)) }
    @objc private func adjustSeek() {
        // VoiceOver adjusts the slider without a touch-up event.
        if !seek.isTracking { scrub() }
    }
    @objc private func playPause() { room?.toggle() }
    @objc private func nextSong() { room?.advance() }
    @objc private func previous() { room?.previous() }
    @objc private func addSong() { room?.openPicker(playlists:false) }
    @objc private func addList() { room?.openPicker(playlists:true) }
    @objc private func closeSession() { room?.requestEndConfirmation() }
    func tick() {
        guard let room else { return }
        refreshPlaybackIndicator()
        if !seek.isTracking { seek.value = Float(max(0, min(1, room.elapsed / max(1,room.duration)))) }
        seek.isEnabled = room.duration > 0
        func time(_ t: Double) -> String {
            let s = Int(max(0,min(t,86400)))
            return String(format:"%d:%02d",s/60,s%60)
        }
        seconds.text = time(room.elapsed)+" / "+time(room.duration)
    }
    private func refreshLabels() {
        guard let room else { return }
        let peer = VGDuet.name(room.contact)
        let key = keys.first ?? 0
        let track = room.currentTrack.map { vgTrackTitle($0).0 } ?? room.names[key] ?? room.state.order.parts.first?.name
        let title = track ?? "Слушать вместе"
        song.text = title
        artist.text = room.state.order.parts.first?.name
        if let message = room.currentTrack, let file = VGDuet.track(message) {
            for attribute in file.attributes {
                if case let .Audio(_, _, name, performer, _) = attribute {
                    if let name, !name.isEmpty { song.text = name }
                    if let performer, !performer.isEmpty { artist.text = performer }
                    break
                }
            }
        }
        if !didJoin {
            participation.text = opened ? "Ждём · " + peer : "Ожидание"
            if !opened { song.text = peer }
        } else if showJoin {
            participation.text = opened ? "Теперь вместе · " + peer : "Подключено"
            if !opened { song.text = peer }
        } else {
            participation.text = opened ? "Вместе · Вы и " + peer : "Вместе · " + peer
        }
        if room.waiting && room.state.playing { artist.text = "Загрузка…" }
        if let error = room.error { song.text = error }
        participation.textColor = showJoin ? .white : muted
        participation.accessibilityLabel = didJoin ? "Слушают двое. Вы и " + peer : "Ждём подключения. " + peer
        queueTitle.text = bounds.width < 340 ? "Очередь" : "Очередь · \(keys.count)"
    }
    private func updateCover(_ room: VGDuet) {
        let message = room.currentTrack
        let key = message.flatMap { VGDuet.track($0)?.fileId.id }
        guard key != coverKey else { return }
        coverKey = key
        coverLoad.set(nil)
        cover.image = nil
        backdrop.image = nil
        note.isHidden = !expandedPresentation
        guard let message, key != nil else { return }
        coverLoad.set((vgSongCover(context: room.context, message: message, size: 256)
            |> deliverOnMainQueue).start(next: { [weak self] image in
                guard let self, !self.didDismiss, self.coverKey == key, let image else { return }
                self.note.isHidden = true
                self.cover.image = image
                UIView.transition(with: self.backdrop, duration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.35, options: [.transitionCrossDissolve, .beginFromCurrentState], animations: {
                    self.backdrop.image = image
                })
            }))
    }
    func update() {
        guard !didDismiss, let room else { return }
        attachIfPossible()
        positionPanel()
        keys = room.state.order.keys
        let theme = room.context.sharedContext.currentPresentationData.with { $0 }.theme
        note.image = vgMusicNote(30, accent: theme.list.itemAccentColor)
        let size = CGSize(width: 28, height: 28)
        avatar.setPeer(context: room.context, theme: theme, peer: room.contact, displayDimensions: size)
        myAvatar.setPeer(context: room.context, theme: theme, peer: room.ownPeer, displayDimensions: size)
        if room.accepted && !didJoin {
            didJoin = true
            showJoin = true
            if !isHidden && UIApplication.shared.applicationState == .active {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                UIAccessibility.post(notification: .announcement, argument: "Слушаем вместе. Вы и " + VGDuet.name(room.contact))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                self?.showJoin = false
                self?.refreshLabels()
            }
        }
        refreshLabels()
        updateCover(room)
        play.setImage(UIImage(systemName: room.error != nil ? "arrow.clockwise" : (room.state.playing ? "pause.fill" : "play.fill")), for: .normal)
        play.accessibilityLabel = room.error != nil ? "Повторить" : (room.state.playing ? "Пауза" : "Играть")
        for button in [play, previousButton, nextButton, addTrack, addPlaylist] { button.isEnabled = didJoin }
        table.isUserInteractionEnabled = didJoin
        tick()
        table.reloadData()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { keys.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier:"track",for:indexPath) as! VGDuetCell
        guard let room else { return cell }
        let key = keys[indexPath.row]
        let mine = (key > 0) == room.host
        let part = room.state.order.parts.first { ($0.first ... $0.last).contains(key) }
        cell.bind(mine ? room.ownPeer : room.contact,context:room.context)
        cell.headline.text = room.names[key] ?? "\(part?.name ?? "Трек") · \(indexPath.row+1)"
        cell.headline.textColor = .white
        cell.headline.font = .systemFont(ofSize: 15, weight: indexPath.row == 0 ? .bold : .medium)
        cell.detail.textColor = indexPath.row == 0 ? .white : muted
        cell.options.tintColor = muted
        cell.selectionStyle = .none
        let prefix = indexPath.row == 0 ? "Сейчас · " : (indexPath.row == 1 ? "Дальше · " : "")
        cell.detail.text = prefix + (mine ? "Вы" : VGDuet.name(room.contact)) + " · " + (part?.name ?? "")
        cell.options.isHidden = indexPath.row == 0 || !room.accepted
        cell.options.menu = UIMenu(children:[
            UIAction(title:"Играть сейчас",image:UIImage(systemName:"play.fill")) { [weak room] _ in room?.select(key,place:.now) },
            UIAction(title:"Играть следующей",image:UIImage(systemName:"text.insert")) { [weak room] _ in room?.select(key,place:.next) },
            UIAction(title:"Убрать из очереди",image:UIImage(systemName:"trash"),attributes:.destructive) { [weak room] _ in room?.select(key,place:nil) }
        ])
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at:indexPath,animated:true)
        guard keys.indices.contains(indexPath.row) else { return }
        room?.select(keys[indexPath.row],place:.now)
    }
}
