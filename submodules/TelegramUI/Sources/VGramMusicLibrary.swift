// MARK: VGRAM — the music library like Apple Music (items 177-180): own covers, own songs from the Files app,
// search through a Telegram music bot, downloads with a toast. Own songs and bot results go to Saved Messages, so
// they become ordinary Telegram songs: they play, sync between devices, go into playlists and can be downloaded.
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
        NotificationCenter.default.post(name: VGDownloads.changed, object: nil)
    }

    static func remove(fileId: Int64, _ accountId: Int64) {
        try? FileManager.default.removeItem(at: url(fileId, accountId))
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
/// Songs from the Files app (mp3, m4a, wav, flac…) go to Saved Messages as music with their title and artist.
func vgPickOwnSongs(from host: UIViewController, context: AccountContext, present: @escaping (ViewController) -> Void) {
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio, .mp3, .mpeg4Audio, .wav], asCopy: true)
    picker.allowsMultipleSelection = true
    let delegate = VGPickerDelegate()
    delegate.documents = { urls in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        var messages: [EnqueueMessage] = []
        for url in urls {
            let id = Int64.random(in: Int64.min ... Int64.max)
            let fileName = url.lastPathComponent
            let path = NSTemporaryDirectory() + "vgown-\(id)-" + fileName
            guard (try? FileManager.default.copyItem(atPath: url.path, toPath: path)) != nil else {
                continue
            }
            let asset = AVURLAsset(url: URL(fileURLWithPath: path))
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
            let file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id), partialReference: nil, resource: LocalFileReferenceMediaResource(localFilePath: path, randomId: id), previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: mimeType, size: size?.int64Value, attributes: [.FileName(fileName: fileName), .Audio(isVoice: false, duration: duration, title: title, performer: artist, waveform: nil)], alternativeRepresentations: [])
            messages.append(.message(text: "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: file), threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: []))
        }
        guard !messages.isEmpty else {
            return
        }
        let _ = enqueueMessages(account: context.account, peerId: context.account.peerId, messages: messages).startStandalone()
        present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: ru ? "Песни загружаются в Избранное и появятся в «Музыке» (\(messages.count))" : "Songs are uploading to Saved Messages and will appear in Music (\(messages.count))", timeout: nil, customUndoText: nil), action: { _ in return false }))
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
            ActionSheetTextItem(title: ru ? "Поиск через @\(bot)" : "Search with @\(bot)"),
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
let vgDefaultMusicSearchBot = "Buddy_musicbot"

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
    let savedId = context.account.peerId
    return context.engine.peers.resolvePeerByName(name: bot, referrer: nil)
    |> mapToSignal { result -> Signal<VGBotSearchResult, NoError> in
        guard case let .result(peer) = result else {
            return .complete()
        }
        guard let peer, case let .user(user) = peer, user.botInfo?.inlinePlaceholder != nil else {
            return .single(.message(ru ? "@\(bot) не найден или не умеет искать. Смени бота в настройках поиска." : "@\(bot) wasn't found or can't search. Change the bot in the search settings."))
        }
        return context.engine.messages.requestChatContextResults(botId: peer.id, peerId: savedId, query: query, offset: "")
        |> map { value -> VGBotSearchResult in
            let results = (value?.results.results ?? []).filter { result in
                if case let .internalReference(reference) = result, let file = reference.file {
                    return file.isMusic || file.isVoice || file.mimeType.hasPrefix("audio/")
                }
                if case let .externalReference(reference) = result {
                    return reference.type == "audio" || reference.type == "voice"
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

/// Saves the song to Saved Messages (without "via @bot") and plays it at once.
func vgPlayBotResult(context: AccountContext, botId: EnginePeer.Id, result: ChatContextResult, present: @escaping (ViewController) -> Void, play: @escaping (EngineRawMessage, [EngineRawMessage]) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
    // MARK: VGRAM — item 318: a found song is kept in the music bot's own chat, not in «Избранное» (Saved Messages)
    let savedId = botId
    let correlationId = Int64.random(in: 1 ... Int64.max)
    guard let message = context.engine.messages.outgoingMessageWithChatContextResult(to: savedId, threadId: nil, botId: botId, result: result, replyToMessageId: nil, replyToStoryId: nil, hideVia: true, silentPosting: true, scheduleTime: nil, sendPaidMessageStars: nil, postpone: false, correlationId: correlationId) else {
        return
    }
    present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: ru ? "Включаю…" : "Playing…", timeout: 2.0, customUndoText: nil), action: { _ in return false }))
    let _ = (enqueueMessages(account: context.account, peerId: savedId, messages: [message])
    |> mapToSignal { ids -> Signal<[EngineRawMessage], NoError> in
        let messageIds = ids.compactMap { $0 }
        if messageIds.isEmpty {
            return .single([])
        }
        return context.engine.messages.getMessagesLoadIfNecessary(messageIds, strategy: .local)
        |> map { result -> [EngineRawMessage] in
            if case let .result(messages) = result {
                return messages
            }
            return []
        }
        |> `catch` { _ -> Signal<[EngineRawMessage], NoError> in
            return .single([])
        }
    }
    |> deliverOnMainQueue).startStandalone(next: { messages in
        if let first = messages.first {
            play(first, [first])
            // MARK: VGRAM — item 255: once it is sent, the star and the download keep the song's real id
            vgWaitSentSong(context: context, correlationId: correlationId, localId: first.id, attempt: 0)
        }
    })
}

private func vgWaitSentSong(context: AccountContext, correlationId: Int64, localId: EngineMessage.Id, attempt: Int) {
    if let realId = context.account.pendingMessageManager.synchronouslyLookupCorrelationId(correlationId: correlationId) {
        vgReplaceSongId(accountId: context.account.peerId.toInt64(), from: localId, to: realId)
        return
    }
    if attempt >= 240 {
        return
    }
    Queue.mainQueue().after(0.5, {
        vgWaitSentSong(context: context, correlationId: correlationId, localId: localId, attempt: attempt + 1)
    })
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

/// The bot's answer as a list. A tap saves the song to Saved Messages (without "via @bot") and plays it at once.
private func vgBotResultsController(context: AccountContext, bot: String, query: String, play: @escaping (EngineRawMessage, [EngineRawMessage]) -> Void) -> ViewController {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
    let savedId = context.account.peerId
    let state = Promise<(String?, [ChatContextResult], EnginePeer.Id?)>((ru ? "Ищу…" : "Searching…", [], nil))
    var current: ([ChatContextResult], EnginePeer.Id?) = ([], nil)
    var presentImpl: ((ViewController) -> Void)?

    state.set(context.engine.peers.resolvePeerByName(name: bot, referrer: nil)
    |> mapToSignal { result -> Signal<(String?, [ChatContextResult], EnginePeer.Id?), NoError> in
        guard case let .result(peer) = result else {
            return .complete()
        }
        guard let peer, case let .user(user) = peer, user.botInfo?.inlinePlaceholder != nil else {
            return .single((ru ? "@\(bot) не найден или не умеет искать inline. Укажи другого бота через «Сменить бота»." : "@\(bot) wasn't found or can't search inline. Pick another bot with Change the bot.", [], nil))
        }
        return context.engine.messages.requestChatContextResults(botId: peer.id, peerId: savedId, query: query, offset: "")
        |> map { value -> (String?, [ChatContextResult], EnginePeer.Id?) in
            let results = (value?.results.results ?? []).filter { result in
                if case let .internalReference(reference) = result, let file = reference.file {
                    return file.isMusic || file.isVoice || file.mimeType.hasPrefix("audio/")
                }
                if case let .externalReference(reference) = result {
                    return reference.type == "audio" || reference.type == "voice"
                }
                return false
            }
            return (results.isEmpty ? (ru ? "Ничего не нашлось. Попробуй по-другому написать название." : "Nothing found. Try writing the name another way.") : nil, results, peer.id)
        }
        |> `catch` { _ -> Signal<(String?, [ChatContextResult], EnginePeer.Id?), NoError> in
            return .single((ru ? "Бот не ответил. Попробуй ещё раз позже." : "The bot didn't answer. Try again later.", [], nil))
        }
    })

    let arguments = VGBotResultsArguments(open: { index in
        guard index < current.0.count, let botId = current.1 else {
            return
        }
        let result = current.0[index]
        guard let message = context.engine.messages.outgoingMessageWithChatContextResult(to: savedId, threadId: nil, botId: botId, result: result, replyToMessageId: nil, replyToStoryId: nil, hideVia: true, silentPosting: true, scheduleTime: nil, sendPaidMessageStars: nil, postpone: false, correlationId: nil) else {
            return
        }
        presentImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: ru ? "Сохраняю в Избранное и включаю…" : "Saving to Saved Messages and playing…", timeout: 2.0, customUndoText: nil), action: { _ in return false }))
        let _ = (enqueueMessages(account: context.account, peerId: savedId, messages: [message])
        |> mapToSignal { ids -> Signal<[EngineRawMessage], NoError> in
            let messageIds = ids.compactMap { $0 }
            if messageIds.isEmpty {
                return .single([])
            }
            return context.engine.messages.getMessagesLoadIfNecessary(messageIds, strategy: .local)
            |> map { result -> [EngineRawMessage] in
                if case let .result(messages) = result {
                    return messages
                }
                return []
            }
            |> `catch` { _ -> Signal<[EngineRawMessage], NoError> in
                return .single([])
            }
        }
        |> deliverOnMainQueue).startStandalone(next: { messages in
            if let first = messages.first {
                play(first, [first])
            }
        })
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, state.get())
    |> map { presentationData, value -> (ItemListControllerState, (ItemListNodeState, Any)) in
        current = (value.1, value.2)
        var entries: [VGBotResultsEntry] = []
        if let text = value.0 {
            entries.append(.info(text))
        } else {
            entries.append(.info(ru ? "Нажми на песню: она сохранится в Избранное и сразу заиграет. Потом её можно скачать и добавить в плейлист." : "Tap a song: it is saved to Saved Messages and starts playing. Then you can download it and add it to a playlist."))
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
