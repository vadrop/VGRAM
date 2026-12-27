// MARK: VGram — item 247: the equalizer screen. Music: 5 bands that change the playing music at once.
// Voice: bass / middle / treble for recorded voice messages, with «Проверить голос» to hear the result right away.
import Foundation
import UIKit
import SGSimpleSettings

public enum VGEqualizerMode {
    case music
    case voice
}

/// Shows the equalizer as a sheet over whatever is on screen.
public func vgPresentEqualizer(mode: VGEqualizerMode, ru: Bool, dark: Bool) {
    let windows = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows })
    var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController {
        top = presented
    }
    let controller = VGEqualizerViewController(mode: mode, ru: ru)
    let navigation = UINavigationController(rootViewController: controller)
    navigation.overrideUserInterfaceStyle = dark ? .dark : .light
    navigation.modalPresentationStyle = .pageSheet
    if let sheet = navigation.sheetPresentationController {
        sheet.detents = [.medium(), .large()]
        sheet.prefersGrabberVisible = true
    }
    top?.present(navigation, animated: true)
}

private final class VGEqualizerViewController: UIViewController {
    private let mode: VGEqualizerMode
    private let ru: Bool
    private let enabledSwitch = UISwitch()
    private var sliders: [UISlider] = []
    private var valueLabels: [UILabel] = []
    private let presetsScroll = VGSettingsPressScrollView(frame: .zero)
    private let presetsStack = UIStackView()
    private let previewButton = VGSettingsPressButton(frame: .zero)
    private let statusLabel = UILabel()
    private let bandsStack = UIStackView()

    init(mode: VGEqualizerMode, ru: Bool) {
        self.mode = mode
        self.ru = ru
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var bandTitles: [String] {
        switch self.mode {
        case .music:
            return VGEqualizer.musicBandTitles
        case .voice:
            return VGEqualizer.voiceBandTitles.map { self.ru ? $0.ru : $0.en }
        }
    }

    private var presets: [VGEqualizer.Preset] {
        switch self.mode {
        case .music:
            return VGEqualizer.musicPresets
        case .voice:
            return VGEqualizer.voicePresets
        }
    }

    private var gains: [Float] {
        get {
            switch self.mode {
            case .music:
                return VGEqualizer.musicGains
            case .voice:
                return VGEqualizer.voiceGains
            }
        }
        set {
            switch self.mode {
            case .music:
                VGEqualizer.musicGains = newValue
            case .voice:
                VGEqualizer.voiceGains = newValue
            }
        }
    }

    private var isOn: Bool {
        get {
            switch self.mode {
            case .music:
                return VGEqualizer.musicEnabled
            case .voice:
                return VGEqualizer.voiceEnabled
            }
        }
        set {
            switch self.mode {
            case .music:
                VGEqualizer.musicEnabled = newValue
            case .voice:
                VGEqualizer.voiceEnabled = newValue
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemBackground
        switch self.mode {
        case .music:
            self.title = self.ru ? "Эквалайзер" : "Equalizer"
        case .voice:
            self.title = self.ru ? "Эквалайзер голоса" : "Voice equalizer"
        }
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.donePressed))

        self.enabledSwitch.isOn = self.isOn
        self.enabledSwitch.onTintColor = .systemGreen // MARK: VGRAM — item 262
        self.enabledSwitch.addTarget(self, action: #selector(self.switchChanged), for: .valueChanged)
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(customView: self.enabledSwitch)

        let hint = UILabel()
        hint.font = .systemFont(ofSize: 13.0)
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 0
        switch self.mode {
        case .music:
            hint.text = self.ru ? "Меняется сразу, пока играет музыка. Действует на музыку и звук видео, кроме голосовых и кружков." : "Changes right away while music plays. Applies to music and video sound, not to voice and round messages."
        case .voice:
            hint.text = self.ru ? "Действует на голосовые, которые ты записываешь. «Проверить голос» запишет 4 секунды и сразу даст послушать, как это прозвучит, вместе со сменой голоса." : "Applies to voice messages you record. «Check voice» records 4 seconds and plays how it will sound, with the voice changer."
        }

        self.presetsStack.axis = .horizontal
        self.presetsStack.spacing = 8.0
        for (index, preset) in self.presets.enumerated() {
            var configuration = UIButton.Configuration.plain()
            configuration.attributedTitle = AttributedString(self.ru ? preset.ru : preset.en, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 14.0, weight: .semibold)]))
            configuration.baseForegroundColor = .label
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 6.0, leading: 14.0, bottom: 6.0, trailing: 14.0)
            configuration.background.backgroundColor = UIColor.label.withAlphaComponent(0.08)
            configuration.background.cornerRadius = 15.0
            let button = UIButton(configuration: configuration)
            button.configurationUpdateHandler = { button in
                guard var updated = button.configuration else { return }
                // Keep content insets, title/font and original corner radius.
                updated.background.backgroundColor = UIColor.label.withAlphaComponent(button.isHighlighted ? 0.20 : 0.08)
                button.configuration = updated
            }
            button.tag = index
            button.addTarget(self, action: #selector(self.presetPressed(_:)), for: .touchUpInside)
            self.presetsStack.addArrangedSubview(button)
        }
        self.presetsScroll.showsHorizontalScrollIndicator = false
        self.presetsScroll.addSubview(self.presetsStack)

        self.bandsStack.axis = .horizontal
        self.bandsStack.distribution = .fillEqually
        self.bandsStack.spacing = 4.0
        let gains = self.gains
        for (index, title) in self.bandTitles.enumerated() {
            let column = UIView()
            let valueLabel = UILabel()
            valueLabel.font = .monospacedDigitSystemFont(ofSize: 12.0, weight: .medium)
            valueLabel.textAlignment = .center
            valueLabel.textColor = .secondaryLabel
            let slider = UISlider()
            slider.minimumValue = -12.0
            slider.maximumValue = 12.0
            slider.value = index < gains.count ? gains[index] : 0.0
            slider.minimumTrackTintColor = .label
            slider.maximumTrackTintColor = UIColor.label.withAlphaComponent(0.15)
            slider.tag = index
            slider.transform = CGAffineTransform(rotationAngle: -CGFloat.pi / 2.0)
            slider.addTarget(self, action: #selector(self.sliderChanged(_:)), for: .valueChanged)
            let titleLabel = UILabel()
            titleLabel.font = .systemFont(ofSize: 12.0, weight: .semibold)
            titleLabel.textAlignment = .center
            titleLabel.adjustsFontSizeToFitWidth = true
            titleLabel.text = title
            column.addSubview(valueLabel)
            column.addSubview(slider)
            column.addSubview(titleLabel)
            self.sliders.append(slider)
            self.valueLabels.append(valueLabel)
            self.bandsStack.addArrangedSubview(column)
        }

        self.previewButton.setTitle(self.ru ? "Проверить голос" : "Check voice", for: .normal)
        self.previewButton.titleLabel?.font = .systemFont(ofSize: 17.0, weight: .semibold)
        self.previewButton.setTitleColor(.systemBackground, for: .normal)
        self.previewButton.backgroundColor = .label
        self.previewButton.layer.cornerRadius = 12.0
        self.previewButton.addTarget(self, action: #selector(self.previewPressed), for: .touchUpInside)
        self.previewButton.isHidden = self.mode != .voice
        self.statusLabel.font = .systemFont(ofSize: 14.0)
        self.statusLabel.textColor = .secondaryLabel
        self.statusLabel.textAlignment = .center
        self.statusLabel.isHidden = self.mode != .voice

        for view in [hint, self.presetsScroll, self.bandsStack, self.previewButton, self.statusLabel] as [UIView] {
            self.view.addSubview(view)
        }
        hint.tag = 999
        self.updateValues()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds
        let safe = self.view.safeAreaInsets
        let side: CGFloat = 16.0
        let width = bounds.width - side * 2.0
        var y = safe.top + 8.0
        if let hint = self.view.viewWithTag(999) {
            let size = hint.sizeThatFits(CGSize(width: width, height: 200.0))
            hint.frame = CGRect(x: side, y: y, width: width, height: size.height)
            y += size.height + 12.0
        }
        let stackSize = self.presetsStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        self.presetsScroll.frame = CGRect(x: 0.0, y: y, width: bounds.width, height: 34.0)
        self.presetsStack.frame = CGRect(x: side, y: 2.0, width: stackSize.width, height: 30.0)
        self.presetsScroll.contentSize = CGSize(width: stackSize.width + side * 2.0, height: 34.0)
        y += 46.0
        let bottomReserve: CGFloat = self.mode == .voice ? 90.0 : 0.0
        let bandsHeight = max(160.0, min(260.0, bounds.height - y - safe.bottom - bottomReserve - 16.0))
        self.bandsStack.frame = CGRect(x: side, y: y, width: width, height: bandsHeight)
        self.bandsStack.layoutIfNeeded()
        for (index, column) in self.bandsStack.arrangedSubviews.enumerated() {
            let size = column.bounds.size
            self.valueLabels[index].frame = CGRect(x: 0.0, y: 0.0, width: size.width, height: 16.0)
            let sliderLength = size.height - 16.0 - 22.0 - 8.0
            let slider = self.sliders[index]
            slider.bounds = CGRect(x: 0.0, y: 0.0, width: sliderLength, height: 30.0)
            slider.center = CGPoint(x: size.width / 2.0, y: 20.0 + sliderLength / 2.0)
            if let titleLabel = column.subviews.last as? UILabel {
                titleLabel.frame = CGRect(x: 0.0, y: size.height - 20.0, width: size.width, height: 18.0)
            }
        }
        y += bandsHeight + 16.0
        self.previewButton.frame = CGRect(x: side, y: y, width: width, height: 48.0)
        self.statusLabel.frame = CGRect(x: side, y: y + 54.0, width: width, height: 20.0)
    }

    private func updateValues() {
        for (index, slider) in self.sliders.enumerated() {
            let value = Int(slider.value.rounded())
            self.valueLabels[index].text = value > 0 ? "+\(value)" : "\(value)"
            slider.alpha = self.enabledSwitch.isOn ? 1.0 : 0.45
        }
    }

    @objc private func switchChanged() {
        self.isOn = self.enabledSwitch.isOn
        self.updateValues()
    }

    @objc private func sliderChanged(_ slider: UISlider) {
        slider.value = slider.value.rounded()
        var gains = self.gains
        if slider.tag < gains.count {
            gains[slider.tag] = slider.value
        }
        self.gains = gains
        if !self.enabledSwitch.isOn {
            self.enabledSwitch.setOn(true, animated: true)
            self.isOn = true
        }
        self.updateValues()
    }

    @objc private func presetPressed(_ button: UIButton) {
        guard button.tag < self.presets.count else {
            return
        }
        let gains = self.presets[button.tag].gains
        self.gains = gains
        for (index, slider) in self.sliders.enumerated() where index < gains.count {
            slider.setValue(gains[index], animated: true)
        }
        if !self.enabledSwitch.isOn {
            self.enabledSwitch.setOn(true, animated: true)
            self.isOn = true
        }
        self.updateValues()
    }

    @objc private func previewPressed() {
        guard let preview = VGEqualizer.voicePreview else {
            self.statusLabel.text = self.ru ? "Проверка недоступна" : "Not available"
            return
        }
        self.previewButton.isEnabled = false
        self.previewButton.alpha = 0.5
        preview({ [weak self] text, finished in
            guard let self else {
                return
            }
            self.statusLabel.text = text
            if finished {
                self.previewButton.isEnabled = true
                self.previewButton.alpha = 1.0
            }
        })
    }

    @objc private func donePressed() {
        self.dismiss(animated: true)
    }
}
