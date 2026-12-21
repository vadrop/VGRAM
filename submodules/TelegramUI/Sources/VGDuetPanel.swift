import UIKit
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
    private let glass = UIVisualEffectView(effect:UIBlurEffect(style:.systemThickMaterial))
    private let avatar = AvatarNode(font:.systemFont(ofSize:16,weight:.semibold))
    private let song = UILabel()
    private let subtitle = UILabel()
    private let seconds = UILabel()
    private let seek = UISlider()
    private let table = UITableView(frame:.zero,style:.plain)
    private let play = UIButton(type:.system)
    private let fold = UIButton(type:.system)
    private let exitButton = UIButton(type:.system)
    private let actions = UIStackView()
    private let dragBar = UIView()
    private var keys: [Int] = []
    private var opened = false
    private var top: CGFloat = 64
    private var accent = UIColor.white
    init(room: VGDuet, window: UIWindow) {
        self.room = room
        super.init(frame:.zero)
        let theme = room.context.sharedContext.currentPresentationData.with { $0 }.theme
        overrideUserInterfaceStyle = theme.overallDarkAppearance ? .dark : .light
        accent = theme.list.itemAccentColor
        tintColor = accent
        layer.shadowOpacity = 0.21
        layer.shadowRadius = 17
        layer.shadowOffset = CGSize(width:0,height:6)
        glass.layer.cornerRadius = 24
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.layer.borderWidth = 0.5
        glass.layer.borderColor = UIColor.secondaryLabel.withAlphaComponent(0.26).cgColor
        glass.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        addSubview(glass)
        for v in [dragBar,avatar.view,song,subtitle,seconds,seek,play,fold,exitButton,actions,table] as [UIView] { glass.contentView.addSubview(v) }
        avatar.view.isUserInteractionEnabled = false
        dragBar.addGestureRecognizer(UIPanGestureRecognizer(target:self,action:#selector(movePanel(_:))))
        dragBar.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(togglePanel)))
        song.font = .systemFont(ofSize:15,weight:.semibold)
        subtitle.font = .systemFont(ofSize:12,weight:.medium)
        subtitle.textColor = .secondaryLabel
        seconds.font = .monospacedDigitSystemFont(ofSize:11,weight:.medium)
        seconds.textAlignment = .right
        seconds.textColor = .secondaryLabel
        seek.addTarget(self,action:#selector(scrub),for:[.touchUpInside,.touchUpOutside])
        seek.accessibilityLabel = "Перемотка"
        table.backgroundColor = .clear
        table.register(VGDuetCell.self,forCellReuseIdentifier:"track")
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 57
        table.separatorInset = UIEdgeInsets(top:0,left:62,bottom:0,right:14)
        actions.axis = .horizontal
        actions.distribution = .fillEqually
        let controls: [(String,String,Selector)] = [
            ("backward.end.fill","Предыдущая",#selector(previous)),
            ("forward.end.fill","Следующая",#selector(nextSong)),
            ("music.note.badge.plus","Добавить песню",#selector(addSong)),
            ("text.badge.plus","Добавить плейлист",#selector(addList))
        ]
        for (icon,title,selector) in controls {
            let b = UIButton(type:.system)
            b.setImage(UIImage(systemName:icon),for:.normal)
            b.accessibilityLabel = title
            b.addTarget(self,action:selector,for:.touchUpInside)
            actions.addArrangedSubview(b)
        }
        play.addTarget(self,action:#selector(playPause),for:.touchUpInside)
        fold.addTarget(self,action:#selector(togglePanel),for:.touchUpInside)
        exitButton.setImage(UIImage(systemName:"xmark"),for:.normal)
        exitButton.accessibilityLabel = "Выйти из сеанса"
        exitButton.addTarget(self,action:#selector(closeSession),for:.touchUpInside)
        window.addSubview(self)
        top = window.safeAreaInsets.top+52
        NotificationCenter.default.addObserver(self,selector:#selector(positionPanel),name:UIDevice.orientationDidChangeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(positionPanel),name:UIApplication.didBecomeActiveNotification,object:nil)
        update()
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func positionPanel() {
        guard let parent = superview else { return }
        let safe = parent.bounds.inset(by:parent.safeAreaInsets)
        let width = min(440,max(0,safe.width-20))
        let height: CGFloat = opened ? min(475,max(185,safe.height-25)) : 68
        top = min(max(top,safe.minY+5),max(safe.minY+5,safe.maxY-height-5))
        frame = CGRect(x:safe.midX-width/2,y:top,width:width,height:height)
        glass.frame = bounds
        fold.setImage(UIImage(systemName:opened ? "chevron.up" : "chevron.down"),for:.normal)
        fold.accessibilityLabel = opened ? "Свернуть" : "Показать очередь"
        for v in [seek,seconds,actions,table] as [UIView] { v.isHidden = !opened }
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        dragBar.frame = CGRect(x:0,y:0,width:max(0,w-132),height:67)
        avatar.frame = CGRect(x:12,y:14,width:40,height:40)
        song.frame = CGRect(x:62,y:13,width:max(0,w-195),height:22)
        subtitle.frame = CGRect(x:62,y:35,width:max(0,w-195),height:19)
        play.frame = CGRect(x:w-132,y:12,width:44,height:44)
        fold.frame = CGRect(x:w-88,y:12,width:44,height:44)
        exitButton.frame = CGRect(x:w-44,y:12,width:44,height:44)
        seek.frame = CGRect(x:17,y:63,width:max(0,w-114),height:34)
        seconds.frame = CGRect(x:w-95,y:68,width:80,height:24)
        actions.frame = CGRect(x:10,y:98,width:max(0,w-20),height:46)
        table.frame = CGRect(x:0,y:148,width:w,height:max(0,bounds.height-148))
        layer.shadowPath = UIBezierPath(roundedRect:bounds,cornerRadius:24).cgPath
    }
    @objc private func movePanel(_ gesture: UIPanGestureRecognizer) {
        top += gesture.translation(in:superview).y
        gesture.setTranslation(.zero,in:superview)
        positionPanel()
    }
    @objc private func togglePanel() { if opened { collapse() } else { expand() } }
    func expand() { opened = true; superview?.bringSubviewToFront(self); positionPanel() }
    func collapse() { opened = false; positionPanel() }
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
    func update() {
        guard let room else { return }
        keys = room.state.order.keys
        let id = keys.first ?? 0
        let owner = (id > 0) == room.host ? room.ownPeer : room.contact
        avatar.setPeer(context:room.context,theme:room.context.sharedContext.currentPresentationData.with { $0 }.theme,peer:room.accepted ? owner : room.contact,displayDimensions:CGSize(width:40,height:40))
        song.text = room.accepted ? (room.names[id] ?? room.state.order.parts.first?.name) : VGDuet.name(room.contact)
        let by = (id > 0) == room.host ? "Вы" : VGDuet.name(room.contact)
        subtitle.text = room.error ?? (!room.accepted ? "Ждём подключения…" : (room.waiting && room.state.playing ? "Загрузка…" : "\(by) · \(keys.count) в очереди"))
        play.setImage(UIImage(systemName:room.error != nil ? "arrow.clockwise" : (room.state.playing ? "pause.fill" : "play.fill")),for:.normal)
        play.isEnabled = room.accepted
        play.accessibilityLabel = room.state.playing ? "Пауза" : "Играть"
        actions.isUserInteractionEnabled = room.accepted
        actions.alpha = room.accepted ? 1 : 0.4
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
        if indexPath.row == 0 { cell.headline.textColor = accent }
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
