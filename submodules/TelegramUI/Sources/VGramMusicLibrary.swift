// VGRAM music library. Imported tracks stay on this device, scoped to the current account.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import PromptUI
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation
import UndoUI

// MARK: Own covers
enum VGCustomCovers {
    private static func url(_ fileId: Int64, _ accountId: Int64) -> URL {
        return VGDownloads.folder(accountId).appendingPathComponent("\(fileId).custom-cover.jpg")
    }

    static func cover(fileId: Int64, _ accountId: Int64) -> UIImage? {
        return UIImage(contentsOfFile: url(fileId, accountId).path)
    }

    static func set(_ image: UIImage, fileId: Int64, _ accountId: Int64) {
        let side: CGFloat = 900.0
        let scale = min(1.0, side / max(image.size.width, image.size.height))
        let size = CGSize(width: floor(image.size.width * scale), height: floor(image.size.height * scale))
        let resized = UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        if let data = resized.jpegData(compressionQuality: 0.88) {
            try? data.write(to: url(fileId, accountId), options: .atomic)
        }
        vgInvalidateSongCover(accountId: accountId, fileId: fileId)
        NotificationCenter.default.post(name: VGDownloads.changed, object: nil)
    }

    static func remove(fileId: Int64, _ accountId: Int64) {
        try? FileManager.default.removeItem(at: url(fileId, accountId))
        vgInvalidateSongCover(accountId: accountId, fileId: fileId)
        NotificationCenter.default.post(name: VGDownloads.changed, object: nil)
    }
}

private final class VGPickerDelegate: NSObject, PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    static var current: VGPickerDelegate?
    var images: ((UIImage) -> Void)?
    var documents: (([URL]) -> Void)?

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        let handler = self.images
        VGPickerDelegate.current = nil
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else {
            return
        }
        provider.loadObject(ofClass: UIImage.self, completionHandler: { object, _ in
            if let image = object as? UIImage {
                DispatchQueue.main.async {
                    handler?(image)
                }
            }
        })
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let handler = self.documents
        VGPickerDelegate.current = nil
        handler?(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        VGPickerDelegate.current = nil
    }
}

/// A picture from the gallery becomes the song's cover in VGRAM's player and library.
func vgPickCover(from host: UIViewController, fileId: Int64, accountId: Int64) {
    var configuration = PHPickerConfiguration()
    configuration.filter = .images
    configuration.selectionLimit = 1
    let picker = PHPickerViewController(configuration: configuration)
    let delegate = VGPickerDelegate()
    delegate.images = { image in
        VGCustomCovers.set(image, fileId: fileId, accountId)
    }
    VGPickerDelegate.current = delegate
    picker.delegate = delegate
    host.present(picker, animated: true)
}

// MARK: Own songs
// The player accepts a custom queue of messages. These are in-memory adapters only.
// Negative local ids belong to this account's library and never enter chat history.
enum VGLocalMusic {
    static let changed = Notification.Name("vadogram.localMusicChanged")

    private struct Track: Codable {
        let id: Int32
        let timestamp: Int32
        let file: TelegramMediaFile

        func message(_ accountId: Int64) -> EngineRawMessage {
            let messageId = EngineMessage.Id(peerId: EnginePeer.Id(accountId), namespace: Namespaces.Message.Local, id: id)
            var media = file
            if let source = file.resource as? LocalFileReferenceMediaResource {
                // The iOS container's absolute path may change when the app is updated.
                let url = VGLocalMusic.sourceURL(source.randomId, accountId)
                media = file.withUpdatedResource(LocalFileReferenceMediaResource(localFilePath: url.path, randomId: source.randomId, size: file.size))
            }
            return EngineRawMessage(stableId: UInt32(bitPattern: id), stableVersion: 0, id: messageId,
                globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: nil, timestamp: timestamp,
                flags: [], tags: [.music], globalTags: [], localTags: [], customTags: [], forwardInfo: nil,
                author: nil, text: "", attributes: [], media: [media], peers: .init(), associatedMessages: .init(),
                associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:])
        }
    }

    private static let lock = NSLock()
    private static var catalogs: [Int64: [Int32: Track]] = [:]

    static func owns(_ id: EngineMessage.Id, _ accountId: Int64) -> Bool {
        return id.namespace == Namespaces.Message.Local && id.id < 0 && id.peerId.toInt64() == accountId
    }

    static func sourceURL(_ fileId: Int64, _ accountId: Int64) -> URL {
        return VGDownloads.folder(accountId).appendingPathComponent("source-\(fileId).audio")
    }

    private static func folder(_ accountId: Int64) -> URL {
        return VGDownloads.folder(accountId).appendingPathComponent("Library", isDirectory: true)
    }

    // Called under lock. Store each entry separately so a failed write cannot lose other tracks.
    private static func load(_ accountId: Int64) -> [Int32: Track] {
        if let cached = catalogs[accountId] {
            return cached
        }
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder(accountId), includingPropertiesForKeys: nil)) ?? []
        var entries: [Int32: Track] = [:]
        for url in urls where url.pathExtension == "json" {
            if let data = try? Data(contentsOf: url), let track = try? JSONDecoder().decode(Track.self, from: data),
               track.id < 0, url.lastPathComponent == "\(track.id).json" {
                entries[track.id] = track
            }
        }
        catalogs[accountId] = entries
        return entries
    }

    static func messages(_ accountId: Int64, ids: [EngineMessage.Id]? = nil) -> [EngineRawMessage] {
        lock.lock()
        let entries = load(accountId)
        lock.unlock()
        if let ids {
            return ids.filter { owns($0, accountId) }.compactMap { entries[$0.id]?.message(accountId) }
        }
        return entries.values.map { $0.message(accountId) }
    }

    static func save(_ file: TelegramMediaFile, _ accountId: Int64) -> EngineRawMessage? {
        lock.lock()
        defer { lock.unlock() }
        let entries = load(accountId)
        let key = EngineMediaResource(file.resource).id.stringRepresentation
        let existing = entries.values.first { EngineMediaResource($0.file.resource).id.stringRepresentation == key }
        var id = existing?.id ?? Int32.random(in: -Int32.max ... -1)
        while existing == nil && entries[id] != nil {
            id = Int32.random(in: -Int32.max ... -1)
        }
        // Inline web results use a generated file id. Preserve it for cover art and downloads.
        let media: TelegramMediaFile
        if let existing, file.fileId.namespace == Namespaces.Media.LocalFile {
            media = existing.file.withUpdatedResource(file.resource)
        } else {
            media = file
        }
        let track = Track(id: id, timestamp: Int32(Date().timeIntervalSince1970), file: media)
        do {
            let directory = folder(accountId)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(track).write(to: directory.appendingPathComponent("\(id).json"), options: .atomic)
            catalogs[accountId]?[id] = track
            return track.message(accountId)
        } catch {
            return nil
        }
    }

    static func saveResult(_ result: ChatContextResult, _ accountId: Int64) -> EngineRawMessage? {
        let file: TelegramMediaFile
        switch result {
        case let .internalReference(reference):
            guard let audio = reference.file, !audio.isVoice, !audio.isInstantVideo else { return nil }
            if audio.isMusic {
                file = audio
            } else {
                var duration = 0
                var attributes = audio.attributes.filter { attribute in
                    if case let .Audio(_, seconds, _, _, _) = attribute {
                        duration = seconds
                        return false
                    }
                    return true
                }
                attributes.append(.Audio(isVoice: false, duration: duration, title: result.title, performer: result.description, waveform: nil))
                file = audio.withUpdatedAttributes(attributes)
            }
        case let .externalReference(reference):
            guard reference.type != "voice", let content = reference.content else { return nil }
            let id = Int64.random(in: 1 ... Int64.max)
            let ext = content.mimeType.contains("mpeg") ? "mp3" : "m4a"
            file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id),
                partialReference: nil, resource: content.resource, previewRepresentations: [], videoThumbnails: [],
                immediateThumbnailData: nil, mimeType: content.mimeType, size: content.size > 0 ? Int64(content.size) : nil,
                attributes: [.FileName(fileName: "music.\(ext)"), .Audio(isVoice: false, duration: Int(content.duration ?? 0),
                    title: result.title, performer: result.description, waveform: nil)], alternativeRepresentations: [])
        }
        return save(file, accountId)
    }

    static func remove(_ id: EngineMessage.Id, _ accountId: Int64) -> Bool {
        guard owns(id, accountId) else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard let track = load(accountId)[id.id] else { return false }
        do {
            try FileManager.default.removeItem(at: folder(accountId).appendingPathComponent("\(id.id).json"))
            catalogs[accountId]?[id.id] = nil
            if let source = track.file.resource as? LocalFileReferenceMediaResource {
                try? FileManager.default.removeItem(at: sourceURL(source.randomId, accountId))
            }
            return true
        } catch {
            return false
        }
    }
}

func vgPickOwnSongs(from host: UIViewController, context: AccountContext, present: @escaping (ViewController) -> Void) {
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio, .mp3, .mpeg4Audio, .wav], asCopy: true)
    picker.allowsMultipleSelection = true
    let delegate = VGPickerDelegate()
    delegate.documents = { urls in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let accountId = context.account.peerId.toInt64()
        DispatchQueue.global(qos: .userInitiated).async {
            var count = 0
            for url in urls {
                let id = Int64.random(in: Int64.min ... Int64.max)
                let fileName = url.lastPathComponent
                let path = VGLocalMusic.sourceURL(id, accountId).path
                guard (try? FileManager.default.copyItem(atPath: url.path, toPath: path)) != nil else {
                    continue
                }
                let asset = AVURLAsset(url: url)
                var title = (fileName as NSString).deletingPathExtension
                var artist: String?
                for item in asset.commonMetadata {
                    if item.commonKey == .commonKeyTitle, let value = item.stringValue, !value.isEmpty {
                        title = value
                    } else if item.commonKey == .commonKeyArtist, let value = item.stringValue, !value.isEmpty {
                        artist = value
                    }
                }
                let seconds = CMTimeGetSeconds(asset.duration)
                let duration = seconds.isFinite ? Int(seconds) : 0
                let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber
                let ext = url.pathExtension.lowercased()
                let mimeType: String
                switch ext {
                case "mp3":
                    mimeType = "audio/mpeg"
                case "wav":
                    mimeType = "audio/wav"
                case "flac":
                    mimeType = "audio/flac"
                case "ogg", "oga", "opus":
                    mimeType = "audio/ogg"
                default:
                    mimeType = "audio/mp4"
                }
                let file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id), partialReference: nil, resource: LocalFileReferenceMediaResource(localFilePath: path, randomId: id, size: size?.int64Value), previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: mimeType, size: size?.int64Value, attributes: [.FileName(fileName: fileName), .Audio(isVoice: false, duration: duration, title: title, performer: artist, waveform: nil)], alternativeRepresentations: [])
                if VGLocalMusic.save(file, accountId) != nil {
                    count += 1
                } else {
                    try? FileManager.default.removeItem(atPath: path)
                }
            }
            let text = ru ? "Добавлено на устройство \(count) из \(urls.count)" : "Added \(count) of \(urls.count) to this device"
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: VGLocalMusic.changed, object: accountId)
                present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), action: { _ in return false }))
            }
        }
    }
    VGPickerDelegate.current = delegate
    picker.delegate = delegate
    host.present(picker, animated: true)
}

// MARK: Downloads with a toast
func vgDownloadWithToast(context: AccountContext, message: EngineRawMessage, present: @escaping (ViewController) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
    present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: ru ? "Скачиваю песню вместе с текстом и тактом…" : "Downloading the song with its lyrics and beat…", timeout: 2.0, customUndoText: nil), action: { _ in return false }))
    VGDownloads.download(context: context, message: message, completion: { success in
        let text: String
        if success {
            text = ru ? "Песня скачана — она в «Загружено»" : "Downloaded — it's in Downloaded"
        } else {
            text = ru ? "Не получилось скачать песню" : "Couldn't download the song"
        }
        context.sharedContext.presentGlobalController(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), action: { _ in return false }), nil)
    })
}

// MARK: Search through a music bot
private let vgMusicBotKey = "vadogram.musicBot"

func vgBotMusicSearch(context: AccountContext, present: @escaping (ViewController) -> Void, push: @escaping (ViewController) -> Void, play: @escaping (EngineRawMessage, [EngineRawMessage]) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
    let askQuery: (String) -> Void = { bot in
        present(promptController(context: context, text: ru ? "Песня или исполнитель (ищет @\(bot))" : "Song or artist (searched by @\(bot))", value: nil, characterLimit: 100, apply: { value in
            guard let query = value?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty else {
                return
            }
            push(vgBotResultsController(context: context, bot: bot, query: query, play: play))
        }))
    }
    let askBot: () -> Void = {
        present(promptController(context: context, text: ru ? "Юзернейм inline-бота поиска музыки (того, что ищет песни через @имя_бота в любом чате)" : "Username of an inline music search bot (one that finds songs via @botname in any chat)", value: vgMusicSearchBot(), characterLimit: 64, apply: { value in
            let bot = (value ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "@ \n"))
            guard !bot.isEmpty else {
                return
            }
            UserDefaults.standard.set(bot, forKey: vgMusicBotKey)
            askQuery(bot)
        }))
    }
    if let bot = vgMusicSearchBot() {
        let sheet = ActionSheetController(presentationData: presentationData)
        sheet.setItemGroups([ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: ru ? "Искать песню" : "Find a song", action: { [weak sheet] in
                sheet?.dismissAnimated()
                askQuery(bot)
            }),
            ActionSheetButtonItem(title: ru ? "Сменить бота" : "Change the bot", action: { [weak sheet] in
                sheet?.dismissAnimated()
                askBot()
            })
        ]), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak sheet] in
            sheet?.dismissAnimated()
        })])])
        present(sheet)
    } else {
        askBot()
    }
}

// MARK: VGRAM — the music bot as part of the search screen (item 227): the bot is chosen once, its results show
// right under the field as you type, and a song that isn't found is searched again by just changing the words

/// The bot everyone starts with; it can be changed or switched off in the search settings.
let vgDefaultMusicSearchBot = "fmusbot"

func vgMusicSearchBot() -> String? {
    // Never chosen: the default bot. An empty value means the user switched the bot off.
    let bot = (UserDefaults.standard.string(forKey: vgMusicBotKey) ?? vgDefaultMusicSearchBot).trimmingCharacters(in: CharacterSet(charactersIn: "@ \n"))
    return bot.isEmpty ? nil : bot
}

/// Asks for the bot's username; `completion` gets the new name, or nil when nothing was changed.
func vgAskMusicSearchBot(context: AccountContext, present: @escaping (ViewController) -> Void, completion: @escaping (String?) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
    present(promptController(context: context, text: ru ? "Бот поиска музыки: юзернейм inline-бота, который ищет песни через @имя_бота в любом чате" : "Music search bot: the username of an inline bot that finds songs via @botname in any chat", value: vgMusicSearchBot(), characterLimit: 64, apply: { value in
        let bot = (value ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "@ \n"))
        guard !bot.isEmpty else {
            completion(nil)
            return
        }
        UserDefaults.standard.set(bot, forKey: vgMusicBotKey)
        completion(bot)
    }))
}

enum VGBotSearchResult {
    case results([ChatContextResult], EnginePeer.Id)
    case message(String)
}

/// One request to the bot: only audio comes back.
func vgBotSearch(context: AccountContext, bot: String, query: String, ru: Bool) -> Signal<VGBotSearchResult, NoError> {
    return context.engine.peers.resolvePeerByName(name: bot, referrer: nil)
    |> mapToSignal { result -> Signal<VGBotSearchResult, NoError> in
        guard case let .result(peer) = result else {
            return .complete()
        }
        guard let peer, case let .user(user) = peer, user.botInfo?.inlinePlaceholder != nil else {
            return .single(.message(ru ? "Поиск недоступен. Смени бота в настройках поиска." : "Search is unavailable. Change the bot in the search settings."))
        }
        return context.engine.messages.requestChatContextResults(botId: peer.id, peerId: context.account.peerId, query: query, offset: "")
        |> map { value -> VGBotSearchResult in
            let results = (value?.results.results ?? []).filter { result in
                if case let .internalReference(reference) = result, let file = reference.file {
                    return !file.isVoice && !file.isInstantVideo && (file.isMusic || file.mimeType.hasPrefix("audio/"))
                }
                if case let .externalReference(reference) = result {
                    return reference.content != nil && reference.type == "audio"
                }
                return false
            }
            if results.isEmpty {
                return .message(ru ? "Ничего не нашлось. Напиши по-другому." : "Nothing found. Try other words.")
            }
            return .results(results, peer.id)
        }
        |> `catch` { _ -> Signal<VGBotSearchResult, NoError> in
            return .single(.message(ru ? "Бот не ответил. Попробуй ещё раз." : "The bot didn't answer. Try again."))
        }
    }
}

/// Title and artist of one result, from the file itself where it has them.
func vgBotResultTitle(_ result: ChatContextResult, ru: Bool) -> (String, String) {
    var title = result.title ?? ""
    var subtitle = result.description ?? ""
    if case let .internalReference(reference) = result, let file = reference.file {
        for attribute in file.attributes {
            if case let .Audio(_, _, titleValue, performer, _) = attribute {
                if let titleValue, !titleValue.isEmpty {
                    title = titleValue
                }
                if let performer, !performer.isEmpty {
                    subtitle = performer
                }
            }
        }
    }
    return (title.isEmpty ? (ru ? "Без названия" : "Untitled") : title, subtitle)
}

/// Play the inline media itself. No outgoing message or pending id is needed.
func vgPlayBotResult(context: AccountContext, result: ChatContextResult, present: @escaping (ViewController) -> Void, play: @escaping (EngineRawMessage, [EngineRawMessage]) -> Void) {
    let accountId = context.account.peerId.toInt64()
    guard let song = VGLocalMusic.saveResult(result, accountId) else {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: ru ? "Не удалось открыть трек на устройстве" : "Couldn't open this track on this device", timeout: 2.0, customUndoText: nil), action: { _ in return false }))
        return
    }
    NotificationCenter.default.post(name: VGLocalMusic.changed, object: accountId)
    play(song, [song])
}

private final class VGBotResultsArguments {
    let open: (Int) -> Void
    init(open: @escaping (Int) -> Void) {
        self.open = open
    }
}

private enum VGBotResultsEntry: ItemListNodeEntry {
    case info(String)
    case result(Int, String, String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int {
        switch self {
        case .info:
            return -1
        case let .result(index, _, _):
            return index
        }
    }

    static func <(lhs: VGBotResultsEntry, rhs: VGBotResultsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    static func ==(lhs: VGBotResultsEntry, rhs: VGBotResultsEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.info(l), .info(r)):
            return l == r
        case let (.result(l1, l2, l3), .result(r1, r2, r3)):
            return l1 == r1 && l2 == r2 && l3 == r3
        default:
            return false
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGBotResultsArguments
        switch self {
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .result(index, title, subtitle):
            return ItemListDisclosureItem(presentationData: presentationData, icon: UIImage(systemName: "music.note")?.withTintColor(presentationData.theme.list.itemAccentColor, renderingMode: .alwaysOriginal), title: title, label: subtitle, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.open(index)
            })
        }
    }
}

/// The list and the inline search use the same local playback path.
private func vgBotResultsController(context: AccountContext, bot: String, query: String, play: @escaping (EngineRawMessage, [EngineRawMessage]) -> Void) -> ViewController {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
    let state = Promise<(String?, [ChatContextResult])>((ru ? "Ищу…" : "Searching…", []))
    var current: [ChatContextResult] = []
    var presentImpl: ((ViewController) -> Void)?

    state.set(vgBotSearch(context: context, bot: bot, query: query, ru: ru)
    |> map { response -> (String?, [ChatContextResult]) in
        switch response {
        case let .results(results, _):
            return (nil, results)
        case let .message(text):
            return (text, [])
        }
    })

    let arguments = VGBotResultsArguments(open: { index in
        guard current.indices.contains(index) else { return }
        vgPlayBotResult(context: context, result: current[index], present: { presentImpl?($0) }, play: play)
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, state.get())
    |> map { presentationData, value -> (ItemListControllerState, (ItemListNodeState, Any)) in
        current = value.1
        var entries: [VGBotResultsEntry] = []
        if let text = value.0 {
            entries.append(.info(text))
        } else {
            entries.append(.info(ru ? "Нажми на песню, чтобы включить её и добавить в медиатеку на этом устройстве." : "Tap a song to play it and add it to the library on this device."))
        }
        for (index, result) in value.1.enumerated() {
            var title = result.title ?? ""
            var subtitle = result.description ?? ""
            if case let .internalReference(reference) = result, let file = reference.file {
                for attribute in file.attributes {
                    if case let .Audio(_, _, titleValue, performer, _) = attribute {
                        if let titleValue, !titleValue.isEmpty {
                            title = titleValue
                        }
                        if let performer, !performer.isEmpty {
                            subtitle = performer
                        }
                    }
                }
            }
            entries.append(.result(index, title.isEmpty ? (ru ? "Без названия" : "Untitled") : title, subtitle))
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(query), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}
