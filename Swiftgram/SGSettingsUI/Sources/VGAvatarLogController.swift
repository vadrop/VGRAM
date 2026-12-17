import Display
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
    private let stone = VGQuartz()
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
        self.contentView.backgroundColor = UIColor.secondarySystemGroupedBackground.withAlphaComponent(0.90)
        self.contentView.layer.cornerRadius = 20
        self.contentView.layer.cornerCurve = .continuous
        self.contentView.clipsToBounds = true
        self.subtitleLabel.numberOfLines = 2
        self.subtitleLabel.font = .monospacedDigitSystemFont(ofSize:11,weight:.regular)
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
        let inset:CGFloat = 6
        self.stone.attach(contentView.layer,size:contentView.bounds.size,radius:20,dark:traitCollection.userInterfaceStyle == .dark,weight:0.74)
        self.imageView.frame = CGRect(x:inset,y:inset,width:width-inset*2,height:width-inset*2)
        self.titleLabel.frame = CGRect(x:10,y:width+2,width:width-20,height:19)
        self.subtitleLabel.frame = CGRect(x:10,y:width+23,width:width-20,height:32)
    }
}

private final class VGAvatarLogViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let ru: Bool
    private var entries: [VGAvatarLogEntry] = []
    private var collectionView: UICollectionView!
    private let emptyLabel = UILabel()
    private let backdrop = VGQuartzBackdrop(frame:.zero)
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
        self.view.backgroundColor = .systemGroupedBackground
        self.backdrop.frame = self.view.bounds
        self.backdrop.dark = self.traitCollection.userInterfaceStyle == .dark
        self.view.addSubview(self.backdrop)
        self.navigationController?.navigationBar.tintColor = .label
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
        if self.backdrop.dark != (self.traitCollection.userInterfaceStyle == .dark) {
            self.backdrop.dark = self.traitCollection.userInterfaceStyle == .dark
        }
        if collectionView.bounds.width != bounds.width {
            collectionView.collectionViewLayout.invalidateLayout()
        }
        self.emptyLabel.frame = CGRect(x: 32.0, y: bounds.height * 0.3, width: bounds.width - 64.0, height: 100.0)
    }

    func scrollViewDidScroll(_ scrollView:UIScrollView) {
        backdrop.scroll(scrollView.contentOffset.y)
    }

    private func reload() {
        self.entries = vgAvatarLogEntries()
        self.emptyLabel.isHidden = !self.entries.isEmpty
        self.navigationItem.leftBarButtonItem?.isEnabled = !self.entries.isEmpty
        self.collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return self.entries.count
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let columns = max(2.0,min(5.0,floor((collectionView.bounds.width - 20.0)/158.0)))
        let width = floor((collectionView.bounds.width - 32.0 - 12.0 * (columns - 1.0)) / columns)
        return CGSize(width:max(1,width),height:max(1,width)+62)
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath) as! VGAvatarLogCell
        let entry = self.entries[indexPath.item]
        cell.imageView.image = UIImage(contentsOfFile: entry.path)
        cell.titleLabel.text = entry.title
        let kind = entry.removed ? (self.ru ? "убрал(а)" : "removed") : (self.ru ? "сменил(а)" : "changed")
        cell.subtitleLabel.text = kind + "\n" + self.dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(entry.date)))
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let entry = self.entries[indexPath.item]
        guard let image = UIImage(contentsOfFile: entry.path) else {
            return
        }
        let viewer = UIViewController()
        viewer.overrideUserInterfaceStyle = .dark
        viewer.view.backgroundColor = .black
        let stone = VGQuartzBackdrop(frame:viewer.view.bounds)
        stone.dark = true
        viewer.view.addSubview(stone)
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.frame = viewer.view.bounds.insetBy(dx:12,dy:12)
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
