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

private let vgPalette: [(String, UInt32)] = [("Mono",0xff808080),("Crystal",VGMaterial.crystal.rawValue),("Aurora Borealis",VGMaterial.aurora.rawValue),("Amethyst",0xffad70f5),("Rose",0xfff579a5),("AMOLED",0xffbabaff),("Graphite",0xff939eae),("Frost",0xff59b7ff),("Aurora",0xff48d4af)]
private let vgPrefs = UserDefaults.standard
private let vgStyleKeys = ["vg.quartz","vg.quartz.power","vg.quartz.custom","vadogram.gradientTheme","vg.glass","vg.blur","vg.tabs","vg.ring","vg.swipe","vg.appear","vadogram.sendAnimation","vg.appearance","vg.schedule","vg.start","vg.end","vg.player","vg.spectrum","vg.fade","vadogram.quickPins","vadogram.quickPinLabels"]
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
    for key in vgStyleKeys { vgPrefs.set(snapshot[key], forKey:key) }
    vgPrefs.removeObject(forKey:"vg.pauseUntil")
    SGSimpleSettings.shared.synchronizeShared()
    let value = vgPrefs.string(forKey:vgThemeKey).flatMap { UInt32($0, radix:16) }
    let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, { $0.withVGramGradientTheme(color:value) }).start()
    VGQuartz.refresh()
    vadoGramNotifySettingsChanged()
}

// A preset is a complete night appearance. Keep the old settings in the studio undo stack.
func vgApplyMaterial(_ material: VGMaterial, context: AccountContext) {
    vgCheckpoint()
    vgPrefs.set(2, forKey: "vg.appearance")
    vgPrefs.set(true, forKey: "vg.quartz")
    vgPrefs.set(true, forKey: "vg.quartz.custom")
    if VGQuartz.strength < 0.15 { vgPrefs.set(0.96, forKey: "vg.quartz.power") }
    vgPrefs.set(material == .crystal ? "crystal" : "on", forKey: "vg.ring")
    vgPrefs.set(String(format: "%08x", material.rawValue), forKey: vgThemeKey)
    let _ = (updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, {
        $0.withVGramGradientTheme(color: material.rawValue)
    }) |> deliverOnMainQueue).startStandalone(completed: {
        VGQuartz.refresh()
        vadoGramNotifySettingsChanged()
    })
}

private final class VGStoneButton: UIButton {
    let stone = VGQuartz()
    override func layoutSubviews() {
        super.layoutSubviews()
        stone.attach(layer,size:bounds.size,radius:layer.cornerRadius,dark:traitCollection.userInterfaceStyle == .dark,weight:0.94)
    }
}

private final class VGPaletteGrid: UIControl {
    private var cards:[UIButton] = []
    var selectedSegmentIndex = -1 {
        didSet {
            for (i,b) in cards.enumerated() {
                let selected = i == selectedSegmentIndex
                b.layer.borderWidth = selected ? 2 : 0
                b.isSelected = selected
                b.viewWithTag(40)?.isHidden = !selected
            }
        }
    }
    init(night:Bool, ru:Bool) {
        super.init(frame:.zero)
        heightAnchor.constraint(equalToConstant:91 + CGFloat(vgPalette.count / 2) * 84).isActive = true
        for (i,pair) in vgPalette.enumerated() {
            let finish = VGMaterial(rawValue: pair.1)
            let dark = finish == nil ? night : true
            let name = ru && finish != nil ? (finish == .crystal ? "Кристалл" : "Северное сияние") : pair.0
            let p = PresentationThemeSettings.vgSurfaceColors(pair.1,dark:dark)
            let card = VGStoneButton(frame:.zero)
            card.stone.previewColor = pair.1
            card.layer.cornerRadius = 21
            card.layer.cornerCurve = .continuous
            card.backgroundColor = vgColor(p.panel)
            card.layer.borderColor = vgColor(p.accent).cgColor
            card.accessibilityLabel = name
            let title = UILabel()
            title.text = name
            title.adjustsFontSizeToFitWidth = true
            title.minimumScaleFactor = 0.72
            title.textColor = vgColor(p.ink)
            title.font = .systemFont(ofSize:15,weight:.semibold)
            title.tag = 10
            card.addSubview(title)
            let mark = UIImageView(image:UIImage(systemName:"checkmark.circle.fill"))
            mark.tintColor = vgColor(p.accent)
            mark.tag = 40
            card.addSubview(mark)
            let colors = [p.accent] + PresentationThemeSettings.vgMessageColors(pair.1,dark:dark) + Array(PresentationThemeSettings.vgThemePreviewColors(pair.1,dark:dark).prefix(1))
            for (j,c) in colors.enumerated() {
                let dot = UIView()
                dot.layer.cornerRadius = 13
                dot.layer.borderColor = vgColor(p.panel).cgColor
                dot.layer.borderWidth = 2
                dot.tag = j+20
                dot.backgroundColor = vgColor(c)
                dot.isUserInteractionEnabled = false
                card.addSubview(dot)
            }
            card.addAction(UIAction { [weak self] _ in
                self?.selectedSegmentIndex = i
                self?.sendActions(for:.valueChanged)
            },for:.touchUpInside)
            cards.append(card)
            addSubview(card)
        }
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = (bounds.width-10)/2
        for (i,b) in cards.enumerated() {
            let col = max(0,i-1)
            b.frame = CGRect(x:CGFloat(col%2)*(w+10),y:i == 0 ? 0 : 91+CGFloat(col/2)*84,width:i == 0 ? bounds.width : w,height:i == 0 ? 81 : 74)
            b.viewWithTag(10)?.frame = CGRect(x:15,y:41,width:b.bounds.width-22,height:23)
            b.viewWithTag(40)?.frame = CGRect(x:b.bounds.width-33,y:13,width:20,height:20)
            for j in 0..<4 {
                b.viewWithTag(j+20)?.frame = CGRect(x:13+CGFloat(j)*min(19,(w-75)/3),y:10,width:26,height:26)
            }
        }
    }
}

final class VGThemePickerController: UIViewController, UIScrollViewDelegate {
    var favoriteFocus: String?
    private weak var favoriteView: UIView?
    private weak var favoriteScroll: UIScrollView?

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
    private let quartzSwitch = UISwitch()
    private let quartzPower = UISlider()
    private let glowSwitch = UISwitch()
    private let quartzPercent = UILabel()
    private let previewIncoming = VGQuartz()
    private let previewOutgoing = VGQuartz()
    private let previewBar = VGQuartz()
    func scrollViewDidScroll(_ scrollView:UIScrollView) {
        backdrop?.scroll(scrollView.contentOffset.y)
        previewBar.move(0.5+0.5*sin(scrollView.contentOffset.y*0.008))
    }
    private func materialControls() {
        let name = UILabel()
        name.text = t("Кристальный интерфейс","Crystal interface")
        name.font = .systemFont(ofSize:16,weight:.semibold)
        name.numberOfLines = 0
        quartzSwitch.isOn = VGQuartz.enabled
        quartzSwitch.accessibilityLabel = name.text
        quartzSwitch.addTarget(self,action:#selector(toggleMaterial),for:.valueChanged)
        let header = UIStackView(arrangedSubviews:[name,quartzSwitch])
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 8
        header.heightAnchor.constraint(greaterThanOrEqualToConstant:44).isActive = true
        stack.addArrangedSubview(header)
        allowFavorite(header, "vg.quartz", name.text ?? "VGRAM")
        let glow = UILabel()
        glow.text = t("Неоновые переливы","Animated glow")
        glow.font = .preferredFont(forTextStyle: .body)
        glow.numberOfLines = 0
        glowSwitch.isOn = !AyuGramSettings.shared.value("staticQuartz")
        glowSwitch.accessibilityLabel = glow.text
        glowSwitch.addTarget(self, action: #selector(toggleGlow), for: .valueChanged)
        let row = UIStackView(arrangedSubviews: [glow, glowSwitch])
        row.alignment = .center
        row.spacing = 8
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        stack.addArrangedSubview(row)
        allowFavorite(row, "neon", glow.text ?? "VGRAM")
        let label = UILabel()
        label.text = t("Интенсивность","Intensity")
        label.font = .systemFont(ofSize:14,weight:.medium)
        quartzPower.isContinuous = false
        quartzPower.accessibilityLabel = label.text
        quartzPower.value = Float(VGQuartz.strength)
        quartzPower.addTarget(self,action:#selector(adjustMaterial),for:.valueChanged)
        quartzPercent.font = .monospacedDigitSystemFont(ofSize:13,weight:.medium)
        quartzPercent.textAlignment = .right
        quartzPercent.widthAnchor.constraint(equalToConstant:44).isActive = true
        let controls = UIStackView(arrangedSubviews:[label,quartzPower,quartzPercent])
        controls.axis = .horizontal
        controls.alignment = .center
        controls.spacing = 8
        controls.heightAnchor.constraint(greaterThanOrEqualToConstant:44).isActive = true
        stack.addArrangedSubview(controls)
        allowFavorite(controls, "vg.quartz.power", label.text ?? "VGRAM")
        updatePower()
    }
    private func updatePower() {
        glowSwitch.isEnabled = quartzSwitch.isOn
        quartzPower.isEnabled = quartzSwitch.isOn
        quartzPercent.text = quartzSwitch.isOn ? String(Int((quartzPower.value*100).rounded()))+"%" : "—"
        quartzPower.accessibilityValue = quartzPercent.text
    }
    @objc private func toggleGlow() {
        AyuGramSettings.shared.set("staticQuartz", !glowSwitch.isOn)
        VGQuartz.refresh()
        vadoGramNotifySettingsChanged()
        refresh()
    }
    @objc private func toggleMaterial() {
        vgCheckpoint()
        vgPrefs.set(quartzSwitch.isOn,forKey:"vg.quartz")
        paletteGrid?.selectedSegmentIndex = vgPalette.firstIndex { $0.1 == color } ?? -1
        updatePower()
        VGQuartz.refresh()
        vadoGramNotifySettingsChanged()
        refresh()
    }
    @objc private func adjustMaterial() {
        vgPrefs.set(quartzPower.value,forKey:"vg.quartz.power")
        updatePower()
        VGQuartz.refresh()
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
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem:.done,target:self,action:#selector(done))
        let scroll = UIScrollView()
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
        stack.spacing = 9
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
        if mode == 1 { icons() } else if mode == 2 { tools() } else { themes() }
    }
    @objc private func done() { self.dismiss(animated:true) }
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
    private func changeIcon(_ id: String?) {
        self.stack.isUserInteractionEnabled = false
        self.context.sharedContext.applicationBindings.requestSetAlternateIconName(id, { [weak self] ok in
            guard let self else { return }
            self.stack.isUserInteractionEnabled = true
            guard ok else { return }
            self.stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            self.icons()
        })
    }
    private func icons() {
        let current = UIApplication.shared.alternateIconName
        // Always offer a repair even if the OS reports the primary icon after an update.
        button(t("Вернуть основную иконку", "Restore primary icon"), "arrow.counterclockwise") { c in
            c.changeIcon(UIApplication.shared.alternateIconName == nil ? "VGQuartz" : nil)
        }
        button(t("Экспорт иконки в PNG", "Export icon as PNG"), "square.and.arrow.up") { c in
            guard let image = UIImage(named: current ?? "VGQuartz"), let png = image.pngData() else { return }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appendingPathComponent("VGRAM.png")
                try png.write(to: file, options: .atomic)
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
        let names = [t("Осн.", "Primary"),"Pearl","Dash","Wink","Shadow","Wave","Joy","Silk"]
        let all = [0,4,1,2,3,5,6,7]
        let active = all.first { index in
            if index == 0 { return current == nil || current == "VGQuartz" }
            return current == "VGShade\(index)"
        }
        let order = active.map { index in [index]+all.filter { $0 != index } } ?? all
        let palette = context.sharedContext.currentPresentationData.with { $0.theme.list }
        var row = UIStackView()
        for (position,i) in order.enumerated() {
            let hero = position == 0 && active != nil
            let key = i == 0 ? "VGQuartz" : "VGShade\(i)"
            let id:String? = i == 0 ? nil : key
            if hero || (position-(active == nil ? 0 : 1)) % 3 == 0 {
                if position == 1 && active != nil { caption(t("Кристальная коллекция","Crystal collection")) }
                row = UIStackView()
                row.axis = .horizontal
                row.distribution = .fillEqually
                row.spacing = 10
                stack.addArrangedSubview(row)
            }
            let b = VGStoneButton(frame:.zero)
            b.accessibilityLabel = names[i]
            b.layer.cornerRadius = hero ? 30 : 21
            b.layer.cornerCurve = .continuous
            b.backgroundColor = hero ? UIColor(white:0.045,alpha:1) : palette.itemBlocksBackgroundColor
            b.layer.borderWidth = hero ? 1.5 : 0.5
            b.layer.borderColor = (hero ? palette.itemAccentColor : palette.itemPrimaryTextColor.withAlphaComponent(0.08)).cgColor
            b.heightAnchor.constraint(equalToConstant:hero ? 194 : 124).isActive = true
            row.addArrangedSubview(b)
            allowFavorite(b, key, names[i])
            let image = UIImageView(image:UIImage(named:key))
            image.clipsToBounds = true
            image.layer.cornerCurve = .continuous
            image.layer.cornerRadius = hero ? 30 : 17
            image.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(image)
            let label = UILabel()
            label.text = hero ? names[i] + t("  ·  Выбрано","  ·  Selected") : names[i]
            label.textColor = hero ? .white : palette.itemPrimaryTextColor
            label.font = .systemFont(ofSize:hero ? 17 : 14,weight:.semibold)
            label.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(label)
            NSLayoutConstraint.activate([
                image.centerXAnchor.constraint(equalTo:b.centerXAnchor), image.topAnchor.constraint(equalTo:b.topAnchor,constant:hero ? 16 : 13),
                image.heightAnchor.constraint(equalToConstant:hero ? 128 : 72),image.widthAnchor.constraint(equalTo:image.heightAnchor),
                label.centerXAnchor.constraint(equalTo:b.centerXAnchor),label.bottomAnchor.constraint(equalTo:b.bottomAnchor,constant:hero ? -19 : -13)
            ])
            if hero { b.accessibilityTraits.insert(.selected) }
            b.addAction(UIAction { [weak self] _ in
                guard let self, !hero else { return }
                self.changeIcon(id)
            },for:.touchUpInside)
        }
        while row.arrangedSubviews.count < 3 { row.addArrangedSubview(UIView()) }
    }
    private func choose(_ label:String, _ key:String, _ names:[String], _ values:[String]) {
        caption(label)
        let control = UISegmentedControl(items:names)
        control.selectedSegmentIndex = values.firstIndex(of:vgPrefs.string(forKey:key) ?? "") ?? 0
        if key == "vg.tabs" && vgPrefs.string(forKey:key) == nil && VGQuartz.enabled { control.selectedSegmentIndex = 1 }
        control.addAction(UIAction { [weak control] _ in
            guard let i = control?.selectedSegmentIndex, values.indices.contains(i) else { return }
            vgCheckpoint()
            vgPrefs.set(values[i],forKey:key)
            if key == "vg.schedule" {
                vgPrefs.removeObject(forKey:"vg.pauseUntil")
                SGSimpleSettings.shared.synchronizeShared()
            }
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
        choose(t("Невидимка каждый день · местное время","Daily ghost mode · local time"),"vg.schedule",ru ? ["Выкл","Вкл"] : ["Off","On"],["off","on"])
        for (key,name,base) in [("vg.start",t("Начало","Start"),1320),("vg.end",t("Конец","End"),480)] {
            let picker = UIDatePicker()
            picker.datePickerMode = .time
            picker.preferredDatePickerStyle = .compact
            let minute = vgPrefs.object(forKey:key) as? Int ?? base
            picker.date = Calendar.current.date(bySettingHour:minute/60,minute:minute%60,second:0,of:Date()) ?? Date()
            picker.addAction(UIAction { [weak picker] _ in
                guard let d = picker?.date else { return }
                vgCheckpoint()
                vgPrefs.set(Calendar.current.component(.hour,from:d)*60 + Calendar.current.component(.minute,from:d),forKey:key)
                vgPrefs.removeObject(forKey:"vg.pauseUntil")
                SGSimpleSettings.shared.synchronizeShared()
            },for:.valueChanged)
            let l = UILabel()
            l.text = name
            let row = UIStackView(arrangedSubviews:[l,picker])
            row.distribution = .equalSpacing
            allowFavorite(row, key, name)
            stack.addArrangedSubview(row)
        }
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
                let keys = vgStyleKeys.filter { String(describing:entry[$0]) != String(describing:newer[$0]) }
                let titles = c.ru ? ["Грани","Интенсивность","Цвет граней","Тема","Стекло","Размытие","Вкладки","Обводка","Свайпы","Сообщения","Отправка","Режим темы","Расписание","Начало","Конец","Плеер","Спектр","Переход","Избранное"] : vgStyleKeys
                let label = keys.compactMap { vgStyleKeys.firstIndex(of:$0) }.map { titles[$0] }.joined(separator:", ")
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
        preview.heightAnchor.constraint(equalToConstant:204).isActive = true
        preview.layer.cornerRadius = 26
        preview.clipsToBounds = true
        preview.layer.addSublayer(mesh)
        preview.addSubview(materialPreview)
        mesh.startPoint = CGPoint(x:0,y:0)
        mesh.endPoint = CGPoint(x:1,y:1)
        preview.addSubview(glass)
        glass.contentView.addSubview(glassTitle)
        glassTitle.font = .systemFont(ofSize:16,weight:.semibold)
        glassTitle.textAlignment = .center
        for l in [incoming,outgoing] {
            l.font = .systemFont(ofSize:15,weight:.medium)
            l.layer.cornerRadius = 17
            l.clipsToBounds = false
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
        caption(t("Потяни сообщение, чтобы посмотреть, как меняется блик.", "Drag a message to see how its highlight moves."))
        materialControls()
        let modePicker = UISegmentedControl(items:ru ? ["Система","Светлая","Тёмная"] : ["System","Light","Dark"])
        modePicker.selectedSegmentIndex = appearance
        modePicker.addAction(UIAction { [weak self, weak modePicker] _ in
            self?.appearance = modePicker?.selectedSegmentIndex ?? 0
            self?.refresh()
        }, for:.valueChanged)
        stack.addArrangedSubview(modePicker)
        allowFavorite(modePicker, "vg.appearance", t("Светлая и тёмная тема", "Light and dark mode"))
        let control = VGPaletteGrid(night:self.overrideUserInterfaceStyle == .dark, ru:ru)
        self.paletteGrid = control
        allowFavorite(control, "palette", t("Цвет темы", "Theme color"))
        control.selectedSegmentIndex = vgPalette.firstIndex { $0.1 == self.color } ?? UISegmentedControl.noSegment
        control.addAction(UIAction { [weak self,weak control,weak modePicker] _ in
            guard let i = control?.selectedSegmentIndex, vgPalette.indices.contains(i) else { return }
            self?.color = vgPalette[i].1
            if VGMaterial(rawValue: vgPalette[i].1) != nil {
                self?.appearance = 2
                if let self, self.quartzPower.value < 0.15 { self.quartzPower.value = 0.96 }
                modePicker?.selectedSegmentIndex = 2
                self?.quartzSwitch.isOn = true
                self?.updatePower()
            }
            self?.refresh()
        },for:.valueChanged)
        stack.addArrangedSubview(control)
        button(t("Свой цвет","Custom color"),"eyedropper") { [weak control] c in
            VGColorPickerHelper.present(initialHex:String(format:"%06x",c.color & 0xffffff)) { [weak c,weak control] hex in
                guard let rgb = UInt32(hex,radix:16) else { return }
                control?.selectedSegmentIndex = UISegmentedControl.noSegment
                c?.color = 0xff000000 | rgb
                c?.refresh()
            }
        }
        for (slider,key,label) in [(alphaSlider,"vg.glass",t("Прозрачность панели","Bar transparency")),(blurSlider,"vg.blur",t("Размытие","Blur"))] {
            caption(label)
            slider.value = (vgPrefs.object(forKey:key) as? NSNumber)?.floatValue ?? 0.55
            slider.addAction(UIAction { [weak self] _ in self?.refresh() },for:.valueChanged)
            stack.addArrangedSubview(slider)
            allowFavorite(slider, key, label)
        }
        if let (rgb,alpha,blur) = incomingLink {
            self.color = rgb
            control.selectedSegmentIndex = vgPalette.firstIndex { $0.1 == rgb } ?? -1
            self.alphaSlider.value = alpha
            self.blurSlider.value = blur
        }
        button(t("Применить тему","Apply theme"),"checkmark.circle.fill") { c in
            vgCheckpoint()
            vgPrefs.set(c.alphaSlider.value,forKey:"vg.glass")
            vgPrefs.set(c.blurSlider.value,forKey:"vg.blur")
            vgPrefs.set(c.quartzSwitch.isOn, forKey: "vg.quartz")
            if VGMaterial(rawValue: c.color) != nil && c.quartzSwitch.isOn {
                c.appearance = 2
                vgPrefs.set(max(0.15, c.quartzPower.value), forKey: "vg.quartz.power")
            }
            c.apply(c.color)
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
        button(t("Открыть ссылку из буфера","Import link from clipboard"),"doc.on.clipboard") { [weak control] c in
            let p = (UIPasteboard.general.string ?? "").trimmingCharacters(in:.whitespacesAndNewlines).components(separatedBy:"/")
            guard p.count == 6, p[0] == "vadogram:", p[1].isEmpty, p[2] == "theme", p[3].count == 8, let rgb = UInt32(p[3],radix:16), let a = Int(p[4]), let b = Int(p[5]), (0...100).contains(a), (0...100).contains(b) else { c.message(c.t("Скопируй ссылку на тему VGRAM","Copy a VGRAM theme link")); return }
            c.color = rgb | 0xff000000
            control?.selectedSegmentIndex = vgPalette.firstIndex { $0.1 == c.color } ?? -1
            c.alphaSlider.value = Float(a)/100
            c.blurSlider.value = Float(b)/100
            c.refresh()
        }
        button(t("Вернуть стандартную тему","Restore default theme"),"arrow.counterclockwise") { c in
            vgCheckpoint()
            for key in ["vg.glass","vg.blur","vg.tabs","vg.ring","vg.quartz","vg.quartz.power"] { vgPrefs.removeObject(forKey:key) }
            c.apply(0xff808080)
        }
    }
    private func apply(_ value:UInt32?) {
        self.stack.isUserInteractionEnabled = false
        vgPrefs.set(value == nil ? 0 : appearance, forKey:"vg.appearance")
        vgPrefs.set(value != nil && value != 0xff808080,forKey:"vg.quartz.custom")
        vgPrefs.set(value.map { String(format:"%08x",$0) } ?? "",forKey:vgThemeKey)
        VGQuartz.refresh()
        let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, { $0.withVGramGradientTheme(color:value) }).start(completed:{ [weak self] in
            DispatchQueue.main.async {
                vadoGramNotifySettingsChanged()
                self?.done()
            }
        })
    }
    private func refresh() {
        let dark = appearance == 2 || (appearance == 0 && (view.window?.windowScene?.traitCollection.userInterfaceStyle ?? self.traitCollection.userInterfaceStyle) == .dark)
        self.overrideUserInterfaceStyle = dark ? .dark : .light
        materialPreview.material = dark && quartzSwitch.isOn ? VGMaterial(rawValue: color) : nil
        mesh.colors = PresentationThemeSettings.vgThemePreviewColors(color,dark:dark).map { vgColor($0).cgColor }
        glass.effect = UIBlurEffect(style:blurSlider.value > 0.66 ? .systemThickMaterial : (blurSlider.value > 0.33 ? .systemMaterial : .systemUltraThinMaterial))
        glass.contentView.backgroundColor = (dark ? UIColor.black : UIColor.white).withAlphaComponent(0.8*(1-CGFloat(alphaSlider.value)))
        glassTitle.text = vgPalette.first { $0.1 == color }?.0 ?? "VGRAM"
        if ru, let material = VGMaterial(rawValue: color) {
            glassTitle.text = material == .crystal ? "Кристалл" : "Северное сияние"
        }
        let p = PresentationThemeSettings.vgSurfaceColors(color,dark:dark)
        let accent = vgColor(p.accent)
        quartzSwitch.onTintColor = dark ? UIColor(white:0.72,alpha:1) : .black
        glowSwitch.onTintColor = quartzSwitch.onTintColor
        quartzPower.minimumTrackTintColor = accent
        backdrop?.dark = dark
        for material in [previewBar, previewIncoming, previewOutgoing] { material.previewColor = color }
        view.setNeedsLayout()
        mesh.zPosition = -1
        view.backgroundColor = vgColor(p.canvas)
        view.tintColor = accent
        glassTitle.textColor = vgColor(p.ink)
        incoming.backgroundColor = vgColor(p.panel)
        incoming.textColor = vgColor(p.ink)
        outgoing.backgroundColor = vgColor(PresentationThemeSettings.vgMessageColors(color,dark:dark)[0])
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
        previewBar.attach(glass.contentView.layer,size:CGSize(width:w-20,height:42),radius:21,dark:dark)
        mesh.frame = preview.bounds
        materialPreview.frame = preview.bounds
        glass.frame = CGRect(x:10,y:9,width:w-20,height:42)
        glass.layer.cornerRadius = 21
        glass.clipsToBounds = true
        glassTitle.frame = glass.bounds
        incoming.frame = CGRect(x:14,y:74,width:min(178,w-28),height:40)
        outgoing.frame = CGRect(x:max(14,w-174),y:135,width:min(160,w-28),height:40)
        previewIncoming.attach(incoming.layer, size: incoming.bounds.size, radius: 17, dark: dark, surface: .incoming)
        previewOutgoing.attach(outgoing.layer, size: outgoing.bounds.size, radius: 17, dark: dark, surface: .outgoing)
        if mesh.colors == nil { refresh() }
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

    private init(completion: @escaping (String) -> Void) {
        self.completion = completion
        super.init()
    }

    static func present(initialHex: String?, completion: @escaping (String) -> Void) {
        let helper = VGColorPickerHelper(completion: completion)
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

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        var red: CGFloat = 0.0
        var green: CGFloat = 0.0
        var blue: CGFloat = 0.0
        var alpha: CGFloat = 0.0
        if viewController.selectedColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            self.completion(String(format: "%02x%02x%02x", Int(max(0.0, min(1.0, red)) * 255.0), Int(max(0.0, min(1.0, green)) * 255.0), Int(max(0.0, min(1.0, blue)) * 255.0)))
        }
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
