import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import SGSimpleSettings
import TelegramPresentationData
import TelegramUIPreferences

private let vgThemeKey = "vadogram.gradientTheme"

private func vgColor(_ value: UInt32) -> UIColor {
    return UIColor(red: CGFloat((value >> 16) & 0xff) / 255.0, green: CGFloat((value >> 8) & 0xff) / 255.0, blue: CGFloat(value & 0xff) / 255.0, alpha: 1.0)
}

private let vgPalette: [(String, UInt32)] = [("Mono",0xff808080),("Amethyst",0xffad70f5),("Rose",0xfff579a5),("Lavender",0xffbabaff),("Graphite",0xff939eae),("Frost",0xff59b7ff),("Mint",0xff48d4af)]
private let vgPrefs = UserDefaults.standard
private let vgStyleKeys = VGRAMSettingsSchema.styleFields.map { $0.key }
private func vgSnapshot() -> [String:Any] {
    return vgPrefs.dictionaryRepresentation().filter { vgStyleKeys.contains($0.key) }
}
func vgCheckpoint() {
    let current = vgSnapshot()
    var list = vgPrefs.array(forKey: "vg.undo") as? [[String:Any]] ?? []
    if let last = list.last, NSDictionary(dictionary:last).isEqual(to: current) { return }
    list.append(current)
    vgPrefs.set(Array(list.suffix(24)), forKey:"vg.undo")
}
private func vgRestore(_ snapshot: [String:Any], context: AccountContext) {
    let snapshot = VGRAMSettingsSchema.cleanedSnapshot(snapshot)
    for key in vgStyleKeys { vgPrefs.set(snapshot[key], forKey:key) }
    vgPrefs.removeObject(forKey:"vg.pauseUntil")
    SGSimpleSettings.shared.synchronizeShared()
    let value = vgPrefs.string(forKey:vgThemeKey).flatMap { UInt32($0, radix:16) }
    let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, { $0.withVGramGradientTheme(color:value) }).start()
    VGQuartz.refresh()
    vadoGramNotifySettingsChanged()
}

private final class VGStoneButton: VGSettingsPressButton {
    let stone = VGQuartz()
    override func layoutSubviews() {
        super.layoutSubviews()
        stone.attach(layer,size:bounds.size,radius:layer.cornerRadius,dark:traitCollection.userInterfaceStyle == .dark,weight:0.94)
    }
}

private final class VGPaletteGrid: UIControl {
    private var cards: [UIButton] = []
    private var night: Bool
    private let names: [String]
    var chooseCustom: (() -> Void)?
    var customButton: UIButton? { cards.last }
    private var columns: Int { traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 1 : 2 }
    private var cardHeight: CGFloat { max(48, UIFont.preferredFont(forTextStyle: .subheadline).lineHeight + 20) }
    override var intrinsicContentSize: CGSize {
        let rows = CGFloat((cards.count + columns - 1) / columns)
        return CGSize(width: UIView.noIntrinsicMetric, height: rows * cardHeight + max(0, rows - 1) * 6)
    }
    var selectedSegmentIndex = -1 {
        didSet {
            for (i, card) in cards.enumerated() {
                let selected = i == selectedSegmentIndex || (selectedSegmentIndex < 0 && i == vgPalette.count)
                card.layer.borderWidth = selected ? 1.5 : 0
                card.isSelected = selected
                card.viewWithTag(40)?.isHidden = !selected
            }
        }
    }
    init(night: Bool, ru: Bool) {
        self.night = night
        self.names = ru ? ["Моно","Аметист","Роза","Лаванда","Графит","Лёд","Мята","Свой цвет"] : vgPalette.map { $0.0 } + ["Custom color"]
        super.init(frame: .zero)
        for (i, name) in names.enumerated() {
            let card = VGStoneButton(frame: .zero)
            card.layer.cornerRadius = 13
            card.layer.cornerCurve = .continuous
            card.isAccessibilityElement = true
            card.accessibilityLabel = name
            let title = UILabel()
            title.text = name
            title.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 14, weight: .semibold))
            title.adjustsFontForContentSizeCategory = true
            title.adjustsFontSizeToFitWidth = true
            title.minimumScaleFactor = 0.8
            title.tag = 10
            card.addSubview(title)
            for j in 0..<2 {
                let dot = UIView()
                dot.layer.cornerRadius = 8
                dot.layer.borderWidth = 1
                dot.tag = j + 20
                dot.isUserInteractionEnabled = false
                card.addSubview(dot)
            }
            let mark = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
            mark.tag = 40
            card.addSubview(mark)
            card.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                if i == vgPalette.count { self.chooseCustom?(); return }
                self.selectedSegmentIndex = i
                self.sendActions(for: .valueChanged)
            }, for: .touchUpInside)
            cards.append(card)
            addSubview(card)
        }
        restyle(custom: VGQuartz.color)
        NotificationCenter.default.addObserver(self, selector: #selector(textSizeChanged), name: UIContentSizeCategory.didChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func textSizeChanged() { invalidateIntrinsicContentSize(); setNeedsLayout() }
    private var lastCustom: UInt32?
    func update(night: Bool, custom: UInt32) {
        guard self.night != night || lastCustom != custom else { return }
        self.night = night
        restyle(custom: custom)
    }
    private func restyle(custom: UInt32) {
        lastCustom = custom
        for (i, card) in cards.enumerated() {
            let rgb = i < vgPalette.count ? vgPalette[i].1 : custom
            let p = PresentationThemeSettings.vgSurfaceColors(rgb, dark: night)
            card.backgroundColor = vgColor(p.panel)
            card.layer.borderColor = vgColor(p.accent).cgColor
            card.tintColor = vgColor(p.accent)
            (card as? VGStoneButton)?.stone.previewColor = rgb
            (card.viewWithTag(10) as? UILabel)?.textColor = vgColor(p.ink)
            let tones = [p.accent, PresentationThemeSettings.vgMessageColors(rgb, dark: night)[0]]
            for (j, tone) in tones.enumerated() {
                card.viewWithTag(20 + j)?.backgroundColor = vgColor(tone)
                card.viewWithTag(20 + j)?.layer.borderColor = vgColor(p.panel).cgColor
            }
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let n = columns, gap: CGFloat = 6, h = cardHeight
        let w = max(0, (bounds.width - CGFloat(n-1)*gap)/CGFloat(n))
        for (i, card) in cards.enumerated() {
            card.frame = CGRect(x: CGFloat(i%n)*(w+gap), y: CGFloat(i/n)*(h+gap), width: w, height: h)
            for j in 0..<2 { card.viewWithTag(20+j)?.frame = CGRect(x: 10+CGFloat(j)*8, y: (h-16)/2, width: 16, height: 16) }
            card.viewWithTag(10)?.frame = CGRect(x: 41, y: 0, width: max(0,w-64), height: h)
            card.viewWithTag(40)?.frame = CGRect(x: w-23, y: (h-16)/2, width: 16, height: 16)
        }
    }
}

final class VGThemePickerController: UIViewController, UIScrollViewDelegate {
    var favoriteFocus: String?
    private weak var favoriteView: UIView?
    private weak var favoriteScroll: UIScrollView?
    private var iconRowsRendered = false
    private var renderedIconID: String?
    private var iconChangePending = false

    private func allowFavorite(_ view: UIView, _ key: String, _ title: String) {
        let item = VGFavorite("theme/\(mode)/" + key, title, self.title ?? "VGRAM")
        if item.id == favoriteFocus { favoriteView = view }
        VGFavoritePress.attach(to: view, target: { _ in item }, show: { [weak self] favorite in
            guard let self else { return }
            favorite.toggle(in: self.view, ru: self.ru)
        })
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if mode == 1 { refreshIconRows() }
        if let link = incomingLink {
            // Opening a shared URL is not consent to replace the saved theme.
            incomingLink = nil
            let prompt = UIAlertController(title: t("Импорт темы","Import theme"), message: t("Применить цвета и параметры из ссылки?", "Use the colors and settings from this link?"), preferredStyle: .alert)
            prompt.addAction(UIAlertAction(title: t("Отмена","Cancel"), style: .cancel))
            prompt.addAction(UIAlertAction(title: t("Импортировать","Import"), style: .default) { [weak self] _ in
                self?.importTheme(link.0, link.1, link.2)
            })
            present(prompt, animated: true)
        }
        guard let target = favoriteView, let scroll = favoriteScroll, favoriteFocus != nil else { return }
        favoriteFocus = nil
        scroll.scrollRectToVisible(target.convert(target.bounds, to: scroll).insetBy(dx: 0, dy: -40), animated: false)
        let ring = UIView(frame: target.bounds.insetBy(dx: -3, dy: -3))
        ring.isUserInteractionEnabled = false
        ring.layer.cornerRadius = 12
        ring.layer.borderWidth = 2
        ring.layer.borderColor = view.tintColor.cgColor
        target.addSubview(ring)
        UIView.animate(withDuration: 0.55, delay: 0.7, options: [], animations: { ring.alpha = 0 }, completion: { _ in ring.removeFromSuperview() })
    }
    private weak var backdrop:VGQuartzBackdrop?
    private weak var paletteGrid:VGPaletteGrid?
    private weak var appearancePicker: UISegmentedControl?
    private var optionPickers: [String: UISegmentedControl] = [:]
    private var pendingMaterials: DispatchWorkItem?
    private var pendingPalette: DispatchWorkItem?
    private weak var alphaValueLabel: UILabel?
    private weak var blurValueLabel: UILabel?
    private var blurBand: Int?
    private var sliderCheckpointed = false
    private var customCheckpointed = false
    private let previewIncoming = VGQuartz()
    private let previewOutgoing = VGQuartz()
    private let previewBar = VGQuartz()
    func scrollViewDidScroll(_ scrollView:UIScrollView) {
        backdrop?.scroll(scrollView.contentOffset.y)
        previewBar.move(0.5+0.5*sin(scrollView.contentOffset.y*0.008))
    }
    private let context: AccountContext
    private let mode: Int
    private let ru: Bool
    private let stack = UIStackView()
    var incomingLink: (UInt32,Float,Float)?
    private let preview = UIView()
    private let mesh = CAGradientLayer()
    private let materialPreview = VGWorldView(frame: .zero)
    private let glass = UIVisualEffectView()
    private let outgoing = UILabel()
    private let incoming = UILabel()
    private let glassTitle = UILabel()
    private let alphaSlider = UISlider()
    private let blurSlider = UISlider()
    private var color: UInt32 = VGQuartz.color
    private var appearance = vgPrefs.integer(forKey:"vg.appearance")
    private var profileKey: String { "vg.saved.\(self.context.account.peerId.toInt64())" }
    private func t(_ a: String, _ b: String) -> String { self.ru ? a : b }
    init(context: AccountContext, mode: Int = 0) {
        self.context = context
        self.mode = mode
        self.ru = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        let list = self.context.sharedContext.currentPresentationData.with { $0.theme.list }
        self.view.backgroundColor = list.blocksBackgroundColor
        self.view.tintColor = list.itemAccentColor
        self.overrideUserInterfaceStyle = self.context.sharedContext.currentPresentationData.with { $0.theme.overallDarkAppearance } ? .dark : .light
        self.title = mode == 0 ? t("Темы VGRAM","VGRAM themes") : (mode == 1 ? t("Иконка приложения","App icon") : "VGRAM")
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem:.done,target:self,action:#selector(confirmSelection))
        let scroll = VGSettingsPressScrollView(frame: .zero)
        favoriteScroll = scroll
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let wall = VGQuartzBackdrop(frame:view.bounds)
        wall.dark = self.overrideUserInterfaceStyle == .dark
        self.view.addSubview(wall)
        self.view.addSubview(scroll)
        scroll.delegate = self
        scroll.alwaysBounceVertical = true
        self.backdrop = wall
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = mode == 0 ? 7 : 9
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo:view.leadingAnchor),scroll.trailingAnchor.constraint(equalTo:view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor),scroll.bottomAnchor.constraint(equalTo:view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo:scroll.contentLayoutGuide.leadingAnchor,constant:18),
            stack.trailingAnchor.constraint(equalTo:scroll.contentLayoutGuide.trailingAnchor,constant:-18),
            stack.widthAnchor.constraint(equalTo:scroll.frameLayoutGuide.widthAnchor,constant:-36),
            stack.topAnchor.constraint(equalTo:scroll.contentLayoutGuide.topAnchor,constant:12),
            stack.bottomAnchor.constraint(equalTo:scroll.contentLayoutGuide.bottomAnchor,constant:-36)
        ])
        if mode == 1 {
            refreshIconRows(force: true)
            NotificationCenter.default.addObserver(self, selector: #selector(appIconDidChange(_:)), name: VGramAppIconPolicy.didChange, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(appIconDidChange(_:)), name: UIApplication.didBecomeActiveNotification, object: nil)
        } else if mode == 2 { tools() } else { themes() }
    }
    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func confirmSelection() { done() }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        flushLiveUpdates()
    }

    private func done() { self.dismiss(animated:true) }
    private func caption(_ title:String) {
        let l = UILabel()
        l.font = .preferredFont(forTextStyle:.subheadline)
        l.textColor = .secondaryLabel
        l.numberOfLines = 0
        l.text = title
        stack.addArrangedSubview(l)
    }
    private func button(_ title:String, _ symbol:String, _ call:@escaping (VGThemePickerController)->Void) {
        let b = VGStoneButton(frame:.zero)
        let primary = symbol == "checkmark.circle.fill"
        b.layer.cornerRadius = primary ? 23 : 15
        b.clipsToBounds = true
        b.layer.cornerCurve = .continuous
        b.backgroundColor = primary ? view.tintColor : .secondarySystemGroupedBackground
        if mode != 0 && !primary {
            b.pressBackgroundColor = context.sharedContext.currentPresentationData.with { $0.theme.list.itemHighlightedBackgroundColor }
        }
        b.titleLabel?.adjustsFontSizeToFitWidth = true
        b.titleLabel?.minimumScaleFactor = 0.80
        if primary { b.tag = 889 }
        b.setImage(UIImage(systemName:symbol),for:.normal)
        b.setTitle("  "+title,for:.normal)
        b.setTitleColor(view.tintColor,for:.normal)
        b.titleLabel?.font = .systemFont(ofSize:16, weight:.medium)
        b.heightAnchor.constraint(equalToConstant:47).isActive = true
        b.addAction(UIAction { [weak self] _ in if let self { call(self) } },for:.touchUpInside)
        stack.addArrangedSubview(b)
        allowFavorite(b, symbol, title)
    }
    private func message(_ text:String) {
        let a = UIAlertController(title:"VGRAM",message:text,preferredStyle:.alert)
        a.addAction(UIAlertAction(title:"OK",style:.default))
        present(a,animated:true)
    }
    @objc private func appIconDidChange(_ notification: Notification) {
        refreshIconRows()
        // The system may finish its icon transition just after foregrounding.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.refreshIconRows() }
    }
    private func refreshIconRows(force: Bool = false) {
        guard mode == 1, isViewLoaded else { return }
        let selected = VGramGhostIcon.selected(UIApplication.shared.alternateIconName)
        let id = selected?.id
        guard force || !iconRowsRendered || renderedIconID != id else { return }
        iconRowsRendered = true
        renderedIconID = id
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        // The same authoritative icon supplies the hero, border, label and
        // accessibility selection; no optimistic or separately saved state.
        icons(selected: selected)
    }
    private func changeIcon(_ id: String?) {
        guard !iconChangePending else { return }
        iconChangePending = true
        self.stack.isUserInteractionEnabled = false
        self.context.sharedContext.applicationBindings.requestSetAlternateIconName(id, { [weak self] ok in
            guard let self else { return }
            self.iconChangePending = false
            self.stack.isUserInteractionEnabled = true
            self.refreshIconRows(force: true)
            if ok, let scroll = self.favoriteScroll {
                scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: true)
            }
        })
    }
    private func icons(selected: VGramGhostIcon?) {
        button(t("Вернуть основную иконку", "Restore primary icon"), "arrow.counterclockwise") { c in
            c.changeIcon(VGramAppIconPolicy.primaryID)
        }
        button(t("Экспорт иконки в PNG", "Export icon as PNG"), "square.and.arrow.up") { c in
            guard let icon = VGramGhostIcon.selected(UIApplication.shared.alternateIconName), let original = icon.originalURL else {
                c.message(c.t("Оригинал этой иконки недоступен.", "This icon's original is unavailable."))
                return
            }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let background = icon.light ? "White" : "Black"
                let file = directory.appendingPathComponent("VGRAM-\(icon.name)-\(background).png")
                try FileManager.default.copyItem(at: original, to: file)
                let share = UIActivityViewController(activityItems: [file], applicationActivities: nil)
                share.popoverPresentationController?.sourceView = c.view
                share.popoverPresentationController?.sourceRect = CGRect(x: c.view.bounds.midX, y: c.view.bounds.midY, width: 1, height: 1)
                share.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: directory) }
                c.present(share, animated: true)
            } catch {
                try? FileManager.default.removeItem(at: directory)
                let alert = UIAlertController(title: "VGRAM", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                c.present(alert, animated: true)
            }
        }
        let palette = context.sharedContext.currentPresentationData.with { $0.theme.list }
        func addTile(_ icon: VGramGhostIcon, to row: UIStackView, hero: Bool) {
            let key = icon.id
            let id: String? = key
            let title = icon.isPrimary ? "VGRAM" : t(icon.ru, icon.name)
            let background = icon.light ? t("белый фон", "white background") : t("чёрный фон", "black background")
            let b = VGStoneButton(frame:.zero)
            b.isAccessibilityElement = true
            b.accessibilityLabel = title + ", " + background
            b.isSelected = hero
            b.layer.cornerRadius = hero ? 30 : 21
            b.layer.cornerCurve = .continuous
            b.backgroundColor = hero ? UIColor(white:0.045,alpha:1) : palette.itemBlocksBackgroundColor
            // The hero stays a dark card even in light themes; use the
            // contrast overlay there, and the native list highlight otherwise.
            b.pressBackgroundColor = hero ? nil : palette.itemHighlightedBackgroundColor
            b.layer.borderWidth = hero ? 1.5 : 0.5
            b.layer.borderColor = (hero ? UIColor(white: 0.75, alpha: 1) : palette.itemPrimaryTextColor.withAlphaComponent(0.08)).cgColor
            b.heightAnchor.constraint(equalToConstant:hero ? 194 : 124).isActive = true
            row.addArrangedSubview(b)
            allowFavorite(b, key, title + " · " + background)
            let image = UIImageView(image: UIImage(named: key) ?? icon.originalURL.flatMap { UIImage(contentsOfFile: $0.path) })
            image.clipsToBounds = true
            image.layer.cornerCurve = .continuous
            image.layer.cornerRadius = hero ? 30 : 17
            image.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(image)
            let label = UILabel()
            label.isAccessibilityElement = false
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.72
            label.textAlignment = .center
            label.text = hero ? title + t("  ·  Выбрано","  ·  Selected") : title
            label.textColor = hero ? .white : palette.itemPrimaryTextColor
            label.font = .systemFont(ofSize:hero ? 17 : 14,weight:.semibold)
            label.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(label)
            NSLayoutConstraint.activate([
                image.centerXAnchor.constraint(equalTo:b.centerXAnchor), image.topAnchor.constraint(equalTo:b.topAnchor,constant:hero ? 16 : 13),
                image.heightAnchor.constraint(equalToConstant:hero ? 128 : 72),image.widthAnchor.constraint(equalTo:image.heightAnchor),
                label.leadingAnchor.constraint(equalTo:b.leadingAnchor,constant:4),
                label.trailingAnchor.constraint(equalTo:b.trailingAnchor,constant:-4),
                label.bottomAnchor.constraint(equalTo:b.bottomAnchor,constant:hero ? -19 : -13)
            ])
            if hero { b.accessibilityTraits.insert(.selected) } else { b.accessibilityTraits.remove(.selected) }
            b.addAction(UIAction { [weak self] _ in
                guard let self, !hero else { return }
                self.changeIcon(id)
            },for:.touchUpInside)
        }
        func newRow() -> UIStackView {
            let row = UIStackView()
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = 10
            stack.addArrangedSubview(row)
            return row
        }
        if let selected {
            addTile(selected, to: newRow(), hero: true)
        }
        let icons = VGramGhostIcon.all.filter { $0.id != selected?.id }
        if !icons.isEmpty {
            caption(t("Другие иконки", "Other icons"))
            for first in stride(from: 0, to: icons.count, by: 3) {
                let row = newRow()
                for icon in icons[first..<min(first+3, icons.count)] { addTile(icon, to: row, hero: false) }
                while row.arrangedSubviews.count < 3 { row.addArrangedSubview(UIView()) }
            }
        }
    }
    private func choose(_ label:String, _ key:String, _ names:[String], _ values:[String]) {
        caption(label)
        let control = UISegmentedControl(items:names)
        if mode == 0 { optionPickers[key] = control }
        control.selectedSegmentIndex = values.firstIndex(of:vgPrefs.string(forKey:key) ?? "") ?? 0
        if key == "vg.tabs" && vgPrefs.string(forKey:key) == nil && VGQuartz.enabled { control.selectedSegmentIndex = 1 }
        control.addAction(UIAction { [weak control] _ in
            guard let i = control?.selectedSegmentIndex, values.indices.contains(i) else { return }
            vgCheckpoint()
            vgPrefs.set(values[i],forKey:key)
            if key == "vg.tabs" || key == "vg.ring" { VGQuartz.refresh() }
        },for:.valueChanged)
        stack.addArrangedSubview(control)
        allowFavorite(control, key, label)
    }
    private func tools() {
        choose(t("Свайп по сообщению","Message swipe"),"vg.swipe",ru ? ["Ответ","Копия","Шаблоны"] : ["Reply","Copy","Replies"],["reply","copy","templates"])
        choose(t("Отправка","Send"),"vadogram.sendAnimation",ru ? ["Обычная","Полёт","Дымка","Сдвиг"] : ["Default","Fly","Fade","Lift"],["off","fly","dissolve","lift"])
        choose(t("Появление сообщений","New messages"),"vg.appear",ru ? ["Обычное","Плавное"] : ["Default","Smooth"],["off","on"])
        caption(t("Коснись чата двумя пальцами, чтобы скрыть экран.","Tap the chat with two fingers to hide it."))
        caption(t("Профиль этого аккаунта · оформление, жесты, расписание, музыка и избранное","This account · appearance, gestures, schedule, music and pins"))
        button(t("Сохранить профиль","Save profile"),"person.crop.circle.badge.checkmark") { c in
            vgPrefs.set(vgSnapshot(),forKey:c.profileKey)
            c.message(c.t("Профиль сохранён","Saved"))
        }
        button(t("Применить профиль","Load profile"),"arrow.down.circle") { c in
            guard let saved = vgPrefs.dictionary(forKey:c.profileKey) else { c.message(c.t("Сначала сохрани профиль","Save a profile first")); return }
            vgCheckpoint()
            vgRestore(saved,context:c.context)
            c.done()
        }
        button(t("История настроек","History"),"clock.arrow.circlepath") { c in
            let history = vgPrefs.array(forKey:"vg.undo") as? [[String:Any]] ?? []
            guard !history.isEmpty else { c.message(c.t("История пуста","History is empty")); return }
            let list = UIAlertController(title:c.t("Вернуть настройки","Restore settings"),message:nil,preferredStyle:.alert)
            var newer = vgSnapshot()
            for (i,entry) in history.reversed().enumerated() {
                let label = VGRAMSettingsSchema.changedStyleTitles(entry, newer, russian: c.ru).joined(separator: ", ")
                newer = entry
                if label.isEmpty { continue }
                list.addAction(UIAlertAction(title:"\(i+1) · \(label)",style:.default) { [weak c] _ in
                    guard let c else { return }
                    vgCheckpoint()
                    vgRestore(entry,context:c.context)
                    c.done()
                })
            }
            list.addAction(UIAlertAction(title:c.t("Отмена","Cancel"),style:.cancel))
            c.present(list,animated:true)
        }
        button(t("Откатить последнее изменение","Undo last change"),"arrow.uturn.backward") { c in
            var list = vgPrefs.array(forKey:"vg.undo") as? [[String:Any]] ?? []
            guard let last = list.popLast() else { c.message(c.t("История пуста","History is empty")); return }
            vgPrefs.set(list,forKey:"vg.undo")
            vgRestore(last,context:c.context)
            c.done()
        }
    }
    @objc private func dragBubble(_ gesture: UIPanGestureRecognizer) {
        guard let bubble = gesture.view else { return }
        let stone = bubble === incoming ? previewIncoming : previewOutgoing
        switch gesture.state {
        case .began, .changed:
            preview.bringSubviewToFront(bubble)
            let delta = gesture.translation(in: preview)
            let x = min(preview.bounds.width - bubble.center.x - bubble.bounds.width / 2 - 6, max(6 - bubble.center.x + bubble.bounds.width / 2, delta.x))
            let y = min(preview.bounds.height - bubble.center.y - 24, max(29 - bubble.center.y, delta.y))
            bubble.transform = CGAffineTransform(translationX: x, y: y)
            stone.move((bubble.center.x + x) / max(1, preview.bounds.width))
        case .ended, .cancelled, .failed:
            stone.move(0.5)
            if UIAccessibility.isReduceMotionEnabled {
                bubble.transform = .identity
            } else {
                UIView.animate(withDuration: 0.47, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.35, options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                    bubble.transform = .identity
                }, completion: nil)
            }
        default: break
        }
    }
    private func themes() {
        preview.heightAnchor.constraint(equalToConstant:124).isActive = true
        preview.layer.cornerRadius = 19
        preview.clipsToBounds = true
        preview.layer.addSublayer(mesh)
        preview.addSubview(materialPreview)
        mesh.startPoint = CGPoint(x:0,y:0)
        mesh.endPoint = CGPoint(x:1,y:1)
        preview.addSubview(glass)
        glass.contentView.addSubview(glassTitle)
        glassTitle.font = .systemFont(ofSize:14,weight:.semibold)
        glassTitle.textAlignment = .center
        for l in [incoming,outgoing] {
            l.font = .systemFont(ofSize:14,weight:.medium)
            l.layer.cornerRadius = 14
            l.clipsToBounds = true
            l.textAlignment = .center
            preview.addSubview(l)
            l.isUserInteractionEnabled = true
            let drag = UIPanGestureRecognizer(target: self, action: #selector(dragBubble(_:)))
            l.addGestureRecognizer(drag)
            (stack.superview as? UIScrollView)?.panGestureRecognizer.require(toFail: drag)
        }
        incoming.text = t("Вечером на связи?","Free tonight?")
        outgoing.text = t("Да, после семи","Yes, after seven")
        stack.addArrangedSubview(preview)
        let modePicker = UISegmentedControl(items:ru ? ["Авто","Светлая","Тёмная","AMOLED"] : ["Auto","Light","Dark","AMOLED"])
        modePicker.accessibilityIdentifier = "VGRAM.InterfaceStylePicker.v2"
        appearancePicker = modePicker
        modePicker.selectedSegmentIndex = appearance
        modePicker.addAction(UIAction { [weak self, weak modePicker] _ in
            guard let self, let index = modePicker?.selectedSegmentIndex, index != self.appearance else { return }
            vgCheckpoint()
            self.appearance = index
            self.commitPalette()
        }, for:.valueChanged)
        stack.addArrangedSubview(modePicker)
        allowFavorite(modePicker, "vg.appearance", t("Светлая и тёмная тема", "Light and dark mode"))
        caption(t("Цветовая палитра", "Color palette"))
        let control = VGPaletteGrid(night:self.overrideUserInterfaceStyle == .dark, ru:ru)
        self.paletteGrid = control
        allowFavorite(control, "palette", t("Цвет темы", "Theme color"))
        control.selectedSegmentIndex = vgPalette.firstIndex { $0.1 == self.color } ?? UISegmentedControl.noSegment
        control.addAction(UIAction { [weak self, weak control] _ in
            guard let i = control?.selectedSegmentIndex, vgPalette.indices.contains(i) else { return }
            guard let self else { return }
            self.selectColor(vgPalette[i].1, continuous: false)
        },for:.valueChanged)
        stack.addArrangedSubview(control)
        control.chooseCustom = { [weak self] in
            guard let self else { return }
            self.customCheckpointed = false
            VGColorPickerHelper.present(initialHex: String(format: "%06x", self.color & 0xffffff), onPreview: { [weak self] hex in
                guard let rgb = UInt32(hex, radix: 16) else { return }
                self?.selectColor(0xff000000 | rgb, continuous: true)
            }, completion: { [weak self] hex in
                guard let self, let rgb = UInt32(hex, radix: 16) else { return }
                self.selectColor(0xff000000 | rgb, continuous: true)
                self.flushLiveUpdates()
                self.customCheckpointed = false
            })
        }
        if let custom = control.customButton { allowFavorite(custom, "eyedropper", t("Свой цвет","Custom color")) }
        for (slider,key,label) in [(alphaSlider,"vg.glass",t("Прозрачность панели","Bar transparency")),(blurSlider,"vg.blur",t("Размытие","Blur"))] {
            let title = UILabel()
            title.font = .preferredFont(forTextStyle: .subheadline)
            title.adjustsFontForContentSizeCategory = true
            title.numberOfLines = 0
            title.text = label
            let number = UILabel()
            number.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            number.textAlignment = .right
            number.textColor = .secondaryLabel
            number.widthAnchor.constraint(greaterThanOrEqualToConstant: 38).isActive = true
            number.isAccessibilityElement = false
            slider.value = (vgPrefs.object(forKey:key) as? NSNumber)?.floatValue ?? 0.55
            slider.accessibilityLabel = label
            slider.accessibilityIdentifier = "VGRAM.Theme." + key
            let showValue = { [weak slider, weak number] in
                guard let slider else { return }
                let value = "\(Int((slider.value * 100).rounded()))%"
                number?.text = value
                slider.accessibilityValue = value
            }
            showValue()
            slider.addAction(UIAction { [weak self, weak slider] _ in
                guard let self, let slider else { return }
                if !self.sliderCheckpointed { vgCheckpoint(); self.sliderCheckpointed = slider.isTracking }
                vgPrefs.set(slider.value, forKey: key)
                showValue()
                self.refreshGlass()
                self.queueMaterialRefresh()
            }, for: .valueChanged)
            slider.addAction(UIAction { [weak self] _ in
                self?.sliderCheckpointed = false
                self?.flushLiveUpdates()
            }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
            let track = UIStackView(arrangedSubviews: [slider, number])
            track.alignment = .center
            track.spacing = 8
            let group = UIStackView(arrangedSubviews: [title, track])
            let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            group.axis = largeText ? .vertical : .horizontal
            group.alignment = largeText ? .fill : .center
            group.spacing = largeText ? 0 : 8
            if !largeText {
                title.widthAnchor.constraint(equalTo: group.widthAnchor, multiplier: 0.4).isActive = true
            }
            slider.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            stack.addArrangedSubview(group)
            allowFavorite(slider, key, label)
            if slider === alphaSlider { alphaValueLabel = number } else { blurValueLabel = number }
        }
        choose(t("Нижняя панель","Tab bar"),"vg.tabs",ru ? ["iOS","Парит","Мини","Стекло"] : ["iOS","Float","Mini","Glass"],["default","float","mini","glass"])
        choose(t("Обводка аватарок","Avatar rings"),"vg.ring",ru ? ["Грани","Сияние","Выкл"] : ["Crystal","Glow","Off"],["crystal","on","off"])
        button(t("Поделиться темой","Share theme"),"square.and.arrow.up") { c in
            let url = "vadogram://theme/\(String(format:"%08x",c.color))/\(Int(c.alphaSlider.value*100))/\(Int(c.blurSlider.value*100))"
            let a = UIActivityViewController(activityItems:[url],applicationActivities:nil)
            a.popoverPresentationController?.sourceView = c.preview
            a.popoverPresentationController?.sourceRect = c.preview.bounds
            c.present(a,animated:true)
        }
        button(t("Открыть ссылку из буфера","Import link from clipboard"),"doc.on.clipboard") { c in
            let p = (UIPasteboard.general.string ?? "").trimmingCharacters(in:.whitespacesAndNewlines).components(separatedBy:"/")
            guard p.count == 6, p[0] == "vadogram:", p[1].isEmpty, p[2] == "theme", p[3].count == 8, let rgb = UInt32(p[3],radix:16), let a = Int(p[4]), let b = Int(p[5]), (0...100).contains(a), (0...100).contains(b) else { c.message(c.t("Скопируй ссылку на тему VGRAM","Copy a VGRAM theme link")); return }
            c.importTheme(rgb | 0xff000000, Float(a)/100, Float(b)/100)
        }
        button(t("Вернуть стандартную тему","Restore default theme"),"arrow.counterclockwise") { c in
            vgCheckpoint()
            for key in ["vg.glass","vg.blur","vg.tabs","vg.ring"] { vgPrefs.removeObject(forKey:key) }
            c.color = 0xff808080
            c.appearance = 0
            c.appearancePicker?.selectedSegmentIndex = 0
            c.paletteGrid?.selectedSegmentIndex = 0
            c.alphaSlider.value = 0.55
            c.blurSlider.value = 0.55
            c.updateSliderValues()
            c.optionPickers["vg.tabs"]?.selectedSegmentIndex = VGQuartz.enabled ? 1 : 0
            c.optionPickers["vg.ring"]?.selectedSegmentIndex = 0
            c.commitPalette()
        }
    }
    private func updateSliderValues() {
        for (slider, label) in [(alphaSlider, alphaValueLabel), (blurSlider, blurValueLabel)] {
            let text = "\(Int((slider.value * 100).rounded()))%"
            label?.text = text
            slider.accessibilityValue = text
        }
    }

    private func importTheme(_ rgb: UInt32, _ alpha: Float, _ blur: Float) {
        vgCheckpoint()
        color = rgb
        paletteGrid?.selectedSegmentIndex = vgPalette.firstIndex { $0.1 == rgb } ?? -1
        alphaSlider.value = alpha
        blurSlider.value = blur
        vgPrefs.set(alpha, forKey: "vg.glass")
        vgPrefs.set(blur, forKey: "vg.blur")
        updateSliderValues()
        commitPalette()
    }

    private func selectColor(_ rgb: UInt32, continuous: Bool) {
        guard rgb != color || vgPrefs.string(forKey: vgThemeKey) == nil else { return }
        if !continuous || !customCheckpointed { vgCheckpoint() }
        if continuous { customCheckpointed = true }
        color = rgb
        paletteGrid?.selectedSegmentIndex = vgPalette.firstIndex { $0.1 == rgb } ?? -1
        commitPalette(coalescing: continuous)
    }

    // All handlers run on the main thread. Persist the actual edit without
    // rebuilding this controller or waiting for a confirmation button.
    private func commitPalette(coalescing: Bool = false) {
        vgPrefs.set(appearance, forKey: "vg.appearance")
        vgPrefs.set(color != 0xff808080, forKey: "vg.quartz.custom")
        vgPrefs.set(String(format: "%08x", color), forKey: vgThemeKey)
        if coalescing {
            guard pendingPalette == nil else { return }
            let work = DispatchWorkItem { [weak self] in self?.publishPalette() }
            pendingPalette = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        } else { publishPalette() }
    }

    private func publishPalette() {
        pendingPalette?.cancel()
        pendingPalette = nil
        pendingMaterials?.cancel()
        pendingMaterials = nil
        refresh()
        let rgb = color, selectedMode = appearance
        let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, {
            $0.withVGramGradientTheme(color: rgb, appearanceMode: selectedMode)
        }).start()
        VGQuartz.refresh()
        vadoGramNotifySettingsChanged()
    }

    // Refresh material subscribers during a drag, at most once per 120ms.
    // The preview and UserDefaults have already changed on the input event.
    // No presentation theme/AccountManager transaction for either slider.
    private func queueMaterialRefresh() {
        guard pendingMaterials == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingMaterials = nil
            VGQuartz.refresh()
        }
        pendingMaterials = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }
    private func flushLiveUpdates() {
        if pendingPalette != nil { publishPalette() }
        if let material = pendingMaterials {
            pendingMaterials = nil
            material.cancel()
            VGQuartz.refresh()
        }
    }
    private func refreshGlass() {
        let band = blurSlider.value > 0.66 ? 2 : (blurSlider.value > 0.33 ? 1 : 0)
        if band != blurBand {
            blurBand = band
            glass.effect = UIBlurEffect(style: band == 2 ? .systemThickMaterial : (band == 1 ? .systemMaterial : .systemUltraThinMaterial))
        }
        glass.contentView.backgroundColor = (overrideUserInterfaceStyle == .dark ? UIColor.black : UIColor.white)
            .withAlphaComponent(0.8 * (1 - CGFloat(alphaSlider.value)))
    }
    private var previewIsDark: Bool {
        appearance == 3 || appearance == 2 || (appearance == 0 && (view.window?.windowScene?.traitCollection.userInterfaceStyle ?? traitCollection.userInterfaceStyle) == .dark)
    }
    private func refresh() {
        let dark = previewIsDark
        let style: UIUserInterfaceStyle = dark ? .dark : .light
        if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
        if navigationController?.overrideUserInterfaceStyle != style { navigationController?.overrideUserInterfaceStyle = style }
        materialPreview.dark = dark
        materialPreview.material = nil
        mesh.colors = appearance == 3 ? [UIColor.black.cgColor, UIColor.black.cgColor] : PresentationThemeSettings.vgThemePreviewColors(color,dark:dark).map { vgColor($0).cgColor }
        refreshGlass()
        paletteGrid?.update(night: dark, custom: color)
        if let i = vgPalette.firstIndex(where: { $0.1 == color }) {
            glassTitle.text = ru ? ["Моно","Аметист","Роза","Лаванда","Графит","Лёд","Мята"][i] : vgPalette[i].0
        } else { glassTitle.text = t("Свой цвет","Custom color") }
        let amoled = appearance == 3
        let p = amoled ? PresentationThemeSettings.vgAmoledSurfaceColors : PresentationThemeSettings.vgSurfaceColors(color,dark:dark)
        let accent = vgColor(p.accent)
        backdrop?.dark = dark
        for material in [previewBar, previewIncoming, previewOutgoing] { material.previewColor = amoled ? 0xff000000 : color }
        view.setNeedsLayout()
        mesh.zPosition = -1
        view.backgroundColor = appearance == 3 ? .black : vgColor(p.canvas)
        view.tintColor = accent
        glassTitle.textColor = vgColor(p.ink)
        incoming.backgroundColor = vgColor(p.panel)
        incoming.textColor = vgColor(p.ink)
        outgoing.backgroundColor = vgColor((amoled ? PresentationThemeSettings.vgAmoledBubbleColors : PresentationThemeSettings.vgMessageColors(color,dark:dark))[0])
        outgoing.textColor = vgColor(p.ink)
        for v in stack.arrangedSubviews {
            if let b = v as? UIButton {
                let primary = b.tag == 889
                b.backgroundColor = primary ? accent : vgColor(p.panel)
                b.tintColor = primary ? vgColor(p.canvas) : accent
                b.setTitleColor(primary ? vgColor(p.canvas) : vgColor(p.ink),for:.normal)
            } else if let label = v as? UILabel { label.textColor = vgColor(p.muted) }
        }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard mode == 0 else { return }
        let w = max(40,preview.bounds.width)
        let dark = self.overrideUserInterfaceStyle == .dark
        previewBar.attach(glass.contentView.layer,size:CGSize(width:w-16,height:29),radius:14,dark:dark)
        mesh.frame = preview.bounds
        materialPreview.frame = preview.bounds
        glass.frame = CGRect(x:8,y:6,width:w-16,height:29)
        glass.layer.cornerRadius = 14
        glass.clipsToBounds = true
        glassTitle.frame = glass.bounds
        incoming.frame = CGRect(x:11,y:44,width:min(155,w-22),height:30)
        outgoing.frame = CGRect(x:max(11,w-161),y:81,width:min(150,w-22),height:30)
        previewIncoming.attach(incoming.layer, size: incoming.bounds.size, radius: 14, dark: dark, surface: .incoming)
        previewOutgoing.attach(outgoing.layer, size: outgoing.bounds.size, radius: 14, dark: dark, surface: .outgoing)
        if mesh.colors == nil || (appearance == 0 && dark != previewIsDark) { refresh() }
    }
}
func vgPresentStudio(context:AccountContext, icons:Bool) {
    let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow }
    guard var host = window?.rootViewController else { return }
    while let presented = host.presentedViewController { host = presented }
    host.present(UINavigationController(rootViewController:VGThemePickerController(context:context,mode:icons ? 1 : 2)),animated:true)
}

public func vgPresentThemePicker(context: AccountContext, link: URL? = nil, source: ViewController? = nil) {
    let keyWindow = source?.view.window ?? UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first(where: { $0.isKeyWindow })
    guard var host = keyWindow?.rootViewController else {
        return
    }
    while let presented = host.presentedViewController {
        host = presented
    }
    let picker = VGThemePickerController(context:context)
    if let link {
        let parts = link.pathComponents
        guard link.scheme == "vadogram", link.host == "theme", parts.count == 4,
              parts[1].count == 8, let color = UInt32(parts[1],radix:16),
              let a = Int(parts[2]), let b = Int(parts[3]), (0...100).contains(a), (0...100).contains(b) else { return }
        picker.incomingLink = (color | 0xff000000,Float(a)/100,Float(b)/100)
    }
    let navigation = UINavigationController(rootViewController:picker)
    navigation.modalPresentationStyle = .pageSheet
    host.present(navigation, animated: true)
}

// MARK: VGRAM — the system colour picker for any VGRAM colour setting; the result comes back as "rrggbb"
final class VGColorPickerHelper: NSObject, UIColorPickerViewControllerDelegate {
    private static var current: VGColorPickerHelper?
    private let completion: (String) -> Void
    private let onPreview: ((String) -> Void)?

    private init(onPreview: ((String) -> Void)?, completion: @escaping (String) -> Void) {
        self.onPreview = onPreview
        self.completion = completion
        super.init()
    }

    static func present(initialHex: String?, onPreview: ((String) -> Void)? = nil, completion: @escaping (String) -> Void) {
        let helper = VGColorPickerHelper(onPreview: onPreview, completion: completion)
        VGColorPickerHelper.current = helper
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        if let initialHex, initialHex.count == 6, let value = UInt32(initialHex, radix: 16) {
            picker.selectedColor = vgColor(0xff000000 | value)
        }
        picker.delegate = helper
        let keyWindow = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
        guard var host = keyWindow?.rootViewController else {
            return
        }
        while let presented = host.presentedViewController {
            host = presented
        }
        host.present(picker, animated: true)
    }

    private func hex(_ color: UIColor) -> String? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        return String(format: "%02x%02x%02x", byte(r), byte(g), byte(b))
    }

    @available(iOS 15.0, *)
    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        if let onPreview, let value = hex(color) { onPreview(value) }
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        if let value = hex(viewController.selectedColor) { completion(value) }
        VGColorPickerHelper.current = nil
    }
}

func vgOpenFavoriteTheme(context: AccountContext, mode: Int, id: String) {
    let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow }
    guard var host = window?.rootViewController else { return }
    while let presented = host.presentedViewController { host = presented }
    let picker = VGThemePickerController(context: context, mode: mode)
    picker.favoriteFocus = id
    host.present(UINavigationController(rootViewController: picker), animated: true)
}
