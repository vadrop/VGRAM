// MARK: VGram — item 249: «Журнал аватарок». Photos people removed, hid or changed, as this phone had them.
import Foundation
import UIKit
import TelegramCore

public func vgPresentAvatarLog(ru: Bool, dark: Bool) {
    let windows = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows })
    var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController {
        top = presented
    }
    let navigation = UINavigationController(rootViewController: VGAvatarLogViewController(ru: ru))
    navigation.overrideUserInterfaceStyle = dark ? .dark : .light
    navigation.modalPresentationStyle = .pageSheet
    top?.present(navigation, animated: true)
}

private final class VGAvatarLogCell: UICollectionViewCell {
    let imageView = UIImageView()
    let titleLabel = UILabel()
    let subtitleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.imageView.contentMode = .scaleAspectFill
        self.imageView.clipsToBounds = true
        self.imageView.layer.cornerRadius = 14.0
        self.imageView.layer.cornerCurve = .continuous
        self.imageView.backgroundColor = UIColor.label.withAlphaComponent(0.06)
        self.titleLabel.font = .systemFont(ofSize: 14.0, weight: .semibold)
        self.subtitleLabel.font = .systemFont(ofSize: 12.0)
        self.subtitleLabel.textColor = .secondaryLabel
        self.contentView.addSubview(self.imageView)
        self.contentView.addSubview(self.titleLabel)
        self.contentView.addSubview(self.subtitleLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = self.contentView.bounds.width
        self.imageView.frame = CGRect(x: 0.0, y: 0.0, width: width, height: width)
        self.titleLabel.frame = CGRect(x: 2.0, y: width + 6.0, width: width - 4.0, height: 18.0)
        self.subtitleLabel.frame = CGRect(x: 2.0, y: width + 24.0, width: width - 4.0, height: 16.0)
    }
}

private final class VGAvatarLogViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let ru: Bool
    private var entries: [VGAvatarLogEntry] = []
    private var collectionView: UICollectionView!
    private let emptyLabel = UILabel()
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()

    init(ru: Bool) {
        self.ru = ru
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = self.ru ? "Журнал аватарок" : "Photo log"
        self.view.backgroundColor = .systemBackground
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.donePressed))
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: self.ru ? "Очистить" : "Clear", style: .plain, target: self, action: #selector(self.clearPressed))

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 12.0
        layout.minimumLineSpacing = 16.0
        layout.sectionInset = UIEdgeInsets(top: 12.0, left: 16.0, bottom: 24.0, right: 16.0)
        let collectionView = UICollectionView(frame: self.view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(VGAvatarLogCell.self, forCellWithReuseIdentifier: "cell")
        self.view.addSubview(collectionView)
        self.collectionView = collectionView

        self.emptyLabel.text = self.ru ? "Пока пусто. Включи «Сохранять убранные и сменённые аватарки» — сюда попадут фото, которые человек убрал, скрыл или сменил." : "Empty for now. Turn on «Keep removed and changed photos»: photos people remove, hide or change will show up here."
        self.emptyLabel.numberOfLines = 0
        self.emptyLabel.textAlignment = .center
        self.emptyLabel.textColor = .secondaryLabel
        self.emptyLabel.font = .systemFont(ofSize: 15.0)
        self.view.addSubview(self.emptyLabel)
        self.reload()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds
        self.emptyLabel.frame = CGRect(x: 32.0, y: bounds.height * 0.3, width: bounds.width - 64.0, height: 100.0)
    }

    private func reload() {
        self.entries = vgAvatarLogEntries()
        self.emptyLabel.isHidden = !self.entries.isEmpty
        self.collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return self.entries.count
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let columns: CGFloat = collectionView.bounds.width > 500.0 ? 4.0 : 3.0
        let width = floor((collectionView.bounds.width - 32.0 - 12.0 * (columns - 1.0)) / columns)
        return CGSize(width: width, height: width + 44.0)
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath) as! VGAvatarLogCell
        let entry = self.entries[indexPath.item]
        cell.imageView.image = UIImage(contentsOfFile: entry.path)
        cell.titleLabel.text = entry.title
        let kind = entry.removed ? (self.ru ? "убрал(а)" : "removed") : (self.ru ? "сменил(а)" : "changed")
        cell.subtitleLabel.text = kind + " · " + self.dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(entry.date)))
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let entry = self.entries[indexPath.item]
        guard let image = UIImage(contentsOfFile: entry.path) else {
            return
        }
        let viewer = UIViewController()
        viewer.view.backgroundColor = .black
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.frame = viewer.view.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        viewer.view.addSubview(imageView)
        viewer.title = entry.title
        viewer.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(self.sharePressed(_:)))
        self.sharedImage = image
        self.navigationController?.pushViewController(viewer, animated: true)
    }

    private var sharedImage: UIImage?

    @objc private func sharePressed(_ sender: UIBarButtonItem) {
        guard let image = self.sharedImage else {
            return
        }
        let activity = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        activity.popoverPresentationController?.barButtonItem = sender
        self.navigationController?.present(activity, animated: true)
    }

    @objc private func clearPressed() {
        let alert = UIAlertController(title: nil, message: self.ru ? "Удалить все сохранённые аватарки из журнала?" : "Delete every kept photo from the log?", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: self.ru ? "Отмена" : "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: self.ru ? "Удалить" : "Delete", style: .destructive, handler: { [weak self] _ in
            vgClearAvatarLog()
            self?.reload()
        }))
        self.present(alert, animated: true)
    }

    @objc private func donePressed() {
        self.dismiss(animated: true)
    }
}
