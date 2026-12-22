import UIKit
import SwiftSignalKit
import Display
import TelegramCore
import TelegramPresentationData
import AccountContext
import AvatarNode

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

// The panel lives inside the existing application window. No extra key window,
// no interception of touches outside its visible bounds.
final class VGDuetPanel: UIView, UITableViewDataSource, UITableViewDelegate {
    private weak var room: VGDuet?
    private let backdrop = UIImageView()
    private let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterialDark))
    private let cover = UIImageView()
    private let note = UIImageView(image: vgCrystalNote(30))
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
    private var keys: [Int] = []
    private var opened = false
    private var top: CGFloat = 64
    private var didJoin = false
    private var showJoin = false
    private let muted = UIColor.white.withAlphaComponent(0.73)

    init(room: VGDuet, window: UIWindow) {
        self.room = room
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
        let controls: [UIView] = [dragBar, cover, note, song, artist, myAvatar.view, avatar.view, participation, seek, seconds, previousButton, play, nextButton, fold, exitButton, queueTitle, addTrack, addPlaylist, table]
        for view in controls { glass.contentView.addSubview(view) }
        for view in [myAvatar.view, avatar.view, note, cover] { view.isUserInteractionEnabled = false }
        dragBar.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(movePanel(_:))))
        dragBar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(togglePanel)))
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
        window.addSubview(self)
        top = window.safeAreaInsets.top + 52
        NotificationCenter.default.addObserver(self, selector: #selector(positionPanel), name: UIDevice.orientationDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(positionPanel), name: UIApplication.didBecomeActiveNotification, object: nil)
        update()
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { coverLoad.dispose() }

    @objc private func positionPanel() {
        guard let parent = superview else { return }
        let safe = parent.bounds.inset(by: parent.safeAreaInsets)
        let width = min(440, max(0, safe.width - 20))
        let height: CGFloat = opened ? min(548, max(240, safe.height - 16)) : 76
        top = min(max(top, safe.minY + 5), max(safe.minY + 5, safe.maxY - height - 5))
        frame = CGRect(x: safe.midX-width/2, y: top, width: width, height: height)
        fold.setImage(UIImage(systemName: opened ? "chevron.down" : "chevron.up"), for: .normal)
        fold.accessibilityLabel = opened ? "Свернуть" : "Показать очередь"
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        backdrop.frame = bounds
        glass.frame = bounds
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 24).cgPath
        let w = bounds.width
        let small = opened && bounds.height < 355
        let waiting = !didJoin
        let expanded: [UIView] = [seek, seconds, previousButton, table, addTrack, addPlaylist, queueTitle]
        for view in expanded { view.isHidden = !opened }
        artist.isHidden = !opened || small
        myAvatar.view.isHidden = !opened || waiting
        exitButton.isHidden = !opened && !waiting
        nextButton.isHidden = !opened && waiting
        play.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: opened ? 28 : 19, weight: .semibold), forImageIn: .normal)
        nextButton.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: opened ? 21 : 16, weight: .semibold), forImageIn: .normal)
        previousButton.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 21, weight: .semibold), forImageIn: .normal)
        song.font = .systemFont(ofSize: opened && !small ? 19 : 15, weight: .semibold)
        participation.font = .systemFont(ofSize: opened ? 14 : 12, weight: .medium)
        if opened {
            dragBar.frame = CGRect(x: 0, y: 0, width: max(0, w-92), height: small ? 88 : 136)
            myAvatar.frame = CGRect(x: 16, y: 14, width: 26, height: 26)
            avatar.frame = CGRect(x: waiting ? 16 : 35, y: 14, width: 26, height: 26)
            let labelX: CGFloat = waiting ? 50 : 70
            participation.frame = CGRect(x: labelX, y: 13, width: max(0, w-labelX-94), height: 28)
            fold.frame = CGRect(x: w-92, y: 5, width: 44, height: 44)
            exitButton.frame = CGRect(x: w-48, y: 5, width: 44, height: 44)
            let side: CGFloat = small ? 36 : 76
            cover.frame = CGRect(x: 16, y: 53, width: side, height: side)
            song.frame = CGRect(x: 30+side, y: small ? 58 : 67, width: max(0,w-side-46), height: 26)
            artist.frame = CGRect(x: 30+side, y: 94, width: max(0,w-side-46), height: 21)
            let y = cover.frame.maxY + 4
            seek.frame = CGRect(x: 17, y: y, width: max(0,w-122), height: 34)
            seconds.frame = CGRect(x: w-102, y: y+5, width: 86, height: 24)
            play.frame = CGRect(x: w/2-28, y: y+34, width: 56, height: 48)
            previousButton.frame = CGRect(x: w*0.25-23, y: y+34, width: 46, height: 48)
            nextButton.frame = CGRect(x: w*0.75-23, y: y+34, width: 46, height: 48)
            queueTitle.frame = CGRect(x: 16, y: y+87, width: max(0,w-216), height: 34)
            addTrack.frame = CGRect(x: w-192, y: y+87, width: 76, height: 34)
            addPlaylist.frame = CGRect(x: w-110, y: y+87, width: 96, height: 34)
            table.frame = CGRect(x: 0, y: y+128, width: w, height: max(0, bounds.height-y-128))
        } else {
            dragBar.frame = CGRect(x: 0, y: 0, width: max(0,w-135), height: 76)
            cover.frame = CGRect(x: 12, y: 12, width: 52, height: 52)
            song.frame = CGRect(x: 76, y: 13, width: max(0,w-210), height: 23)
            avatar.frame = CGRect(x: 76, y: 40, width: 20, height: 20)
            participation.frame = CGRect(x: 101, y: 39, width: max(0,w-235), height: 22)
            play.frame = CGRect(x: w-135, y: 16, width: 44, height: 44)
            nextButton.frame = CGRect(x: w-91, y: 16, width: 44, height: 44)
            exitButton.frame = nextButton.frame
            fold.frame = CGRect(x: w-47, y: 16, width: 44, height: 44)
        }
        note.frame = cover.frame
    }
    @objc private func movePanel(_ gesture: UIPanGestureRecognizer) {
        top += gesture.translation(in: superview).y
        gesture.setTranslation(.zero, in: superview)
        positionPanel()
    }
    @objc private func togglePanel() { if opened { collapse() } else { expand() } }
    private func setOpen(_ value: Bool) {
        guard value != opened else { return }
        opened = value
        refreshLabels()
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.32, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
            self.positionPanel()
            self.layoutIfNeeded()
        })
    }
    func expand() { superview?.bringSubviewToFront(self); setOpen(true) }
    func collapse() { setOpen(false) }

    @objc private func scrub() { room?.seek(Double(seek.value)) }
    @objc private func playPause() { room?.toggle() }
    @objc private func nextSong() { room?.advance() }
    @objc private func previous() { room?.previous() }
    @objc private func addSong() { room?.openPicker(playlists:false) }
    @objc private func addList() { room?.openPicker(playlists:true) }
    @objc private func closeSession() { room?.leave() }
    func tick() {
        guard let room else { return }
        if !seek.isTracking { seek.value = Float(room.elapsed / max(1,room.duration)) }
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
        note.isHidden = false
        guard let message, key != nil else { return }
        coverLoad.set((vgSongCover(context: room.context, message: message, size: 256)
            |> deliverOnMainQueue).start(next: { [weak self] image in
                guard let self, self.coverKey == key, let image else { return }
                self.note.isHidden = true
                self.cover.image = image
                UIView.transition(with: self.backdrop, duration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.35, options: [.transitionCrossDissolve, .beginFromCurrentState], animations: {
                    self.backdrop.image = image
                })
            }))
    }
    func update() {
        guard let room else { return }
        keys = room.state.order.keys
        let theme = room.context.sharedContext.currentPresentationData.with { $0 }.theme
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
        positionPanel()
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
