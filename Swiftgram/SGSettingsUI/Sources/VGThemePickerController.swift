import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import TelegramUIPreferences

// MARK: VGRAM — VGRAM themes as big tappable cards: each shows its wallpaper gradient with two sample bubbles, a tap
// applies it at once (light by day, dark with the phone's dark mode). The first card is the black-and-white VGRAM look.
private let vgThemeKey = "vadogram.gradientTheme"

private let vgThemeNames: [UInt32: (String, String)] = [
    0xffff5a52: ("Красная", "Red"), 0xffff9500: ("Оранжевая", "Orange"), 0xffffcc00: ("Жёлтая", "Yellow"),
    0xff56c447: ("Зелёная", "Green"), 0xff30d5c8: ("Бирюзовая", "Turquoise"), 0xff2ebfd1: ("Морская", "Teal"),
    0xff4a9ff3: ("Голубая", "Light blue"), 0xff007aff: ("Синяя", "Blue"), 0xff5856d6: ("Индиго", "Indigo"),
    0xff9f6cf1: ("Лавандовая", "Lavender"), 0xffaf52de: ("Фиолетовая", "Purple"), 0xffff5294: ("Розовая", "Pink"),
    0xffff2d55: ("Малиновая", "Crimson"), 0xffa2845e: ("Кофейная", "Coffee"), 0xff8e8e93: ("Серая", "Grey")
]

private func vgColor(_ value: UInt32) -> UIColor {
    return UIColor(red: CGFloat((value >> 16) & 0xff) / 255.0, green: CGFloat((value >> 8) & 0xff) / 255.0, blue: CGFloat(value & 0xff) / 255.0, alpha: 1.0)
}

private final class VGThemeCardView: UIControl {
    private(set) var value: UInt32?
    private let dark: Bool
    private let gradient = CAGradientLayer()
    private let incoming = UIView()
    private let outgoing = UIView()
    private let nameLabel = UILabel()
    private let check = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))

    init(value: UInt32?, title: String, dark: Bool) {
        self.value = value
        self.dark = dark
        super.init(frame: .zero)
        self.layer.cornerRadius = 18.0
        self.layer.cornerCurve = .continuous
        self.clipsToBounds = true
        let colors = value.map { PresentationThemeSettings.vgThemePreviewColors($0, dark: dark) } ?? (dark ? [0xff1c1c1e, 0xff3a3a3c, 0xff000000] : [0xfff2f2f7, 0xffc7c7cc, 0xffe5e5ea])
        self.gradient.colors = colors.map { vgColor($0).cgColor }
        self.gradient.startPoint = CGPoint(x: 0.0, y: 0.0)
        self.gradient.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.layer.addSublayer(self.gradient)

        self.incoming.backgroundColor = dark ? UIColor(white: 0.18, alpha: 1.0) : .white
        self.outgoing.backgroundColor = value.map { vgColor(PresentationThemeSettings.vgMix($0, dark ? 0xff000000 : 0xffffffff, dark ? 0.35 : 0.25)) } ?? (dark ? UIColor(white: 0.3, alpha: 1.0) : UIColor(white: 0.25, alpha: 1.0))
        for bubble in [self.incoming, self.outgoing] {
            bubble.layer.cornerRadius = 8.0
            bubble.isUserInteractionEnabled = false
            self.addSubview(bubble)
        }
        self.nameLabel.text = title
        self.nameLabel.font = UIFont.systemFont(ofSize: 13.0, weight: .semibold)
        self.nameLabel.textAlignment = .center
        self.nameLabel.textColor = dark ? .white : .black
        self.addSubview(self.nameLabel)
        self.check.tintColor = dark ? .white : .black
        self.check.isHidden = true
        self.addSubview(self.check)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: VGRAM — the "Own colour" card shows the colour picked last (item 146)
    func setColor(_ value: UInt32) {
        self.value = value
        self.gradient.colors = PresentationThemeSettings.vgThemePreviewColors(value, dark: self.dark).map { vgColor($0).cgColor }
        self.outgoing.backgroundColor = vgColor(PresentationThemeSettings.vgMix(value, self.dark ? 0xff000000 : 0xffffffff, self.dark ? 0.35 : 0.25))
    }

    var isChosen: Bool = false {
        didSet {
            self.check.isHidden = !self.isChosen
            self.layer.borderWidth = self.isChosen ? 3.0 : 0.0
            self.layer.borderColor = self.nameLabel.textColor.cgColor
        }
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.15, animations: {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
            })
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = self.bounds.size
        self.gradient.frame = self.bounds
        self.incoming.frame = CGRect(x: 10.0, y: 14.0, width: size.width * 0.55, height: 18.0)
        self.outgoing.frame = CGRect(x: size.width - 10.0 - size.width * 0.5, y: 38.0, width: size.width * 0.5, height: 18.0)
        self.nameLabel.frame = CGRect(x: 4.0, y: size.height - 26.0, width: size.width - 8.0, height: 18.0)
        self.check.frame = CGRect(x: size.width - 26.0, y: size.height - 50.0, width: 20.0, height: 20.0)
    }
}

final class VGThemePickerController: UIViewController {
    private let context: AccountContext
    private let ru: Bool
    private let dark: Bool
    private let scrollView = UIScrollView()
    private var cards: [VGThemeCardView] = []
    private var customCard: VGThemeCardView?

    init(context: AccountContext) {
        self.context = context
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        self.dark = presentationData.theme.overallDarkAppearance
        super.init(nibName: nil, bundle: nil)
        self.title = self.ru ? "Темы VGRAM" : "VGRAM themes"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        self.view.backgroundColor = presentationData.theme.list.blocksBackgroundColor
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.donePressed))
        // MARK: VGRAM — any colour of your own, from the system colour picker
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: self.ru ? "Свой цвет" : "Own colour", style: .plain, target: self, action: #selector(self.customPressed))
        self.scrollView.frame = self.view.bounds
        self.scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.scrollView.alwaysBounceVertical = true
        self.view.addSubview(self.scrollView)

        var values: [UInt32?] = [nil]
        values.append(contentsOf: PresentationThemeSettings.vgGradientColors.map { Optional($0) })
        for value in values {
            let title: String
            if let value {
                title = vgThemeNames[value].map { self.ru ? $0.0 : $0.1 } ?? ""
            } else {
                title = self.ru ? "Чёрно-белая" : "Black & white"
            }
            let card = VGThemeCardView(value: value, title: title, dark: self.dark)
            card.addTarget(self, action: #selector(self.cardPressed(_:)), for: .touchUpInside)
            self.scrollView.addSubview(card)
            self.cards.append(card)
        }
        // MARK: VGRAM — "Own colour" is also a card at the end of the list, not only a button in the corner (item 146)
        let current = UserDefaults.standard.string(forKey: vgThemeKey).flatMap { UInt32($0, radix: 16) }
        let customValue = current.flatMap { vgThemeNames[$0] == nil ? $0 : nil } ?? 0xff6e5bd8
        let customCard = VGThemeCardView(value: customValue, title: self.ru ? "Свой цвет…" : "Own colour…", dark: self.dark)
        customCard.addTarget(self, action: #selector(self.customPressed), for: .touchUpInside)
        self.scrollView.addSubview(customCard)
        self.cards.append(customCard)
        self.customCard = customCard
        self.updateChosen()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let columns: CGFloat = 3.0
        let spacing: CGFloat = 12.0
        let inset: CGFloat = 16.0
        let width = floor((self.view.bounds.width - inset * 2.0 - spacing * (columns - 1.0)) / columns)
        let height = width * 1.3
        var maxY: CGFloat = 0.0
        for (index, card) in self.cards.enumerated() {
            let column = CGFloat(index % 3)
            let row = CGFloat(index / 3)
            card.frame = CGRect(x: inset + column * (width + spacing), y: inset + row * (height + spacing), width: width, height: height)
            maxY = card.frame.maxY
        }
        self.scrollView.contentSize = CGSize(width: self.view.bounds.width, height: maxY + inset + self.view.safeAreaInsets.bottom)
    }

    private func updateChosen() {
        let current = UserDefaults.standard.string(forKey: vgThemeKey).flatMap { UInt32($0, radix: 16) }
        let isCustom = current.map { vgThemeNames[$0] == nil } ?? false
        for card in self.cards {
            if card === self.customCard {
                card.isChosen = isCustom
            } else {
                card.isChosen = card.value == current
            }
        }
    }

    @objc private func cardPressed(_ card: VGThemeCardView) {
        let value = card.value
        UserDefaults.standard.set(value.map { String(format: "%08x", $0) } ?? "", forKey: vgThemeKey)
        let _ = updatePresentationThemeSettingsInteractively(accountManager: self.context.sharedContext.accountManager, { settings in
            return settings.withVGramGradientTheme(color: value)
        }).start()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        self.updateChosen()
    }

    @objc private func donePressed() {
        self.dismiss(animated: true)
    }

    @objc private func customPressed() {
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        if let current = UserDefaults.standard.string(forKey: vgThemeKey).flatMap({ UInt32($0, radix: 16) }) {
            picker.selectedColor = vgColor(current)
        }
        picker.delegate = self
        // Presented from the sheet's own navigation controller, so it always comes up on top.
        (self.navigationController ?? self).present(picker, animated: true)
    }

    fileprivate func applyCustom(_ color: UIColor) {
        var red: CGFloat = 0.0
        var green: CGFloat = 0.0
        var blue: CGFloat = 0.0
        var alpha: CGFloat = 0.0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return
        }
        let value: UInt32 = 0xff000000 | (UInt32(max(0.0, min(1.0, red)) * 255.0) << 16) | (UInt32(max(0.0, min(1.0, green)) * 255.0) << 8) | UInt32(max(0.0, min(1.0, blue)) * 255.0)
        if UserDefaults.standard.string(forKey: vgThemeKey) == String(format: "%08x", value) {
            return
        }
        UserDefaults.standard.set(String(format: "%08x", value), forKey: vgThemeKey)
        let _ = updatePresentationThemeSettingsInteractively(accountManager: self.context.sharedContext.accountManager, { settings in
            return settings.withVGramGradientTheme(color: value)
        }).start()
        self.customCard?.setColor(value)
        self.updateChosen()
    }
}

extension VGThemePickerController: UIColorPickerViewControllerDelegate {
    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        self.applyCustom(viewController.selectedColor)
    }

    // The colour applies as soon as it is picked, without having to close the picker.
    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        if !continuously {
            self.applyCustom(color)
        }
    }
}

func vgPresentThemePicker(context: AccountContext) {
    let keyWindow = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first(where: { $0.isKeyWindow })
    guard var host = keyWindow?.rootViewController else {
        return
    }
    while let presented = host.presentedViewController {
        host = presented
    }
    let navigation = UINavigationController(rootViewController: VGThemePickerController(context: context))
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
