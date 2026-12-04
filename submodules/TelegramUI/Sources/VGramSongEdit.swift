// MARK: VGRAM — item 265: a song's own name, performer and cover, set by the user. Kept on this phone by the song's
// file, shown in the player and the library instead of the file's tags, and used to look for its lyrics.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext

struct VGSongTag: Codable, Equatable {
    var title: String
    var artist: String
}

enum VGSongTags {
    private static let key = "vadogram.music.songTags"

    private static func all() -> [String: VGSongTag] {
        guard let data = UserDefaults.standard.data(forKey: key), let decoded = try? JSONDecoder().decode([String: VGSongTag].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func get(fileId: Int64) -> VGSongTag? {
        return all()["\(fileId)"]
    }

    static func set(_ tag: VGSongTag?, fileId: Int64) {
        var list = all()
        if let tag, !(tag.title.isEmpty && tag.artist.isEmpty) {
            list["\(fileId)"] = tag
        } else {
            list.removeValue(forKey: "\(fileId)")
        }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
        NotificationCenter.default.post(name: VGDownloads.changed, object: nil)
    }
}

/// The song's editor as a sheet: a big cover to tap, the name and the performer.
/// `title` and `artist` are the file's own tags; `shownTitle` and `shownArtist` fill the fields when nothing was set yet.
func vgPresentSongEditor(from host: UIViewController, fileId: Int64, accountId: Int64, title: String, artist: String, shownTitle: String, shownArtist: String, cover: UIImage?, ru: Bool, saved: @escaping () -> Void) {
    let controller = VGSongEditController(fileId: fileId, accountId: accountId, title: title, artist: artist, shownTitle: shownTitle, shownArtist: shownArtist, cover: cover, ru: ru, saved: saved)
    let navigation = UINavigationController(rootViewController: controller)
    navigation.overrideUserInterfaceStyle = .dark
    navigation.modalPresentationStyle = .pageSheet
    if let sheet = navigation.sheetPresentationController {
        sheet.detents = [.large()]
        sheet.prefersGrabberVisible = true
    }
    host.present(navigation, animated: true)
}

private final class VGSongEditController: UIViewController, UITextFieldDelegate {
    private let fileId: Int64
    private let accountId: Int64
    private let originalTitle: String
    private let originalArtist: String
    private let shownTitle: String
    private let shownArtist: String
    private let fallbackCover: UIImage?
    private let ru: Bool
    private let saved: () -> Void

    private let scroll = UIScrollView()
    private let coverShadow = UIView()
    private let coverView = UIImageView()
    private let coverHint = UILabel()
    private let resetCoverButton = UIButton(type: .system)
    private let titleCaption = UILabel()
    private let titleField = UITextField()
    private let artistCaption = UILabel()
    private let artistField = UITextField()
    private let saveButton = UIButton(type: .system)
    private let restoreButton = UIButton(type: .system)
    private var observer: NSObjectProtocol?

    init(fileId: Int64, accountId: Int64, title: String, artist: String, shownTitle: String, shownArtist: String, cover: UIImage?, ru: Bool, saved: @escaping () -> Void) {
        self.fileId = fileId
        self.accountId = accountId
        self.originalTitle = title
        self.originalArtist = artist
        self.shownTitle = shownTitle
        self.shownArtist = shownArtist
        self.fallbackCover = cover
        self.ru = ru
        self.saved = saved
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = UIColor(white: 0.07, alpha: 1.0)
        self.title = self.ru ? "Песня" : "Song"
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(self.cancelPressed))

        self.scroll.alwaysBounceVertical = true
        self.scroll.keyboardDismissMode = .interactive
        self.view.addSubview(self.scroll)

        self.coverShadow.layer.shadowColor = UIColor.black.cgColor
        self.coverShadow.layer.shadowOpacity = 0.55
        self.coverShadow.layer.shadowRadius = 24.0
        self.coverShadow.layer.shadowOffset = CGSize(width: 0.0, height: 12.0)
        self.coverView.contentMode = .scaleAspectFill
        self.coverView.clipsToBounds = true
        self.coverView.layer.cornerRadius = 22.0
        self.coverView.layer.cornerCurve = .continuous
        self.coverView.backgroundColor = UIColor(white: 0.18, alpha: 1.0)
        self.coverView.isUserInteractionEnabled = true
        self.coverView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.pickCover)))
        self.coverShadow.addSubview(self.coverView)
        self.scroll.addSubview(self.coverShadow)

        self.coverHint.text = self.ru ? "Нажми на обложку, чтобы выбрать свою" : "Tap the cover to pick your own"
        self.coverHint.font = .systemFont(ofSize: 13.0, weight: .medium)
        self.coverHint.textColor = UIColor(white: 1.0, alpha: 0.5)
        self.coverHint.textAlignment = .center
        self.scroll.addSubview(self.coverHint)

        self.resetCoverButton.setTitle(self.ru ? "Вернуть обложку песни" : "Restore the song's cover", for: .normal)
        self.resetCoverButton.titleLabel?.font = .systemFont(ofSize: 15.0, weight: .semibold)
        self.resetCoverButton.tintColor = .white
        self.resetCoverButton.addTarget(self, action: #selector(self.resetCover), for: .touchUpInside)
        self.scroll.addSubview(self.resetCoverButton)

        let tag = VGSongTags.get(fileId: self.fileId)
        for (caption, field, text, placeholder) in [(self.titleCaption, self.titleField, tag?.title ?? self.shownTitle, self.ru ? "Название песни" : "Song title"), (self.artistCaption, self.artistField, tag?.artist ?? self.shownArtist, self.ru ? "Кто поёт" : "Performer")] {
            caption.font = .systemFont(ofSize: 13.0, weight: .semibold)
            caption.textColor = UIColor(white: 1.0, alpha: 0.55)
            field.text = text
            field.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: UIColor(white: 1.0, alpha: 0.3)])
            field.font = .systemFont(ofSize: 20.0, weight: .semibold)
            field.textColor = .white
            field.tintColor = .white
            field.backgroundColor = UIColor(white: 1.0, alpha: 0.08)
            field.layer.cornerRadius = 16.0
            field.layer.cornerCurve = .continuous
            field.leftView = UIView(frame: CGRect(x: 0.0, y: 0.0, width: 16.0, height: 10.0))
            field.leftViewMode = .always
            field.clearButtonMode = .whileEditing
            field.returnKeyType = .done
            field.autocorrectionType = .no
            field.delegate = self
            self.scroll.addSubview(caption)
            self.scroll.addSubview(field)
        }
        self.titleCaption.text = self.ru ? "НАЗВАНИЕ" : "TITLE"
        self.artistCaption.text = self.ru ? "ИСПОЛНИТЕЛЬ" : "PERFORMER"

        var configuration = UIButton.Configuration.filled()
        configuration.attributedTitle = AttributedString(self.ru ? "Сохранить" : "Save", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 17.0, weight: .bold)]))
        configuration.baseBackgroundColor = .white
        configuration.baseForegroundColor = .black
        configuration.cornerStyle = .capsule
        self.saveButton.configuration = configuration
        self.saveButton.addTarget(self, action: #selector(self.savePressed), for: .touchUpInside)
        self.scroll.addSubview(self.saveButton)

        self.restoreButton.setTitle(self.ru ? "Вернуть название и исполнителя из файла" : "Restore the file's title and performer", for: .normal)
        self.restoreButton.titleLabel?.font = .systemFont(ofSize: 15.0, weight: .medium)
        self.restoreButton.tintColor = UIColor(white: 1.0, alpha: 0.6)
        self.restoreButton.addTarget(self, action: #selector(self.restorePressed), for: .touchUpInside)
        self.restoreButton.isHidden = tag == nil
        self.scroll.addSubview(self.restoreButton)

        self.observer = NotificationCenter.default.addObserver(forName: VGDownloads.changed, object: nil, queue: .main, using: { [weak self] _ in
            self?.updateCover()
        })
        self.updateCover()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds
        self.scroll.frame = bounds
        let side: CGFloat = 20.0
        let width = bounds.width - side * 2.0
        let coverSide = min(240.0, width * 0.68)
        var y: CGFloat = 24.0
        self.coverShadow.frame = CGRect(x: (bounds.width - coverSide) / 2.0, y: y, width: coverSide, height: coverSide)
        self.coverView.frame = self.coverShadow.bounds
        self.coverShadow.layer.shadowPath = UIBezierPath(roundedRect: self.coverShadow.bounds, cornerRadius: 22.0).cgPath
        y += coverSide + 12.0
        self.coverHint.frame = CGRect(x: side, y: y, width: width, height: 18.0)
        y += 22.0
        self.resetCoverButton.frame = CGRect(x: side, y: y, width: width, height: self.resetCoverButton.isHidden ? 0.0 : 32.0)
        y += self.resetCoverButton.isHidden ? 12.0 : 44.0
        self.titleCaption.frame = CGRect(x: side + 4.0, y: y, width: width, height: 16.0)
        y += 22.0
        self.titleField.frame = CGRect(x: side, y: y, width: width, height: 56.0)
        y += 72.0
        self.artistCaption.frame = CGRect(x: side + 4.0, y: y, width: width, height: 16.0)
        y += 22.0
        self.artistField.frame = CGRect(x: side, y: y, width: width, height: 56.0)
        y += 80.0
        self.saveButton.frame = CGRect(x: side, y: y, width: width, height: 54.0)
        y += 66.0
        self.restoreButton.frame = CGRect(x: side, y: y, width: width, height: self.restoreButton.isHidden ? 0.0 : 36.0)
        y += 60.0
        self.scroll.contentSize = CGSize(width: bounds.width, height: y)
    }

    private func updateCover() {
        let custom = VGCustomCovers.cover(fileId: self.fileId, self.accountId)
        self.coverView.image = custom ?? self.fallbackCover ?? UIImage(systemName: "music.note", withConfiguration: UIImage.SymbolConfiguration(pointSize: 64.0, weight: .semibold))?.withTintColor(UIColor(white: 1.0, alpha: 0.4), renderingMode: .alwaysOriginal)
        self.coverView.contentMode = (custom ?? self.fallbackCover) == nil ? .center : .scaleAspectFill
        self.resetCoverButton.isHidden = custom == nil
        self.view.setNeedsLayout()
    }

    @objc private func pickCover() {
        vgPickCover(from: self, fileId: self.fileId, accountId: self.accountId)
    }

    @objc private func resetCover() {
        VGCustomCovers.remove(fileId: self.fileId, self.accountId)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === self.titleField {
            self.artistField.becomeFirstResponder()
        } else {
            textField.resignFirstResponder()
        }
        return true
    }

    @objc private func savePressed() {
        let title = (self.titleField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = (self.artistField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if title == self.originalTitle && artist == self.originalArtist {
            VGSongTags.set(nil, fileId: self.fileId)
        } else {
            VGSongTags.set(VGSongTag(title: title, artist: artist), fileId: self.fileId)
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let saved = self.saved
        self.dismiss(animated: true, completion: {
            saved()
        })
    }

    @objc private func restorePressed() {
        VGSongTags.set(nil, fileId: self.fileId)
        let saved = self.saved
        self.dismiss(animated: true, completion: {
            saved()
        })
    }

    @objc private func cancelPressed() {
        self.dismiss(animated: true)
    }
}
