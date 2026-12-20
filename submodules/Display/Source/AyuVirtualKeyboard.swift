import Foundation
import UIKit
import SGSimpleSettings

private final class AyuVirtualKeyboardResponderProbe {
    static weak var current: UIResponder?
}

extension UIResponder {
    @objc fileprivate func ayuVirtualKeyboardCaptureFirstResponder(_ sender: Any?) {
        AyuVirtualKeyboardResponderProbe.current = self
    }
}

public final class AyuVirtualKeyboard: UIInputView, UIInputViewAudioFeedback {
    public static var isEnabled: Bool {
        return AyuGramSettings.shared.extra.virtualKeyboard
    }

    public static var isSuspended = false

    public static let shared = AyuVirtualKeyboard()

    public var onSystemKeyboardRequest: (() -> Void)?

    public var enableInputClicksWhenVisible: Bool {
        return true
    }

    private enum Page {
        case letters
        case numbers
        case symbols
    }

    private enum Action: Equatable {
        case character(String)
        case shift
        case backspace
        case page(Page)
        case globe
        case space
        case newline
    }

    private struct Palette {
        var normal: UIColor
        var function: UIColor
        var pressed: UIColor
        var text: UIColor
        var secondaryText: UIColor
    }

    private final class KeyView: UIView {
        let action: Action
        let label = UILabel()
        let iconView = UIImageView()
        var alternates: [String] = []
        var palette = Palette(normal: .white, function: .lightGray, pressed: .lightGray, text: .black, secondaryText: .darkGray)
        var isLatched = false {
            didSet {
                self.updateColors()
            }
        }
        var isPressed = false {
            didSet {
                self.updateColors()
            }
        }

        var isFunction: Bool {
            switch self.action {
            case .character, .space:
                return false
            default:
                return true
            }
        }

        init(action: Action) {
            self.action = action
            super.init(frame: CGRect())
            self.isUserInteractionEnabled = false
            self.layer.cornerRadius = 5.0
            self.layer.shadowColor = UIColor.black.cgColor
            self.layer.shadowOpacity = 0.3
            self.layer.shadowRadius = 0.0
            self.layer.shadowOffset = CGSize(width: 0.0, height: 1.0)
            self.label.textAlignment = .center
            self.label.adjustsFontSizeToFitWidth = true
            self.label.minimumScaleFactor = 0.5
            self.label.baselineAdjustment = .alignCenters
            self.addSubview(self.label)
            self.iconView.contentMode = .center
            self.addSubview(self.iconView)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func updateColors() {
            let background: UIColor
            if self.isFunction {
                background = (self.isPressed || self.isLatched) ? self.palette.normal : self.palette.function
            } else {
                background = self.isPressed ? self.palette.pressed : self.palette.normal
            }
            self.backgroundColor = background
            if case .space = self.action {
                self.label.textColor = self.palette.secondaryText
            } else {
                self.label.textColor = self.palette.text
            }
            self.iconView.tintColor = self.palette.text
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            self.label.frame = self.bounds.insetBy(dx: 2.0, dy: 0.0)
            self.iconView.frame = self.bounds
        }
    }

    private static let supportedLanguages: [String] = ["en", "ru", "uk", "be", "ar", "de", "fr", "es", "pl", "tr"]
    private static let languageDefaultsKey = "ayu.vkb.lang"

    private var languages: [String] = []
    private var languageIndex = 0
    private var page: Page = .letters
    private var shiftOn = false
    private var capsLock = false
    private var lastShiftTap: Double = 0.0
    private var lastSpaceTime: Double = 0.0
    private var palette = Palette(normal: .white, function: UIColor(white: 0.68, alpha: 1.0), pressed: UIColor(white: 0.85, alpha: 1.0), text: .black, secondaryText: UIColor(white: 0.45, alpha: 1.0))
    private var isDark = false
    private var accentColor: UIColor = .systemBlue
    private var isCompactLayout = false

    private var keys: [KeyView] = []
    private var rows: [[KeyView]] = []
    private var builtLayoutKey = ""

    private let suggestionBar = UIView()
    private var suggestionButtons: [UIButton] = []
    private var suggestions: [String] = []
    private var suggestionPrefix = ""

    private let previewView = UIView()
    private let previewLabel = UILabel()

    private let popupView = UIView()
    private var popupLabels: [UILabel] = []
    private var popupItems: [String] = []
    private var popupSelected = 0
    private var popupKey: KeyView?
    private var popupTouch: UITouch?

    private var activeTouches: [UITouch: KeyView] = [:]
    private var longPressTimer: Timer?
    private var repeatTimer: Timer?
    private let checker = UITextChecker()

    private init() {
        super.init(frame: CGRect(x: 0.0, y: 0.0, width: 320.0, height: 260.0), inputViewStyle: .keyboard)
        self.allowsSelfSizing = true
        self.isMultipleTouchEnabled = true
        self.clipsToBounds = false

        self.addSubview(self.suggestionBar)
        for _ in 0 ..< 3 {
            let button = UIButton(type: .system)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 16.0)
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.addTarget(self, action: #selector(self.suggestionPressed(_:)), for: .touchUpInside)
            self.suggestionBar.addSubview(button)
            self.suggestionButtons.append(button)
        }

        self.previewView.isHidden = true
        self.previewView.isUserInteractionEnabled = false
        self.previewView.layer.cornerRadius = 8.0
        self.previewView.layer.shadowColor = UIColor.black.cgColor
        self.previewView.layer.shadowOpacity = 0.3
        self.previewView.layer.shadowRadius = 2.0
        self.previewView.layer.shadowOffset = CGSize(width: 0.0, height: 1.0)
        self.previewLabel.textAlignment = .center
        self.previewLabel.font = UIFont.systemFont(ofSize: 34.0)
        self.previewView.addSubview(self.previewLabel)
        self.addSubview(self.previewView)

        self.popupView.isHidden = true
        self.popupView.isUserInteractionEnabled = false
        self.popupView.layer.cornerRadius = 8.0
        self.popupView.layer.shadowColor = UIColor.black.cgColor
        self.popupView.layer.shadowOpacity = 0.3
        self.popupView.layer.shadowRadius = 3.0
        self.popupView.layer.shadowOffset = CGSize(width: 0.0, height: 1.0)
        self.addSubview(self.popupView)

        self.reloadLanguages()
        self.applyPalette()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func configure(dark: Bool, accent: UIColor) {
        if self.isDark == dark && self.accentColor.isEqual(accent) {
            return
        }
        self.isDark = dark
        self.accentColor = accent
        if dark {
            self.palette = Palette(normal: UIColor(white: 0.42, alpha: 1.0), function: UIColor(white: 0.27, alpha: 1.0), pressed: UIColor(white: 0.55, alpha: 1.0), text: .white, secondaryText: UIColor(white: 0.75, alpha: 1.0))
        } else {
            self.palette = Palette(normal: .white, function: UIColor(white: 0.68, alpha: 1.0), pressed: UIColor(white: 0.85, alpha: 1.0), text: .black, secondaryText: UIColor(white: 0.45, alpha: 1.0))
        }
        self.applyPalette()
    }

    public func reloadLanguages() {
        var result: [String] = []
        for mode in UITextInputMode.activeInputModes {
            guard let primary = mode.primaryLanguage else {
                continue
            }
            let code = String(primary.split(separator: "-").first ?? Substring(primary)).lowercased()
            if AyuVirtualKeyboard.supportedLanguages.contains(code) && !result.contains(code) {
                result.append(code)
            }
        }
        if result.isEmpty {
            result = ["en"]
        }
        self.languages = result
        if let saved = UserDefaults.standard.string(forKey: AyuVirtualKeyboard.languageDefaultsKey), let index = result.firstIndex(of: saved) {
            self.languageIndex = index
        } else {
            self.languageIndex = 0
        }
        self.builtLayoutKey = ""
        self.setNeedsLayout()
    }

    override public var intrinsicContentSize: CGSize {
        return CGSize(width: UIView.noIntrinsicMetric, height: self.barHeight + self.rowHeight * 4.0 + 4.0 + self.safeAreaInsets.bottom)
    }

    override public func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        self.invalidateIntrinsicContentSize()
        self.setNeedsLayout()
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        if self.window != nil {
            self.reloadLanguages()
            self.page = .letters
            self.capsLock = false
            self.updateAutoShift()
            self.updateSuggestions()
        } else {
            self.cancelAllTouches()
        }
    }

    private var rowHeight: CGFloat {
        return self.isCompactLayout ? 40.0 : 54.0
    }

    private var barHeight: CGFloat {
        return self.isCompactLayout ? 32.0 : 40.0
    }

    private var currentLanguage: String {
        if self.languages.isEmpty {
            return "en"
        }
        return self.languages[min(self.languageIndex, self.languages.count - 1)]
    }

    private func hasCase(_ language: String) -> Bool {
        return language != "ar"
    }

    private func letterRows(_ language: String) -> [String] {
        switch language {
        case "ru":
            return ["йцукенгшщзх", "фывапролджэ", "ячсмитьбю"]
        case "uk":
            return ["йцукенгшщзхї", "фівапролджє", "ячсмитьбю"]
        case "be":
            return ["йцукенгшўзх", "фывапролджэ", "ячсмітьбю"]
        case "ar":
            return ["ضصثقفغعهخحج", "شسيبلاتنمكط", "ذءؤرىةوزظد"]
        case "de":
            return ["qwertzuiopü", "asdfghjklöä", "yxcvbnm"]
        case "fr":
            return ["azertyuiop", "qsdfghjklm", "wxcvbn"]
        case "es":
            return ["qwertyuiop", "asdfghjklñ", "zxcvbnm"]
        case "tr":
            return ["qwertyuıopğü", "asdfghjklşi", "zxcvbnmöç"]
        default:
            return ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        }
    }

    private func alternates(for value: String, language: String) -> [String] {
        switch language {
        case "ru":
            switch value {
            case "е":
                return ["е", "ё"]
            case "ь":
                return ["ь", "ъ"]
            default:
                return []
            }
        case "uk":
            switch value {
            case "г":
                return ["г", "ґ"]
            case "ь":
                return ["ь", "'"]
            default:
                return []
            }
        case "be":
            switch value {
            case "ь":
                return ["ь", "'"]
            default:
                return []
            }
        case "ar":
            switch value {
            case "ا":
                return ["ا", "أ", "إ", "آ"]
            case "ي":
                return ["ي", "ئ"]
            case "و":
                return ["و", "ؤ"]
            default:
                return []
            }
        default:
            switch value {
            case "a":
                return ["a", "à", "á", "â", "ä", "æ", "ã", "å", "ą"]
            case "e":
                return ["e", "è", "é", "ê", "ë", "ę", "ė"]
            case "i":
                return ["i", "ì", "í", "î", "ï", "ı"]
            case "o":
                return ["o", "ò", "ó", "ô", "ö", "õ", "ø", "œ"]
            case "u":
                return ["u", "ù", "ú", "û", "ü"]
            case "c":
                return ["c", "ç", "ć", "č"]
            case "n":
                return ["n", "ñ", "ń"]
            case "s":
                return ["s", "ß", "ś", "š", "ş"]
            case "z":
                return ["z", "ź", "ż", "ž"]
            case "l":
                return ["l", "ł"]
            case "g":
                return ["g", "ğ"]
            case "y":
                return ["y", "ÿ"]
            default:
                return []
            }
        }
    }

    private func uppercased(_ value: String, language: String) -> String {
        if language == "tr" {
            return value.uppercased(with: Locale(identifier: "tr"))
        }
        return value.uppercased()
    }

    private func languageTitle(_ language: String) -> String {
        let name = Locale(identifier: language).localizedString(forLanguageCode: language) ?? language
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    private func lettersPageTitle(_ language: String) -> String {
        switch language {
        case "ru", "uk", "be":
            return "АБВ"
        case "ar":
            return "أبج"
        default:
            return "ABC"
        }
    }

    private func checkerLanguage(_ language: String) -> String? {
        let available = UITextChecker.availableLanguages
        if let exact = available.first(where: { $0.lowercased().hasPrefix(language + "_") || $0.lowercased() == language }) {
            return exact
        }
        return nil
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        var compact = false
        if let window = self.window {
            compact = window.bounds.width > window.bounds.height
        }
        if compact != self.isCompactLayout {
            self.isCompactLayout = compact
            self.invalidateIntrinsicContentSize()
        }
        self.rebuildIfNeeded()
        self.layoutKeys()
    }

    private func rebuildIfNeeded() {
        let language = self.currentLanguage
        let layoutKey = "\(language)|\(self.page)"
        if layoutKey == self.builtLayoutKey {
            return
        }
        self.builtLayoutKey = layoutKey
        for key in self.keys {
            key.removeFromSuperview()
        }
        self.keys = []

        var built: [[KeyView]] = []
        switch self.page {
        case .letters:
            let source = self.letterRows(language)
            for (index, row) in source.enumerated() {
                let isLast = index == source.count - 1
                var line: [KeyView] = []
                if isLast && self.hasCase(language) {
                    line.append(KeyView(action: .shift))
                }
                for character in row {
                    let value = String(character)
                    let key = KeyView(action: .character(value))
                    key.alternates = self.alternates(for: value, language: language)
                    line.append(key)
                }
                if isLast {
                    line.append(KeyView(action: .backspace))
                }
                built.append(line)
            }
        case .numbers, .symbols:
            let first: [String]
            let second: [String]
            if self.page == .numbers {
                first = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
                second = ["-", "/", ":", ";", "(", ")", "₴", "&", "@", "\""]
            } else {
                first = ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]
                second = ["_", "\\", "|", "~", "<", ">", "€", "$", "£", "•"]
            }
            let third = [".", ",", "?", "!", "'"]
            built.append(first.map { KeyView(action: .character($0)) })
            built.append(second.map { KeyView(action: .character($0)) })
            var line: [KeyView] = [KeyView(action: .page(self.page == .numbers ? .symbols : .numbers))]
            line.append(contentsOf: third.map { KeyView(action: .character($0)) })
            line.append(KeyView(action: .backspace))
            built.append(line)
        }
        built.append([
            KeyView(action: .page(self.page == .letters ? .numbers : .letters)),
            KeyView(action: .globe),
            KeyView(action: .space),
            KeyView(action: .newline)
        ])

        for line in built {
            for key in line {
                self.insertSubview(key, belowSubview: self.previewView)
                self.keys.append(key)
            }
        }
        self.rows = built
        self.applyPalette()
        self.updateKeyLabels()
    }

    private func layoutKeys() {
        let width = self.bounds.width
        let rowHeight = self.rowHeight
        let barHeight = self.barHeight
        let side: CGFloat = 3.0
        let gapX: CGFloat = 3.0
        let gapY: CGFloat = 5.0

        self.suggestionBar.frame = CGRect(x: 0.0, y: 0.0, width: width, height: barHeight)
        let buttonWidth = width / CGFloat(self.suggestionButtons.count)
        for (index, button) in self.suggestionButtons.enumerated() {
            button.frame = CGRect(x: CGFloat(index) * buttonWidth, y: 0.0, width: buttonWidth, height: barHeight)
        }

        guard self.rows.count == 4 else {
            return
        }
        let available = width - side * 2.0
        let maxColumns = CGFloat(max(self.rows[0].count, self.rows[1].count, 10))
        let unit = available / maxColumns

        for (rowIndex, row) in self.rows.enumerated() {
            let y = barHeight + CGFloat(rowIndex) * rowHeight
            var frames: [CGRect] = []
            if rowIndex == 3 {
                let modeWidth = floor(available * 0.125)
                let globeWidth = floor(available * 0.11)
                let returnWidth = floor(available * 0.21)
                let spaceWidth = available - modeWidth - globeWidth - returnWidth
                var x = side
                for itemWidth in [modeWidth, globeWidth, spaceWidth, returnWidth] {
                    frames.append(CGRect(x: x, y: y, width: itemWidth, height: rowHeight))
                    x += itemWidth
                }
            } else {
                let characterCount = row.filter { key in
                    if case .character = key.action {
                        return true
                    }
                    return false
                }.count
                let functionCount = row.count - characterCount
                var characterWidth = unit
                var functionWidth: CGFloat = 0.0
                if functionCount > 0 {
                    functionWidth = (available - CGFloat(characterCount) * characterWidth) / CGFloat(functionCount)
                    if functionWidth < unit * 1.25 {
                        characterWidth = available / (CGFloat(characterCount) + CGFloat(functionCount) * 1.25)
                        functionWidth = characterWidth * 1.25
                    }
                    if functionWidth > unit * 1.6 && rowIndex == 2 {
                        functionWidth = unit * 1.6
                    }
                }
                let totalWidth = CGFloat(characterCount) * characterWidth + CGFloat(functionCount) * functionWidth
                let characterStart: CGFloat
                if functionCount > 0 {
                    characterStart = side + functionWidth
                } else {
                    characterStart = side + floor((available - totalWidth) * 0.5)
                }
                var x = characterStart
                for key in row {
                    if case .character = key.action {
                        frames.append(CGRect(x: x, y: y, width: characterWidth, height: rowHeight))
                        x += characterWidth
                    } else {
                        frames.append(CGRect())
                    }
                }
                var functionIndex = 0
                for (index, key) in row.enumerated() {
                    if case .character = key.action {
                        continue
                    }
                    if functionIndex == 0 && index == 0 {
                        frames[index] = CGRect(x: side, y: y, width: functionWidth, height: rowHeight)
                    } else {
                        frames[index] = CGRect(x: side + available - functionWidth, y: y, width: functionWidth, height: rowHeight)
                    }
                    functionIndex += 1
                }
                if functionCount > 0 {
                    var hasLeadingFunction = true
                    var hasTrailingFunction = true
                    if let first = row.first, case .character = first.action {
                        hasLeadingFunction = false
                    }
                    if let last = row.last, case .character = last.action {
                        hasTrailingFunction = false
                    }
                    let charactersWidth = CGFloat(characterCount) * characterWidth
                    let leftLimit = hasLeadingFunction ? side + functionWidth + gapX : side
                    let rightLimit = hasTrailingFunction ? side + available - functionWidth - gapX : side + available
                    let start = max(leftLimit, floor(leftLimit + (rightLimit - leftLimit - charactersWidth) * 0.5))
                    var offsetX = start
                    for (index, key) in row.enumerated() {
                        if case .character = key.action {
                            frames[index] = CGRect(x: offsetX, y: y, width: characterWidth, height: rowHeight)
                            offsetX += characterWidth
                        }
                    }
                }
            }
            for (index, key) in row.enumerated() where index < frames.count {
                key.frame = frames[index].insetBy(dx: gapX, dy: gapY * 0.5).offsetBy(dx: 0.0, dy: gapY * 0.5 - 1.0)
            }
        }
    }

    private func applyPalette() {
        for key in self.keys {
            key.palette = self.palette
            key.updateColors()
        }
        self.previewView.backgroundColor = self.palette.normal
        self.previewLabel.textColor = self.palette.text
        self.popupView.backgroundColor = self.palette.normal
        for button in self.suggestionButtons {
            button.setTitleColor(self.palette.text, for: .normal)
        }
        for label in self.popupLabels {
            label.textColor = self.palette.text
        }
    }

    private func updateKeyLabels() {
        let language = self.currentLanguage
        let upper = self.page == .letters && (self.shiftOn || self.capsLock)
        let iconConfiguration = UIImage.SymbolConfiguration(pointSize: 19.0, weight: .regular)
        let characterFont = UIFont.systemFont(ofSize: self.page == .letters ? 23.0 : 22.0)
        for key in self.keys {
            key.label.text = nil
            key.iconView.image = nil
            key.isLatched = false
            switch key.action {
            case let .character(value):
                key.label.font = characterFont
                key.label.text = upper ? self.uppercased(value, language: language) : value
            case .shift:
                let name = self.capsLock ? "capslock.fill" : (self.shiftOn ? "shift.fill" : "shift")
                key.iconView.image = UIImage(systemName: name, withConfiguration: iconConfiguration)?.withRenderingMode(.alwaysTemplate)
                key.isLatched = self.shiftOn || self.capsLock
            case .backspace:
                key.iconView.image = UIImage(systemName: "delete.left", withConfiguration: iconConfiguration)?.withRenderingMode(.alwaysTemplate)
            case let .page(target):
                key.label.font = UIFont.systemFont(ofSize: 16.0)
                switch target {
                case .letters:
                    key.label.text = self.lettersPageTitle(language)
                case .numbers:
                    key.label.text = "123"
                case .symbols:
                    key.label.text = "#+="
                }
            case .globe:
                key.iconView.image = UIImage(systemName: "globe", withConfiguration: iconConfiguration)?.withRenderingMode(.alwaysTemplate)
            case .space:
                key.label.font = UIFont.systemFont(ofSize: 15.0)
                key.label.text = self.languages.count > 1 ? self.languageTitle(language) : nil
            case .newline:
                key.iconView.image = UIImage(systemName: "return", withConfiguration: iconConfiguration)?.withRenderingMode(.alwaysTemplate)
            }
        }
    }

    private func key(at point: CGPoint) -> KeyView? {
        guard point.y >= self.barHeight else {
            return nil
        }
        var best: KeyView?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for key in self.keys {
            let frame = key.frame.insetBy(dx: -3.0, dy: -5.0)
            if frame.contains(point) {
                return key
            }
            let dx = max(frame.minX - point.x, 0.0, point.x - frame.maxX)
            let dy = max(frame.minY - point.y, 0.0, point.y - frame.maxY)
            let distance = dx * dx + dy * dy
            if distance < bestDistance {
                bestDistance = distance
                best = key
            }
        }
        if bestDistance < 400.0 {
            return best
        }
        return nil
    }

    private var target: UIKeyInput? {
        AyuVirtualKeyboardResponderProbe.current = nil
        let _ = UIApplication.shared.sendAction(#selector(UIResponder.ayuVirtualKeyboardCaptureFirstResponder(_:)), to: nil, from: nil, for: nil)
        let responder = AyuVirtualKeyboardResponderProbe.current
        AyuVirtualKeyboardResponderProbe.current = nil
        return responder as? UIKeyInput
    }

    private func textBeforeCursor(_ target: UIKeyInput?, limit: Int = 64) -> String {
        guard let input = target as? UITextInput, let selected = input.selectedTextRange else {
            return ""
        }
        let start = input.position(from: selected.start, offset: -limit) ?? input.beginningOfDocument
        guard let range = input.textRange(from: start, to: selected.start) else {
            return ""
        }
        return input.text(in: range) ?? ""
    }

    override public func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if self.popupTouch != nil {
                continue
            }
            guard let key = self.key(at: touch.location(in: self)) else {
                continue
            }
            self.activeTouches[touch] = key
            key.isPressed = true
            UIDevice.current.playInputClick()
            switch key.action {
            case .character:
                self.showPreview(for: key)
                self.longPressTimer?.invalidate()
                if !key.alternates.isEmpty {
                    self.longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false, block: { [weak self, weak key, weak touch] _ in
                        guard let self, let key, let touch else {
                            return
                        }
                        self.showPopup(for: key, items: key.alternates.map { self.displayValue($0) }, values: key.alternates, selected: 0, touch: touch)
                    })
                }
            case .backspace:
                self.performBackspace()
                self.repeatTimer?.invalidate()
                self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false, block: { [weak self] _ in
                    guard let self else {
                        return
                    }
                    self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true, block: { [weak self] _ in
                        self?.performBackspace()
                    })
                })
            case .globe:
                self.longPressTimer?.invalidate()
                self.longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false, block: { [weak self, weak key, weak touch] _ in
                    guard let self, let key, let touch else {
                        return
                    }
                    var items = self.languages.map { $0.uppercased() }
                    var values = self.languages
                    items.append("iOS")
                    values.append("")
                    self.showPopup(for: key, items: items, values: values, selected: self.languageIndex, touch: touch)
                })
            default:
                break
            }
        }
    }

    override public func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if touch === self.popupTouch {
                self.updatePopupSelection(with: touch)
                continue
            }
            guard let current = self.activeTouches[touch] else {
                continue
            }
            if case .backspace = current.action {
                continue
            }
            if let key = self.key(at: touch.location(in: self)), key !== current {
                current.isPressed = false
                key.isPressed = true
                self.activeTouches[touch] = key
                self.longPressTimer?.invalidate()
                self.longPressTimer = nil
                if case .character = key.action {
                    self.showPreview(for: key)
                } else {
                    self.hidePreview()
                }
            }
        }
    }

    override public func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if touch === self.popupTouch {
                self.commitPopup()
                continue
            }
            guard let key = self.activeTouches.removeValue(forKey: touch) else {
                continue
            }
            key.isPressed = false
            self.longPressTimer?.invalidate()
            self.longPressTimer = nil
            if case .backspace = key.action {
                self.repeatTimer?.invalidate()
                self.repeatTimer = nil
                continue
            }
            self.hidePreview()
            self.performAction(key.action)
        }
    }

    override public func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if touch === self.popupTouch {
                self.hidePopup()
                continue
            }
            if let key = self.activeTouches.removeValue(forKey: touch) {
                key.isPressed = false
            }
        }
        if self.activeTouches.isEmpty {
            self.longPressTimer?.invalidate()
            self.longPressTimer = nil
            self.repeatTimer?.invalidate()
            self.repeatTimer = nil
            self.hidePreview()
        }
    }

    private func cancelAllTouches() {
        for key in self.activeTouches.values {
            key.isPressed = false
        }
        self.activeTouches.removeAll()
        self.longPressTimer?.invalidate()
        self.longPressTimer = nil
        self.repeatTimer?.invalidate()
        self.repeatTimer = nil
        self.hidePreview()
        self.hidePopup()
    }

    private func displayValue(_ value: String) -> String {
        if self.page == .letters && (self.shiftOn || self.capsLock) {
            return self.uppercased(value, language: self.currentLanguage)
        }
        return value
    }

    private func showPreview(for key: KeyView) {
        guard !self.isCompactLayout, case .character = key.action else {
            self.hidePreview()
            return
        }
        let width = key.frame.width + 16.0
        let height = key.frame.height + 46.0
        var x = key.frame.midX - width * 0.5
        x = max(2.0, min(self.bounds.width - width - 2.0, x))
        self.previewView.frame = CGRect(x: x, y: key.frame.maxY - height, width: width, height: height)
        self.previewLabel.frame = CGRect(x: 0.0, y: 0.0, width: width, height: height - key.frame.height)
        self.previewLabel.text = key.label.text
        self.previewView.isHidden = false
        self.bringSubviewToFront(self.previewView)
    }

    private func hidePreview() {
        self.previewView.isHidden = true
    }

    private func showPopup(for key: KeyView, items: [String], values: [String], selected: Int, touch: UITouch) {
        self.hidePreview()
        self.popupKey = key
        self.popupTouch = touch
        self.popupItems = values
        self.popupSelected = max(0, min(values.count - 1, selected))
        for label in self.popupLabels {
            label.removeFromSuperview()
        }
        self.popupLabels = []
        let cellWidth = max(key.frame.width, 34.0)
        let cellHeight: CGFloat = 46.0
        let width = cellWidth * CGFloat(items.count) + 8.0
        var x = key.frame.minX - 4.0
        if x + width > self.bounds.width - 2.0 {
            x = key.frame.maxX + 4.0 - width
        }
        x = max(2.0, min(self.bounds.width - width - 2.0, x))
        self.popupView.frame = CGRect(x: x, y: key.frame.minY - cellHeight - 6.0, width: width, height: cellHeight + 4.0)
        for (index, item) in items.enumerated() {
            let label = UILabel()
            label.text = item
            label.textAlignment = .center
            label.font = UIFont.systemFont(ofSize: item.count > 1 ? 16.0 : 24.0)
            label.textColor = self.palette.text
            label.layer.cornerRadius = 6.0
            label.clipsToBounds = true
            label.frame = CGRect(x: 4.0 + CGFloat(index) * cellWidth, y: 2.0, width: cellWidth, height: cellHeight)
            self.popupView.addSubview(label)
            self.popupLabels.append(label)
        }
        self.popupView.isHidden = false
        self.bringSubviewToFront(self.popupView)
        self.updatePopupHighlight()
        self.updatePopupSelection(with: touch)
    }

    private func updatePopupSelection(with touch: UITouch) {
        guard !self.popupLabels.isEmpty else {
            return
        }
        let point = touch.location(in: self.popupView)
        let cellWidth = self.popupLabels[0].frame.width
        let index = Int(floor((point.x - 4.0) / cellWidth))
        let clamped = max(0, min(self.popupLabels.count - 1, index))
        if clamped != self.popupSelected {
            self.popupSelected = clamped
            self.updatePopupHighlight()
        }
    }

    private func updatePopupHighlight() {
        for (index, label) in self.popupLabels.enumerated() {
            if index == self.popupSelected {
                label.backgroundColor = self.accentColor
                label.textColor = .white
            } else {
                label.backgroundColor = .clear
                label.textColor = self.palette.text
            }
        }
    }

    private func hidePopup() {
        self.popupView.isHidden = true
        self.popupTouch = nil
        if let key = self.popupKey {
            key.isPressed = false
        }
        self.popupKey = nil
        for label in self.popupLabels {
            label.removeFromSuperview()
        }
        self.popupLabels = []
    }

    private func commitPopup() {
        guard let key = self.popupKey, self.popupSelected < self.popupItems.count else {
            self.hidePopup()
            return
        }
        let value = self.popupItems[self.popupSelected]
        if let touch = self.popupTouch {
            self.activeTouches.removeValue(forKey: touch)
        }
        self.hidePopup()
        switch key.action {
        case .globe:
            if value.isEmpty {
                self.switchToSystemKeyboard()
            } else if let index = self.languages.firstIndex(of: value) {
                self.selectLanguage(index)
            }
        default:
            self.insertCharacter(value)
        }
    }

    private func performAction(_ action: Action) {
        switch action {
        case let .character(value):
            self.insertCharacter(value)
        case .shift:
            let now = CACurrentMediaTime()
            if self.capsLock {
                self.capsLock = false
                self.shiftOn = false
            } else if self.shiftOn && now - self.lastShiftTap < 0.35 {
                self.capsLock = true
            } else {
                self.shiftOn = !self.shiftOn
            }
            self.lastShiftTap = now
            self.updateKeyLabels()
        case .backspace:
            self.performBackspace()
        case let .page(target):
            self.page = target
            self.setNeedsLayout()
            self.layoutIfNeeded()
            self.updateAutoShift()
        case .globe:
            if self.languages.count > 1 {
                self.selectLanguage((self.languageIndex + 1) % self.languages.count)
            } else {
                self.switchToSystemKeyboard()
            }
        case .space:
            self.insertSpace()
        case .newline:
            self.target?.insertText("\n")
            self.afterInsert()
        }
    }

    private func selectLanguage(_ index: Int) {
        self.languageIndex = index
        UserDefaults.standard.set(self.currentLanguage, forKey: AyuVirtualKeyboard.languageDefaultsKey)
        self.page = .letters
        self.setNeedsLayout()
        self.layoutIfNeeded()
        self.updateAutoShift()
        self.updateSuggestions()
    }

    private func switchToSystemKeyboard() {
        AyuVirtualKeyboard.isSuspended = true
        self.cancelAllTouches()
        self.onSystemKeyboardRequest?()
    }

    private func insertCharacter(_ value: String) {
        guard let target = self.target else {
            return
        }
        let output = self.displayValue(value)
        target.insertText(output)
        if self.shiftOn && !self.capsLock {
            self.shiftOn = false
        }
        if self.page != .letters && value == "'" {
            self.page = .letters
            self.setNeedsLayout()
        }
        self.afterInsert()
    }

    private func insertSpace() {
        guard let target = self.target else {
            return
        }
        let now = CACurrentMediaTime()
        let before = self.textBeforeCursor(target, limit: 2)
        if now - self.lastSpaceTime < 0.6, before.count == 2, before.hasSuffix(" "), let first = before.first, first.isLetter || first.isNumber {
            target.deleteBackward()
            target.insertText(". ")
            self.lastSpaceTime = 0.0
        } else {
            target.insertText(" ")
            self.lastSpaceTime = now
        }
        if self.page != .letters {
            self.page = .letters
            self.setNeedsLayout()
        }
        self.afterInsert()
    }

    private func performBackspace() {
        guard let target = self.target else {
            return
        }
        if target.hasText {
            target.deleteBackward()
            UIDevice.current.playInputClick()
        }
        self.afterInsert()
    }

    private func afterInsert() {
        self.updateAutoShift()
        self.updateSuggestions()
    }

    private func updateAutoShift() {
        guard !self.capsLock else {
            self.updateKeyLabels()
            return
        }
        let language = self.currentLanguage
        guard self.page == .letters, self.hasCase(language) else {
            self.shiftOn = false
            self.updateKeyLabels()
            return
        }
        let before = self.textBeforeCursor(self.target, limit: 3)
        let trimmed = before.trimmingCharacters(in: .whitespaces)
        if before.isEmpty || before.hasSuffix("\n") {
            self.shiftOn = true
        } else if before.hasSuffix(" "), let last = trimmed.last, ".!?".contains(last) {
            self.shiftOn = true
        } else {
            self.shiftOn = false
        }
        self.updateKeyLabels()
    }

    private func updateSuggestions() {
        var words: [String] = []
        var prefix = ""
        if self.page == .letters, let language = self.checkerLanguage(self.currentLanguage) {
            let before = self.textBeforeCursor(self.target, limit: 40)
            var partial = ""
            for character in before.reversed() {
                if character.isLetter || character == "'" {
                    partial.insert(character, at: partial.startIndex)
                } else {
                    break
                }
            }
            if partial.count >= 2 {
                prefix = partial
                let range = NSRange(location: 0, length: (partial as NSString).length)
                let completions = self.checker.completions(forPartialWordRange: range, in: partial, language: language) ?? []
                for completion in completions where completion != partial && !words.contains(completion) {
                    words.append(completion)
                    if words.count == self.suggestionButtons.count {
                        break
                    }
                }
            }
        }
        self.suggestionPrefix = prefix
        self.suggestions = words
        for (index, button) in self.suggestionButtons.enumerated() {
            if index < words.count {
                button.setTitle(words[index], for: .normal)
                button.isHidden = false
            } else {
                button.setTitle(nil, for: .normal)
                button.isHidden = true
            }
        }
    }

    @objc private func suggestionPressed(_ sender: UIButton) {
        guard let index = self.suggestionButtons.firstIndex(of: sender), index < self.suggestions.count, let target = self.target else {
            return
        }
        let word = self.suggestions[index]
        UIDevice.current.playInputClick()
        for _ in 0 ..< self.suggestionPrefix.count {
            target.deleteBackward()
        }
        target.insertText(word + " ")
        self.lastSpaceTime = 0.0
        self.afterInsert()
    }
}
