// MARK: VGRAM — open a saved chat export on the phone: VGRAM's own text export, or a Telegram Desktop JSON export
// (result.json). The file is only read and shown as a conversation; nothing is sent to Telegram or anywhere else.
import Foundation
import UIKit
import UniformTypeIdentifiers
import TelegramPresentationData

struct VGImportedMessage {
    let date: String
    let author: String
    let text: String
    let isOwn: Bool
    let isDeleted: Bool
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
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count < 200 * 1024 * 1024 else {
        return nil
    }
    let fallbackTitle = url.deletingPathExtension().lastPathComponent
    if url.pathExtension.lowercased() == "json" {
        return vgParseTelegramDesktopJSON(data, fallbackTitle: fallbackTitle)
    }
    guard let text = String(data: data, encoding: .utf8) else {
        return nil
    }
    let chat = vgParseVGramTextExport(text, fallbackTitle: fallbackTitle)
    return chat.messages.isEmpty ? nil : chat
}

private final class VGImportedMessageCell: UITableViewCell {
    static let reuseId = "VGImportedMessageCell"
    private let bubble = UIView()
    private let authorLabel = UILabel()
    private let bodyLabel = UILabel()
    private let dateLabel = UILabel()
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
        let stack = UIStackView(arrangedSubviews: [self.authorLabel, self.bodyLabel, self.dateLabel])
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

    private init(presentationData: PresentationData, host: UIViewController) {
        self.presentationData = presentationData
        self.host = host
        super.init()
    }

    static func present(presentationData: PresentationData, host: UIViewController) {
        let picker = VGChatImportPicker(presentationData: presentationData, host: host)
        VGChatImportPicker.current = picker
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.plainText, .json, .text], asCopy: true)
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
            let alert = UIAlertController(title: nil, message: ru ? "Не получилось прочитать файл. Подходит выгрузка VGRAM (.txt) или выгрузка Telegram Desktop в JSON (result.json)." : "Could not read the file. Use a VGRAM export (.txt) or a Telegram Desktop JSON export (result.json).", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            host.present(alert, animated: true)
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
