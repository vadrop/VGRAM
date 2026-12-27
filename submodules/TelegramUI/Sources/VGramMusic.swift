// MARK: VGRAM — "Музыка": every song from your chats in one list (Telegram's own music search, nothing new is sent
// anywhere) and your own playlists. A tap plays the song in Telegram's player with the list as its queue, so the
// next track follows by itself. Playlists are kept on this phone, per account.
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
import AsyncDisplayKit
import PhotoResources
import MusicAlbumArtResources
import UniversalMediaPlayer
import SGSettingsUI
import PeerMessagesMediaPlaylist
import AlertComponent

/// Whether the song is in «Избранное».
func vgFavoriteSongContains(accountId: Int64, messageId: EngineMessage.Id) -> Bool {
    return VGPlaylistStore.load(accountId).first?.ids.contains(VGPlaylistStore.idString(vgRealSongId(messageId))) ?? false
}

/// Temporary ids of songs sent from search, and the ids they got once sent (item 255). Kept on the phone too
/// (item 261), so a song starred while it was still being sent is found after the app restarts.
var vgSentSongIds: [EngineMessage.Id: EngineMessage.Id] = vgLoadSentSongIds()

private let vgSentSongIdsKey = "vadogram.music.sentSongIds"

private func vgLoadSentSongIds() -> [EngineMessage.Id: EngineMessage.Id] {
    var result: [EngineMessage.Id: EngineMessage.Id] = [:]
    for (key, value) in UserDefaults.standard.dictionary(forKey: vgSentSongIdsKey) as? [String: String] ?? [:] {
        if let from = VGPlaylistStore.messageId(key), let to = VGPlaylistStore.messageId(value) {
            result[from] = to
        }
    }
    return result
}

private func vgSaveSentSongIds() {
    var raw: [String: String] = [:]
    for (from, to) in vgSentSongIds.suffix(300) {
        raw[VGPlaylistStore.idString(from)] = VGPlaylistStore.idString(to)
    }
    UserDefaults.standard.set(raw, forKey: vgSentSongIdsKey)
}

func vgRealSongId(_ id: EngineMessage.Id) -> EngineMessage.Id {
    return vgSentSongIds[id] ?? id
}

/// Puts the song into «Избранное» or takes it out; returns whether it is there now.
@discardableResult
func vgFavoriteSongToggle(accountId: Int64, messageId: EngineMessage.Id) -> Bool {
    var list = VGPlaylistStore.load(accountId)
    let id = VGPlaylistStore.idString(vgRealSongId(messageId))
    guard !list.isEmpty else {
        return false
    }
    if let index = list[0].ids.firstIndex(of: id) {
        list[0].ids.remove(at: index)
        VGPlaylistStore.save(list, accountId)
        return false
    } else {
        list[0].ids.insert(id, at: 0)
        VGPlaylistStore.save(list, accountId)
        return true
    }
}

/// MARK: VGRAM — item 255: a song found by search plays right away as the message being sent, whose temporary id goes
/// away once it is sent. A star or a download tapped meanwhile kept that temporary id, so «Избранное» and «Загружено»
/// showed nothing. Once the song is sent, every place that keeps the temporary id gets the real one.
func vgReplaceSongId(accountId: Int64, from oldId: EngineMessage.Id, to newId: EngineMessage.Id) {
    vgSentSongIds[oldId] = newId
    vgSaveSentSongIds()
    let oldString = VGPlaylistStore.idString(oldId)
    let newString = VGPlaylistStore.idString(newId)
    var list = VGPlaylistStore.load(accountId)
    var changed = false
    for i in 0 ..< list.count {
        if let index = list[i].ids.firstIndex(of: oldString) {
            if list[i].ids.contains(newString) {
                list[i].ids.remove(at: index)
            } else {
                list[i].ids[index] = newString
            }
            changed = true
        }
    }
    if changed {
        VGPlaylistStore.save(list, accountId)
    }
    VGDownloads.replaceId(from: oldString, to: newString, accountId)
}

/// The account the music screens show, for sending songs added to a joint playlist (item 318).
private weak var vgMusicContext: AccountContext?

private enum VGPlaylistStore {
    static let changed = Notification.Name("vadogram.musicPlaylistsChanged")

    static func load(_ accountId: Int64) -> [VGPlaylist] {
        return VGPlaylist.load(accountId)
    }

    // Never apply an old menu selection to a different (possibly chat-linked) playlist.
    static func add(_ id: String, to index: Int, expected: VGPlaylist, context: AccountContext) -> Bool {
        let accountId = context.account.peerId.toInt64()
        var list = load(accountId)
        guard list.indices.contains(index), list[index].name == expected.name,
              list[index].isFavorites == expected.isFavorites, list[index].chatPeerId == expected.chatPeerId,
              list[index].addSong(id) else { return false }
        vgMusicContext = context
        save(list, accountId)
        return true
    }

    // Do not infer new forwards from shifted array positions when removing a playlist.
    static func remove(at index: Int, expected: VGPlaylist, _ accountId: Int64) -> Bool {
        var list = load(accountId)
        guard VGPlaylist.removeIfUnchanged(at: index, expected: expected, from: &list) else { return false }
        VGPlaylist.store(list, accountId)
        NotificationCenter.default.post(name: changed, object: nil)
        return true
    }

    static func save(_ list: [VGPlaylist], _ accountId: Int64) {
        // MARK: VGRAM — item 318: songs newly added to a joint playlist go to its chat
        if let context = vgMusicContext, context.account.peerId.toInt64() == accountId {
            let previous = load(accountId)
            for (index, playlist) in list.enumerated() {
                guard let chatPeerId = playlist.chatPeerId, chatPeerId != accountId, previous.count == list.count, previous[index].chatPeerId == chatPeerId else {
                    continue
                }
                let old = Set(previous[index].ids)
                let added = playlist.ids.filter { !old.contains($0) }.compactMap(messageId).filter { $0.peerId.toInt64() != chatPeerId && $0.namespace == Namespaces.Message.Cloud }
                if !added.isEmpty {
                    let messages: [EnqueueMessage] = added.map { .forward(source: $0, threadId: nil, grouping: .none, attributes: [], correlationId: nil) }
                    let _ = enqueueMessages(account: context.account, peerId: EnginePeer.Id(chatPeerId), messages: messages).startStandalone()
                }
            }
        }
        VGPlaylist.store(list, accountId)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static func idString(_ id: EngineMessage.Id) -> String {
        return "\(id.peerId.toInt64()):\(id.namespace):\(id.id)"
    }

    static func messageId(_ string: String) -> EngineMessage.Id? {
        let parts = string.split(separator: ":")
        guard parts.count == 3, let peer = Int64(parts[0]), let namespace = Int32(parts[1]), let id = Int32(parts[2]) else {
            return nil
        }
        return EngineMessage.Id(peerId: EnginePeer.Id(peer), namespace: namespace, id: id)
    }
}

private func vgPlaylistChanges() -> Signal<Int, NoError> {
    return Signal { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: VGPlaylistStore.changed, object: nil, queue: .main, using: { _ in
            subscriber.putNext(0)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

func vgTrackTitle(_ message: EngineRawMessage) -> (String, String) {
    for media in message.media {
        if let file = media as? TelegramMediaFile {
            for attribute in file.attributes {
                if case let .Audio(_, duration, title, performer, _) = attribute {
                    let name = (title?.isEmpty == false ? title! : (file.fileName ?? "—"))
                    let artist = performer ?? ""
                    let minutes = Int(duration) / 60
                    let seconds = Int(duration) % 60
                    let length = String(format: "%d:%02d", minutes, seconds)
                    return (artist.isEmpty ? name : artist + " — " + name, length)
                }
            }
            return (file.fileName ?? "—", "")
        }
    }
    return (message.text, "")
}

private final class VGMusicArguments {
    let openTrack: (Int) -> Void
    let openPlaylist: (Int) -> Void
    let newPlaylist: () -> Void
    let removePlaylist: () -> Void
    let shuffle: () -> Void
    let search: () -> Void
    let toggleAll: () -> Void
    let openDownloaded: () -> Void
    let botSearch: () -> Void
    let addOwnSong: () -> Void
    let downloadAll: () -> Void

    init(openTrack: @escaping (Int) -> Void, openPlaylist: @escaping (Int) -> Void, newPlaylist: @escaping () -> Void, removePlaylist: @escaping () -> Void, shuffle: @escaping () -> Void, search: @escaping () -> Void, toggleAll: @escaping () -> Void, openDownloaded: @escaping () -> Void = {}, botSearch: @escaping () -> Void = {}, addOwnSong: @escaping () -> Void = {}, downloadAll: @escaping () -> Void = {}) {
        self.toggleAll = toggleAll
        self.openDownloaded = openDownloaded
        self.botSearch = botSearch
        self.addOwnSong = addOwnSong
        self.downloadAll = downloadAll
        self.openTrack = openTrack
        self.openPlaylist = openPlaylist
        self.newPlaylist = newPlaylist
        self.removePlaylist = removePlaylist
        self.shuffle = shuffle
        self.search = search
    }
}

private enum VGMusicEntry: ItemListNodeEntry {
    case header(Int, String)
    case playlist(Int, String, String)
    case newPlaylist(String)
    case search(String)
    case track(Int, String, String)
    case shuffle(String)
    case info(Int, String)
    case removePlaylist(String)
    case toggleAll(String) // MARK: VGRAM — show or fold the songs from all chats (item 143)
    // MARK: VGRAM — library like Apple Music (items 177-179)
    case downloaded(String, String)
    case botSearch(String)
    case addOwnSong(String)
    case downloadAll(String)

    var section: ItemListSectionId {
        switch self {
        case let .header(section, _), let .info(section, _):
            return Int32(section)
        case .playlist, .newPlaylist, .search, .downloaded, .botSearch, .addOwnSong:
            return 0
        case .track, .shuffle, .toggleAll, .downloadAll:
            return 1
        case .removePlaylist:
            return 3
        }
    }

    var stableId: Int {
        switch self {
        case let .header(section, _):
            return section * 100000
        case let .playlist(index, _, _):
            return 10 + index
        case .newPlaylist:
            return 9000
        case .search:
            return 1
        case .botSearch:
            return 2
        case .addOwnSong:
            return 3
        case .downloaded:
            return 4
        case .downloadAll:
            return 100003
        case .toggleAll:
            return 100001
        case .shuffle:
            return 100002
        case let .track(index, _, _):
            return 100000 + 10 + index
        case let .info(section, _):
            return section * 100000 + 99999
        case .removePlaylist:
            return 300001
        }
    }

    static func <(lhs: VGMusicEntry, rhs: VGMusicEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    static func ==(lhs: VGMusicEntry, rhs: VGMusicEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.header(l1, l2), .header(r1, r2)), let (.info(l1, l2), .info(r1, r2)):
            return l1 == r1 && l2 == r2
        case let (.playlist(l1, l2, l3), .playlist(r1, r2, r3)), let (.track(l1, l2, l3), .track(r1, r2, r3)):
            return l1 == r1 && l2 == r2 && l3 == r3
        case let (.newPlaylist(l), .newPlaylist(r)), let (.removePlaylist(l), .removePlaylist(r)), let (.shuffle(l), .shuffle(r)), let (.search(l), .search(r)), let (.toggleAll(l), .toggleAll(r)):
            return l == r
        case let (.botSearch(l), .botSearch(r)), let (.addOwnSong(l), .addOwnSong(r)), let (.downloadAll(l), .downloadAll(r)):
            return l == r
        case let (.downloaded(l1, l2), .downloaded(r1, r2)):
            return l1 == r1 && l2 == r2
        default:
            return false
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGMusicArguments
        switch self {
        case let .header(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .playlist(index, name, count):
            return ItemListDisclosureItem(presentationData: presentationData, icon: UIImage(systemName: index == 0 ? "star.fill" : "music.note.list")?.withTintColor(presentationData.theme.list.itemAccentColor, renderingMode: .alwaysOriginal), title: name, label: count, sectionId: self.section, style: .blocks, action: {
                arguments.openPlaylist(index)
            })
        case let .newPlaylist(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.newPlaylist()
            })
        case let .track(index, title, length):
            return ItemListDisclosureItem(presentationData: presentationData, icon: UIImage(systemName: "music.note")?.withTintColor(presentationData.theme.list.itemPrimaryTextColor, renderingMode: .alwaysOriginal), title: title, label: length, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.openTrack(index)
            })
        case let .info(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .search(text):
            return ItemListDisclosureItem(presentationData: presentationData, icon: UIImage(systemName: "magnifyingglass")?.withTintColor(presentationData.theme.list.itemAccentColor, renderingMode: .alwaysOriginal), title: text, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.search()
            })
        case let .shuffle(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.shuffle()
            })
        case let .toggleAll(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.toggleAll()
            })
        case let .downloaded(text, count):
            return ItemListDisclosureItem(presentationData: presentationData, icon: UIImage(systemName: "arrow.down.circle.fill")?.withTintColor(presentationData.theme.list.itemAccentColor, renderingMode: .alwaysOriginal), title: text, label: count, sectionId: self.section, style: .blocks, action: {
                arguments.openDownloaded()
            })
        case let .botSearch(text):
            return ItemListDisclosureItem(presentationData: presentationData, icon: UIImage(systemName: "magnifyingglass.circle.fill")?.withTintColor(presentationData.theme.list.itemAccentColor, renderingMode: .alwaysOriginal), title: text, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.botSearch()
            })
        case let .addOwnSong(text):
            return ItemListDisclosureItem(presentationData: presentationData, icon: UIImage(systemName: "plus.circle.fill")?.withTintColor(presentationData.theme.list.itemAccentColor, renderingMode: .alwaysOriginal), title: text, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.addOwnSong()
            })
        case let .downloadAll(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.downloadAll()
            })
        case let .removePlaylist(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.removePlaylist()
            })
        }
    }
}

/// Plays `message` in Telegram's music player with `queue` as the playlist.
private func vgPlayTrack(context: AccountContext, message: EngineRawMessage, queue: [EngineRawMessage], navigationController: NavigationController?, present: @escaping (ViewController) -> Void) {
    if let room = VGDuet.session(context), room.accepted {
        guard VGDuet.track(message) != nil else { vgDuetNotice(context,"Вместе можно слушать только доступные музыкальные треки"); return }
        vgDuetOptions(room,[message],title:vgTrackTitle(message).0,playlist:false,present:present,done:{ [weak room] in room?.presentPanel() })
        return
    }
    // Downloaded songs come back into Telegram's cache from the saved copy if it was cleaned
    VGDownloads.restoreIfNeeded(context: context, messageIds: queue.map { VGPlaylistStore.idString($0.id) })
    let _ = context.sharedContext.openChatMessage(OpenChatMessageParams(context: context, chatLocation: .peer(id: message.id.peerId), chatFilterTag: nil, chatLocationContextHolder: nil, message: message, standalone: false, reverseMessageGalleryOrder: false, navigationController: navigationController, dismissInput: {}, present: { c, _, _ in
        present(c)
    }, transitionNode: { _, _, _ in
        return nil
    }, addToTransitionSurface: { _ in
    }, openUrl: { _ in
    }, openPeer: { _, _ in
    }, callPeer: { _, _ in
    }, openConferenceCall: { _ in
    }, enqueueMessage: { _ in
    }, sendSticker: nil, sendEmoji: nil, setupTemporaryHiddenMedia: { _, _, _ in
    }, chatAvatarHiddenMedia: { _, _ in
    }, playlistLocation: .custom(messages: .single((queue, Int32(queue.count), false)), canReorder: false, at: message.id, loadMore: nil, hidePanel: false)))
}

/// The list of songs (all, or one playlist when `playlistIndex` is set).
private func vgMusicController(context: AccountContext, playlistIndex: Int?, query: String = "", downloaded: Bool = false, allSongs: Bool = false, playlistsOnly: Bool = false) -> ViewController {
    let accountId = context.account.peerId.toInt64()
    var presentImpl: ((ViewController) -> Void)?
    var pushImpl: ((ViewController) -> Void)?
    var popImpl: (() -> Void)?
    var navigationImpl: (() -> NavigationController?)?
    var hostImpl: (() -> UIViewController?)?
    var currentTracks: [EngineRawMessage] = []
    var displayedPlaylist: VGPlaylist?

    let tracksPromise = Promise<[EngineRawMessage]>([])
    if downloaded {
        // MARK: VGRAM — "Загружено": read from the phone only, so it works without the network
        tracksPromise.set(vgDownloadChanges()
        |> mapToSignal { _ -> Signal<[EngineRawMessage], NoError> in
            let ids = VGDownloads.load(accountId).compactMap { VGPlaylistStore.messageId($0.id) }
            return vgMessagesByIds(context: context, ids: ids, localOnly: true)
        })
    } else if let playlistIndex {
        tracksPromise.set(vgPlaylistChanges()
        |> mapToSignal { _ -> Signal<[EngineRawMessage], NoError> in
            let current = (VGPlaylistStore.load(accountId)[safe: playlistIndex]?.ids ?? []).compactMap(VGPlaylistStore.messageId)
            // MARK: VGRAM — an empty playlist («Избранное» with no songs) closed the app: Telegram's loader reads the
            // first id without checking (item 225)
            if current.isEmpty {
                return .single([])
            }
            // MARK: VGRAM — item 261: chat by chat, so one song that can't load doesn't empty the playlist
            return vgMessagesByIds(context: context, ids: current, localOnly: false)
        })
    } else {
        let ru = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")
        tracksPromise.set(vgLibrarySongs(context: context, ru: ru)
        |> map { songs -> [EngineRawMessage] in
            return songs.filter { query.isEmpty || vgSearchKey($0.artist + " " + $0.title).contains(vgSearchKey(query)) }.map { $0.message }
        })
    }

    let addToPlaylist: (EngineRawMessage) -> Void = { message in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "Добавить в плейлист" : "Add to playlist")]
        for (index, playlist) in VGPlaylistStore.load(accountId).enumerated() {
            items.append(ActionSheetButtonItem(title: playlist.displayName(ru: ru), action: { [weak sheet] in
                sheet?.dismissAnimated()
                let id = VGPlaylistStore.idString(message.id)
                _ = VGPlaylistStore.add(id, to: index, expected: playlist, context: context)
            }))
        }
        items.append(ActionSheetButtonItem(title: ru ? "Новый плейлист…" : "New playlist…", action: { [weak sheet] in
            sheet?.dismissAnimated()
            presentImpl?(promptController(context: context, text: ru ? "Название плейлиста" : "Playlist name", value: nil, characterLimit: 60, apply: { value in
                guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                    return
                }
                var list = VGPlaylistStore.load(accountId)
                list.append(VGPlaylist(name: name, ids: [VGPlaylistStore.idString(message.id)]))
                VGPlaylistStore.save(list, accountId)
            }))
        }))
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak sheet] in
            sheet?.dismissAnimated()
        })])])
        presentImpl?(sheet)
    }

    let arguments = VGMusicArguments(openTrack: { index in
        guard index < currentTracks.count else {
            return
        }
        let message = currentTracks[index]
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: vgTrackTitle(message).0)]
        items.append(ActionSheetButtonItem(title: ru ? "Играть" : "Play", action: { [weak sheet] in
            sheet?.dismissAnimated()
            vgPlayTrack(context: context, message: message, queue: currentTracks, navigationController: navigationImpl?(), present: { c in
                presentImpl?(c)
            })
        }))
        items += vgRoomMusicActions(context: context, message: message, sheet: sheet, navigation: navigationImpl?(), ru: ru, present: { c in presentImpl?(c) })
        let trackId = VGPlaylistStore.idString(message.id)
        if VGDownloads.isDownloaded(trackId, accountId) {
            items.append(ActionSheetButtonItem(title: ru ? "Удалить из загруженных" : "Remove download", color: .destructive, action: { [weak sheet] in
                sheet?.dismissAnimated()
                VGDownloads.remove(id: trackId, accountId)
            }))
        } else if !VGDownloads.isInProgress(trackId) {
            items.append(ActionSheetButtonItem(title: ru ? "Скачать" : "Download", action: { [weak sheet] in
                sheet?.dismissAnimated()
                vgDownloadWithToast(context: context, message: message, present: { c in
                    presentImpl?(c)
                })
            }))
        }
        items.append(ActionSheetButtonItem(title: ru ? "Сменить обложку" : "Change the cover", action: { [weak sheet] in
            sheet?.dismissAnimated()
            if let file = message.media.first(where: { $0 is TelegramMediaFile }) as? TelegramMediaFile, let host = hostImpl?() {
                vgPickCover(from: host, fileId: file.fileId.id, accountId: accountId)
            }
        }))
        if VGCustomCovers.cover(fileId: (message.media.first(where: { $0 is TelegramMediaFile }) as? TelegramMediaFile)?.fileId.id ?? 0, accountId) != nil {
            items.append(ActionSheetButtonItem(title: ru ? "Вернуть обложку песни" : "Restore the song's cover", action: { [weak sheet] in
                sheet?.dismissAnimated()
                if let file = message.media.first(where: { $0 is TelegramMediaFile }) as? TelegramMediaFile {
                    VGCustomCovers.remove(fileId: file.fileId.id, accountId)
                }
            }))
        }
        items.append(ActionSheetButtonItem(title: ru ? "Добавить в плейлист" : "Add to playlist", action: { [weak sheet] in
            sheet?.dismissAnimated()
            addToPlaylist(message)
        }))
        if let playlistIndex, let expected = VGPlaylistStore.load(accountId)[safe: playlistIndex] {
            items.append(ActionSheetButtonItem(title: ru ? "Убрать из плейлиста" : "Remove from playlist", color: .destructive, action: { [weak sheet] in
                sheet?.dismissAnimated()
                var list = VGPlaylistStore.load(accountId)
                if list[safe: playlistIndex] == expected {
                    list[playlistIndex].ids.removeAll(where: { $0 == VGPlaylistStore.idString(message.id) })
                    VGPlaylistStore.save(list, accountId)
                }
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak sheet] in
            sheet?.dismissAnimated()
        })])])
        presentImpl?(sheet)
    }, openPlaylist: { index in
        pushImpl?(vgMusicController(context: context, playlistIndex: index))
    }, newPlaylist: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        presentImpl?(promptController(context: context, text: ru ? "Название плейлиста" : "Playlist name", value: nil, characterLimit: 60, apply: { value in
            guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return
            }
            var list = VGPlaylistStore.load(accountId)
            list.append(VGPlaylist(name: name, ids: []))
            VGPlaylistStore.save(list, accountId)
        }))
    }, removePlaylist: {
        guard let playlistIndex, let expected = displayedPlaylist else { return }
        if VGPlaylistStore.remove(at: playlistIndex, expected: expected, accountId) { popImpl?() }
    }, shuffle: {
        // MARK: VGRAM — the whole list in random order, starting now
        let queue = currentTracks.shuffled()
        guard let first = queue.first else {
            return
        }
        vgPlayTrack(context: context, message: first, queue: queue, navigationController: navigationImpl?(), present: { c in
            presentImpl?(c)
        })
    }, search: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        presentImpl?(promptController(context: context, text: ru ? "Название песни или исполнитель" : "Song or artist", value: nil, characterLimit: 100, apply: { value in
            guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                return
            }
            pushImpl?(vgMusicController(context: context, playlistIndex: nil, query: text))
        }))
    }, toggleAll: {
        let collapsed = (UserDefaults.standard.object(forKey: "vadogram.musicAllCollapsed") as? Bool) ?? true
        UserDefaults.standard.set(!collapsed, forKey: "vadogram.musicAllCollapsed")
        NotificationCenter.default.post(name: VGPlaylistStore.changed, object: nil)
    }, openDownloaded: {
        pushImpl?(vgMusicController(context: context, playlistIndex: nil, downloaded: true))
    }, botSearch: {
        vgBotMusicSearch(context: context, present: { c in
            presentImpl?(c)
        }, push: { c in
            pushImpl?(c)
        }, play: { message, queue in
            vgPlayTrack(context: context, message: message, queue: queue, navigationController: navigationImpl?(), present: { c in
                presentImpl?(c)
            })
        })
    }, addOwnSong: {
        if let host = hostImpl?() {
            vgPickOwnSongs(from: host, context: context, present: { c in
                presentImpl?(c)
            })
        }
    }, downloadAll: {
        for message in currentTracks {
            VGDownloads.download(context: context, message: message, completion: { _ in })
        }
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, tracksPromise.get(), vgPlaylistChanges(), vgDownloadChanges())
    |> map { presentationData, tracks, _, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        currentTracks = tracks
        var entries: [VGMusicEntry] = []
        let playlists = VGPlaylistStore.load(accountId)
        displayedPlaylist = playlistIndex.flatMap { playlists[safe: $0] }
        if playlistsOnly {
            // MARK: VGRAM — the "Плейлисты" page of the library (item 195)
            for (index, playlist) in playlists.enumerated() {
                entries.append(.playlist(index, playlist.displayName(ru: ru), "\(playlist.ids.count)"))
            }
            entries.append(.newPlaylist(ru ? "Новый плейлист" : "New playlist"))
            let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(ru ? "Плейлисты" : "Playlists"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
            let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
            return (controllerState, (listState, arguments))
        }
        if playlistIndex == nil && query.isEmpty && !downloaded && !allSongs {
            entries.append(.search(ru ? "Найти в моих чатах" : "Find in my chats"))
            entries.append(.botSearch(ru ? "Поиск музыки" : "Search music"))
            entries.append(.addOwnSong(ru ? "Добавить свою песню" : "Add my own song"))
            entries.append(.downloaded(ru ? "Загружено" : "Downloaded", "\(VGDownloads.load(accountId).count)"))
            entries.append(.header(0, ru ? "ПЛЕЙЛИСТЫ" : "PLAYLISTS"))
            for (index, playlist) in playlists.enumerated() {
                entries.append(.playlist(index, playlist.displayName(ru: ru), "\(playlist.ids.count)"))
            }
            entries.append(.newPlaylist(ru ? "Новый плейлист" : "New playlist"))
        }
        entries.append(.header(1, (playlistIndex == nil && !downloaded && !allSongs) ? (ru ? "ВСЯ МУЗЫКА ИЗ ЧАТОВ" : "ALL MUSIC FROM CHATS") : (ru ? "ПЕСНИ" : "SONGS")))
        // MARK: VGRAM — on the main music screen the songs from all chats are folded by default (item 143)
        let foldable = playlistIndex == nil && query.isEmpty && !downloaded && !allSongs
        let collapsed = foldable && ((UserDefaults.standard.object(forKey: "vadogram.musicAllCollapsed") as? Bool) ?? true)
        if foldable && !tracks.isEmpty {
            entries.append(.toggleAll(collapsed ? (ru ? "▸ Показать песни (\(tracks.count))" : "▸ Show songs (\(tracks.count))") : (ru ? "▾ Свернуть" : "▾ Fold")))
        }
        if !collapsed {
            if tracks.count > 1 {
                entries.append(.shuffle(ru ? "🔀 Перемешать и играть" : "🔀 Shuffle and play"))
            }
            if playlistIndex != nil, tracks.contains(where: { !VGDownloads.isDownloaded(VGPlaylistStore.idString($0.id), accountId) }) {
                entries.append(.downloadAll(ru ? "⬇︎ Скачать весь плейлист" : "⬇︎ Download the playlist"))
            }
            for (index, track) in tracks.enumerated() {
                let (title, length) = vgTrackTitle(track)
                let trackId = VGPlaylistStore.idString(track.id)
                let mark = VGDownloads.isDownloaded(trackId, accountId) ? "✓ " : (VGDownloads.isInProgress(trackId) ? "⏳ " : "")
                entries.append(.track(index, mark + title, length))
            }
        }
        if downloaded {
            let size = ByteCountFormatter.string(fromByteCount: VGDownloads.totalSize(accountId), countStyle: .file)
            entries.append(.info(2, tracks.isEmpty ? (ru ? "Здесь будут песни, которые ты скачал: нажми на песню и выбери «Скачать». Они играют без интернета, вместе с текстом, обложкой и вибрацией." : "Songs you download appear here: tap a song and pick Download. They play offline, with lyrics, cover and vibration.") : (ru ? "Скачано на телефон: \(size). Играют без интернета, вместе с текстом, обложкой и вибрацией." : "Kept on the phone: \(size). They play offline, with lyrics, cover and vibration.")))
        } else {
        if tracks.isEmpty {
            entries.append(.info(2, ru ? "Песен пока нет. Песни из любых чатов добавляются в плейлист через нажатие на песню." : "No songs yet. Tap a song to add it to a playlist."))
        }
        }
        if let playlistIndex, !(playlists[safe: playlistIndex]?.isFavorites ?? false) {
            entries.append(.removePlaylist(ru ? "Удалить плейлист" : "Delete playlist"))
        }
        let title: String
        if downloaded {
            title = ru ? "Загружено" : "Downloaded"
        } else if let playlistIndex {
            title = playlists[safe: playlistIndex]?.displayName(ru: ru) ?? (ru ? "Плейлист" : "Playlist")
        } else if !query.isEmpty {
            title = query
        } else if allSongs {
            title = ru ? "Песни" : "Songs"
        } else {
            title = ru ? "Музыка" : "Music"
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    pushImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    popImpl = { [weak controller] in
        let _ = controller?.navigationController?.popViewController(animated: true)
    }
    navigationImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    hostImpl = { [weak controller] in
        return controller
    }
    return controller
}

func vgMusicRootController(context: AccountContext) -> ViewController {
    return VGMusicLibraryController(context: context)
}

// MARK: VGRAM — the same screen as a tab of the bottom bar, the leftmost one (item 142, a switch in the menu)
func vgMakeMusicTabController(context: AccountContext) -> ViewController {
    let controller = VGMusicLibraryController(context: context, isTab: true)
    let ru = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")
    controller.tabBarItem.title = ru ? "Музыка" : "Music"
    let icon = UIImage(systemName: "music.note", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22.0, weight: .semibold))?.withRenderingMode(.alwaysTemplate)
    controller.tabBarItem.image = icon
    controller.tabBarItem.selectedImage = icon
    return controller
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        return index >= 0 && index < self.count ? self[index] : nil
    }
}

// MARK: VGRAM — "Add to playlist" in the message menu of a song
func vgPresentAddToPlaylist(context: AccountContext, messageId: EngineMessage.Id, present: @escaping (ViewController) -> Void) {
    let accountId = context.account.peerId.toInt64()
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
    let id = VGPlaylistStore.idString(vgRealSongId(messageId))
    let sheet = ActionSheetController(presentationData: presentationData)
    var items: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "Добавить в плейлист" : "Add to playlist")]
    for (index, playlist) in VGPlaylistStore.load(accountId).enumerated() {
        items.append(ActionSheetButtonItem(title: playlist.destinationTitle(ru: ru) + (playlist.ids.contains(id) ? " ✓" : ""), action: { [weak sheet] in
            sheet?.dismissAnimated()
            _ = VGPlaylistStore.add(id, to: index, expected: playlist, context: context)
        }))
    }
    items.append(ActionSheetButtonItem(title: ru ? "Новый плейлист…" : "New playlist…", action: { [weak sheet] in
        sheet?.dismissAnimated()
        present(promptController(context: context, text: ru ? "Название плейлиста" : "Playlist name", value: nil, characterLimit: 60, apply: { value in
            guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return
            }
            var list = VGPlaylistStore.load(accountId)
            list.append(VGPlaylist(name: name, ids: [id]))
            VGPlaylistStore.save(list, accountId)
        }))
    }))
    sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak sheet] in
        sheet?.dismissAnimated()
    })])])
    present(sheet)
}

private extension VGPlaylist {
    func destinationTitle(ru: Bool) -> String {
        let suffix = chatPeerId == nil ? "" : (ru ? " · с отправкой в чат" : " · shared to chat")
        return displayName(ru: ru) + suffix
    }
}

// The full-screen player is a UIKit modal. Keep its playlist menu on that same controller.
func vgPlayerPlaylistMenu(context: AccountContext, message: EngineRawMessage, host: UIViewController, ru: Bool, feedback: @escaping (String) -> Void) -> UIMenu {
    let accountId = context.account.peerId.toInt64()
    let id = VGPlaylistStore.idString(vgRealSongId(message.id))
    let create = UIAction(title: ru ? "Новый плейлист…" : "New playlist…", image: UIImage(systemName: "plus")) { [weak host] _ in
        guard let host else { return }
        let alert = UIAlertController(title: ru ? "Новый плейлист" : "New playlist", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = ru ? "Название плейлиста" : "Playlist name" }
        alert.addAction(UIAlertAction(title: ru ? "Отмена" : "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: ru ? "Создать" : "Create", style: .default) { [weak alert] _ in
            guard let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return }
            var list = VGPlaylistStore.load(accountId)
            list.append(VGPlaylist(name: String(name.prefix(60)), ids: [id]))
            VGPlaylistStore.save(list, accountId)
            feedback(name)
        })
        host.present(alert, animated: true)
    }
    var choices: [UIMenuElement] = [create]
    for (index, playlist) in VGPlaylistStore.load(accountId).enumerated() {
        let included = playlist.ids.contains(id)
        let image = UIImage(systemName: playlist.isFavorites ? "star" : "music.note.list")
        let action = UIAction(title: playlist.destinationTitle(ru: ru), image: image, attributes: included ? .disabled : [], state: included ? .on : .off) { _ in
            if VGPlaylistStore.add(id, to: index, expected: playlist, context: context) {
                feedback(playlist.displayName(ru: ru))
            }
        }
        choices.append(action)
    }
    return UIMenu(title: ru ? "Добавить в плейлист" : "Add to playlist", image: UIImage(systemName: "text.badge.plus"), identifier: UIMenu.Identifier("VGRAM.Player.AddToPlaylist"), children: choices)
}

func vgStartTogether(context: AccountContext, message: EngineRawMessage? = nil) {
    if let room = VGDuet.session(context) { room.presentPanel(); return }
    if let message {
        vgDuetInvite(context, songs: [message], title: vgTrackTitle(message).0)
        return
    }
    context.sharedContext.presentGlobalController(VGDuetPicker(context, .library), nil)
}

// MARK: VGRAM — the music section looks like Apple Music's Library (item 195): a large title with search and add
// buttons, rows with icons (Playlists, Artists, Songs, Downloaded), a row of big playlist cards with
// «Избранное» first, a grid of recently added songs with their covers, and a glass mini-player over the tab bar.


private func vgMessageFile(_ message: EngineRawMessage) -> TelegramMediaFile? {
    for media in message.media {
        if let file = media as? TelegramMediaFile {
            return file
        }
    }
    return nil
}

private func vgMessageTitleArtist(_ message: EngineRawMessage) -> (String, String) {
    guard let file = vgMessageFile(message) else {
        return (message.text, "")
    }
    for attribute in file.attributes {
        if case let .Audio(_, _, title, performer, _) = attribute {
            return ((title?.isEmpty == false ? title! : (file.fileName ?? "—")), performer ?? "")
        }
    }
    return (file.fileName ?? "—", "")
}

/// The cover of a song: the one the user picked, the saved one, or the song's own / found album art.
// MARK: VGRAM — covers are made once and kept in memory while the app runs (item 218), so scrolling doesn't redraw them
// Each account/file has its own bucket. A late callback can only populate the
// bucket it started with; replacing artwork evicts that bucket for every size.
private typealias VGArtworkBucket = NSCache<NSNumber, UIImage>
private let vgArtworkBuckets: NSCache<NSString, VGArtworkBucket> = {
    let cache = NSCache<NSString, VGArtworkBucket>()
    cache.countLimit = 100
    return cache
}()
private let vgArtworkLock = NSLock()

private func vgArtworkBucket(accountId: Int64, fileId: Int64) -> VGArtworkBucket {
    let key = "\(accountId):\(fileId)" as NSString
    vgArtworkLock.lock()
    defer { vgArtworkLock.unlock() }
    if let existing = vgArtworkBuckets.object(forKey: key) { return existing }
    let bucket = VGArtworkBucket()
    bucket.countLimit = 4
    vgArtworkBuckets.setObject(bucket, forKey: key)
    return bucket
}

func vgInvalidateSongCover(accountId: Int64, fileId: Int64) {
    vgArtworkLock.lock()
    defer { vgArtworkLock.unlock() }
    vgArtworkBuckets.removeObject(forKey: "\(accountId):\(fileId)" as NSString)
}

func vgSongCover(context: AccountContext, message: EngineRawMessage, size: CGFloat) -> Signal<UIImage?, NoError> {
    guard let file = vgMessageFile(message) else { return .single(nil) }
    let bucket = vgArtworkBucket(accountId: context.account.peerId.toInt64(), fileId: file.fileId.id)
    let key = NSNumber(value: Double(size))
    if let cached = bucket.object(forKey: key) { return .single(cached) }
    return vgSongCoverUncached(context: context, message: message, file: file, size: size)
    |> map { image -> UIImage? in
        if let image { bucket.setObject(image, forKey: key) }
        return image
    }
}

private func vgSongCoverUncached(context: AccountContext, message: EngineRawMessage, file: TelegramMediaFile, size: CGFloat) -> Signal<UIImage?, NoError> {
    let accountId = context.account.peerId.toInt64()
    if let custom = VGCustomCovers.cover(fileId: file.fileId.id, accountId) {
        return .single(custom)
    }
    if let saved = VGDownloads.cover(fileId: file.fileId.id, accountId) {
        return .single(saved)
    }
    let (title, artist) = vgMessageTitleArtist(message)
    let reference = FileMediaReference.message(message: MessageReference(message), media: file)
    let albumArt = SharedMediaPlaybackAlbumArt(thumbnailResource: ExternalMusicAlbumArtResource(file: reference, title: title, performer: artist, isThumbnail: true), fullSizeResource: ExternalMusicAlbumArtResource(file: reference, title: title, performer: artist, isThumbnail: false))
    return playerAlbumArt(engine: context.engine, fileReference: reference, albumArt: albumArt, thumbnail: false, drawPlaceholderWhenEmpty: false)
    |> map { generator -> UIImage? in
        let imageSize = CGSize(width: size, height: size)
        return generator(TransformImageArguments(corners: ImageCorners(), imageSize: imageSize, boundingSize: imageSize, intrinsicInsets: .zero))?.generateImage()
    }
}

private let vgNotes = NSCache<NSString, UIImage>()
func vgCrystalNote(_ side: CGFloat) -> UIImage? {
    let key = "\(VGQuartz.color):\(side)" as NSString
    if let cached = vgNotes.object(forKey: key) { return cached }
    guard let note = UIImage(systemName: "music.note", withConfiguration: UIImage.SymbolConfiguration(pointSize: side * 0.78, weight: .black)) else { return nil }
    let size = CGSize(width: side, height: side)
    let image = UIGraphicsImageRenderer(size: size).image { renderer in
        let c = renderer.cgContext
        let accent = VGQuartz.tint(VGQuartz.color, dark: true)
        let shade = VGQuartz.tint(VGQuartz.color, dark: false)
        let scale = 0.87 * side / max(note.size.width, note.size.height)
        let frame = CGRect(x:(side - note.size.width * scale)/2, y:(side - note.size.height * scale)/2, width:note.size.width * scale, height:note.size.height * scale)
        c.setShadow(offset:.zero, blur:side * 0.06, color:shade.cgColor)
        note.withTintColor(.white, renderingMode:.alwaysOriginal).draw(in:frame)
        c.setShadow(offset:.zero, blur:0, color:nil)
        c.setBlendMode(.sourceAtop)
        let stops = [UIColor.white.cgColor, shade.cgColor, accent.cgColor, UIColor.white.cgColor, shade.cgColor, accent.cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors:stops, locations:nil) {
            c.drawLinearGradient(gradient, start:.zero, end:CGPoint(x:side * 0.58, y:side), options:.drawsAfterEndLocation)
        }
        c.scaleBy(x:side, y:side)
        for i in 0..<7 {
            let y = CGFloat(i) / 7
            c.move(to:CGPoint(x:0.04,y:y))
            c.addLine(to:CGPoint(x:0.9,y:y - 0.19))
            c.addLine(to:CGPoint(x:0.56,y:y + 0.16))
            c.closePath()
            c.setFillColor((i % 2 == 0 ? UIColor.white : shade).withAlphaComponent(0.47).cgColor)
            c.setStrokeColor(UIColor.white.withAlphaComponent(0.75).cgColor)
            c.setLineWidth(0.008)
            c.drawPath(using:.fillStroke)
        }
    }.withRenderingMode(.alwaysOriginal)
    vgNotes.countLimit = 24
    vgNotes.setObject(image, forKey: key)
    return image
}

private func vgGradientImage(seed: String, size: CGSize) -> UIImage {
    var hash: UInt32 = 5381
    for scalar in seed.unicodeScalars {
        hash = (hash &* 33) &+ scalar.value
    }
    let hue = CGFloat(hash % 360) / 360.0
    let first = VGQuartz.enabled ? VGQuartz.tint(VGQuartz.color, dark:true) : UIColor(hue: hue, saturation: 0.65, brightness: 0.85, alpha: 1.0)
    let second = VGQuartz.enabled ? VGQuartz.tint(VGQuartz.color, dark:false) : UIColor(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1.0), saturation: 0.75, brightness: 0.45, alpha: 1.0)
    return UIGraphicsImageRenderer(size: size).image { context in
        let colors = [first.cgColor, second.cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        }
    }
}

private final class VGLibraryRowCell: UICollectionViewCell {
    let stone = VGQuartz()
    var night = true
    let highlight = UIView()
    let icon = UIImageView()
    let label = UILabel()
    let chevron = UIImageView()
    let separator = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.icon.contentMode = .scaleAspectFit
        self.contentView.layer.cornerCurve = .continuous
        self.contentView.layer.cornerRadius = 22
        self.contentView.layer.borderWidth = 0.6
        self.contentView.clipsToBounds = true
        self.icon.layer.cornerCurve = .continuous
        self.icon.layer.cornerRadius = 12
        self.icon.contentMode = .center
        self.label.adjustsFontSizeToFitWidth = true
        self.label.minimumScaleFactor = 0.74
        self.separator.isHidden = true
        self.isAccessibilityElement = true
        self.accessibilityTraits = .button
        self.label.font = .systemFont(ofSize: 17.0, weight: .semibold)
        self.chevron.image = UIImage(systemName: "arrow.up.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14.0, weight: .semibold))
        self.chevron.contentMode = .center
        self.highlight.layer.cornerRadius = 12.0
        self.highlight.layer.cornerCurve = .continuous
        self.highlight.alpha = 0.0
        for view in [self.highlight, self.icon, self.label, self.chevron, self.separator] as [UIView] {
            self.contentView.addSubview(view)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = self.contentView.bounds
        stone.attach(contentView.layer,size:bounds.size,radius:22,dark:night,weight:1.2)
        self.icon.frame = CGRect(x:13,y:11,width:36,height:36)
        self.label.frame = CGRect(x:14,y:bounds.height-36,width:max(1,bounds.width-24),height:25)
        self.chevron.frame = CGRect(x:bounds.width-35,y:15,width:24,height:24)
        self.highlight.frame = bounds
    }

    // MARK: VGRAM — a pressed row lights up and gives a soft click, like Apple Music's (item 217)
    override var isHighlighted: Bool {
        didSet {
            if self.isHighlighted {
                self.highlight.alpha = 1.0
            } else {
                UIView.animate(withDuration: 0.3, delay: 0.0, options: [.allowUserInteraction], animations: {
                    self.highlight.alpha = 0.0
                })
            }
        }
    }

    func flash() {
        self.highlight.alpha = 1.0
        UIView.animate(withDuration: 0.35, delay: 0.12, options: [.allowUserInteraction], animations: {
            self.highlight.alpha = 0.0
        })
    }
}

private final class VGLibraryCoverCell: UICollectionViewCell {
    private let coverStone = VGQuartz()
    let cover = UIImageView()
    let title = UILabel()
    let subtitle = UILabel()
    let glyph = UIImageView()
    var disposable: Disposable?
    var token: String = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.cover.contentMode = .scaleAspectFill
        self.cover.clipsToBounds = true
        self.cover.layer.cornerRadius = 19
        self.layer.shadowOpacity = 0.13
        self.layer.shadowRadius = 10
        self.layer.shadowOffset = CGSize(width:0,height:5)
        self.cover.layer.cornerCurve = .continuous
        self.glyph.contentMode = .center
        self.title.font = .systemFont(ofSize: 16.0, weight: .semibold)
        self.subtitle.font = .systemFont(ofSize: 13.0, weight: .regular)
        for view in [self.cover, self.glyph, self.title, self.subtitle] as [UIView] {
            self.contentView.addSubview(view)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.disposable?.dispose()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        self.disposable?.dispose()
        self.disposable = nil
        self.cover.image = nil
        self.glyph.image = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = self.contentView.bounds.width
        self.cover.frame = CGRect(x: 0.0, y: 0.0, width: width, height: width)
        self.layer.shadowPath = UIBezierPath(roundedRect:self.cover.frame,cornerRadius:19).cgPath
        self.coverStone.attach(self.cover.layer, size:self.cover.bounds.size, radius:self.cover.layer.cornerRadius, dark:self.traitCollection.userInterfaceStyle == .dark, surface:.media)
        self.coverStone.layer.zPosition = 1
        self.glyph.frame = self.cover.frame
        self.title.frame = CGRect(x: 0.0, y: width + 6.0, width: width, height: 19.0)
        self.subtitle.frame = CGRect(x: 0.0, y: width + 25.0, width: width, height: 19.0)
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.15, animations: {
                self.contentView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity
            })
        }
    }
}

private final class VGLibraryTitleView: UICollectionReusableView {
    let label = UILabel()
    let chevron = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.label.font = .systemFont(ofSize: 22.0, weight: .bold)
        self.addSubview(self.label)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.label.frame = CGRect(x: 0.0, y: self.bounds.height - 30.0, width: self.bounds.width, height: 28.0)
    }
}

private final class VGLibraryHeaderView: UICollectionReusableView {
    let title = UILabel()
    let searchButton = UIButton(type: .system)
    let addButton = UIButton(type: .system)
    private let pillStone = VGQuartz()
    let pill = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.title.font = .systemFont(ofSize: 34.0, weight: .bold)
        self.pill.layer.cornerRadius = 22.0
        self.pill.layer.cornerCurve = .continuous
        self.addSubview(self.title)
        self.addSubview(self.pill)
        let configuration = UIImage.SymbolConfiguration(pointSize: 18.0, weight: .semibold)
        self.searchButton.setImage(UIImage(systemName: "magnifyingglass", withConfiguration: configuration), for: .normal)
        self.addButton.setImage(UIImage(systemName: "plus", withConfiguration: configuration), for: .normal)
        self.addSubview(self.searchButton)
        self.addSubview(self.addButton)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = self.bounds
        self.title.frame = CGRect(x: 0.0, y: bounds.height - 48.0, width: bounds.width - 120.0, height: 42.0)
        self.pill.frame = CGRect(x: bounds.width - 104.0, y: bounds.height - 48.0, width: 104.0, height: 44.0)
        self.pillStone.attach(self.pill.layer, size:self.pill.bounds.size, radius:22, dark:self.traitCollection.userInterfaceStyle == .dark)
        self.searchButton.frame = CGRect(x: bounds.width - 104.0, y: bounds.height - 48.0, width: 52.0, height: 44.0)
        self.addButton.frame = CGRect(x: bounds.width - 52.0, y: bounds.height - 48.0, width: 52.0, height: 44.0)
    }
}

private final class VGMiniPlayerView: UIView {
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let coverStone = VGQuartz()
    let cover = UIImageView()
    let title = UILabel()
    let artist = UILabel()
    let playButton = UIButton(type: .system)
    let nextButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.blur.clipsToBounds = true
        self.blur.layer.cornerRadius = 28.0
        self.blur.layer.cornerCurve = .continuous
        self.addSubview(self.blur)
        self.layer.shadowColor = UIColor.black.cgColor
        self.layer.shadowOpacity = 0.18
        self.layer.shadowRadius = 14.0
        self.layer.shadowOffset = CGSize(width: 0.0, height: 4.0)
        self.cover.contentMode = .scaleAspectFill
        self.cover.clipsToBounds = true
        self.cover.layer.cornerRadius = 8.0
        self.cover.backgroundColor = UIColor(white: 0.5, alpha: 0.2)
        self.title.font = .systemFont(ofSize: 15.0, weight: .semibold)
        self.artist.font = .systemFont(ofSize: 13.0, weight: .regular)
        let configuration = UIImage.SymbolConfiguration(pointSize: 20.0, weight: .semibold)
        self.playButton.setImage(UIImage(systemName: "play.fill", withConfiguration: configuration), for: .normal)
        self.nextButton.setImage(UIImage(systemName: "forward.fill", withConfiguration: configuration), for: .normal)
        for view in [self.cover, self.title, self.artist, self.playButton, self.nextButton] as [UIView] {
            self.blur.contentView.addSubview(view)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = self.bounds
        self.blur.frame = bounds
        self.coverStone.attach(self.layer, size:bounds.size, radius:28, dark:self.traitCollection.userInterfaceStyle == .dark)
        self.coverStone.layer.zPosition = 1
        self.layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 28.0).cgPath
        self.cover.frame = CGRect(x: 10.0, y: (bounds.height - 40.0) / 2.0, width: 40.0, height: 40.0)
        let textWidth = bounds.width - 60.0 - 104.0
        self.title.frame = CGRect(x: 60.0, y: bounds.height / 2.0 - 19.0, width: textWidth, height: 20.0)
        self.artist.frame = CGRect(x: 60.0, y: bounds.height / 2.0 + 1.0, width: textWidth, height: 18.0)
        self.playButton.frame = CGRect(x: bounds.width - 100.0, y: 0.0, width: 46.0, height: bounds.height)
        self.nextButton.frame = CGRect(x: bounds.width - 54.0, y: 0.0, width: 46.0, height: bounds.height)
    }
}

/// MARK: VGRAM — item 240: the mini player for every screen of «Музыка», shown while a song plays.
private final class VGMiniPlayerBinding: NSObject {
    let view = VGMiniPlayerView()
    private let context: AccountContext
    private let ru: Bool
    private var playerDisposable: Disposable?
    private var artDisposable: Disposable?
    private var key: String?
    var visibilityChanged: (() -> Void)?

    var isVisible: Bool {
        return !self.view.isHidden
    }

    init(context: AccountContext, theme: PresentationTheme, ru: Bool) {
        self.context = context
        self.ru = ru
        super.init()
        self.view.isHidden = true
        self.view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapped)))
        self.view.playButton.addTarget(self, action: #selector(self.playPressed), for: .touchUpInside)
        self.view.nextButton.addTarget(self, action: #selector(self.nextPressed), for: .touchUpInside)
        self.view.title.textColor = theme.list.itemPrimaryTextColor
        self.view.artist.textColor = theme.list.itemSecondaryTextColor
        self.view.playButton.tintColor = theme.list.itemPrimaryTextColor
        self.view.nextButton.tintColor = theme.list.itemPrimaryTextColor
        self.playerDisposable = (context.sharedContext.mediaManager.globalMediaPlayerState
        |> deliverOnMainQueue).start(next: { [weak self] value in
            self?.update(value?.1, type: value?.2)
        })
    }

    deinit {
        self.playerDisposable?.dispose()
        self.artDisposable?.dispose()
    }

    func layout(in size: CGSize, bottomInset: CGFloat) {
        let width = min(size.width - 24.0, 560.0)
        self.view.frame = CGRect(x: (size.width - width) / 2.0, y: size.height - bottomInset - 66.0, width: width, height: 58.0)
    }

    private func setVisible(_ visible: Bool) {
        if self.view.isHidden == visible {
            self.view.isHidden = !visible
            self.view.superview?.bringSubviewToFront(self.view)
            self.visibilityChanged?()
        }
    }

    private func update(_ state: SharedMediaPlayerItemPlaybackStateOrLoading?, type: MediaManagerPlayerType?) {
        guard let state, case let .state(value) = state, type == .music else {
            self.setVisible(false)
            return
        }
        var title = ""
        var artist = ""
        var albumArt: SharedMediaPlaybackAlbumArt?
        if case let .music(titleValue, performer, albumArtValue, _, _) = value.item.displayData {
            title = titleValue ?? ""
            artist = performer ?? ""
            albumArt = albumArtValue
        }
        self.view.title.text = title.isEmpty ? (self.ru ? "Без названия" : "Untitled") : title
        self.view.artist.text = artist
        var playing = false
        if case .playing = value.status.status {
            playing = true
        }
        self.view.playButton.setImage(UIImage(systemName: playing ? "pause.fill" : "play.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20.0, weight: .semibold)), for: .normal)
        let key = "\(title)|\(artist)"
        if key != self.key {
            self.key = key
            self.view.cover.image = vgCrystalNote(40)
            var fileReference: FileMediaReference?
            if case let .telegramFile(reference, _, _) = value.item.playbackData?.source {
                fileReference = reference
            }
            let accountId = self.context.account.peerId.toInt64()
            if let fileId = fileReference?.media.fileId.id, let custom = VGCustomCovers.cover(fileId: fileId, accountId) ?? VGDownloads.cover(fileId: fileId, accountId) {
                self.view.cover.image = custom
            } else if fileReference != nil || albumArt != nil {
                self.artDisposable?.dispose()
                self.artDisposable = (playerAlbumArt(engine: self.context.engine, fileReference: fileReference, albumArt: albumArt, thumbnail: true, drawPlaceholderWhenEmpty: false)
                |> map { generator -> UIImage? in
                    let size = CGSize(width: 120.0, height: 120.0)
                    return generator(TransformImageArguments(corners: ImageCorners(), imageSize: size, boundingSize: size, intrinsicInsets: .zero))?.generateImage()
                }
                |> deliverOnMainQueue).start(next: { [weak self] image in
                    self?.view.cover.image = image ?? vgCrystalNote(40)
                })
            }
        }
        self.setVisible(true)
    }

    @objc private func tapped() {
        vgPresentLyrics(context: self.context)
    }

    @objc private func playPressed() {
        self.context.sharedContext.mediaManager.playlistControl(.playback(.togglePlayPause), type: .music)
    }

    @objc private func nextPressed() {
        self.context.sharedContext.mediaManager.playlistControl(.next, type: .music)
    }
}

final class VGMusicLibraryController: ViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private enum Section: Int, CaseIterable {
        case rows
        case playlists
        case recent
    }

    private struct Row {
        let icon: String
        let title: String
        let action: () -> Void
    }

    private let context: AccountContext
    private let isTab: Bool
    private var presentationData: PresentationData
    private let ru: Bool
    private var collectionView: UICollectionView?
    private let miniPlayer = VGMiniPlayerView()
    private var recent: [EngineRawMessage] = []
    private var recentChats: [EngineRawMessage] = []
    private var playlists: [VGPlaylist] = []
    private weak var quartzMist:VGLibraryMist?
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        quartzMist?.stone.move(0.5+0.5*sin(scrollView.contentOffset.y*0.005))
        if let grid = scrollView as? UICollectionView {
            for case let cell as VGLibraryRowCell in grid.visibleCells {
                cell.stone.move((cell.center.y-grid.contentOffset.y)/max(1,grid.bounds.height))
            }
        }
    }
    private var rows: [Row] = []
    private var recentDisposable: Disposable?
    private var playerDisposable: Disposable?
    private var miniArtDisposable: Disposable?
    private var miniKey: String?
    private var observers: [NSObjectProtocol] = []
    private var validLayout: ContainerViewLayout?

    init(context: AccountContext, isTab: Bool = false) {
        self.context = context
        vgMusicContext = context
        self.isTab = isTab
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.ru = self.presentationData.strings.baseLanguageCode.hasPrefix("ru")
        super.init(navigationBarPresentationData: isTab ? nil : NavigationBarPresentationData(presentationData: self.presentationData))
        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.navigationItem.backBarButtonItem = UIBarButtonItem(title: self.presentationData.strings.Common_Back, style: .plain, target: nil, action: nil)
        self.playlists = VGPlaylistStore.load(context.account.peerId.toInt64())
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.recentDisposable?.dispose()
        self.playerDisposable?.dispose()
        self.miniArtDisposable?.dispose()
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private var accountId: Int64 {
        return self.context.account.peerId.toInt64()
    }

    private func vgPush(_ controller: ViewController) {
        (self.navigationController as? NavigationController)?.pushViewController(controller)
    }

    private func presentController(_ controller: ViewController) {
        self.present(controller, in: .window(.root))
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let theme = self.presentationData.theme
        self.displayNode.backgroundColor = theme.list.plainBackgroundColor
        self.displayNodeDidLoad()
        let mist = VGLibraryMist(frame:self.displayNode.view.bounds)
        self.quartzMist = mist
        mist.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        mist.isUserInteractionEnabled = false
        mist.configure(theme:theme)
        self.displayNode.view.insertSubview(mist,at:0)

        let ru = self.ru
        self.rows = [
            Row(icon: "music.note.list", title: ru ? "Плейлисты" : "Playlists", action: { [weak self] in
                guard let self else {
                    return
                }
                self.vgPush(VGPlaylistsScreen(context: self.context))
            }),
            Row(icon: "person.2.fill", title: ru ? "Слушать вместе" : "Listen together", action: { [weak self] in
                guard let self else { return }
                vgStartTogether(context: self.context)
            }),
            Row(icon: "music.mic", title: ru ? "Артисты" : "Artists", action: { [weak self] in
                self?.openArtists()
            }),
            Row(icon: "music.note", title: ru ? "Песни" : "Songs", action: { [weak self] in
                guard let self else {
                    return
                }
                self.vgPush(VGSongsScreen(context: self.context, kind: .all))
            }),
            Row(icon: "arrow.down.circle", title: ru ? "Загружено" : "Downloaded", action: { [weak self] in
                guard let self else {
                    return
                }
                self.vgPush(VGSongsScreen(context: self.context, kind: .downloaded))
            }),
            // MARK: VGram — item 247
            Row(icon: "slider.vertical.3", title: ru ? "Эквалайзер" : "Equalizer", action: { [weak self] in
                guard let self else {
                    return
                }
                vgPresentEqualizer(mode: .music, ru: self.ru, dark: self.presentationData.theme.overallDarkAppearance)
            })
        ]

        let layout = UICollectionViewCompositionalLayout { [weak self] sectionIndex, environment -> NSCollectionLayoutSection? in
            return self?.layoutSection(sectionIndex, environment: environment)
        }
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.alwaysBounceVertical = true
        collectionView.delaysContentTouches = false
        collectionView.register(VGLibraryRowCell.self, forCellWithReuseIdentifier: "row")
        collectionView.register(VGLibraryCoverCell.self, forCellWithReuseIdentifier: "cover")
        collectionView.register(VGLibraryHeaderView.self, forSupplementaryViewOfKind: "header", withReuseIdentifier: "header")
        collectionView.register(VGLibraryTitleView.self, forSupplementaryViewOfKind: "title", withReuseIdentifier: "title")
        self.displayNode.view.addSubview(collectionView)
        self.collectionView = collectionView

        self.miniPlayer.isHidden = true
        self.miniPlayer.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.miniPlayerTapped)))
        self.miniPlayer.playButton.addTarget(self, action: #selector(self.miniPlayPressed), for: .touchUpInside)
        self.miniPlayer.nextButton.addTarget(self, action: #selector(self.miniNextPressed), for: .touchUpInside)
        self.miniPlayer.title.textColor = theme.list.itemPrimaryTextColor
        self.miniPlayer.artist.textColor = theme.list.itemSecondaryTextColor
        self.miniPlayer.playButton.tintColor = theme.list.itemPrimaryTextColor
        self.miniPlayer.nextButton.tintColor = theme.list.itemPrimaryTextColor
        self.displayNode.view.addSubview(self.miniPlayer)

        self.refreshRecent()
        self.recentDisposable = (self.context.engine.messages.searchMessages(location: .general(scope: .everywhere, groupId: nil, tags: .music, minDate: nil, maxDate: nil, folderId: nil, communityId: nil), query: "", state: nil, limit: 100)
        |> deliverOnMainQueue).start(next: { [weak self] result, _ in
            self?.recentChats = result.messages
            self?.refreshRecent()
        })
        self.observers.append(NotificationCenter.default.addObserver(forName: VGLocalMusic.changed, object: nil, queue: .main, using: { [weak self] notification in
            guard let self, (notification.object as? Int64) == self.accountId else { return }
            self.refreshRecent()
        }))

        self.observers.append(NotificationCenter.default.addObserver(forName: VGPlaylistStore.changed, object: nil, queue: .main, using: { [weak self] _ in
            guard let self else {
                return
            }
            self.playlists = VGPlaylistStore.load(self.accountId)
            self.collectionView?.reloadSections(IndexSet(integer: Section.playlists.rawValue))
        }))

        self.playerDisposable = (self.context.sharedContext.mediaManager.globalMediaPlayerState
        |> deliverOnMainQueue).start(next: { [weak self] value in
            self?.updateMiniPlayer(value?.1, type: value?.2)
        })
    }

    private func refreshRecent() {
        let messages = VGLocalMusic.messages(self.accountId) + self.recentChats
        self.recent = vgUniqueSongs(messages.sorted(by: { $0.timestamp > $1.timestamp }), ru: self.ru).prefix(40).map { $0.message }
        self.collectionView?.reloadSections(IndexSet(integer: Section.recent.rawValue))
    }

    private func layoutSection(_ index: Int, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        let side: CGFloat = 20.0
        guard let section = Section(rawValue: index) else {
            return nil
        }
        switch section {
        case .rows:
            let columns = environment.container.effectiveContentSize.width >= 600 ? 3 : 2
            let item = NSCollectionLayoutItem(layoutSize:NSCollectionLayoutSize(widthDimension:.fractionalWidth(1/CGFloat(columns)),heightDimension:.fractionalHeight(1)))
            item.contentInsets = NSDirectionalEdgeInsets(top:5,leading:5,bottom:5,trailing:5)
            let group = NSCollectionLayoutGroup.horizontal(layoutSize:NSCollectionLayoutSize(widthDimension:.fractionalWidth(1),heightDimension:.absolute(102)),subitem:item,count:columns)
            let result = NSCollectionLayoutSection(group:group)
            result.contentInsets = NSDirectionalEdgeInsets(top:4,leading:side-5,bottom:14,trailing:side-5)
            let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(self.isTab ? 108.0 : 64.0)), elementKind: "header", alignment: .top)
            result.boundarySupplementaryItems = [header]
            return result
        case .playlists:
            // MARK: VGRAM — on a phone turned sideways the playlists are a grid that scrolls up and down with the page,
            // not a row that takes every swipe left and right
            if environment.traitCollection.verticalSizeClass == .compact {
                let columns = max(3, Int(environment.container.effectiveContentSize.width / 190.0))
                let available = environment.container.effectiveContentSize.width - side * 2.0 + 14.0
                let cellWidth = available / CGFloat(columns) - 14.0
                let gridItem = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0 / CGFloat(columns)), heightDimension: .fractionalHeight(1.0)))
                gridItem.contentInsets = NSDirectionalEdgeInsets(top: 0.0, leading: 7.0, bottom: 0.0, trailing: 7.0)
                let gridGroup = NSCollectionLayoutGroup.horizontal(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(cellWidth + 48.0)), subitem: gridItem, count: columns)
                let grid = NSCollectionLayoutSection(group: gridGroup)
                grid.interGroupSpacing = 12.0
                grid.contentInsets = NSDirectionalEdgeInsets(top: 8.0, leading: side - 7.0, bottom: 8.0, trailing: side - 7.0)
                let gridTitle = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(48.0)), elementKind: "title", alignment: .top)
                gridTitle.contentInsets = NSDirectionalEdgeInsets(top: 0.0, leading: 7.0, bottom: 0.0, trailing: 7.0)
                grid.boundarySupplementaryItems = [gridTitle]
                return grid
            }
            let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .fractionalHeight(1.0)))
            let width: CGFloat = 170.0
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: .absolute(width + 48.0)), subitems: [item])
            let result = NSCollectionLayoutSection(group: group)
            result.orthogonalScrollingBehavior = .continuous
            result.interGroupSpacing = 14.0
            result.contentInsets = NSDirectionalEdgeInsets(top: 8.0, leading: side, bottom: 8.0, trailing: side)
            let title = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(48.0)), elementKind: "title", alignment: .top)
            result.boundarySupplementaryItems = [title]
            return result
        case .recent:
            // MARK: VGRAM — more columns when the phone is turned sideways, so the covers stay their size
            let columns = environment.traitCollection.verticalSizeClass == .compact ? max(3, Int(environment.container.effectiveContentSize.width / 190.0)) : 2
            let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0 / CGFloat(columns)), heightDimension: .fractionalHeight(1.0)))
            item.contentInsets = NSDirectionalEdgeInsets(top: 0.0, leading: 7.0, bottom: 0.0, trailing: 7.0)
            let available = environment.container.effectiveContentSize.width - side * 2.0 + 14.0
            let cellWidth = available / CGFloat(columns) - 14.0
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(cellWidth + 56.0)), subitem: item, count: columns)
            let result = NSCollectionLayoutSection(group: group)
            result.interGroupSpacing = 12.0
            result.contentInsets = NSDirectionalEdgeInsets(top: 8.0, leading: side - 7.0, bottom: 24.0, trailing: side - 7.0)
            let title = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(48.0)), elementKind: "title", alignment: .top)
            title.contentInsets = NSDirectionalEdgeInsets(top: 0.0, leading: 7.0, bottom: 0.0, trailing: 7.0)
            result.boundarySupplementaryItems = [title]
            return result
        }
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.validLayout = layout
        let top = self.isTab ? (layout.statusBarHeight ?? layout.safeInsets.top) : self.navigationLayout(layout: layout).navigationFrame.maxY
        let bottomInset = max(layout.intrinsicInsets.bottom, layout.safeInsets.bottom)
        if let collectionView = self.collectionView {
            collectionView.frame = CGRect(x: 0.0, y: top, width: layout.size.width, height: max(0.0, layout.size.height - top))
            collectionView.contentInset = UIEdgeInsets(top: 0.0, left: layout.safeInsets.left, bottom: bottomInset + (self.miniPlayer.isHidden ? 16.0 : 88.0), right: layout.safeInsets.right)
            collectionView.verticalScrollIndicatorInsets = UIEdgeInsets(top: 0.0, left: 0.0, bottom: bottomInset, right: 0.0)
        }
        let miniWidth = min(layout.size.width - 24.0, 560.0)
        self.miniPlayer.frame = CGRect(x: (layout.size.width - miniWidth) / 2.0, y: layout.size.height - bottomInset - 66.0, width: miniWidth, height: 58.0)
    }

    // MARK: Data source
    func numberOfSections(in collectionView: UICollectionView) -> Int {
        return Section.allCases.count
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .rows:
            return self.rows.count
        case .playlists:
            return self.playlists.count + 1
        case .recent:
            return self.recent.count
        case .none:
            return 0
        }
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let theme = self.presentationData.theme
        if kind == "header" {
            let view = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "header", for: indexPath) as! VGLibraryHeaderView
            view.title.text = self.ru ? "Медиатека" : "Library"
            view.title.textColor = theme.list.itemPrimaryTextColor
            view.pill.backgroundColor = theme.list.itemPrimaryTextColor.withAlphaComponent(0.08)
            view.searchButton.tintColor = theme.list.itemAccentColor
            view.addButton.tintColor = theme.list.itemAccentColor
            view.searchButton.removeTarget(nil, action: nil, for: .allEvents)
            view.addButton.removeTarget(nil, action: nil, for: .allEvents)
            view.searchButton.addTarget(self, action: #selector(self.searchPressed), for: .touchUpInside)
            view.addButton.addTarget(self, action: #selector(self.addPressed), for: .touchUpInside)
            return view
        }
        let view = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "title", for: indexPath) as! VGLibraryTitleView
        view.label.textColor = theme.list.itemPrimaryTextColor
        if indexPath.section == Section.playlists.rawValue {
            view.label.text = self.ru ? "Плейлисты" : "Playlists"
        } else {
            view.label.text = self.recent.isEmpty ? "" : (self.ru ? "Недавно добавленные" : "Recently Added")
        }
        return view
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let theme = self.presentationData.theme
        switch Section(rawValue: indexPath.section) {
        case .rows:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "row", for: indexPath) as! VGLibraryRowCell
            let row = self.rows[indexPath.item]
            cell.icon.image = UIImage(systemName: row.icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 22.0, weight: .regular))
            cell.night = theme.overallDarkAppearance
            cell.setNeedsLayout()
            cell.accessibilityLabel = row.title
            cell.icon.tintColor = theme.list.itemAccentColor
            cell.icon.backgroundColor = theme.list.itemAccentColor.withAlphaComponent(0.12)
            cell.contentView.backgroundColor = theme.list.itemBlocksBackgroundColor.withAlphaComponent(0.84)
            cell.contentView.layer.borderColor = theme.list.itemAccentColor.withAlphaComponent(0.12).cgColor
            cell.label.text = row.title
            cell.label.textColor = theme.list.itemPrimaryTextColor
            cell.chevron.tintColor = theme.list.disclosureArrowColor
            cell.separator.backgroundColor = theme.list.itemPlainSeparatorColor
            cell.highlight.backgroundColor = theme.list.itemPrimaryTextColor.withAlphaComponent(0.08)
            return cell
        case .playlists:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cover", for: indexPath) as! VGLibraryCoverCell
            cell.title.textColor = theme.list.itemPrimaryTextColor
            cell.subtitle.textColor = theme.list.itemSecondaryTextColor
            if indexPath.item < self.playlists.count {
                let playlist = self.playlists[indexPath.item]
                cell.title.text = playlist.displayName(ru: self.ru)
                let count = playlist.ids.count
                cell.subtitle.text = self.ru ? "\(count) \(vgSongsWord(count))" : "\(count) songs"
                if playlist.isFavorites {
                    // Like Apple Music's «Favourite Songs»: a red star on a light card
                    cell.cover.image = nil
                    cell.cover.backgroundColor = theme.list.itemAccentColor.withAlphaComponent(0.16)
                    cell.glyph.image = UIImage(systemName: "star.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 64.0, weight: .bold))
                    cell.glyph.tintColor = theme.list.itemAccentColor
                } else {
                    cell.cover.backgroundColor = nil
                    cell.cover.image = vgGradientImage(seed: playlist.name, size: CGSize(width: 170.0, height: 170.0))
                    cell.glyph.image = UIImage(systemName: "music.note.list", withConfiguration: UIImage.SymbolConfiguration(pointSize: 44.0, weight: .semibold))
                    cell.glyph.tintColor = UIColor(white: 1.0, alpha: 0.9)
                }
            } else {
                cell.title.text = self.ru ? "Новый плейлист" : "New Playlist"
                cell.subtitle.text = ""
                cell.cover.image = nil
                cell.cover.backgroundColor = theme.list.itemAccentColor.withAlphaComponent(0.12)
                cell.glyph.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 44.0, weight: .semibold))
                cell.glyph.tintColor = theme.list.itemAccentColor
            }
            return cell
        default:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cover", for: indexPath) as! VGLibraryCoverCell
            let message = self.recent[indexPath.item]
            let song = vgSongInfo(message, ru: self.ru)
            cell.title.text = song?.title ?? vgMessageTitleArtist(message).0
            cell.subtitle.text = song?.artist ?? vgMessageTitleArtist(message).1
            cell.title.textColor = theme.list.itemPrimaryTextColor
            cell.subtitle.textColor = theme.list.itemSecondaryTextColor
            cell.cover.backgroundColor = theme.list.itemAccentColor.withAlphaComponent(0.12)
            cell.glyph.image = vgCrystalNote(72)
            cell.glyph.tintColor = theme.list.itemSecondaryTextColor
            let token = "\(message.id)"
            cell.token = token
            cell.disposable?.dispose()
            cell.disposable = (vgSongCover(context: self.context, message: message, size: 400.0)
            |> deliverOnMainQueue).start(next: { [weak cell] image in
                guard let cell, cell.token == token, let image else {
                    return
                }
                cell.cover.image = image
                cell.glyph.image = nil
            })
            return cell
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        UISelectionFeedbackGenerator().selectionChanged()
        (collectionView.cellForItem(at: indexPath) as? VGLibraryRowCell)?.flash()
        switch Section(rawValue: indexPath.section) {
        case .rows:
            self.rows[indexPath.item].action()
        case .playlists:
            if indexPath.item < self.playlists.count {
                self.vgPush(VGSongsScreen(context: self.context, kind: .playlist(indexPath.item)))
            } else {
                self.newPlaylist()
            }
        case .recent:
            // A tap plays the song at once, the rest of the grid follows as the queue
            let message = self.recent[indexPath.item]
            vgPlayTrack(context: self.context, message: message, queue: self.recent, navigationController: self.navigationController as? NavigationController, present: { [weak self] c in
                self?.presentController(c)
            })
        case .none:
            break
        }
    }

    // MARK: Actions
    private func newPlaylist() {
        let accountId = self.accountId
        self.presentController(promptController(context: self.context, text: self.ru ? "Название плейлиста" : "Playlist name", value: nil, characterLimit: 60, apply: { [weak self] value in
            guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return
            }
            var list = VGPlaylistStore.load(accountId)
            list.append(VGPlaylist(name: name, ids: []))
            VGPlaylistStore.save(list, accountId)
            if let self {
                self.vgPush(VGSongsScreen(context: self.context, kind: .playlist(list.count - 1)))
            }
        }))
    }

    @objc private func searchPressed() {
        // MARK: VGRAM — search like Apple Music's: a field that filters the library as you type (item 208)
        self.vgPush(VGSongsScreen(context: self.context, kind: .search))
    }

    @objc private func addPressed() {
        let ru = self.ru
        let sheet = ActionSheetController(presentationData: self.presentationData)
        sheet.setItemGroups([ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: ru ? "Новый плейлист" : "New playlist", action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                self?.newPlaylist()
            }),
            ActionSheetButtonItem(title: ru ? "Перенести плейлист (ВК, Яндекс, Apple Music)" : "Import a playlist (VK, Yandex, Apple Music)", action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                guard let self else {
                    return
                }
                // MARK: VGRAM — item 229: the songs found are put into a new playlist
                let accountId = self.accountId
                // MARK: VGRAM — item 241: the playlist is made at once and the songs are added in the background
                let screen = VGPlaylistImportController(context: self.context, createPlaylist: { name in
                    let key = UUID().uuidString
                    var list = VGPlaylistStore.load(accountId)
                    list.append(VGPlaylist(name: name, ids: [], importId: key))
                    VGPlaylistStore.save(list, accountId)
                    return key
                }, appendSong: { key, id in
                    var list = VGPlaylistStore.load(accountId)
                    guard let index = list.firstIndex(where: { $0.importId == key }) else {
                        return
                    }
                    let idString = VGPlaylistStore.idString(id)
                    if !list[index].ids.contains(idString) {
                        list[index].ids.append(idString)
                        VGPlaylistStore.save(list, accountId)
                    }
                }, finishPlaylist: { key, found in
                    var list = VGPlaylistStore.load(accountId)
                    guard let index = list.firstIndex(where: { $0.importId == key }) else {
                        return
                    }
                    if found == 0 && list[index].ids.isEmpty {
                        list.remove(at: index)
                    } else {
                        list[index].importId = nil
                    }
                    VGPlaylistStore.save(list, accountId)
                })
                let navigation = UINavigationController(rootViewController: screen)
                navigation.modalPresentationStyle = .pageSheet
                self.present(navigation, animated: true)
            }),
            ActionSheetButtonItem(title: ru ? "Добавить свою песню" : "Add my own song", action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                guard let self else {
                    return
                }
                vgPickOwnSongs(from: self, context: self.context, present: { [weak self] c in
                    self?.presentController(c)
                })
            })
        ]), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: self.presentationData.strings.Common_Cancel, action: { [weak sheet] in
            sheet?.dismissAnimated()
        })])])
        self.presentController(sheet)
    }

    private func openArtists() {
        self.vgPush(VGArtistsScreen(context: self.context))
    }

    // MARK: Mini-player
    private func updateMiniPlayer(_ state: SharedMediaPlayerItemPlaybackStateOrLoading?, type: MediaManagerPlayerType?) {
        guard let state, case let .state(value) = state, type == .music else {
            if !self.miniPlayer.isHidden {
                self.miniPlayer.isHidden = true
                if let layout = self.validLayout {
                    self.containerLayoutUpdated(layout, transition: .immediate)
                }
            }
            return
        }
        var title = ""
        var artist = ""
        var albumArt: SharedMediaPlaybackAlbumArt?
        if case let .music(titleValue, performer, albumArtValue, _, _) = value.item.displayData {
            title = titleValue ?? ""
            artist = performer ?? ""
            albumArt = albumArtValue
        }
        self.miniPlayer.title.text = title.isEmpty ? (self.ru ? "Без названия" : "Untitled") : title
        self.miniPlayer.artist.text = artist
        var playing = false
        if case .playing = value.status.status {
            playing = true
        }
        self.miniPlayer.playButton.setImage(UIImage(systemName: playing ? "pause.fill" : "play.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20.0, weight: .semibold)), for: .normal)
        let key = "\(title)|\(artist)"
        if key != self.miniKey {
            self.miniKey = key
            self.miniPlayer.cover.image = vgCrystalNote(40)
            var fileReference: FileMediaReference?
            if case let .telegramFile(reference, _, _) = value.item.playbackData?.source {
                fileReference = reference
            }
            if let fileId = fileReference?.media.fileId.id, let custom = VGCustomCovers.cover(fileId: fileId, self.accountId) ?? VGDownloads.cover(fileId: fileId, self.accountId) {
                self.miniPlayer.cover.image = custom
            } else if fileReference != nil || albumArt != nil {
                self.miniArtDisposable?.dispose()
                self.miniArtDisposable = (playerAlbumArt(engine: self.context.engine, fileReference: fileReference, albumArt: albumArt, thumbnail: true, drawPlaceholderWhenEmpty: false)
                |> map { generator -> UIImage? in
                    let size = CGSize(width: 120.0, height: 120.0)
                    return generator(TransformImageArguments(corners: ImageCorners(), imageSize: size, boundingSize: size, intrinsicInsets: .zero))?.generateImage()
                }
                |> deliverOnMainQueue).start(next: { [weak self] image in
                    self?.miniPlayer.cover.image = image ?? vgCrystalNote(40)
                })
            }
        }
        if self.miniPlayer.isHidden {
            self.miniPlayer.isHidden = false
            if let layout = self.validLayout {
                self.containerLayoutUpdated(layout, transition: .immediate)
            }
        }
    }

    @objc private func miniPlayerTapped() {
        vgPresentLyrics(context: self.context)
    }

    @objc private func miniPlayPressed() {
        self.context.sharedContext.mediaManager.playlistControl(.playback(.togglePlayPause), type: .music)
    }

    @objc private func miniNextPressed() {
        self.context.sharedContext.mediaManager.playlistControl(.next, type: .music)
    }
}

private func vgSongsWord(_ count: Int) -> String {
    let mod10 = count % 10
    let mod100 = count % 100
    if mod10 == 1 && mod100 != 11 {
        return "песня"
    }
    if (2 ... 4).contains(mod10) && !(12 ... 14).contains(mod100) {
        return "песни"
    }
    return "песен"
}

// MARK: VGRAM — the screens inside the Library look like Apple Music's too (item 207): a large title, Play and
// Shuffle, songs with their covers in two lines, artists with round pictures, playlists with square covers, an empty
// screen with a picture and a title, and search that filters as you type. Each song shows once, with a clean name.

/// A song of the library, ready to show.
private struct VGSong {
    let message: EngineRawMessage
    let title: String
    let artist: String
    let duration: Int
}

private let vgAudioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "ogg", "opus", "oga", "aiff", "aif", "wma", "alac", "caf", "amr", "mp4"]

/// A file name made by a machine (numbers only, or a UUID) says nothing about the song.
private func vgIsMachineName(_ name: String) -> Bool {
    let compact = name.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
    if compact.isEmpty {
        return true
    }
    if compact.allSatisfy({ $0.isNumber }) {
        return true
    }
    if compact.count >= 24 && compact.allSatisfy({ $0.isHexDigit }) {
        return true
    }
    return false
}

private func vgSongInfo(_ message: EngineRawMessage, ru: Bool) -> VGSong? {
    guard let file = vgMessageFile(message) else {
        return nil
    }
    var title = ""
    var artist = ""
    var duration = 0
    for attribute in file.attributes {
        if case let .Audio(_, durationValue, titleValue, performer, _) = attribute {
            duration = Int(durationValue)
            title = titleValue ?? ""
            artist = performer ?? ""
        }
    }
    title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
    if title.isEmpty, let fileName = file.fileName {
        var base = fileName
        let ext = (fileName as NSString).pathExtension.lowercased()
        if vgAudioExtensions.contains(ext) {
            base = (fileName as NSString).deletingPathExtension
        }
        base = base.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        title = vgIsMachineName(base) ? "" : base
    }
    // MARK: VGRAM — the name Shazam heard in the song itself, when the file's own tags are only a file name (item 228)
    if let match = VGShazamCache.match(fileId: file.fileId.id), title.isEmpty || artist.isEmpty || vgLooksLikeFileName(title) {
        title = match.title
        if !match.artist.isEmpty {
            artist = match.artist
        }
    }
    // MARK: VGRAM — item 265: the name and performer the user set for this song
    if let tag = VGSongTags.get(fileId: file.fileId.id) {
        if !tag.title.isEmpty {
            title = tag.title
        }
        if !tag.artist.isEmpty {
            artist = tag.artist
        }
    }
    if title.isEmpty && artist.isEmpty && duration < 1 {
        // An empty entry ("— 0:00"): nothing to play or show
        return nil
    }
    if title.isEmpty {
        title = ru ? "Без названия" : "Untitled"
    }
    return VGSong(message: message, title: title, artist: artist, duration: duration)
}

/// Each song once: the same file sent to several chats, or the same title, artist and length.
private func vgUniqueSongs(_ messages: [EngineRawMessage], ru: Bool) -> [VGSong] {
    var seenFiles = Set<Int64>()
    var seenKeys = Set<String>()
    var result: [VGSong] = []
    for message in messages {
        guard let song = vgSongInfo(message, ru: ru), let file = vgMessageFile(message) else {
            continue
        }
        let key = "\(song.title.lowercased())|\(song.artist.lowercased())|\(song.duration)"
        if seenFiles.contains(file.fileId.id) || seenKeys.contains(key) {
            continue
        }
        seenFiles.insert(file.fileId.id)
        seenKeys.insert(key)
        result.append(song)
    }
    return result
}

/// Merge local imports and chat audio without posting the imports to Telegram.
private func vgLibrarySongs(context: AccountContext, ru: Bool) -> Signal<[VGSong], NoError> {
    let local = VGLocalMusic.messages(context.account.peerId.toInt64())
    return context.engine.messages.searchMessages(location: .general(scope: .everywhere, groupId: nil, tags: .music, minDate: nil, maxDate: nil, folderId: nil, communityId: nil), query: "", state: nil, limit: 400)
    |> map { result, _ -> [VGSong] in
        return vgUniqueSongs((local + result.messages).sorted(by: { $0.timestamp > $1.timestamp }), ru: ru)
    }
    |> timeout(6.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(vgUniqueSongs(local.sorted(by: { $0.timestamp > $1.timestamp }), ru: ru)))
}

/// MARK: VGRAM — item 261: the songs of a playlist, in its order. Each chat's songs load on their own, so one song from a
/// channel that is gone or closed (an error from Telegram) no longer empties the whole list, as it did for «Избранное».
/// A song kept by its temporary id while it was being sent is found by the id it got once sent.
private func vgMessagesByIds(context: AccountContext, ids: [EngineMessage.Id], localOnly: Bool) -> Signal<[EngineRawMessage], NoError> {
    var seen = Set<EngineMessage.Id>()
    let mapped = ids.map { vgRealSongId($0) }.filter { seen.insert($0).inserted }
    if mapped.isEmpty {
        return .single([])
    }
    var groups: [EnginePeer.Id: [EngineMessage.Id]] = [:]
    var order: [EnginePeer.Id] = []
    let accountId = context.account.peerId.toInt64()
    let localIds = mapped.filter { VGLocalMusic.owns($0, accountId) }
    let local = VGLocalMusic.messages(accountId, ids: localIds)
    if mapped.count == localIds.count {
        return .single(local)
    }
    for id in mapped where !VGLocalMusic.owns(id, accountId) {
        if groups[id.peerId] == nil {
            order.append(id.peerId)
        }
        groups[id.peerId, default: []].append(id)
    }
    func load(_ list: [EngineMessage.Id], _ strategy: GetMessagesStrategy) -> Signal<[EngineRawMessage], NoError> {
        if list.isEmpty {
            return .single([])
        }
        return context.engine.messages.getMessagesLoadIfNecessary(list, strategy: strategy)
        |> map { result -> [EngineRawMessage]? in
            if case let .result(messages) = result {
                return messages
            }
            return nil
        }
        |> filter { $0 != nil }
        |> map { $0 ?? [] }
        |> take(1)
        |> `catch` { _ -> Signal<[EngineRawMessage], NoError> in
            return .single([])
        }
        |> timeout(20.0, queue: Queue.concurrentDefaultQueue(), alternate: .single([]))
    }
    let signals = order.map { peerId -> Signal<[EngineRawMessage], NoError> in
        let group = groups[peerId] ?? []
        let cloud = group.filter { $0.namespace == Namespaces.Message.Cloud }
        let other = group.filter { $0.namespace != Namespaces.Message.Cloud }
        return combineLatest(load(cloud, localOnly ? .local : .cloud(skipLocal: false)), load(other, .local))
        |> map { a, b -> [EngineRawMessage] in
            return a + b
        }
    }
    return combineLatest(signals)
    |> map { results -> [EngineRawMessage] in
        var byId: [EngineMessage.Id: EngineRawMessage] = [:]
        for message in local + results.flatMap({ $0 }) {
            byId[message.id] = message
        }
        return mapped.compactMap { byId[$0] }
    }
}

private func vgSearchKey(_ text: String) -> String {
    return text.lowercased().replacingOccurrences(of: "ё", with: "е")
}

/// The actions of a song: download, cover, playlists.
private func vgPresentSongActions(context: AccountContext, message: EngineRawMessage, playlistIndex: Int?, host: UIViewController?, present: @escaping (ViewController) -> Void) {
    let accountId = context.account.peerId.toInt64()
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
    let sheet = ActionSheetController(presentationData: presentationData)
    var items: [ActionSheetItem] = []
    if let song = vgSongInfo(message, ru: ru) {
        items.append(ActionSheetTextItem(title: song.artist.isEmpty ? song.title : song.artist + " — " + song.title))
    }
    items += vgRoomMusicActions(context: context, message: message, sheet: sheet, navigation: host?.navigationController as? NavigationController, ru: ru, present: present)
    let trackId = VGPlaylistStore.idString(message.id)
    let isFavorite = vgFavoriteSongContains(accountId: accountId, messageId: message.id)
    items.append(ActionSheetButtonItem(title: isFavorite ? (ru ? "Убрать из «Избранного»" : "Remove from Favorites") : (ru ? "В «Избранное»" : "Add to Favorites"), action: { [weak sheet] in
        sheet?.dismissAnimated()
        vgFavoriteSongToggle(accountId: accountId, messageId: message.id)
    }))
    items.append(ActionSheetButtonItem(title: ru ? "Добавить в плейлист" : "Add to playlist", action: { [weak sheet] in
        sheet?.dismissAnimated()
        vgPresentAddToPlaylist(context: context, messageId: message.id, present: present)
    }))
    if VGDownloads.isDownloaded(trackId, accountId) {
        items.append(ActionSheetButtonItem(title: ru ? "Удалить из загруженных" : "Remove download", color: .destructive, action: { [weak sheet] in
            sheet?.dismissAnimated()
            VGDownloads.remove(id: trackId, accountId)
        }))
    } else if !VGDownloads.isInProgress(trackId) {
        items.append(ActionSheetButtonItem(title: ru ? "Скачать" : "Download", action: { [weak sheet] in
            sheet?.dismissAnimated()
            vgDownloadWithToast(context: context, message: message, present: present)
        }))
    }
    if let file = vgMessageFile(message) {
        // MARK: VGRAM — item 265: name, performer and cover in one place
        items.append(ActionSheetButtonItem(title: ru ? "Изменить песню" : "Edit the song", action: { [weak sheet] in
            sheet?.dismissAnimated()
            guard let host else {
                return
            }
            var fileTitle = ""
            var fileArtist = ""
            for attribute in file.attributes {
                if case let .Audio(_, _, title, performer, _) = attribute {
                    fileTitle = title ?? ""
                    fileArtist = performer ?? ""
                }
            }
            let song = vgSongInfo(message, ru: ru)
            vgPresentSongEditor(from: host, fileId: file.fileId.id, accountId: accountId, title: fileTitle, artist: fileArtist, shownTitle: song?.title ?? fileTitle, shownArtist: song?.artist ?? fileArtist, cover: VGCustomCovers.cover(fileId: file.fileId.id, accountId) ?? VGDownloads.cover(fileId: file.fileId.id, accountId), ru: ru, saved: {
                NotificationCenter.default.post(name: VGPlaylistStore.changed, object: nil)
            })
        }))
        if VGCustomCovers.cover(fileId: file.fileId.id, accountId) != nil {
            items.append(ActionSheetButtonItem(title: ru ? "Вернуть обложку песни" : "Restore the song's cover", action: { [weak sheet] in
                sheet?.dismissAnimated()
                VGCustomCovers.remove(fileId: file.fileId.id, accountId)
            }))
        }
    }
    if let playlistIndex, let expected = VGPlaylistStore.load(accountId)[safe: playlistIndex] {
        items.append(ActionSheetButtonItem(title: ru ? "Убрать из плейлиста" : "Remove from playlist", color: .destructive, action: { [weak sheet] in
            sheet?.dismissAnimated()
            var list = VGPlaylistStore.load(accountId)
            if list[safe: playlistIndex] == expected {
                list[playlistIndex].ids.removeAll(where: { $0 == trackId })
                VGPlaylistStore.save(list, accountId)
            }
        }))
    }
    if VGLocalMusic.owns(message.id, accountId) && playlistIndex == nil {
        items.append(ActionSheetButtonItem(title: ru ? "Удалить из медиатеки" : "Remove from library", color: .destructive, action: { [weak sheet] in
            sheet?.dismissAnimated()
            present(textAlertController(context: context, title: nil, text: ru ? "Удалить трек с устройства и из всех плейлистов VGRAM?" : "Remove this track from the device and all VGRAM playlists?", actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .defaultAction, title: ru ? "Удалить" : "Remove", action: {
                    guard VGLocalMusic.remove(message.id, accountId) else { return }
                    var list = VGPlaylistStore.load(accountId)
                    for index in list.indices {
                        list[index].ids.removeAll(where: { $0 == trackId })
                    }
                    VGPlaylistStore.save(list, accountId)
                    VGDownloads.remove(id: trackId, accountId)
                    NotificationCenter.default.post(name: VGLocalMusic.changed, object: accountId)
                })
            ]))
        }))
    }
    sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak sheet] in
        sheet?.dismissAnimated()
    })])])
    present(sheet)
}

// MARK: Cells
private final class VGSongCell: UITableViewCell {
    private let coverStone = VGQuartz()
    let cover = UIImageView()
    let glyph = UIImageView()
    let titleLabel = UILabel()
    let artistLabel = UILabel()
    let mark = UIImageView()
    let moreButton = UIButton(type: .system)
    let separator = UIView()
    var disposable: Disposable?
    var token: String = ""
    var round = false
    var showsMore = true
    var coverSize: CGFloat = 48.0

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        self.backgroundColor = .clear
        self.cover.contentMode = .scaleAspectFill
        self.cover.clipsToBounds = true
        self.cover.layer.cornerCurve = .continuous
        self.glyph.contentMode = .center
        self.titleLabel.font = .systemFont(ofSize: 16.0, weight: .medium)
        self.artistLabel.font = .systemFont(ofSize: 13.0, weight: .regular)
        self.mark.contentMode = .center
        self.moreButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15.0, weight: .semibold)), for: .normal)
        for view in [self.cover, self.glyph, self.titleLabel, self.artistLabel, self.mark, self.moreButton, self.separator] as [UIView] {
            self.contentView.addSubview(view)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.disposable?.dispose()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        self.disposable?.dispose()
        self.disposable = nil
        self.cover.image = nil
        self.glyph.image = nil
        self.mark.image = nil
        self.accessibilityValue = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = self.contentView.bounds
        let side: CGFloat = 20.0
        let size = self.coverSize
        self.cover.frame = CGRect(x: side, y: (bounds.height - size) / 2.0, width: size, height: size)
        self.cover.layer.cornerRadius = self.round ? size / 2.0 : (size > 50.0 ? 15.0 : 12.0)
        self.coverStone.attach(self.cover.layer, size:self.cover.bounds.size, radius:self.cover.layer.cornerRadius, dark:self.traitCollection.userInterfaceStyle == .dark, surface:.media)
        self.coverStone.layer.zPosition = 1
        self.glyph.frame = self.cover.frame
        let textX = side + size + 14.0
        let trailing: CGFloat = self.showsMore ? 44.0 : 20.0
        let markWidth: CGFloat = self.mark.image == nil ? 0.0 : 22.0
        self.moreButton.isHidden = !self.showsMore
        self.moreButton.frame = CGRect(x: bounds.width - 48.0, y: 0.0, width: 44.0, height: bounds.height)
        self.mark.frame = CGRect(x: bounds.width - trailing - markWidth, y: 0.0, width: markWidth, height: bounds.height)
        let textWidth = max(10.0, bounds.width - textX - trailing - markWidth - 6.0)
        if (self.artistLabel.text ?? "").isEmpty {
            self.titleLabel.frame = CGRect(x: textX, y: 0.0, width: textWidth, height: bounds.height)
            self.artistLabel.frame = .zero
        } else {
            self.titleLabel.frame = CGRect(x: textX, y: bounds.height / 2.0 - 20.0, width: textWidth, height: 21.0)
            self.artistLabel.frame = CGRect(x: textX, y: bounds.height / 2.0 + 1.0, width: textWidth, height: 18.0)
        }
        self.separator.frame = CGRect(x: textX, y: bounds.height - 0.5, width: bounds.width - textX, height: 0.5)
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        self.contentView.alpha = highlighted ? 0.55 : 1.0
    }
}

private final class VGLibraryButtonsView: UIView {
    private let playStone = VGQuartz()
    private let shuffleStone = VGQuartz()
    private var stoneNight = true
    let playButton = UIButton(type: .system)
    let shuffleButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        for (button, icon) in [(self.playButton, "play.fill"), (self.shuffleButton, "shuffle")] {
            button.layer.cornerRadius = 24
            button.layer.cornerCurve = .continuous
            button.titleLabel?.font = .systemFont(ofSize: 15.0, weight: .semibold)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.7
            button.setImage(UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15.0, weight: .bold)), for: .normal)
            self.addSubview(button)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setup(ru: Bool, theme: PresentationTheme) {
        stoneNight = theme.overallDarkAppearance
        self.playButton.setTitle(ru ? " Воспроизвести" : " Play", for: .normal)
        self.shuffleButton.setTitle(ru ? " Перемешать" : " Shuffle", for: .normal)
        for button in [self.playButton, self.shuffleButton] {
            let primary = button === self.playButton
            let accent = theme.list.itemAccentColor
            let ink = primary ? theme.list.itemBlocksBackgroundColor : accent
            button.backgroundColor = primary ? accent : theme.list.itemBlocksBackgroundColor.withAlphaComponent(0.90)
            button.tintColor = ink
            button.setTitleColor(ink, for: .normal)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = max(0.0, (self.bounds.width - 40.0 - 14.0) / 2.0)
        self.playButton.frame = CGRect(x: 20.0, y: 0.0, width: width, height: 48.0)
        self.shuffleButton.frame = CGRect(x: 20.0 + width + 14.0, y: 0.0, width: width, height: 48.0)
        playStone.attach(playButton.layer,size:playButton.bounds.size,radius:24,dark:!stoneNight)
        shuffleStone.attach(shuffleButton.layer,size:shuffleButton.bounds.size,radius:24,dark:stoneNight)
    }
}

/// A picture and a title in the middle of an empty screen, like Apple Music.
private func vgEmptyStateView(icon: String, title: String, theme: PresentationTheme) -> UIView {
    let container = UIView()
    let image = UIImageView(image: UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 56.0, weight: .regular)))
    image.tintColor = theme.list.itemSecondaryTextColor
    image.contentMode = .center
    let label = UILabel()
    label.text = title
    label.font = .systemFont(ofSize: 22.0, weight: .bold)
    label.textColor = theme.list.itemPrimaryTextColor
    label.textAlignment = .center
    label.numberOfLines = 0
    image.translatesAutoresizingMaskIntoConstraints = false
    label.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(image)
    container.addSubview(label)
    NSLayoutConstraint.activate([
        image.centerXAnchor.constraint(equalTo: container.centerXAnchor),
        image.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: -40.0),
        label.topAnchor.constraint(equalTo: image.bottomAnchor, constant: 16.0),
        label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 32.0),
        label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -32.0)
    ])
    return container
}

/// A table header that lays its contents out from its own width every time it changes.
private final class VGHeaderLayoutView: UIView {
    var onLayout: ((CGFloat) -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        if self.bounds.width > 0.0 {
            self.onLayout?(self.bounds.width)
        }
    }
}

// MARK: Base screen
private class VGLibraryListScreen: ViewController, UITableViewDataSource, UITableViewDelegate {
    private weak var quartzMist:VGLibraryMist?
    let context: AccountContext
    var presentationData: PresentationData
    let ru: Bool
    let tableView = UITableView(frame: .zero, style: .plain)
    let titleLabel = UILabel()
    var largeTitle: String = ""
    var observers: [NSObjectProtocol] = []
    private var miniPlayer: VGMiniPlayerBinding?
    private var listLayout: ContainerViewLayout?

    var accountId: Int64 {
        return self.context.account.peerId.toInt64()
    }

    init(context: AccountContext) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.ru = self.presentationData.strings.baseLanguageCode.hasPrefix("ru")
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))
        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.navigationItem.backBarButtonItem = UIBarButtonItem(title: self.presentationData.strings.Common_Back, style: .plain, target: nil, action: nil)
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func vgPush(_ controller: ViewController) {
        UISelectionFeedbackGenerator().selectionChanged()
        (self.navigationController as? NavigationController)?.pushViewController(controller)
    }

    func presentController(_ controller: ViewController) {
        self.present(controller, in: .window(.root))
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let theme = self.presentationData.theme
        self.displayNode.backgroundColor = theme.list.plainBackgroundColor
        self.displayNodeDidLoad()
        let mist = VGLibraryMist(frame:self.displayNode.view.bounds)
        self.quartzMist = mist
        mist.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        mist.isUserInteractionEnabled = false
        mist.configure(theme:theme)
        self.displayNode.view.insertSubview(mist,at:0)
        self.tableView.delaysContentTouches = false
        self.tableView.backgroundColor = .clear
        self.tableView.separatorStyle = .none
        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.rowHeight = 64.0
        self.tableView.keyboardDismissMode = .onDrag
        self.tableView.register(VGSongCell.self, forCellReuseIdentifier: "song")
        if #available(iOS 15.0, *) {
            self.tableView.sectionHeaderTopPadding = 0.0
        }
        self.titleLabel.font = .systemFont(ofSize: 34.0, weight: .bold)
        self.titleLabel.textColor = theme.list.itemPrimaryTextColor
        self.titleLabel.text = self.largeTitle
        self.displayNode.view.addSubview(self.tableView)
        self.buildHeader()
        // MARK: VGRAM — item 240: while a song plays, the mini player stays on every screen of «Музыка»
        let miniPlayer = VGMiniPlayerBinding(context: self.context, theme: theme, ru: self.ru)
        miniPlayer.visibilityChanged = { [weak self] in
            guard let self, let layout = self.listLayout else {
                return
            }
            self.containerLayoutUpdated(layout, transition: .immediate)
        }
        self.displayNode.view.addSubview(miniPlayer.view)
        self.miniPlayer = miniPlayer
    }

    /// The header above the rows; the large title by default.
    func buildHeader() {
        let header = VGHeaderLayoutView(frame: CGRect(x: 0.0, y: 0.0, width: UIScreen.main.bounds.width, height: 56.0))
        header.addSubview(self.titleLabel)
        header.onLayout = { [weak self] width in
            self?.titleLabel.frame = CGRect(x: 20.0, y: 4.0, width: max(0.0, width - 40.0), height: 44.0)
        }
        header.onLayout?(header.bounds.width)
        self.tableView.tableHeaderView = header
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        let bottomInset = max(layout.intrinsicInsets.bottom, layout.safeInsets.bottom)
        self.tableView.frame = CGRect(x: 0.0, y: top, width: layout.size.width, height: max(0.0, layout.size.height - top))
        self.listLayout = layout
        let miniVisible = self.miniPlayer?.isVisible ?? false
        self.tableView.contentInset = UIEdgeInsets(top: 0.0, left: 0.0, bottom: bottomInset + (miniVisible ? 88.0 : 16.0), right: 0.0)
        self.miniPlayer?.layout(in: layout.size, bottomInset: bottomInset)
        if let header = self.tableView.tableHeaderView, header.frame.width != layout.size.width {
            header.frame.size.width = layout.size.width
            header.setNeedsLayout()
            header.layoutIfNeeded()
            self.tableView.tableHeaderView = header
        }
    }

    // The title moves into the bar once the large one is scrolled away
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        quartzMist?.stone.move(0.5+0.5*sin(scrollView.contentOffset.y*0.005))
        let showTitle = scrollView.contentOffset.y > 44.0
        let title = showTitle ? self.largeTitle : ""
        if self.title != title {
            self.title = title
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return nil
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return 0
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        return UITableViewCell()
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        return nil
    }

    func styleCell(_ cell: VGSongCell) {
        let theme = self.presentationData.theme
        cell.titleLabel.textColor = theme.list.itemPrimaryTextColor
        cell.artistLabel.textColor = theme.list.itemSecondaryTextColor
        cell.separator.backgroundColor = theme.list.itemPlainSeparatorColor
        cell.moreButton.tintColor = theme.list.itemAccentColor
        cell.mark.tintColor = theme.list.itemSecondaryTextColor
        cell.cover.backgroundColor = theme.list.itemAccentColor.withAlphaComponent(0.12)
        cell.glyph.tintColor = theme.list.itemSecondaryTextColor
        let selected = UIView()
        selected.backgroundColor = theme.list.itemHighlightedBackgroundColor
        cell.selectedBackgroundView = selected
    }

    func loadCover(_ cell: VGSongCell, message: EngineRawMessage) {
        let token = "\(message.id)"
        cell.token = token
        cell.disposable?.dispose()
        cell.glyph.image = vgCrystalNote(cell.coverSize * 0.74)
        cell.disposable = (vgSongCover(context: self.context, message: message, size: 160.0)
        |> deliverOnMainQueue).start(next: { [weak cell] image in
            guard let cell, cell.token == token, let image else {
                return
            }
            cell.cover.image = image
            cell.glyph.image = nil
        })
    }
}

// MARK: Songs
private final class VGSongsScreen: VGLibraryListScreen, UITextFieldDelegate {
    enum Kind {
        case all
        case artist(String)
        case playlist(Int)
        case downloaded
        case search
    }

    private let kind: Kind
    private var songs: [VGSong] = []
    private var allSongs: [VGSong] = []
    private var loaded = false
    private var disposable: Disposable?
    private var downloadsDisposable: Disposable?
    private let buttons = VGLibraryButtonsView()
    private let artwork = UIImageView()
    private let artworkGlyph = UIImageView()
    private let subtitleLabel = UILabel()
    private let moreButton = UIButton(type: .system)
    private var searchField: UITextField?
    private var query = ""
    private lazy var recentQueries = VGMusicSearchHistory.load(self.accountId)
    private var showingRecents: Bool {
        self.isSearch && self.destination == nil && !self.recentQueries.isEmpty &&
            self.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func rememberQuery() {
        VGMusicSearchHistory.record(self.query, self.accountId)
        self.recentQueries = VGMusicSearchHistory.load(self.accountId)
    }
    // The music bot's answer for the current words (item 227)
    private var botResults: [ChatContextResult] = []
    private var botStatus: String?
    private var botQuery = ""
    private var botDisposable: Disposable?
    private var botTimer: Foundation.Timer?

    private let destination: (index: Int, playlist: VGPlaylist)?
    private var savedIds = Set<String>()
    private var savedBotRows = Set<Int>()
    private var inviteAfterAdding = false
    private var pickedSongs: [EngineRawMessage] = []
    init(context: AccountContext, kind: Kind, addingTo: (index: Int, playlist: VGPlaylist)? = nil) {
        self.destination = addingTo
        self.kind = kind
        super.init(context: context)
        vgMusicContext = context
        let ru = self.ru
        switch kind {
        case .all:
            self.largeTitle = ru ? "Песни" : "Songs"
        case let .artist(name):
            self.largeTitle = name
        case let .playlist(index):
            self.largeTitle = VGPlaylistStore.load(context.account.peerId.toInt64())[safe: index]?.displayName(ru: ru) ?? (ru ? "Плейлист" : "Playlist")
        case .downloaded:
            self.largeTitle = ru ? "Загружено" : "Downloaded"
        case .search:
            if let destination {
                self.largeTitle = destination.playlist.destinationTitle(ru: ru)
                self.savedIds = Set(destination.playlist.ids)
                self.titleLabel.adjustsFontSizeToFitWidth = true
                self.titleLabel.minimumScaleFactor = 0.55
                self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: ru ? "Готово" : "Done", style: .done, target: self, action: #selector(finishAdding))
            } else {
                self.largeTitle = ru ? "Поиск" : "Search"
            }
        }
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.disposable?.dispose()
        self.downloadsDisposable?.dispose()
        self.botDisposable?.dispose()
        self.botTimer?.invalidate()
    }

    private var playlistIndex: Int? {
        if case let .playlist(index) = self.kind {
            return index
        }
        return nil
    }

    private var isSearch: Bool {
        if case .search = self.kind {
            return true
        }
        return false
    }

    override func buildHeader() {
        // MARK: VGRAM — item 239: every frame is laid out again from the header's real width.
        // Autoresizing from a made-up width squeezed the header to zero first, so the cover
        // stuck to the left edge and the title and the buttons went off the right side.
        let theme = self.presentationData.theme
        let header = VGHeaderLayoutView()
        var layoutSteps: [(CGFloat) -> Void] = []
        var y: CGFloat = 4.0
        if let playlistIndex = self.playlistIndex {
            // A playlist: its cover in the middle, the name and the count under it
            let playlist = VGPlaylistStore.load(self.accountId)[safe: playlistIndex]
            let side = VGPlaylistLayout.side
            self.artwork.autoresizingMask = []
            self.artwork.layer.cornerRadius = 34.0
            self.artwork.layer.cornerCurve = .continuous
            self.artwork.clipsToBounds = true
            self.artwork.contentMode = .scaleAspectFill
            self.artworkGlyph.autoresizingMask = []
            self.artworkGlyph.contentMode = .center
            if playlist?.isFavorites == true {
                self.artwork.image = nil
                self.artwork.backgroundColor = theme.list.itemPrimaryTextColor.withAlphaComponent(0.06)
                self.artworkGlyph.image = UIImage(systemName: "star.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 90.0, weight: .bold))
                self.artworkGlyph.tintColor = self.presentationData.theme.list.itemAccentColor
            } else {
                self.artwork.image = vgGradientImage(seed: playlist?.name ?? "", size: CGSize(width: side, height: side))
                self.artworkGlyph.image = UIImage(systemName: "music.note.list", withConfiguration: UIImage.SymbolConfiguration(pointSize: 64.0, weight: .semibold))
                self.artworkGlyph.tintColor = UIColor(white: 1.0, alpha: 0.9)
            }
            header.addSubview(self.artwork)
            header.addSubview(self.artworkGlyph)
            layoutSteps.append { [weak self] width in
                guard let self else { return }
                self.artwork.frame = VGPlaylistLayout.artwork(width: width)
                self.artworkGlyph.frame = self.artwork.frame
            }
            y = VGPlaylistLayout.titleY
            self.titleLabel.font = .systemFont(ofSize: 22.0, weight: .bold)
            self.titleLabel.textAlignment = .center
            self.titleLabel.adjustsFontSizeToFitWidth = true
            self.titleLabel.minimumScaleFactor = 0.7
            header.addSubview(self.titleLabel)
            let titleY = y
            self.subtitleLabel.font = .systemFont(ofSize: 15.0, weight: .regular)
            self.subtitleLabel.textColor = theme.list.itemSecondaryTextColor
            self.subtitleLabel.textAlignment = .center
            header.addSubview(self.subtitleLabel)
            let subtitleY = VGPlaylistLayout.subtitleY
            self.moreButton.setImage(UIImage(systemName: "ellipsis.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28.0, weight: .regular)), for: .normal)
            self.moreButton.tintColor = theme.list.itemAccentColor
            self.moreButton.accessibilityLabel = self.ru ? "Действия с плейлистом" : "Playlist actions"
            self.moreButton.addTarget(self, action: #selector(self.playlistMorePressed), for: .touchUpInside)
            header.addSubview(self.moreButton)
            layoutSteps.append { [weak self] width in
                guard let self else { return }
                self.titleLabel.frame = CGRect(x: 20.0, y: titleY, width: max(0.0, width - 40.0), height: 28.0)
                self.subtitleLabel.frame = CGRect(x: 20.0, y: subtitleY, width: max(0.0, width - 40.0), height: 20.0)
                self.moreButton.frame = VGPlaylistLayout.more(width: width)
            }
        } else {
            header.addSubview(self.titleLabel)
            let titleY = y
            layoutSteps.append { [weak self] width in
                self?.titleLabel.frame = CGRect(x: 20.0, y: titleY, width: max(0.0, width - 40.0), height: 44.0)
            }
            y += 52.0
        }
        self.titleLabel.autoresizingMask = []
        self.subtitleLabel.autoresizingMask = []
        self.moreButton.autoresizingMask = []
        if self.playlistIndex != nil {
            for isAdd in [true, false] {
                let button = UIButton(type: .system)
                let title = isAdd ? (ru ? "Добавить песни" : "Add songs") : (ru ? "Слушать вместе" : "Listen together")
                button.accessibilityIdentifier = isAdd ? "VGRAM.Playlist.AddSongs" : "VGRAM.Music.Together"
                button.setTitle("  " + title, for: .normal)
                button.setImage(UIImage(systemName: isAdd ? "plus" : "person.2.fill"), for: .normal)
                button.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
                button.tintColor = theme.list.itemAccentColor
                button.backgroundColor = theme.list.itemAccentColor.withAlphaComponent(0.12)
                button.layer.cornerRadius = 14
                button.addTarget(self, action: isAdd ? #selector(addSongsPressed) : #selector(duetPressed), for: .touchUpInside)
                header.addSubview(button)
                layoutSteps.append { width in
                    button.frame = VGPlaylistLayout.action(width: width, add: isAdd)
                }
            }
            y = VGPlaylistLayout.height(empty: true)
            if self.songs.isEmpty {
                self.buttons.isHidden = true
            }
        }
        if self.isSearch {
            // The search field, like Apple Music's: everything matching shows as you type
            let field = UISearchTextField()
            field.placeholder = self.ru ? "Песни, артисты" : "Songs, artists"
            field.textColor = theme.list.itemPrimaryTextColor
            field.returnKeyType = .search
            field.clearButtonMode = .whileEditing
            field.autocorrectionType = .no
            field.delegate = self
            field.addTarget(self, action: #selector(self.queryChanged), for: .editingChanged)
            header.addSubview(field)
            self.searchField = field
            // The search settings: which music bot looks for songs that aren't in any chat yet
            let settings = UIButton(type: .system)
            settings.setImage(UIImage(systemName: "slider.horizontal.3", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.0, weight: .medium)), for: .normal)
            settings.tintColor = self.presentationData.theme.list.itemAccentColor
            settings.addTarget(self, action: #selector(self.searchSettingsPressed), for: .touchUpInside)
            header.addSubview(settings)
            let fieldY = y
            layoutSteps.append { width in
                field.frame = CGRect(x: 16.0, y: fieldY, width: max(0.0, width - 32.0 - 44.0), height: 38.0)
                settings.frame = CGRect(x: width - 16.0 - 40.0, y: fieldY - 1.0, width: 40.0, height: 40.0)
            }
            y += 50.0
        } else {
            self.buttons.setup(ru: self.ru, theme: theme)
            self.buttons.autoresizingMask = []
            self.buttons.playButton.addTarget(self, action: #selector(self.playPressed), for: .touchUpInside)
            self.buttons.shuffleButton.addTarget(self, action: #selector(self.shufflePressed), for: .touchUpInside)
            header.addSubview(self.buttons)
            let buttonsY = y
            layoutSteps.append { [weak self] width in
                guard let self else { return }
                self.buttons.frame = CGRect(x: 0.0, y: buttonsY, width: width, height: 48.0)
                self.buttons.setNeedsLayout()
            }
            y += 60.0
        }
        header.onLayout = { width in
            for step in layoutSteps {
                step(width)
            }
        }
        let initialWidth = self.tableView.bounds.width > 0.0 ? self.tableView.bounds.width : UIScreen.main.bounds.width
        header.frame = CGRect(x: 0.0, y: 0.0, width: initialWidth, height: y)
        header.onLayout?(initialWidth)
        self.tableView.tableHeaderView = header
    }

    // MARK: VGRAM — item 306: «Выбрать» — tick several songs, then add them to a playlist, download them or take them out
    private var selecting = false

    private func updateSelectButton() {
        if self.isSearch {
            return
        }
        if playlistIndex != nil && songs.isEmpty {
            self.navigationItem.leftBarButtonItem = nil
            self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: ru ? "Добавить" : "Add", style: .plain, target: self, action: #selector(addSongsPressed))
            return
        }
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: self.selecting ? (self.ru ? "Действия" : "Actions") : (self.ru ? "Выбрать" : "Select"), style: self.selecting ? .done : .plain, target: self, action: #selector(self.selectPressed))
        self.navigationItem.leftBarButtonItem = self.selecting ? UIBarButtonItem(title: self.presentationData.strings.Common_Cancel, style: .plain, target: self, action: #selector(self.cancelSelectPressed)) : nil
    }

    @objc private func selectPressed() {
        if !self.selecting {
            self.selecting = true
            self.tableView.allowsMultipleSelectionDuringEditing = true
            self.tableView.setEditing(true, animated: true)
            self.updateSelectButton()
            return
        }
        let chosen = (self.tableView.indexPathsForSelectedRows ?? []).filter { $0.section == 0 && $0.row < self.songs.count }.map { self.songs[$0.row] }
        guard !chosen.isEmpty else {
            return
        }
        let ru = self.ru
        let context = self.context
        let accountId = self.accountId
        let ids = chosen.map { VGPlaylistStore.idString($0.message.id) }
        let sheet = ActionSheetController(presentationData: self.presentationData)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "Выбрано песен: \(chosen.count)" : "\(chosen.count) songs chosen")]
        for (index, playlist) in VGPlaylistStore.load(accountId).enumerated() {
            items.append(ActionSheetButtonItem(title: (ru ? "В плейлист «" : "To «") + playlist.displayName(ru: ru) + "»", action: { [weak sheet, weak self] in
                sheet?.dismissAnimated()
                var list = VGPlaylistStore.load(accountId)
                if list[safe: index] == playlist {
                    for id in ids where !list[index].ids.contains(id) {
                        list[index].ids.append(id)
                    }
                    VGPlaylistStore.save(list, accountId)
                }
                self?.cancelSelectPressed()
            }))
        }
        items.append(ActionSheetButtonItem(title: ru ? "Скачать" : "Download", action: { [weak sheet, weak self] in
            sheet?.dismissAnimated()
            for song in chosen {
                let trackId = VGPlaylistStore.idString(song.message.id)
                if !VGDownloads.isDownloaded(trackId, accountId) && !VGDownloads.isInProgress(trackId) {
                    VGDownloads.download(context: context, message: song.message, completion: { _ in })
                }
            }
            self?.cancelSelectPressed()
        }))
        if let playlistIndex = self.playlistIndex, let expected = VGPlaylistStore.load(accountId)[safe: playlistIndex] {
            items.append(ActionSheetButtonItem(title: ru ? "Убрать из плейлиста" : "Remove from playlist", color: .destructive, action: { [weak sheet, weak self] in
                sheet?.dismissAnimated()
                var list = VGPlaylistStore.load(accountId)
                if list[safe: playlistIndex] == expected {
                    list[playlistIndex].ids.removeAll(where: { ids.contains($0) })
                    VGPlaylistStore.save(list, accountId)
                }
                self?.cancelSelectPressed()
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: self.presentationData.strings.Common_Cancel, action: { [weak sheet] in
            sheet?.dismissAnimated()
        })])])
        self.presentController(sheet)
    }

    @objc func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return indexPath.section == 0
    }

    @objc private func cancelSelectPressed() {
        self.selecting = false
        self.tableView.setEditing(false, animated: true)
        self.updateSelectButton()
    }

    override func loadDisplayNode() {
        super.loadDisplayNode()
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "action")
        self.updateSelectButton()
        self.reload()
        let refresh: (Notification) -> Void = { [weak self] _ in
            self?.reload()
        }
        self.observers.append(NotificationCenter.default.addObserver(forName: VGPlaylistStore.changed, object: nil, queue: .main, using: refresh))
        self.observers.append(NotificationCenter.default.addObserver(forName: VGLocalMusic.changed, object: nil, queue: .main, using: { [weak self] notification in
            guard let self, (notification.object as? Int64) == self.accountId else { return }
            self.reload()
        }))
        if case .downloaded = self.kind {
            self.downloadsDisposable = (vgDownloadChanges() |> deliverOnMainQueue).start(next: { [weak self] _ in
                self?.reload()
            })
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if self.destination == nil, self.isSearch, let field = self.searchField, (field.text ?? "").isEmpty {
            field.becomeFirstResponder()
        }
    }

    private func reload() {
        let context = self.context
        let ru = self.ru
        let accountId = self.accountId
        let signal: Signal<[VGSong], NoError>
        switch self.kind {
        case .all, .search:
            signal = vgLibrarySongs(context: context, ru: ru)
        case let .artist(name):
            signal = vgLibrarySongs(context: context, ru: ru)
            |> map { songs in
                return songs.filter { $0.artist.caseInsensitiveCompare(name) == .orderedSame }
            }
        case let .playlist(index):
            let playlist = VGPlaylistStore.load(accountId)[safe: index]
            let ids = (playlist?.ids ?? []).compactMap(VGPlaylistStore.messageId)
            let own = vgMessagesByIds(context: context, ids: ids, localOnly: false)
            |> map { messages in
                return messages.compactMap { vgSongInfo($0, ru: ru) }
            }
            if let chatPeerId = playlist?.chatPeerId, chatPeerId != accountId {
                // MARK: VGRAM — item 318: a joint playlist also has every song sent to its chat, newest first
                let chat = context.engine.messages.searchMessages(location: .peer(peerId: EnginePeer.Id(chatPeerId), fromId: nil, tags: .music, reactions: nil, threadId: nil, minDate: nil, maxDate: nil), query: "", state: nil, limit: 400)
                |> map { result, _ -> [VGSong] in
                    return vgUniqueSongs(result.messages.sorted(by: { $0.timestamp > $1.timestamp }), ru: ru)
                }
                signal = combineLatest(own |> take(1), chat |> take(1))
                |> map { own, chat -> [VGSong] in
                    var seen = Set(chat.map { $0.message.id })
                    var result = chat
                    for song in own where seen.insert(song.message.id).inserted {
                        result.append(song)
                    }
                    return result
                }
            } else {
                signal = own
            }
        case .downloaded:
            let ids = VGDownloads.load(accountId).compactMap { VGPlaylistStore.messageId($0.id) }
            signal = vgMessagesByIds(context: context, ids: ids, localOnly: true)
            |> map { messages in
                return messages.compactMap { vgSongInfo($0, ru: ru) }
            }
        }
        self.disposable?.dispose()
        self.disposable = (signal
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak self] songs in
            guard let self else {
                return
            }
            self.loaded = true
            self.allSongs = songs
            self.applyFilter()
        })
    }

    private func applyFilter() {
        if self.isSearch {
            let words = vgSearchKey(self.query).split(separator: " ").map(String.init)
            if words.isEmpty {
                self.songs = self.destination == nil ? [] : self.allSongs
            } else {
                self.songs = self.allSongs.filter { song in
                    let text = vgSearchKey(song.title + " " + song.artist)
                    return words.allSatisfy { text.contains($0) }
                }
            }
        } else {
            self.songs = self.allSongs
        }
        if let playlistIndex = self.playlistIndex {
            let playlist = VGPlaylistStore.load(self.accountId)[safe: playlistIndex]
            self.largeTitle = playlist?.displayName(ru: self.ru) ?? self.largeTitle
            self.titleLabel.text = self.largeTitle
            let count = self.songs.count
            self.subtitleLabel.text = self.ru ? "\(count) \(vgSongsWord(count))" : "\(count) songs"
            // MARK: VGRAM — item 241: a playlist still being imported says how far it has got
            if let key = playlist?.importId, let job = VGPlaylistImportJob.running(playlistKey: key) {
                let done = min(job.index, job.tracks.count)
                self.subtitleLabel.text = (self.subtitleLabel.text ?? "") + (self.ru ? " · добавляются: \(done) из \(job.tracks.count)" : " · adding: \(done) of \(job.tracks.count)")
            }
            if playlist?.isFavorites != true, let first = self.songs.first {
                let _ = (vgSongCover(context: self.context, message: first.message, size: 460.0)
                |> take(1)
                |> deliverOnMainQueue).start(next: { [weak self] image in
                    if let self, let image {
                        self.artwork.image = image
                        self.artworkGlyph.image = nil
                    }
                })
            }
        }
        self.buttons.isHidden = self.songs.isEmpty
        if playlistIndex != nil {
            if songs.isEmpty && selecting {
                selecting = false
                tableView.setEditing(false, animated: false)
            }
            updateSelectButton()
            if let header = tableView.tableHeaderView {
                let height = VGPlaylistLayout.height(empty: songs.isEmpty)
                if header.frame.height != height {
                    header.frame.size.height = height
                    tableView.tableHeaderView = header
                }
            }
        }
        self.updateEmptyState()
        self.tableView.reloadData()
    }

    private func updateEmptyState() {
        guard self.loaded, self.songs.isEmpty else {
            self.tableView.backgroundView = nil
            return
        }
        let theme = self.presentationData.theme
        let ru = self.ru
        switch self.kind {
        case .downloaded:
            self.tableView.backgroundView = vgEmptyStateView(icon: "arrow.down.circle", title: ru ? "Нет загрузок" : "No Downloads", theme: theme)
        case .playlist:
            // The header already shows a zero count and an actionable Add Songs button.
            self.tableView.backgroundView = nil
        case .search:
            if self.query.trimmingCharacters(in: .whitespaces).isEmpty || vgMusicSearchBot() != nil {
                self.tableView.backgroundView = nil
            } else {
                self.tableView.backgroundView = vgEmptyStateView(icon: "magnifyingglass", title: ru ? "Ничего не найдено" : "No Results", theme: theme)
            }
        default:
            self.tableView.backgroundView = vgEmptyStateView(icon: "music.note", title: ru ? "Песен пока нет" : "No Songs", theme: theme)
        }
    }

    @objc private func queryChanged() {
        self.query = self.searchField?.text ?? ""
        self.savedBotRows.removeAll()
        self.botDisposable?.dispose()
        self.botQuery = ""
        self.botResults.removeAll()
        self.botStatus = nil
        self.applyFilter()
        // The bot is asked once typing pauses, so every letter doesn't send a request
        self.botTimer?.invalidate()
        self.botTimer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false, block: { [weak self] _ in
            self?.searchBot()
        })
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        self.botTimer?.invalidate()
        self.searchBot()
        return true
    }

    private func searchBot(force: Bool = false, rememberRecent: Bool = true) {
        let query = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard force || query != self.botQuery else {
            return
        }
        self.botQuery = query
        if rememberRecent && !query.isEmpty { self.rememberQuery() }
        self.savedBotRows.removeAll()
        self.botDisposable?.dispose()
        self.botResults = []
        guard !query.isEmpty, let bot = vgMusicSearchBot() else {
            self.botStatus = nil
            self.tableView.reloadData()
            return
        }
        self.botStatus = self.ru ? "Ищу песни…" : "Searching…"
        self.tableView.reloadData()
        self.botDisposable = (vgBotSearch(context: self.context, bot: bot, query: query, ru: self.ru)
        |> deliverOnMainQueue).start(next: { [weak self] result in
            guard let self, self.botQuery == query else {
                return
            }
            switch result {
            case let .results(results, _):
                self.botResults = results
                self.botStatus = nil
            case let .message(text):
                self.botStatus = text
            }
            self.updateEmptyState()
            self.tableView.reloadData()
        })
    }

    @objc private func searchSettingsPressed() {
        let ru = self.ru
        let sheet = ActionSheetController(presentationData: self.presentationData)
        var items: [ActionSheetItem] = []
        items.append(ActionSheetButtonItem(title: vgMusicSearchBot() == nil ? (ru ? "Выбрать бота" : "Choose a bot") : (ru ? "Сменить бота" : "Change the bot"), action: { [weak self, weak sheet] in
            sheet?.dismissAnimated()
            self?.chooseBot()
        }))
        if vgMusicSearchBot() != nil {
            items.append(ActionSheetButtonItem(title: ru ? "Искать только в моей музыке" : "Search only my music", color: .destructive, action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                UserDefaults.standard.set("", forKey: "vadogram.musicBot")
                self?.searchBot(force: true)
                self?.updateEmptyState()
            }))
        }
        self.recentQueries = VGMusicSearchHistory.load(self.accountId)
        if self.destination == nil && !self.recentQueries.isEmpty {
            items.append(ActionSheetButtonItem(title: ru ? "Очистить историю" : "Clear history", color: .destructive, action: { [weak self, weak sheet] in
                guard let self, let sheet else { return }
                sheet.dismissed = { [weak self] cancelled in
                    guard !cancelled else { return }
                    DispatchQueue.main.async { [weak self] in self?.confirmClearMusicSearchHistory() }
                }
                sheet.dismissAnimated()
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: self.presentationData.strings.Common_Cancel, action: { [weak sheet] in
            sheet?.dismissAnimated()
        })])])
        self.searchField?.resignFirstResponder()
        self.presentController(sheet)
    }

    private func confirmClearMusicSearchHistory() {
        guard self.destination == nil, !VGMusicSearchHistory.load(self.accountId).isEmpty else { return }
        let ru = self.ru
        let alert = textAlertController(context: self.context, title: ru ? "Очистить историю поиска?" : "Clear search history?", text: ru ? "Будут удалены только поисковые запросы в Музыке. Песни и плейлисты останутся." : "Only your music search queries will be removed. Songs and playlists will stay.", actions: [
            TextAlertAction(type: .genericAction, title: self.presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: ru ? "Очистить" : "Clear", action: { [weak self] in
                self?.clearMusicSearchHistory()
            })
        ])
        self.presentController(alert)
    }

    private func clearMusicSearchHistory() {
        guard self.destination == nil else { return }
        // A search already queued by typing should continue, but must not
        // immediately recreate the entry the listener just removed.
        if self.botTimer?.isValid == true {
            self.botTimer?.invalidate()
            self.botTimer = nil
            self.searchBot(rememberRecent: false)
        }
        VGMusicSearchHistory.clear(self.accountId)
        self.recentQueries.removeAll()
        self.updateEmptyState()
        self.tableView.reloadData()
    }

    private func chooseBot() {
        vgAskMusicSearchBot(context: self.context, present: { [weak self] c in
            self?.presentController(c)
        }, completion: { [weak self] bot in
            guard let self, bot != nil else {
                return
            }
            self.searchBot(force: true)
            self.updateEmptyState()
            self.searchField?.becomeFirstResponder()
        })
    }

    /// What the bot section shows: a line (choose a bot, searching, nothing found) or the songs.
    private var botRowsAreStatus: Bool {
        return vgMusicSearchBot() == nil || self.botStatus != nil
    }

    private func play(from index: Int, shuffled: Bool, wholePlaylist: Bool = false) {
        var queue = self.songs.map { $0.message }
        guard !queue.isEmpty else {
            return
        }
        var first = queue[min(max(0, index), queue.count - 1)]
        if shuffled {
            queue.shuffle()
            first = queue[0]
        }
        if let room = VGDuet.session(context), room.accepted, self.playlistIndex != nil, wholePlaylist {
            vgDuetOptions(room,queue,title:largeTitle,playlist:true,present:{ [weak self] c in self?.presentController(c) },done:{ [weak room] in room?.presentPanel() })
            return
        }
        vgPlayTrack(context: self.context, message: first, queue: queue, navigationController: self.navigationController as? NavigationController, present: { [weak self] c in
            self?.presentController(c)
        })
    }

    @objc private func playPressed() {
        self.play(from: 0, shuffled: false, wholePlaylist:true)
    }

    @objc private func shufflePressed() {
        self.play(from: 0, shuffled: true, wholePlaylist:true)
    }

    @objc private func addSongsPressed() {
        pickSongs(invite: false)
    }

    private func pickSongs(invite: Bool) {
        guard let index = playlistIndex, let playlist = VGPlaylistStore.load(accountId)[safe: index] else { return }
        if selecting { cancelSelectPressed() }
        let picker = VGSongsScreen(context: context, kind: .search, addingTo: (index, playlist))
        picker.inviteAfterAdding = invite
        if invite { picker.largeTitle = ru ? "Выбери песни для двоих" : "Pick songs to share" }
        vgPush(picker)
    }

    @objc private func finishAdding() {
        searchField?.resignFirstResponder()
        if inviteAfterAdding && pickedSongs.isEmpty {
            vgDuetNotice(context, ru ? "Сначала выбери хотя бы одну песню" : "Choose at least one song")
            return
        }
        let _ = navigationController?.popViewController(animated: true)
        if inviteAfterAdding, let destination {
            vgDuetInvite(context, songs: pickedSongs, title: destination.playlist.displayName(ru: ru))
        }
    }

    private func savePickedSong(_ message: EngineRawMessage, botRow: Int? = nil) {
        guard let destination, let file = vgMessageFile(message), !file.isVoice, !file.isInstantVideo else { return }
        let id = VGPlaylistStore.idString(vgRealSongId(message.id))
        let list = VGPlaylistStore.load(accountId)
        if list[safe: destination.index]?.ids.contains(id) != true {
            guard VGPlaylistStore.add(id, to: destination.index, expected: destination.playlist, context: context) else {
                vgDuetNotice(context, ru ? "Плейлист изменился. Открой его заново." : "The playlist changed. Please reopen it.")
                return
            }
            UISelectionFeedbackGenerator().selectionChanged()
        }
        if savedIds.insert(id).inserted && inviteAfterAdding { pickedSongs.append(message) }
        if let botRow { savedBotRows.insert(botRow) }
        tableView.reloadData()
    }

    private func showAddMark(_ cell: VGSongCell, added: Bool) {
        cell.showsMore = false
        cell.mark.image = UIImage(systemName: added ? "checkmark.circle.fill" : "plus.circle")
        cell.mark.tintColor = presentationData.theme.list.itemAccentColor
        cell.accessibilityValue = added ? (ru ? "Добавлено" : "Added") : (ru ? "Добавить" : "Add")
    }

    @objc private func duetPressed() {
        let tracks = songs.map { $0.message }
        if let room = VGDuet.session(context) {
            guard room.accepted, !tracks.isEmpty else { room.presentPanel(); return }
            vgDuetOptions(room,tracks,title:largeTitle,playlist:true,present:{ [weak self] c in self?.presentController(c) },done:{ [weak room] in room?.presentPanel() })
        } else if tracks.isEmpty {
            pickSongs(invite: true)
        } else { vgDuetInvite(context,songs:tracks,title:largeTitle) }
    }

    @objc private func playlistMorePressed() {
        guard let playlistIndex = self.playlistIndex else {
            return
        }
        let ru = self.ru
        let context = self.context
        let accountId = self.accountId
        let songs = self.songs
        guard let expected = VGPlaylistStore.load(accountId)[safe: playlistIndex] else { return }
        let isFavorites = expected.isFavorites
        let sheet = ActionSheetController(presentationData: self.presentationData)
        var items: [ActionSheetItem] = []
        items.append(ActionSheetButtonItem(title: ru ? "Добавить песни" : "Add songs", action: { [weak self, weak sheet] in
            sheet?.dismissAnimated()
            self?.addSongsPressed()
        }))
        items.append(ActionSheetButtonItem(title: ru ? "Слушать вместе" : "Listen together", action: { [weak self, weak sheet] in
            sheet?.dismissAnimated()
            self?.duetPressed()
        }))
        if songs.contains(where: { !VGDownloads.isDownloaded(VGPlaylistStore.idString($0.message.id), accountId) }) {
            items.append(ActionSheetButtonItem(title: ru ? "Скачать весь плейлист" : "Download the playlist", action: { [weak sheet] in
                sheet?.dismissAnimated()
                for song in songs {
                    VGDownloads.download(context: context, message: song.message, completion: { _ in })
                }
            }))
        }
        // MARK: VGRAM — item 318: a playlist is shared as one link; someone with VGRAM who taps it gets the playlist
        // (its songs are found again with the music bot), anyone else just sees the list's name
        if !songs.isEmpty {
            let playlistName = VGPlaylistStore.load(accountId)[safe: playlistIndex]?.displayName(ru: ru) ?? (ru ? "Плейлист" : "Playlist")
            let tracks = songs.map { ($0.artist, $0.title) }
            items.append(ActionSheetButtonItem(title: ru ? "Поделиться ссылкой" : "Share a link", action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                let controller = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyWriteable, .excludeDisabled]))
                controller.peerSelected = { [weak controller] peer, threadId in
                    controller?.dismiss()
                    guard let link = vgPlaylistShareLink(name: playlistName, tracks: tracks) else {
                        return
                    }
                    let title = "🎵 " + playlistName + " · " + (ru ? "\(tracks.count) песен" : "\(tracks.count) songs")
                    let text = title + "\n" + (ru ? "Открой в VGRAM — плейлист добавится к тебе" : "Open in VGRAM to add the playlist")
                    let entity = MessageTextEntity(range: 0 ..< (title as NSString).length, type: .TextUrl(url: link))
                    let message: EnqueueMessage = .message(text: text, attributes: [TextEntitiesMessageAttribute(entities: [entity]), OutgoingContentInfoMessageAttribute(flags: [.disableLinkPreviews])], inlineStickers: [:], mediaReference: nil, threadId: threadId, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
                    let _ = enqueueMessages(account: context.account, peerId: peer.id, messages: [message]).startStandalone()
                }
                self?.vgPush(controller)
            }))
        }
        // MARK: VGRAM — item 318: a joint playlist, shared through a chat
        if let chatPeerId = VGPlaylistStore.load(accountId)[safe: playlistIndex]?.chatPeerId {
            items.append(ActionSheetButtonItem(title: ru ? "Открыть чат плейлиста" : "Open the playlist's chat", action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                guard let navigationController = self?.navigationController as? NavigationController else {
                    return
                }
                let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id(chatPeerId)))
                |> deliverOnMainQueue).startStandalone(next: { peer in
                    guard let peer else {
                        return
                    }
                    context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer)))
                })
            }))
            items.append(ActionSheetButtonItem(title: ru ? "Сделать обычным плейлистом" : "Make it a regular playlist", action: { [weak sheet] in
                sheet?.dismissAnimated()
                var list = VGPlaylistStore.load(accountId)
                if list[safe: playlistIndex] == expected {
                    list[playlistIndex].chatPeerId = nil
                    VGPlaylistStore.save(list, accountId)
                }
            }))
        } else if !isFavorites {
            items.append(ActionSheetButtonItem(title: ru ? "Сделать совместным с чатом" : "Make it joint with a chat", action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                let controller = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyWriteable, .excludeDisabled]))
                controller.peerSelected = { [weak self, weak controller] peer, _ in
                    controller?.dismiss()
                    var list = VGPlaylistStore.load(accountId)
                    guard peer.id != context.account.peerId, list[safe: playlistIndex] == expected else {
                        return
                    }
                    let songIds = list[playlistIndex].ids.compactMap(VGPlaylistStore.messageId).filter { $0.namespace == Namespaces.Message.Cloud && $0.peerId != peer.id }
                    list[playlistIndex].chatPeerId = peer.id.toInt64()
                    VGPlaylistStore.save(list, accountId)
                    // The songs already in it go to the chat once, so the other side has them too
                    if !songIds.isEmpty {
                        let name = list[playlistIndex].displayName(ru: ru)
                        var messages: [EnqueueMessage] = [.message(text: (ru ? "🎵 Совместный плейлист «" : "🎵 Joint playlist «") + name + "»", attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])]
                        for id in songIds {
                            messages.append(.forward(source: id, threadId: nil, grouping: .none, attributes: [], correlationId: nil))
                        }
                        let _ = enqueueMessages(account: context.account, peerId: peer.id, messages: messages).startStandalone()
                    }
                    self?.presentController(textAlertController(context: context, title: ru ? "Совместный плейлист" : "Joint playlist", text: ru ? "Теперь в плейлисте все песни из этого чата. Песня, добавленная в плейлист, отправляется в чат, а песня, которую кто-то пришлёт в чат, появляется в плейлисте." : "The playlist now has every song from this chat. A song you add is sent to the chat, and a song anyone sends there shows up in the playlist.", actions: [TextAlertAction(type: .defaultAction, title: context.sharedContext.currentPresentationData.with { $0 }.strings.Common_OK, action: {})]))
                }
                self?.vgPush(controller)
            }))
        }
        if !isFavorites {
            items.append(ActionSheetButtonItem(title: ru ? "Переименовать" : "Rename", action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                let current = expected.name
                self?.presentController(promptController(context: context, text: ru ? "Название плейлиста" : "Playlist name", value: current, characterLimit: 60, apply: { value in
                    guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                        return
                    }
                    var list = VGPlaylistStore.load(accountId)
                    if list[safe: playlistIndex] == expected {
                        list[playlistIndex].name = name
                        VGPlaylistStore.save(list, accountId)
                    }
                }))
            }))
            items.append(ActionSheetButtonItem(title: ru ? "Удалить плейлист" : "Delete playlist", color: .destructive, action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                if VGPlaylistStore.remove(at: playlistIndex, expected: expected, accountId) {
                    let _ = self?.navigationController?.popViewController(animated: true)
                }
            }))
        }
        if items.isEmpty {
            return
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: self.presentationData.strings.Common_Cancel, action: { [weak sheet] in
            sheet?.dismissAnimated()
        })])])
        self.presentController(sheet)
    }

    @objc private func botSongMorePressed(_ sender: UIButton) {
        guard botResults.indices.contains(sender.tag) else { return }
        searchField?.resignFirstResponder()
        let context = self.context
        vgPlayBotResult(context: context, result: botResults[sender.tag], present: { [weak self] in self?.presentController($0) }, play: { [weak self] song, _ in
            vgPresentSongActions(context: context, message: song, playlistIndex: nil, host: self, present: { [weak self] in self?.presentController($0) })
        })
    }

    @objc private func songMorePressed(_ sender: UIButton) {
        let index = sender.tag
        guard index >= 0, index < self.songs.count else {
            return
        }
        vgPresentSongActions(context: self.context, message: self.songs[index].message, playlistIndex: self.playlistIndex, host: self, present: { [weak self] c in
            self?.presentController(c)
        })
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return self.isSearch ? 2 : 1
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 1 {
            // The music bot: songs that are in no chat yet, right under the field (item 227)
            if self.query.trimmingCharacters(in: .whitespaces).isEmpty {
                return 0
            }
            return self.botRowsAreStatus ? 1 : self.botResults.count
        }
        return self.showingRecents ? self.recentQueries.count : self.songs.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if self.showingRecents {
            return section == 0 ? (self.ru ? "История поиска" : "Recent searches") : nil
        }
        guard self.isSearch, !self.query.trimmingCharacters(in: .whitespaces).isEmpty else {
            return nil
        }
        if section == 0 {
            return self.songs.isEmpty ? nil : (self.ru ? "Моя музыка" : "My Music")
        }
        return self.ru ? "Поиск песен в Telegram" : "Songs on Telegram"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if self.showingRecents && indexPath.section == 0 {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            var content = cell.defaultContentConfiguration()
            content.image = UIImage(systemName: "clock")
            content.text = self.recentQueries[safe: indexPath.row]
            content.textProperties.color = self.presentationData.theme.list.itemPrimaryTextColor
            content.imageProperties.tintColor = self.presentationData.theme.list.itemSecondaryTextColor
            cell.contentConfiguration = content
            cell.backgroundColor = .clear
            return cell
        }
        if indexPath.section == 1 && self.botRowsAreStatus {
            let cell = tableView.dequeueReusableCell(withIdentifier: "action", for: indexPath)
            cell.backgroundColor = .clear
            var content = cell.defaultContentConfiguration()
            if vgMusicSearchBot() == nil {
                content.text = self.ru ? "Выбрать бота поиска музыки" : "Choose a music search bot"
                content.secondaryText = self.ru ? "Один раз, потом ищет прямо здесь" : "Once, then it searches right here"
                content.textProperties.color = self.presentationData.theme.list.itemAccentColor
                content.image = UIImage(systemName: "sparkle.magnifyingglass")
                content.imageProperties.tintColor = self.presentationData.theme.list.itemAccentColor
            } else {
                content.text = self.botStatus
                content.textProperties.color = self.presentationData.theme.list.itemSecondaryTextColor
                content.image = UIImage(systemName: "magnifyingglass")
                content.imageProperties.tintColor = self.presentationData.theme.list.itemSecondaryTextColor
            }
            content.secondaryTextProperties.color = self.presentationData.theme.list.itemSecondaryTextColor
            cell.contentConfiguration = content
            return cell
        }
        if indexPath.section == 1 {
            // Play the inline result from the local music library.
            let cell = tableView.dequeueReusableCell(withIdentifier: "song", for: indexPath) as! VGSongCell
            self.styleCell(cell)
            cell.round = false
            cell.coverSize = 48.0
            cell.showsMore = false
            cell.disposable?.dispose()
            cell.token = ""
            cell.cover.image = nil
            cell.mark.image = nil
            cell.glyph.image = vgCrystalNote(26)
            let (title, artist) = vgBotResultTitle(self.botResults[indexPath.row], ru: self.ru)
            cell.titleLabel.text = title
            cell.artistLabel.text = artist
            if destination != nil {
                showAddMark(cell, added: savedBotRows.contains(indexPath.row))
            } else {
                cell.showsMore = true
                cell.moreButton.tag = indexPath.row
                cell.moreButton.removeTarget(nil, action: nil, for: .allEvents)
                cell.moreButton.addTarget(self, action: #selector(botSongMorePressed(_:)), for: .touchUpInside)
            }
            cell.setNeedsLayout()
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "song", for: indexPath) as! VGSongCell
        self.styleCell(cell)
        let song = self.songs[indexPath.row]
        cell.round = false
        cell.coverSize = 48.0
        cell.showsMore = true
        cell.titleLabel.text = song.title
        cell.artistLabel.text = song.artist
        let trackId = VGPlaylistStore.idString(song.message.id)
        if VGDownloads.isDownloaded(trackId, self.accountId) {
            cell.mark.image = UIImage(systemName: "arrow.down.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13.0, weight: .regular))
        } else if VGDownloads.isInProgress(trackId) {
            cell.mark.image = UIImage(systemName: "arrow.down.circle.dotted", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13.0, weight: .regular))
        }
        cell.moreButton.tag = indexPath.row
        cell.moreButton.removeTarget(nil, action: nil, for: .allEvents)
        cell.moreButton.addTarget(self, action: #selector(self.songMorePressed(_:)), for: .touchUpInside)
        if destination != nil {
            showAddMark(cell, added: savedIds.contains(VGPlaylistStore.idString(vgRealSongId(song.message.id))))
        }
        self.loadCover(cell, message: song.message)
        cell.setNeedsLayout()
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if self.selecting {
            return
        }
        tableView.deselectRow(at: indexPath, animated: true)
        if self.showingRecents {
            if self.recentQueries.indices.contains(indexPath.row) {
                self.searchField?.text = self.recentQueries[indexPath.row]
                self.queryChanged()
                self.botTimer?.invalidate()
                self.searchBot()
            }
            return
        }
        if self.isSearch { self.rememberQuery() }
        if indexPath.section == 1 {
            if vgMusicSearchBot() == nil {
                self.chooseBot()
                return
            }
            guard !self.botRowsAreStatus, indexPath.row < self.botResults.count else {
                return
            }
            if self.destination != nil && self.savedBotRows.contains(indexPath.row) { return }
            self.searchField?.resignFirstResponder()
            let context = self.context
            vgPlayBotResult(context: context, result: self.botResults[indexPath.row], present: { [weak self] c in
                self?.presentController(c)
            }, play: { [weak self] message, queue in
                if let self, self.destination != nil {
                    self.savePickedSong(message, botRow: indexPath.row)
                    return
                }
                vgPlayTrack(context: context, message: message, queue: queue, navigationController: self?.navigationController as? NavigationController, present: { [weak self] c in
                    self?.presentController(c)
                })
            })
            return
        }
        self.searchField?.resignFirstResponder()
        guard songs.indices.contains(indexPath.row) else { return }
        if destination != nil {
            savePickedSong(songs[indexPath.row].message)
            return
        }
        self.play(from: indexPath.row, shuffled: false)
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 0, let playlistIndex = self.playlistIndex, indexPath.row < self.songs.count else {
            return nil
        }
        let accountId = self.accountId
        guard let expected = VGPlaylistStore.load(accountId)[safe: playlistIndex] else { return nil }
        let trackId = VGPlaylistStore.idString(self.songs[indexPath.row].message.id)
        let action = UIContextualAction(style: .destructive, title: self.ru ? "Убрать" : "Remove", handler: { _, _, completion in
            var list = VGPlaylistStore.load(accountId)
            if list[safe: playlistIndex] == expected {
                list[playlistIndex].ids.removeAll(where: { $0 == trackId })
                VGPlaylistStore.save(list, accountId)
                completion(true)
            } else { completion(false) }
        })
        return UISwipeActionsConfiguration(actions: [action])
    }
}

// MARK: Artists
private final class VGArtistsScreen: VGLibraryListScreen {
    private var artists: [(name: String, songs: [VGSong])] = []
    private var loaded = false
    private var disposable: Disposable?

    override init(context: AccountContext) {
        super.init(context: context)
        self.largeTitle = self.ru ? "Артисты" : "Artists"
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.disposable?.dispose()
    }

    override func loadDisplayNode() {
        super.loadDisplayNode()
        self.tableView.rowHeight = 68.0
        let ru = self.ru
        self.disposable = (vgLibrarySongs(context: self.context, ru: ru)
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak self] songs in
            guard let self else {
                return
            }
            var groups: [String: [VGSong]] = [:]
            var names: [String: String] = [:]
            for song in songs where !song.artist.isEmpty {
                let key = song.artist.lowercased()
                groups[key, default: []].append(song)
                if names[key] == nil {
                    names[key] = song.artist
                }
            }
            self.artists = groups.map { item -> (name: String, songs: [VGSong]) in
                return (name: names[item.key] ?? item.key, songs: item.value)
            }.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
            self.loaded = true
            self.tableView.backgroundView = self.artists.isEmpty ? vgEmptyStateView(icon: "music.mic", title: ru ? "Артистов пока нет" : "No Artists", theme: self.presentationData.theme) : nil
            self.tableView.reloadData()
        })
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.artists.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "song", for: indexPath) as! VGSongCell
        self.styleCell(cell)
        let artist = self.artists[indexPath.row]
        cell.round = true
        cell.coverSize = 52.0
        cell.showsMore = false
        cell.titleLabel.font = .systemFont(ofSize: 17.0, weight: .regular)
        cell.titleLabel.text = artist.name
        let count = artist.songs.count
        cell.artistLabel.text = self.ru ? "\(count) \(vgSongsWord(count))" : (count == 1 ? "1 song" : "\(count) songs")
        cell.mark.image = UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13.0, weight: .semibold))
        cell.mark.tintColor = self.presentationData.theme.list.disclosureArrowColor
        if let first = artist.songs.first {
            self.loadCover(cell, message: first.message)
            cell.glyph.image = UIImage(systemName: "music.mic", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20.0, weight: .regular))
        }
        cell.setNeedsLayout()
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        self.vgPush(VGSongsScreen(context: self.context, kind: .artist(self.artists[indexPath.row].name)))
    }
}

// MARK: Playlists
private final class VGPlaylistsScreen: VGLibraryListScreen {
    private var playlists: [VGPlaylist] = []
    private var coverDisposables: [Int: Disposable] = [:]
    private var covers: [Int: UIImage] = [:]

    override func buildHeader() {
        super.buildHeader()
        guard let header = tableView.tableHeaderView as? VGHeaderLayoutView else { return }
        let button = UIButton(type: .system)
        button.accessibilityIdentifier = "VGRAM.Playlists.ListenTogether"
        button.setTitle(ru ? "  Слушать вместе" : "  Listen together", for: .normal)
        button.setImage(UIImage(systemName: "person.2.fill"), for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        button.tintColor = presentationData.theme.list.itemAccentColor
        button.backgroundColor = presentationData.theme.list.itemAccentColor.withAlphaComponent(0.12)
        button.layer.cornerRadius = 14
        button.addTarget(self, action: #selector(listenTogetherPressed), for: .touchUpInside)
        header.addSubview(button)
        let layout = header.onLayout
        header.onLayout = { width in
            layout?(width)
            button.frame = CGRect(x: 16, y: 58, width: max(0, width - 32), height: 46)
        }
        header.frame.size.height = 114
        header.onLayout?(header.bounds.width)
        tableView.tableHeaderView = header
    }

    @objc private func listenTogetherPressed() { vgStartTogether(context: context) }

    override init(context: AccountContext) {
        super.init(context: context)
        self.largeTitle = self.ru ? "Плейлисты" : "Playlists"
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for disposable in self.coverDisposables.values {
            disposable.dispose()
        }
    }

    override func loadDisplayNode() {
        super.loadDisplayNode()
        self.tableView.rowHeight = 76.0
        self.reload()
        self.observers.append(NotificationCenter.default.addObserver(forName: VGPlaylistStore.changed, object: nil, queue: .main, using: { [weak self] _ in
            self?.reload()
        }))
    }

    private func reload() {
        self.playlists = VGPlaylistStore.load(self.accountId)
        self.covers = [:]
        for disposable in self.coverDisposables.values {
            disposable.dispose()
        }
        self.coverDisposables = [:]
        let ru = self.ru
        for (index, playlist) in self.playlists.enumerated() where !playlist.isFavorites {
            guard let firstId = playlist.ids.first.flatMap(VGPlaylistStore.messageId) else {
                continue
            }
            let context = self.context
            self.coverDisposables[index] = (vgMessagesByIds(context: context, ids: [firstId], localOnly: false)
            |> mapToSignal { messages -> Signal<UIImage?, NoError> in
                guard let message = messages.first, vgSongInfo(message, ru: ru) != nil else {
                    return .single(nil)
                }
                return vgSongCover(context: context, message: message, size: 160.0)
            }
            |> take(1)
            |> deliverOnMainQueue).start(next: { [weak self] image in
                guard let self, let image else {
                    return
                }
                self.covers[index] = image
                self.tableView.reloadRows(at: [IndexPath(row: index + 1, section: 0)], with: .none)
            })
        }
        self.tableView.reloadData()
    }

    private func newPlaylist() {
        let accountId = self.accountId
        self.presentController(promptController(context: self.context, text: self.ru ? "Название плейлиста" : "Playlist name", value: nil, characterLimit: 60, apply: { [weak self] value in
            guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return
            }
            var list = VGPlaylistStore.load(accountId)
            list.append(VGPlaylist(name: name, ids: []))
            VGPlaylistStore.save(list, accountId)
            if let self {
                self.vgPush(VGSongsScreen(context: self.context, kind: .playlist(list.count - 1)))
            }
        }))
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.playlists.count + 1
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "song", for: indexPath) as! VGSongCell
        self.styleCell(cell)
        cell.round = false
        cell.coverSize = 60.0
        cell.showsMore = false
        cell.titleLabel.font = .systemFont(ofSize: 17.0, weight: .regular)
        cell.disposable?.dispose()
        cell.cover.image = nil
        if indexPath.row == 0 {
            cell.titleLabel.text = self.ru ? "Новый плейлист…" : "New Playlist…"
            cell.titleLabel.textColor = self.presentationData.theme.list.itemAccentColor
            cell.artistLabel.text = ""
            cell.glyph.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26.0, weight: .semibold))
            cell.glyph.tintColor = self.presentationData.theme.list.itemAccentColor
            cell.mark.image = nil
        } else {
            let index = indexPath.row - 1
            let playlist = self.playlists[index]
            cell.titleLabel.text = playlist.displayName(ru: self.ru)
            let count = playlist.ids.count
            cell.artistLabel.text = self.ru ? "\(count) \(vgSongsWord(count))" : (count == 1 ? "1 song" : "\(count) songs")
            cell.mark.image = UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13.0, weight: .semibold))
            cell.mark.tintColor = self.presentationData.theme.list.disclosureArrowColor
            if playlist.isFavorites {
                cell.cover.backgroundColor = self.presentationData.theme.list.itemAccentColor.withAlphaComponent(0.16)
                cell.glyph.image = UIImage(systemName: "star.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26.0, weight: .bold))
                cell.glyph.tintColor = self.presentationData.theme.list.itemAccentColor
            } else if let cover = self.covers[index] {
                cell.cover.image = cover
                cell.glyph.image = nil
            } else {
                cell.cover.image = vgGradientImage(seed: playlist.name, size: CGSize(width: 60.0, height: 60.0))
                cell.glyph.image = UIImage(systemName: "music.note.list", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22.0, weight: .semibold))
                cell.glyph.tintColor = UIColor(white: 1.0, alpha: 0.9)
            }
        }
        cell.setNeedsLayout()
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.row == 0 {
            self.newPlaylist()
        } else {
            self.vgPush(VGSongsScreen(context: self.context, kind: .playlist(indexPath.row - 1)))
        }
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let index = indexPath.row - 1
        guard index >= 0, index < self.playlists.count, !self.playlists[index].isFavorites else {
            return nil
        }
        let accountId = self.accountId
        let expected = self.playlists[index]
        let action = UIContextualAction(style: .destructive, title: self.ru ? "Удалить" : "Delete", handler: { _, _, completion in
            completion(VGPlaylistStore.remove(at: index, expected: expected, accountId))
        })
        return UISwipeActionsConfiguration(actions: [action])
    }
}

// MARK: VGRAM — item 318: a playlist in a link. The link carries the list's name and its songs (artist and title),
// packed and compressed, so one message holds the whole playlist; VGRAM opens it, Telegram does not.
/// An ordinary https link (Telegram keeps it as is), to VGRAM's own page: the playlist rides in the part after "#",
/// which no browser sends anywhere; without VGRAM the link just opens the page where VGRAM is.
private let vgPlaylistLinkPrefix = "https://github.com/vadrop/VGRAM#vgplaylist="

func vgPlaylistShareLink(name: String, tracks: [(String, String)]) -> String? {
    var list = tracks.map { [$0.0, $0.1] }
    while true {
        let payload: [String: Any] = ["n": name, "t": list]
        guard let json = try? JSONSerialization.data(withJSONObject: payload), let packed = try? (json as NSData).compressed(using: .zlib) else {
            return nil
        }
        let encoded = (packed as Data).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        if encoded.count <= 3500 || list.count <= 1 {
            return vgPlaylistLinkPrefix + encoded
        }
        // Too long for one link: the last songs stay out
        list.removeLast(max(1, list.count / 10))
    }
}

/// Opens a playlist link: asks, then makes the playlist and finds its songs with the music bot.
func vgHandlePlaylistLink(context: AccountContext, url: String, present: @escaping (ViewController) -> Void) -> Bool {
    guard url.hasPrefix(vgPlaylistLinkPrefix) else {
        return false
    }
    var encoded = String(url.dropFirst(vgPlaylistLinkPrefix.count)).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while encoded.count % 4 != 0 {
        encoded += "="
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
    guard let packed = Data(base64Encoded: encoded), let json = try? (packed as NSData).decompressed(using: .zlib), let payload = (try? JSONSerialization.jsonObject(with: json as Data)) as? [String: Any], let name = payload["n"] as? String, let raw = payload["t"] as? [[String]] else {
        present(textAlertController(context: context, title: nil, text: ru ? "Ссылка на плейлист повреждена" : "The playlist link is broken", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
        return true
    }
    let tracks = raw.compactMap { pair -> VGImportTrack? in
        guard pair.count == 2 else {
            return nil
        }
        return VGImportTrack(title: pair[1], artist: pair[0])
    }
    guard let bot = vgMusicSearchBot() else {
        present(textAlertController(context: context, title: nil, text: ru ? "Чтобы добавить плейлист, выбери музыкального бота: Музыка → поиск" : "To add the playlist, choose a music bot: Music → search", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
        return true
    }
    let accountId = context.account.peerId.toInt64()
    present(textAlertController(context: context, title: "🎵 " + name, text: ru ? "Добавить плейлист себе? Песен: \(tracks.count). Они найдутся через музыкального бота." : "Add this playlist? \(tracks.count) songs, found with the music bot.", actions: [
        TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
        TextAlertAction(type: .defaultAction, title: ru ? "Добавить" : "Add", action: {
            vgMusicContext = context
            let key = UUID().uuidString
            var list = VGPlaylistStore.load(accountId)
            list.append(VGPlaylist(name: name, ids: [], importId: key))
            VGPlaylistStore.save(list, accountId)
            let job = VGPlaylistImportJob(context: context, name: name, playlistKey: key, tracks: tracks, bot: bot, ru: ru, appendSong: { id in
                var list = VGPlaylistStore.load(accountId)
                guard let index = list.firstIndex(where: { $0.importId == key }) else {
                    return
                }
                let idString = VGPlaylistStore.idString(id)
                if !list[index].ids.contains(idString) {
                    list[index].ids.append(idString)
                    VGPlaylistStore.save(list, accountId)
                }
            }, finished: { found in
                var list = VGPlaylistStore.load(accountId)
                guard let index = list.firstIndex(where: { $0.importId == key }) else {
                    return
                }
                if found == 0 && list[index].ids.isEmpty {
                    list.remove(at: index)
                } else {
                    list[index].importId = nil
                }
                VGPlaylistStore.save(list, accountId)
            })
            job.detach()
            job.start()
            present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: ru ? "Плейлист «\(name)» добавляется в Музыку" : "Adding \"\(name)\" to Music", timeout: 3.0, customUndoText: nil), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return true }))
        })
    ]))
    return true
}

private final class VGLibraryMist: UIView {
    let stone = VGQuartz()
    private var night = true
    private var pools: [CAGradientLayer] = []
    func configure(theme:PresentationTheme) {
        let dark = theme.overallDarkAppearance
        backgroundColor = theme.list.blocksBackgroundColor
        let accent = VGQuartz.enabled ? VGQuartz.tint(VGQuartz.color, dark:dark) : theme.list.itemAccentColor
        night = dark
        let palette:[UIColor] = [accent,theme.list.itemBlocksBackgroundColor,accent]
        for color in palette {
            let glow = CAGradientLayer()
            glow.type = .radial
            glow.startPoint = CGPoint(x:0.5,y:0.5)
            glow.endPoint = CGPoint(x:1,y:1)
            glow.colors = [color.withAlphaComponent(dark ? 0.29 : 0.18).cgColor,color.withAlphaComponent(0).cgColor]
            self.layer.addSublayer(glow)
            pools.append(glow)
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        stone.attach(layer,size:bounds.size,radius:0,dark:night,wallpaper:true,weight:1.12)
        let points = [CGPoint(x:0.14*w,y:0.12*h),CGPoint(x:w,y:0.38*h),CGPoint(x:w*0.2,y:h)]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index,pool) in pools.enumerated() {
            pool.bounds = CGRect(x:0,y:0,width:w*1.6,height:max(w*1.5,h*0.68))
            pool.position = points[index]
        }
        CATransaction.commit()
    }
}

// While sharing, edits target the live order rather than the local music playlist.
private func vgRoomMusicActions(context: AccountContext, message: EngineRawMessage, sheet: ActionSheetController, navigation: NavigationController?, ru: Bool, present: @escaping (ViewController) -> Void) -> [ActionSheetItem] {
    var items: [ActionSheetItem] = []
    items.append(ActionSheetButtonItem(title: ru ? "Играть следующую" : "Play next", action: { [weak sheet, weak navigation] in
        sheet?.dismissAnimated()
        if let room = VGDuet.session(context), room.accepted {
            if !room.add([message],title:vgTrackTitle(message).0,place:.next) { vgDuetNotice(context,"Нельзя добавить этот трек в общую очередь") }
            else { room.presentPanel() }
            return
        }
        if PeerMessagesMediaPlaylist.vgPlayNext(context: context, song: message) {
            if VGRoom.file(message) != nil { VGDownloads.download(context: context, message: message, completion: { _ in }) }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            vgPlayTrack(context: context, message: message, queue: [message], navigationController: navigation, present: present)
        }
    }))
    if VGDuet.track(message) != nil {
        let action = VGDuet.session(context) == nil ? (ru ? "Слушать вместе" : "Listen together") : (ru ? "В общую очередь" : "Add to shared queue")
        items.append(ActionSheetButtonItem(title:action,action:{ [weak sheet] in
            sheet?.dismissAnimated()
            if let room = VGDuet.session(context) {
                if room.accepted {
                    vgDuetOptions(room,[message],title:vgTrackTitle(message).0,playlist:false,present:present,done:{ [weak room] in room?.presentPanel() })
                } else { room.presentPanel() }
            } else { vgDuetInvite(context,songs:[message],title:vgTrackTitle(message).0) }
        }))
    }
    return items
}

// Reuse the music library's table and theme. A session is never stored as a playlist.
private final class VGDuetPicker: VGLibraryListScreen, UISearchBarDelegate {
    enum Source {
        case contacts([EngineRawMessage],String)
        case library
        case tracks
        case lists
    }
    private enum Row {
        case contact(EnginePeer)
        case track(VGSong)
        case playlist(VGPlaylist)
    }
    private struct Section {
        let title: String?
        let rows: [Row]
    }
    private let source: Source
    private weak var session: VGDuet?
    private let starting: Bool
    private var people: [EnginePeer] = []
    private var lists: [VGPlaylist] = []
    private var tracks: [VGSong] = []
    private var sections: [Section] = []
    private var tracksLoading = false
    private let data = MetaDisposable()
    private let load = MetaDisposable()
    private let bar = UISearchBar()
    private let note = UILabel()
    private var busy = false

    init(_ context: AccountContext, _ source: Source, room: VGDuet? = nil) {
        self.source = source
        self.session = room
        self.starting = room == nil
        super.init(context:context)
        switch source {
        case .contacts, .library: largeTitle = ru ? "Слушать вместе" : "Listen together"
        case .tracks: largeTitle = ru ? "Добавить песню" : "Add a song"
        case .lists: largeTitle = ru ? "Добавить плейлист" : "Add a playlist"
        }
    }
    required init(coder: NSCoder) { fatalError() }
    deinit {
        data.dispose()
        load.dispose()
        if let room = session {
            DispatchQueue.main.async { [weak room] in room?.presentPanel() }
        }
    }
    override func buildHeader() {
        let host = VGHeaderLayoutView()
        let closeButton = UIButton(type:.system)
        closeButton.setImage(UIImage(systemName:"xmark.circle.fill"),for:.normal)
        closeButton.tintColor = presentationData.theme.list.itemSecondaryTextColor
        closeButton.addTarget(self,action:#selector(cancelPicker),for:.touchUpInside)
        closeButton.accessibilityLabel = "Закрыть"
        titleLabel.font = .systemFont(ofSize:23,weight:.bold)
        titleLabel.adjustsFontSizeToFitWidth = true
        note.font = .systemFont(ofSize:13)
        note.textColor = presentationData.theme.list.itemSecondaryTextColor
        note.numberOfLines = 0
        if case let .contacts(songs, title) = source {
            note.text = ru ? "«\(VGDuetOrder.clean(title,24))» · \(songs.count) треков. Для совместного прослушивания VGRAM нужен обоим. После согласия в чат отправятся очередь и аудио." : "«\(VGDuetOrder.clean(title,24))» · \(songs.count) tracks. Both listeners need VGRAM. Once accepted, the queue and audio are sent to the chat."
        } else if starting {
            note.text = ru ? "Выбери плейлист или песню, затем контакт. Приглашение отправится только после подтверждения." : "Choose a playlist or a song, then a contact. Confirm before sending the invitation."
        } else {
            note.text = "Трек станет доступен собеседнику в чате, когда начнёт играть."
        }
        bar.searchBarStyle = .minimal
        bar.delegate = self
        bar.placeholder = "Поиск"
        bar.autocorrectionType = .no
        for v in [titleLabel,closeButton,note,bar] as [UIView] { host.addSubview(v) }
        host.onLayout = { [weak self] w in
            guard let self else { return }
            self.titleLabel.frame = CGRect(x:18,y:4,width:max(0,w-76),height:44)
            closeButton.frame = CGRect(x:w-56,y:4,width:44,height:44)
            self.note.frame = CGRect(x:18,y:48,width:max(0,w-36),height:94)
            self.bar.frame = CGRect(x:8,y:145,width:max(0,w-16),height:52)
        }
        host.frame = CGRect(x:0,y:0,width:UIScreen.main.bounds.width,height:203)
        host.onLayout?(host.bounds.width)
        tableView.tableHeaderView = host
    }
    override func loadDisplayNode() {
        super.loadDisplayNode()
        tableView.register(VGDuetCell.self,forCellReuseIdentifier:"person")
        switch source {
        case .contacts:
            let signal = context.engine.data.get(TelegramEngine.EngineData.Item.Contacts.List(includePresences:false))
            data.set((signal |> deliverOnMainQueue).start(next:{ [weak self] result in
                guard let self else { return }
                self.people = result.peers.filter { p in
                    if case .user = p { return VGRoom.allowed(p,context:self.context) }
                    return false
                }.sorted { a,b in
                    let lhs = VGDuet.known(self.context,a.id)
                    let rhs = VGDuet.known(self.context,b.id)
                    if lhs != rhs { return lhs }
                    return VGDuet.name(a).localizedCaseInsensitiveCompare(VGDuet.name(b)) == .orderedAscending
                }
                self.filterRows()
            }))
        case .library:
            loadPlaylists()
            loadTracks()
        case .tracks:
            loadTracks()
        case .lists:
            loadPlaylists()
        }
    }
    private func loadPlaylists() {
        let refresh: () -> Void = { [weak self] in
            guard let self else { return }
            self.lists = VGPlaylistStore.load(self.accountId).filter { !$0.ids.isEmpty || $0.chatPeerId != nil }
            self.filterRows()
        }
        observers.append(NotificationCenter.default.addObserver(forName: VGPlaylistStore.changed, object: nil, queue: .main) { _ in refresh() })
        refresh()
    }
    private func loadTracks() {
        tracksLoading = true
        filterRows()
        data.set((vgLibrarySongs(context: context, ru: ru) |> take(1) |> deliverOnMainQueue).start(next: { [weak self] value in
            guard let self else { return }
            self.tracksLoading = false
            self.tracks = value.filter { VGDuet.track($0.message) != nil }
            self.filterRows()
        }))
    }
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) { filterRows() }
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) { searchBar.resignFirstResponder() }
    private func filterRows() {
        let query = (bar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ title: String) -> Bool { query.isEmpty || title.localizedCaseInsensitiveContains(query) }
        let playlistRows = lists.filter { matches($0.displayName(ru: ru)) }.map { Row.playlist($0) }
        let trackRows = tracks.filter { matches($0.title + " " + $0.artist) }.map { Row.track($0) }
        switch source {
        case .contacts:
            sections = [Section(title: nil, rows: people.filter { matches(VGDuet.name($0)) }.map { Row.contact($0) })]
        case .library:
            sections = [
                Section(title: ru ? "Плейлисты" : "Playlists", rows: playlistRows),
                Section(title: ru ? "Песни" : "Songs", rows: trackRows)
            ].filter { !$0.rows.isEmpty }
        case .tracks: sections = [Section(title: nil, rows: trackRows)]
        case .lists: sections = [Section(title: nil, rows: playlistRows)]
        }
        let empty = sections.allSatisfy { $0.rows.isEmpty }
        let title = tracksLoading ? (ru ? "Загрузка песен…" : "Loading songs…") : (ru ? "Ничего не найдено" : "Nothing found")
        tableView.backgroundView = empty ? vgEmptyStateView(icon: "magnifyingglass", title: title, theme: presentationData.theme) : nil
        tableView.reloadData()
    }
    @objc private func cancelPicker() {
        load.set(nil)
        dismiss()
        session?.presentPanel()
    }
    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[safe: section]?.title }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[safe: section]?.rows.count ?? 0 }
    private func row(at path: IndexPath) -> Row? { sections[safe: path.section]?.rows[safe: path.row] }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let row = row(at: indexPath) else { return UITableViewCell() }
        if case let .contact(peer) = row {
            let cell = tableView.dequeueReusableCell(withIdentifier:"person",for:indexPath) as! VGDuetCell
            cell.bind(peer,context:context)
            cell.options.isHidden = true
            cell.headline.text = VGDuet.name(peer)
            if VGDuet.known(context,peer.id) {
                cell.detail.text = "VGRAM · уже подключался"
                cell.detail.textColor = presentationData.theme.list.itemAccentColor
            } else { cell.detail.text = ru ? "VGRAM у контакта не подтверждён" : "VGRAM not confirmed for this contact" }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier:"song",for:indexPath) as! VGSongCell
        styleCell(cell)
        cell.showsMore = false
        switch row {
        case let .playlist(list):
            cell.disposable?.dispose()
            cell.disposable = nil
            cell.token = ""
            cell.cover.image = nil
            cell.titleLabel.text = list.displayName(ru: ru)
            cell.artistLabel.text = list.chatPeerId == nil
                ? (ru ? "Треков: \(Set(list.ids).count)" : "\(Set(list.ids).count) tracks")
                : (ru ? "Совместный плейлист" : "Joint playlist")
            cell.glyph.image = UIImage(systemName: list.isFavorites ? "star.fill" : "music.note.list")
        case let .track(song):
            cell.titleLabel.text = song.title
            cell.artistLabel.text = song.artist
            loadCover(cell, message: song.message)
        case .contact: break
        }
        cell.setNeedsLayout()
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at:indexPath,animated:true)
        guard !busy, let row = row(at: indexPath) else { return }
        bar.resignFirstResponder()
        switch row {
        case let .contact(peer):
            guard case let .contacts(songs, title) = source, let window = view.window, VGDuet.active == nil else { cancelPicker(); return }
            busy = true
            let warning = ru ? "У тебя и у \(VGDuet.name(peer)) должен быть обновлённый VGRAM. Обычный Telegram не сможет подключиться. Отправить приглашение?" : "Both you and \(VGDuet.name(peer)) need updated VGRAM. Regular Telegram cannot join. Send an invitation?"
            var confirmed = false
            let alert = textAlertController(context:context,title:ru ? "Для обоих нужен VGRAM" : "VGRAM required for both",text:warning,actions:[
                TextAlertAction(type:.genericAction,title:ru ? "Отмена" : "Cancel",action:{ [weak self] in self?.busy = false }),
                TextAlertAction(type:.defaultAction,title:ru ? "Пригласить" : "Invite",action:{ [weak self, weak window] in
                    guard let self, let window, VGDuet.active == nil else { self?.busy = false; return }
                    confirmed = true
                    self.busy = true
                    self.load.set((self.context.sharedContext.activeAccountContexts |> take(1) |> deliverOnMainQueue).start(next: { [weak self, weak window] accounts in
                        guard let self, let window, VGDuet.active == nil,
                              accounts.primary?.account.id == self.context.account.id else {
                            self?.cancelPicker()
                            return
                        }
                        self.busy = false
                        VGDuet.start(context:self.context,peer:peer,songs:songs,title:title,window:window)
                        self.dismiss()
                    }))
                })
            ],dismissOnOutsideTap:false)
            (alert as? AlertScreen)?.dismissed = { [weak self] _ in if !confirmed { self?.busy = false } }
            presentController(alert)
        case let .track(song): offer([song.message], title: song.title, playlist: false)
        case let .playlist(list):
            busy = true
            // Resolve every stored id in list order, not just the recently visible library songs.
            let own = vgMessagesByIds(context: context, ids: list.ids.compactMap(VGPlaylistStore.messageId), localOnly: false)
            var signal = own
            let ru = self.ru
            if let peer = list.chatPeerId, peer != accountId {
                let chat = context.engine.messages.searchMessages(location:.peer(peerId:EnginePeer.Id(peer),fromId:nil,tags:.music,reactions:nil,threadId:nil,minDate:nil,maxDate:nil),query:"",state:nil,limit:400)
                signal = combineLatest(own,chat) |> map { local,result -> [EngineRawMessage] in
                    // Match the existing joint-playlist browsing order: chat songs newest first,
                    // then local playlist entries not already represented by the same message.
                    let remote = vgUniqueSongs(result.0.messages.sorted { $0.timestamp > $1.timestamp }, ru: ru).map { $0.message }
                    return VGDuetSelection.orderedUnique(remote + local, key: { $0.id })
                }
            }
            load.set((signal |> take(1) |> deliverOnMainQueue).start(next:{ [weak self] messages in
                guard let self else { return }
                self.busy = false
                self.offer(messages,title:list.displayName(ru:self.ru),playlist:true)
            }))
        }
    }
    private func offer(_ songs: [EngineRawMessage], title: String, playlist: Bool) {
        if starting {
            let valid = VGDuetSelection.orderedUnique(songs.filter { VGDuet.track($0) != nil }, key: { $0.id })
            guard VGDuetSelection.canInvite(count: valid.count) else {
                // Stay in this picker when a playlist has no accessible music or exceeds the existing limit.
                let text = ru ? "Выбери от 1 до 5000 доступных песен. Голосовые и защищённые файлы исключены." : "Choose 1–5000 available songs. Voice messages and protected files are excluded."
                presentController(textAlertController(context: context, title: nil, text: text, actions: [
                    TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                ]))
                return
            }
            let context = self.context
            dismiss(completion: { vgDuetInvite(context, songs: valid, title: title) })
            return
        }
        guard let room = session, room === VGDuet.active else { cancelPicker(); return }
        vgDuetOptions(room,songs,title:title,playlist:playlist,present:{ [weak self] c in self?.presentController(c) },done:{ [weak self] in self?.cancelPicker() })
    }
}

func vgDuetPick(_ room: VGDuet, playlists: Bool) {
    room.context.sharedContext.presentGlobalController(VGDuetPicker(room.context,playlists ? .lists : .tracks,room:room),nil)
}
private func vgDuetOptions(_ room: VGDuet, _ songs: [EngineRawMessage], title: String, playlist: Bool, present: @escaping (ViewController)->Void, done: @escaping ()->Void) {
    let data = room.context.sharedContext.currentPresentationData.with { $0 }
    let sheet = ActionSheetController(presentationData:data)
    var items: [ActionSheetItem] = [ActionSheetTextItem(title:title)]
    let choices: [(String,VGDuetOrder.Placement)] = [
        ("Играть сейчас",.now),
        (playlist ? "После текущей песни" : "Играть следующей",.next),
        (playlist ? "Следующий плейлист" : "В конец очереди",playlist ? .afterPlaylist : .end)
    ]
    for (name,place) in choices {
        items.append(ActionSheetButtonItem(title:name,action:{ [weak sheet,weak room] in
            sheet?.dismissAnimated()
            guard let room, room === VGDuet.active else { return }
            if room.add(songs,title:title,place:place) { done() }
            else { vgDuetNotice(room.context,"Нет доступных песен или очередь заполнена") }
        }))
    }
    sheet.setItemGroups([ActionSheetItemGroup(items:items),ActionSheetItemGroup(items:[ActionSheetButtonItem(title:data.strings.Common_Cancel,action:{ [weak sheet] in sheet?.dismissAnimated() })])])
    present(sheet)
}
private func vgDuetNotice(_ context: AccountContext, _ title: String) {
    context.sharedContext.presentGlobalController(textAlertController(context:context,title:nil,text:title,actions:[TextAlertAction(type:.defaultAction,title:"OK",action:{})]),nil)
}
private func vgDuetInvite(_ context: AccountContext, songs: [EngineRawMessage], title: String) {
    let tracks = VGDuetSelection.orderedUnique(songs.filter { VGDuet.track($0) != nil }, key: { $0.id })
    guard VGDuetSelection.canInvite(count: tracks.count) else { vgDuetNotice(context,"Выбери от 1 до 5000 доступных песен. Голосовые и защищённые файлы исключены."); return }
    context.sharedContext.presentGlobalController(VGDuetPicker(context,.contacts(tracks,title)),nil)
}
