import Foundation
import UIKit
import Display
import AccountContext
import PresentationDataUtils
import SGStrings
import TelegramPresentationData
import SGSimpleSettings

// MARK: VGRAM — "What's new": after VGRAM is updated, the first launch of the new build shows what changed in it, once.
// A fresh install shows nothing; opening the same build again shows nothing.
private let vgWhatsNewBuildKey = "vadogram.whatsNew.lastBuild"

func vgShowWhatsNewIfNeeded(context: AccountContext) {
    // MARK: VGRAM — the "like VK" switch was removed at the user's word; its tab bar change is undone once
    // MARK: VGRAM — the send animation was removed at the user's word (it did not work for him)
    UserDefaults.standard.removeObject(forKey: "vadogram.sendAnimation")
    if VadoGramSettings.vkStyle {
        VadoGramSettings.vkStyle = false
        SGSimpleSettings.shared.showTabNames = true
    }
    let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
    if build.isEmpty {
        return
    }
    let defaults = UserDefaults.standard
    let previous = defaults.string(forKey: vgWhatsNewBuildKey)
    // Saved before anything is shown, so a crash or a quick close can't bring the window back next time.
    defaults.set(build, forKey: vgWhatsNewBuildKey)
    guard let previous, previous != build else {
        return
    }
    vgPresentWhatsNew(context: context, delay: 1.5)
}

/// The "What's new in this version" card; also opened from the VGRAM menu (item 138).
func vgPresentWhatsNew(context: AccountContext, delay: Double = 0.0) {
    let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    let text = i18n("VGram.WhatsNew.Text", lang)
    if text == "VGram.WhatsNew.Text" || text.isEmpty {
        return
    }
    let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    let title = (lang == "ru" ? "Что нового в VGRAM " : "What's new in VGRAM ") + version + " (" + build + ")"
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        // A compact card that scrolls, with an OK button always in view (the old alert grew past the screen).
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
        let card = VGWhatsNewCardController(title: title, text: text, okTitle: presentationData.strings.Common_OK, theme: presentationData.theme)
        host.present(card, animated: true)
    }
}

private final class VGWhatsNewCardController: UIViewController {
    private let titleText: String
    private let bodyText: String
    private let okTitle: String
    private let theme: PresentationTheme

    init(title: String, text: String, okTitle: String, theme: PresentationTheme) {
        self.titleText = title
        self.bodyText = text
        self.okTitle = okTitle
        self.theme = theme
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .overFullScreen
        self.modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = UIColor.black.withAlphaComponent(0.4)

        let card = UIView()
        card.backgroundColor = self.theme.actionSheet.opaqueItemBackgroundColor
        card.layer.cornerRadius = 22.0
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(card)

        let titleLabel = UILabel()
        titleLabel.text = self.titleText
        titleLabel.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        titleLabel.textColor = self.theme.actionSheet.primaryTextColor
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(titleLabel)

        let textView = UITextView()
        textView.text = self.bodyText
        textView.font = UIFont.systemFont(ofSize: 15.0)
        textView.textColor = self.theme.actionSheet.primaryTextColor
        textView.backgroundColor = .clear
        textView.isEditable = false
        textView.showsVerticalScrollIndicator = true
        textView.textContainerInset = UIEdgeInsets(top: 4.0, left: 12.0, bottom: 8.0, right: 12.0)
        textView.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(textView)

        let separator = UIView()
        separator.backgroundColor = self.theme.actionSheet.opaqueItemSeparatorColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(separator)

        let button = UIButton(type: .system)
        button.setTitle(self.okTitle, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        button.setTitleColor(self.theme.actionSheet.controlAccentColor, for: .normal)
        button.addTarget(self, action: #selector(self.okPressed), for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(button)

        let height = textView.heightAnchor.constraint(equalToConstant: 2000.0)
        height.priority = .defaultLow
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: self.view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: self.view.centerYAnchor),
            card.widthAnchor.constraint(equalTo: self.view.widthAnchor, multiplier: 0.84),
            card.heightAnchor.constraint(lessThanOrEqualTo: self.view.heightAnchor, multiplier: 0.55),
            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 18.0),
            titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16.0),
            titleLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16.0),
            textView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8.0),
            textView.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            height,
            separator.topAnchor.constraint(equalTo: textView.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),
            button.topAnchor.constraint(equalTo: separator.bottomAnchor),
            button.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            button.heightAnchor.constraint(equalToConstant: 50.0),
            button.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
    }

    @objc private func okPressed() {
        self.dismiss(animated: true)
    }
}
