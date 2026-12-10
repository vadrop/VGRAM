// MARK: VGRAM — open a saved chat export on the phone: VGRAM's own text export, or a Telegram Desktop JSON export
// (result.json). The file is only read and shown as a conversation; nothing is sent to Telegram or anywhere else.
// Item 268: also a VGRAM .zip archive of a whole chat (vgram.txt + photos), or a WhatsApp-layout archive (_chat.txt),
// with its photos shown in the bubbles.
import Foundation
import UIKit
import UniformTypeIdentifiers
import TelegramPresentationData
import ZipArchive

struct VGImportedMessage {
    let date: String
    let author: String
    let text: String
    let isOwn: Bool
    let isDeleted: Bool
    var imagePath: String? = nil
}

struct VGImportedChat {
    let title: String
    let messages: [VGImportedMessage]
}

private let vgOwnNames: Set<String> = ["Я", "Me"]

/// VGRAM's text export: "[dd.MM.yyyy HH:mm] Author (удалено): text", with a few header lines on top.
func vgParseVGramTextExport(_ text: String, fallbackTitle: String) -> VGImportedChat {
    var title = fallbackTitle
    var messages: [VGImportedMessage] = []
    for line in text.components(separatedBy: .newlines) {
        if line.hasPrefix("Чат: ") || line.hasPrefix("Chat: ") {
            if let range = line.range(of: ": ") {
                title = String(line[range.upperBound...])
            }
            continue
        }
        guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else {
            // A line without a date carries on the previous message (multi-line text).
            if !line.isEmpty, let last = messages.popLast() {
                messages.append(VGImportedMessage(date: last.date, author: last.author, text: last.text + "\n" + line, isOwn: last.isOwn, isDeleted: last.isDeleted))
            }
            continue
        }
        let date = String(line[line.index(after: line.startIndex) ..< close])
        let rest = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
        guard let colon = rest.range(of: ": ") else {
            continue
        }
        var author = String(rest[rest.startIndex ..< colon.lowerBound])
        let body = String(rest[colon.upperBound...])
        var isDeleted = false
        for mark in [" (удалено)", " (deleted)"] where author.hasSuffix(mark) {
            author.removeLast(mark.count)
            isDeleted = true
        }
        messages.append(VGImportedMessage(date: date, author: author, text: body, isOwn: vgOwnNames.contains(author), isDeleted: isDeleted))
    }
    return VGImportedChat(title: title, messages: messages)
}

/// Telegram Desktop "Export chat history" in JSON (result.json).
func vgParseTelegramDesktopJSON(_ data: Data, fallbackTitle: String) -> VGImportedChat? {
    guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
        return nil
    }
    var chat = root
    if let chats = root["chats"] as? [String: Any], let list = chats["list"] as? [[String: Any]], let first = list.first {
        chat = first
    }
    guard let rawMessages = chat["messages"] as? [[String: Any]] else {
        return nil
    }
    let title = (chat["name"] as? String) ?? fallbackTitle
    let ownName = ((root["personal_information"] as? [String: Any]).flatMap { info -> String? in
        let first = (info["first_name"] as? String) ?? ""
        let last = (info["last_name"] as? String) ?? ""
        let full = (first + " " + last).trimmingCharacters(in: .whitespaces)
        return full.isEmpty ? nil : full
    })
    let inFormatter = DateFormatter()
    inFormatter.locale = Locale(identifier: "en_US_POSIX")
    inFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    let outFormatter = DateFormatter()
    outFormatter.dateFormat = "dd.MM.yyyy HH:mm"

    var messages: [VGImportedMessage] = []
    for item in rawMessages {
        guard (item["type"] as? String) == "message" else {
            continue
        }
        var text = ""
        if let plain = item["text"] as? String {
            text = plain
        } else if let parts = item["text"] as? [Any] {
            for part in parts {
                if let plain = part as? String {
                    text += plain
                } else if let entity = part as? [String: Any], let plain = entity["text"] as? String {
                    text += plain
                }
            }
        }
        var media: [String] = []
        if item["photo"] != nil {
            media.append("[фото]")
        }
        if let kind = item["media_type"] as? String {
            switch kind {
            case "video_message": media.append("[кружок]")
            case "voice_message": media.append("[голосовое]")
            case "sticker": media.append("[стикер]" + ((item["sticker_emoji"] as? String).map { " " + $0 } ?? ""))
            case "video_file", "animation": media.append("[видео]")
            case "audio_file": media.append("[музыка]")
            default: media.append("[файл]")
            }
        } else if item["file"] != nil {
            media.append("[файл]")
        }
        let body = (media + (text.isEmpty ? [] : [text])).joined(separator: " ")
        if body.isEmpty {
            continue
        }
        let author = (item["from"] as? String) ?? title
        var date = (item["date"] as? String) ?? ""
        if let parsed = inFormatter.date(from: date) {
            date = outFormatter.string(from: parsed)
        }
        messages.append(VGImportedMessage(date: date, author: author, text: body, isOwn: ownName != nil && author == ownName, isDeleted: false))
    }
    return VGImportedChat(title: title, messages: messages)
}

func vgParseChatExport(url: URL) -> VGImportedChat? {
    let accessing = url.startAccessingSecurityScopedResource()
    defer {
        if accessing {
            url.stopAccessingSecurityScopedResource()
        }
    }
    let fallbackTitle = url.deletingPathExtension().lastPathComponent
    if url.pathExtension.lowercased() == "zip" {
        return vgParseChatArchive(url: url, fallbackTitle: fallbackTitle)
    }
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count < 200 * 1024 * 1024 else {
        return nil
    }
    if url.pathExtension.lowercased() == "json" {
        return vgParseTelegramDesktopJSON(data, fallbackTitle: fallbackTitle)
    }
    guard let text = String(data: data, encoding: .utf8) else {
        return nil
    }
    let chat = vgParseVGramTextExport(text, fallbackTitle: fallbackTitle)
    return chat.messages.isEmpty ? nil : chat
}

/// A .zip archive: VGRAM's own (vgram.txt + photos) or a WhatsApp-layout one (_chat.txt + photos). Unpacked into a
/// temporary folder that the next archive opened replaces.
private func vgParseChatArchive(url: URL, fallbackTitle: String) -> VGImportedChat? {
    let fileManager = FileManager.default
    let temp = URL(fileURLWithPath: NSTemporaryDirectory())
    if let old = try? fileManager.contentsOfDirectory(atPath: temp.path) {
        for name in old where name.hasPrefix("vgram-import-") {
            try? fileManager.removeItem(at: temp.appendingPathComponent(name))
        }
    }
    let folder = temp.appendingPathComponent("vgram-import-" + UUID().uuidString)
    guard (try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)) != nil, SSZipArchive.unzipFile(atPath: url.path, toDestination: folder.path) else {
        return nil
    }
    // Every file in the archive by its own name, wherever it lies inside
    var files: [String: String] = [:]
    if let enumerator = fileManager.enumerator(atPath: folder.path) {
        while let relative = enumerator.nextObject() as? String {
            let name = (relative as NSString).lastPathComponent
            if files[name] == nil {
                files[name] = folder.appendingPathComponent(relative).path
            }
        }
    }
    let photoPattern = try? NSRegularExpression(pattern: "\\[(?:фото|photo) ([^\\]\\s]+\\.jpg)\\]", options: [])
    let attachedPattern = try? NSRegularExpression(pattern: "<attached: ([^>]+)>", options: [])
    func withImages(_ chat: VGImportedChat, pattern: NSRegularExpression?) -> VGImportedChat {
        guard let pattern else {
            return chat
        }
        let messages = chat.messages.map { message -> VGImportedMessage in
            let ns = message.text as NSString
            guard let match = pattern.firstMatch(in: message.text, options: [], range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 else {
                return message
            }
            let name = ns.substring(with: match.range(at: 1))
            var text = ns.replacingCharacters(in: match.range, with: "").replacingOccurrences(of: "\u{200E}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            let path = files[name]
            if path == nil && text.isEmpty {
                text = "[фото]"
            }
            var updated = VGImportedMessage(date: message.date, author: message.author, text: text, isOwn: message.isOwn, isDeleted: message.isDeleted)
            updated.imagePath = path
            return updated
        }
        return VGImportedChat(title: chat.title, messages: messages)
    }
    if let path = files["vgram.txt"], let text = try? String(contentsOfFile: path, encoding: .utf8) {
        let chat = vgParseVGramTextExport(text, fallbackTitle: fallbackTitle)
        return chat.messages.isEmpty ? nil : withImages(chat, pattern: photoPattern)
    }
    if let name = files.keys.first(where: { $0.hasSuffix("_chat.txt") || $0.hasSuffix(".txt") }), let path = files[name], let text = try? String(contentsOfFile: path, encoding: .utf8) {
        let chat = vgParseVGramTextExport(text, fallbackTitle: fallbackTitle)
        return chat.messages.isEmpty ? nil : withImages(chat, pattern: attachedPattern)
    }
    if let path = files["result.json"], let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
        return vgParseTelegramDesktopJSON(data, fallbackTitle: fallbackTitle)
    }
    return nil
}

private final class VGImportedMessageCell: UITableViewCell {
    static let reuseId = "VGImportedMessageCell"
    private let bubble = UIView()
    private let authorLabel = UILabel()
    private let bodyLabel = UILabel()
    private let dateLabel = UILabel()
    private let photoView = UIImageView()
    private var photoHeight: NSLayoutConstraint?
    private var leading: NSLayoutConstraint?
    private var trailing: NSLayoutConstraint?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        self.backgroundColor = .clear
        self.selectionStyle = .none
        self.bubble.layer.cornerRadius = 16.0
        self.bubble.layer.cornerCurve = .continuous
        self.bubble.translatesAutoresizingMaskIntoConstraints = false
        self.contentView.addSubview(self.bubble)
        self.authorLabel.font = UIFont.systemFont(ofSize: 13.0, weight: .semibold)
        self.bodyLabel.font = UIFont.systemFont(ofSize: 16.0)
        self.bodyLabel.numberOfLines = 0
        self.dateLabel.font = UIFont.systemFont(ofSize: 11.0)
        self.photoView.contentMode = .scaleAspectFill
        self.photoView.clipsToBounds = true
        self.photoView.layer.cornerRadius = 10.0
        self.photoView.translatesAutoresizingMaskIntoConstraints = false
        let photoWidth = self.photoView.widthAnchor.constraint(equalToConstant: 230.0)
        photoWidth.priority = .defaultHigh
        let photoHeight = self.photoView.heightAnchor.constraint(equalToConstant: 230.0)
        photoHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([photoWidth, photoHeight])
        self.photoHeight = photoHeight
        let stack = UIStackView(arrangedSubviews: [self.authorLabel, self.photoView, self.bodyLabel, self.dateLabel])
        stack.axis = .vertical
        stack.spacing = 2.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.bubble.addSubview(stack)
        NSLayoutConstraint.activate([
            self.bubble.topAnchor.constraint(equalTo: self.contentView.topAnchor, constant: 3.0),
            self.bubble.bottomAnchor.constraint(equalTo: self.contentView.bottomAnchor, constant: -3.0),
            self.bubble.widthAnchor.constraint(lessThanOrEqualTo: self.contentView.widthAnchor, multiplier: 0.78),
            stack.topAnchor.constraint(equalTo: self.bubble.topAnchor, constant: 7.0),
            stack.bottomAnchor.constraint(equalTo: self.bubble.bottomAnchor, constant: -6.0),
            stack.leadingAnchor.constraint(equalTo: self.bubble.leadingAnchor, constant: 12.0),
            stack.trailingAnchor.constraint(equalTo: self.bubble.trailingAnchor, constant: -12.0)
        ])
        self.leading = self.bubble.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor, constant: 10.0)
        self.trailing = self.bubble.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor, constant: -10.0)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(message: VGImportedMessage, theme: PresentationTheme, ru: Bool) {
        let colors = message.isOwn ? theme.chat.message.outgoing : theme.chat.message.incoming
        self.bubble.backgroundColor = colors.bubble.withoutWallpaper.fill.first ?? theme.list.itemBlocksBackgroundColor
        self.authorLabel.text = message.author
        self.authorLabel.textColor = colors.accentTextColor
        self.authorLabel.isHidden = message.isOwn
        self.bodyLabel.text = message.text
        self.bodyLabel.isHidden = message.text.isEmpty
        if let path = message.imagePath, let image = UIImage(contentsOfFile: path) {
            let thumbnail = image.preparingThumbnail(of: CGSize(width: 460.0, height: 460.0 * image.size.height / max(1.0, image.size.width))) ?? image
            self.photoView.image = thumbnail
            self.photoView.isHidden = false
            self.photoHeight?.constant = min(320.0, max(120.0, 230.0 * image.size.height / max(1.0, image.size.width)))
        } else {
            self.photoView.image = nil
            self.photoView.isHidden = true
        }
        self.bodyLabel.textColor = colors.primaryTextColor
        self.dateLabel.text = message.date + (message.isDeleted ? (ru ? " · удалено" : " · deleted") : "")
        self.dateLabel.textColor = message.isDeleted ? theme.list.itemDestructiveColor : colors.secondaryTextColor
        self.leading?.isActive = !message.isOwn
        self.trailing?.isActive = message.isOwn
    }
}

final class VGImportedChatViewController: UIViewController, UITableViewDataSource {
    private let chat: VGImportedChat
    private let theme: PresentationTheme
    private let ru: Bool
    private let tableView = UITableView(frame: .zero, style: .plain)

    init(chat: VGImportedChat, presentationData: PresentationData) {
        self.chat = chat
        self.theme = presentationData.theme
        self.ru = presentationData.strings.baseLanguageCode == "ru"
        super.init(nibName: nil, bundle: nil)
        self.title = chat.title
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = self.theme.list.plainBackgroundColor
        self.tableView.backgroundColor = .clear
        self.tableView.separatorStyle = .none
        self.tableView.dataSource = self
        self.tableView.rowHeight = UITableView.automaticDimension
        self.tableView.estimatedRowHeight = 60.0
        self.tableView.register(VGImportedMessageCell.self, forCellReuseIdentifier: VGImportedMessageCell.reuseId)
        self.tableView.frame = self.view.bounds
        self.tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(self.tableView)
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.donePressed))
        self.navigationItem.prompt = (self.ru ? "Сообщений: " : "Messages: ") + "\(self.chat.messages.count)"
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !self.chat.messages.isEmpty {
            self.tableView.scrollToRow(at: IndexPath(row: self.chat.messages.count - 1, section: 0), at: .bottom, animated: false)
        }
    }

    @objc private func donePressed() {
        self.dismiss(animated: true)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.chat.messages.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: VGImportedMessageCell.reuseId, for: indexPath)
        if let cell = cell as? VGImportedMessageCell {
            cell.update(message: self.chat.messages[indexPath.row], theme: self.theme, ru: self.ru)
        }
        return cell
    }
}

/// Picks a .txt or .json export from Files and shows it.
final class VGChatImportPicker: NSObject, UIDocumentPickerDelegate {
    private static var current: VGChatImportPicker?
    private let presentationData: PresentationData
    private weak var host: UIViewController?
    // MARK: VGRAM — 317: importing into an open chat hands the read file over instead of showing it
    private var onChat: ((VGImportedChat) -> Void)?

    private init(presentationData: PresentationData, host: UIViewController) {
        self.presentationData = presentationData
        self.host = host
        super.init()
    }

    static func present(presentationData: PresentationData, host: UIViewController, onChat: ((VGImportedChat) -> Void)? = nil) {
        let picker = VGChatImportPicker(presentationData: presentationData, host: host)
        picker.onChat = onChat
        VGChatImportPicker.current = picker
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.plainText, .json, .text, .zip], asCopy: true)
        controller.delegate = picker
        controller.allowsMultipleSelection = false
        host.present(controller, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        defer {
            VGChatImportPicker.current = nil
        }
        guard let url = urls.first, let host = self.host else {
            return
        }
        let ru = self.presentationData.strings.baseLanguageCode == "ru"
        guard let chat = vgParseChatExport(url: url) else {
            let alert = UIAlertController(title: nil, message: ru ? "Не получилось прочитать файл. Подходит выгрузка VGRAM (.zip или .txt), архив WhatsApp или выгрузка Telegram Desktop в JSON (result.json)." : "Could not read the file. Use a VGRAM export (.zip or .txt), a WhatsApp archive or a Telegram Desktop JSON export (result.json).", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            host.present(alert, animated: true)
            return
        }
        if let onChat = self.onChat {
            onChat(chat)
            return
        }
        let navigation = UINavigationController(rootViewController: VGImportedChatViewController(chat: chat, presentationData: self.presentationData))
        navigation.modalPresentationStyle = .pageSheet
        host.present(navigation, animated: true)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        VGChatImportPicker.current = nil
    }
}


// MARK: VGRAM — 317: the date of an imported message as a Unix time ("dd.MM.yyyy HH:mm", with or without seconds)
func vgImportedMessageTimestamp(_ date: String) -> Int32? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    for format in ["dd.MM.yyyy HH:mm:ss", "dd.MM.yyyy HH:mm", "dd.MM.yy, HH:mm:ss", "dd.MM.yy, HH:mm", "yyyy-MM-dd'T'HH:mm:ss"] {
        formatter.dateFormat = format
        if let value = formatter.date(from: date.trimmingCharacters(in: .whitespaces)) {
            return Int32(value.timeIntervalSince1970)
        }
    }
    return nil
}
