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

private struct VGPlaylist: Codable, Equatable {
    var name: String
    var ids: [String]
    // MARK: VGRAM — «Избранное» is always first and can't be deleted (item 192)
    var favorites: Bool? = nil

    var isFavorites: Bool {
        return self.favorites == true
    }

    func displayName(ru: Bool) -> String {
        return self.isFavorites ? (ru ? "Избранное" : "Favorites") : self.name
    }
}

/// Whether the song is in «Избранное».
func vgFavoriteSongContains(accountId: Int64, messageId: EngineMessage.Id) -> Bool {
    return VGPlaylistStore.load(accountId).first?.ids.contains(VGPlaylistStore.idString(messageId)) ?? false
}

/// Puts the song into «Избранное» or takes it out; returns whether it is there now.
@discardableResult
func vgFavoriteSongToggle(accountId: Int64, messageId: EngineMessage.Id) -> Bool {
    var list = VGPlaylistStore.load(accountId)
    let id = VGPlaylistStore.idString(messageId)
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

private enum VGPlaylistStore {
    static let changed = Notification.Name("vadogram.musicPlaylistsChanged")

    private static func key(_ accountId: Int64) -> String {
        return "vadogram.music.playlists.\(accountId)"
    }

    static func load(_ accountId: Int64) -> [VGPlaylist] {
        var list: [VGPlaylist] = []
        if let data = UserDefaults.standard.data(forKey: key(accountId)), let decoded = try? JSONDecoder().decode([VGPlaylist].self, from: data) {
            list = decoded
        }
        // «Избранное» is always there, first in the list
        if let index = list.firstIndex(where: { $0.isFavorites }) {
            if index != 0 {
                let favorites = list.remove(at: index)
                list.insert(favorites, at: 0)
            }
        } else {
            list.insert(VGPlaylist(name: "Избранное", ids: [], favorites: true), at: 0)
        }
        return list
    }

    static func save(_ list: [VGPlaylist], _ accountId: Int64) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key(accountId))
        }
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

private func vgTrackTitle(_ message: EngineRawMessage) -> (String, String) {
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

    let tracksPromise = Promise<[EngineRawMessage]>([])
    if downloaded {
        // MARK: VGRAM — "Загружено": read from the phone only, so it works without the network
        tracksPromise.set(vgDownloadChanges()
        |> mapToSignal { _ -> Signal<[EngineRawMessage], NoError> in
            let ids = VGDownloads.load(accountId).compactMap { VGPlaylistStore.messageId($0.id) }
            if ids.isEmpty {
                return .single([])
            }
            return context.engine.messages.getMessagesLoadIfNecessary(ids, strategy: .local)
            |> map { result -> [EngineRawMessage] in
                if case let .result(messages) = result {
                    let byId = Dictionary(messages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                    return ids.compactMap { byId[$0] }
                }
                return []
            }
            |> `catch` { _ -> Signal<[EngineRawMessage], NoError> in
                return .single([])
            }
        })
    } else if let playlistIndex {
        let ids = (VGPlaylistStore.load(accountId)[safe: playlistIndex]?.ids ?? []).compactMap(VGPlaylistStore.messageId)
        tracksPromise.set(vgPlaylistChanges()
        |> mapToSignal { _ -> Signal<[EngineRawMessage], NoError> in
            let current = (VGPlaylistStore.load(accountId)[safe: playlistIndex]?.ids ?? []).compactMap(VGPlaylistStore.messageId)
            return context.engine.messages.getMessagesLoadIfNecessary(current.isEmpty ? ids : current)
            |> map { result -> [EngineRawMessage] in
                if case let .result(messages) = result {
                    let byId = Dictionary(messages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                    return current.compactMap { byId[$0] }
                }
                return []
            }
            |> `catch` { _ -> Signal<[EngineRawMessage], NoError> in
                return .single([])
            }
        })
    } else {
        tracksPromise.set(context.engine.messages.searchMessages(location: .general(scope: .everywhere, groupId: nil, tags: .music, minDate: nil, maxDate: nil, folderId: nil, communityId: nil), query: query, state: nil, limit: 200)
        |> map { result, _ -> [EngineRawMessage] in
            return result.messages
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
                var list = VGPlaylistStore.load(accountId)
                let id = VGPlaylistStore.idString(message.id)
                if index < list.count, !list[index].ids.contains(id) {
                    list[index].ids.append(id)
                    VGPlaylistStore.save(list, accountId)
                }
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
        if let playlistIndex {
            items.append(ActionSheetButtonItem(title: ru ? "Убрать из плейлиста" : "Remove from playlist", color: .destructive, action: { [weak sheet] in
                sheet?.dismissAnimated()
                var list = VGPlaylistStore.load(accountId)
                if playlistIndex < list.count {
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
        guard let playlistIndex else {
            return
        }
        var list = VGPlaylistStore.load(accountId)
        if playlistIndex < list.count, !list[playlistIndex].isFavorites {
            list.remove(at: playlistIndex)
            VGPlaylistStore.save(list, accountId)
        }
        popImpl?()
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
            entries.append(.botSearch(ru ? "Найти через бота музыки" : "Find with a music bot"))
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
    let id = VGPlaylistStore.idString(messageId)
    let sheet = ActionSheetController(presentationData: presentationData)
    var items: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "Добавить в плейлист" : "Add to playlist")]
    for (index, playlist) in VGPlaylistStore.load(accountId).enumerated() {
        items.append(ActionSheetButtonItem(title: playlist.displayName(ru: ru) + (playlist.ids.contains(id) ? " ✓" : ""), action: { [weak sheet] in
            sheet?.dismissAnimated()
            var list = VGPlaylistStore.load(accountId)
            if index < list.count, !list[index].ids.contains(id) {
                list[index].ids.append(id)
                VGPlaylistStore.save(list, accountId)
            }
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

// MARK: VGRAM — the music section looks like Apple Music's Library (item 195): a large title with search and add
// buttons, rows with icons (Playlists, Artists, Songs, Downloaded), a row of big playlist cards with
// «Избранное» first, a grid of recently added songs with their covers, and a glass mini-player over the tab bar.
private let vgLibraryAccent = UIColor(red: 0.98, green: 0.18, blue: 0.33, alpha: 1.0)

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
private func vgSongCover(context: AccountContext, message: EngineRawMessage, size: CGFloat) -> Signal<UIImage?, NoError> {
    guard let file = vgMessageFile(message) else {
        return .single(nil)
    }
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

private func vgGradientImage(seed: String, size: CGSize) -> UIImage {
    var hash: UInt32 = 5381
    for scalar in seed.unicodeScalars {
        hash = (hash &* 33) &+ scalar.value
    }
    let hue = CGFloat(hash % 360) / 360.0
    let first = UIColor(hue: hue, saturation: 0.65, brightness: 0.85, alpha: 1.0)
    let second = UIColor(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1.0), saturation: 0.75, brightness: 0.45, alpha: 1.0)
    return UIGraphicsImageRenderer(size: size).image { context in
        let colors = [first.cgColor, second.cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        }
    }
}

private final class VGLibraryRowCell: UICollectionViewCell {
    let icon = UIImageView()
    let label = UILabel()
    let chevron = UIImageView()
    let separator = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.icon.contentMode = .scaleAspectFit
        self.icon.tintColor = vgLibraryAccent
        self.label.font = .systemFont(ofSize: 20.0, weight: .regular)
        self.chevron.image = UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14.0, weight: .semibold))
        self.chevron.contentMode = .center
        for view in [self.icon, self.label, self.chevron, self.separator] as [UIView] {
            self.contentView.addSubview(view)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = self.contentView.bounds
        self.icon.frame = CGRect(x: 0.0, y: (bounds.height - 28.0) / 2.0, width: 30.0, height: 28.0)
        self.label.frame = CGRect(x: 46.0, y: 0.0, width: bounds.width - 46.0 - 24.0, height: bounds.height)
        self.chevron.frame = CGRect(x: bounds.width - 16.0, y: 0.0, width: 16.0, height: bounds.height)
        self.separator.frame = CGRect(x: 46.0, y: bounds.height - 0.5, width: bounds.width - 46.0, height: 0.5)
    }

    override var isHighlighted: Bool {
        didSet {
            self.contentView.alpha = self.isHighlighted ? 0.5 : 1.0
        }
    }
}

private final class VGLibraryCoverCell: UICollectionViewCell {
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
        self.cover.layer.cornerRadius = 10.0
        self.cover.layer.cornerCurve = .continuous
        self.glyph.contentMode = .center
        self.title.font = .systemFont(ofSize: 15.0, weight: .medium)
        self.subtitle.font = .systemFont(ofSize: 15.0, weight: .regular)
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
        self.searchButton.frame = CGRect(x: bounds.width - 104.0, y: bounds.height - 48.0, width: 52.0, height: 44.0)
        self.addButton.frame = CGRect(x: bounds.width - 52.0, y: bounds.height - 48.0, width: 52.0, height: 44.0)
    }
}

private final class VGMiniPlayerView: UIView {
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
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
        self.layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 28.0).cgPath
        self.cover.frame = CGRect(x: 10.0, y: (bounds.height - 40.0) / 2.0, width: 40.0, height: 40.0)
        let textWidth = bounds.width - 60.0 - 104.0
        self.title.frame = CGRect(x: 60.0, y: bounds.height / 2.0 - 19.0, width: textWidth, height: 20.0)
        self.artist.frame = CGRect(x: 60.0, y: bounds.height / 2.0 + 1.0, width: textWidth, height: 18.0)
        self.playButton.frame = CGRect(x: bounds.width - 100.0, y: 0.0, width: 46.0, height: bounds.height)
        self.nextButton.frame = CGRect(x: bounds.width - 54.0, y: 0.0, width: 46.0, height: bounds.height)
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
    private var playlists: [VGPlaylist] = []
    private var rows: [Row] = []
    private var recentDisposable: Disposable?
    private var playerDisposable: Disposable?
    private var miniArtDisposable: Disposable?
    private var miniKey: String?
    private var observers: [NSObjectProtocol] = []
    private var validLayout: ContainerViewLayout?

    init(context: AccountContext, isTab: Bool = false) {
        self.context = context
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

        let ru = self.ru
        self.rows = [
            Row(icon: "music.note.list", title: ru ? "Плейлисты" : "Playlists", action: { [weak self] in
                guard let self else {
                    return
                }
                self.vgPush(vgMusicController(context: self.context, playlistIndex: nil, playlistsOnly: true))
            }),
            Row(icon: "music.mic", title: ru ? "Артисты" : "Artists", action: { [weak self] in
                self?.openArtists()
            }),
            Row(icon: "music.note", title: ru ? "Песни" : "Songs", action: { [weak self] in
                guard let self else {
                    return
                }
                self.vgPush(vgMusicController(context: self.context, playlistIndex: nil, allSongs: true))
            }),
            Row(icon: "arrow.down.circle", title: ru ? "Загружено" : "Downloaded", action: { [weak self] in
                guard let self else {
                    return
                }
                self.vgPush(vgMusicController(context: self.context, playlistIndex: nil, downloaded: true))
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

        // Recently added songs from all chats, newest first, each song once
        self.recentDisposable = (self.context.engine.messages.searchMessages(location: .general(scope: .everywhere, groupId: nil, tags: .music, minDate: nil, maxDate: nil, folderId: nil, communityId: nil), query: "", state: nil, limit: 100)
        |> map { result, _ -> [EngineRawMessage] in
            var seen = Set<Int64>()
            var list: [EngineRawMessage] = []
            for message in result.messages.sorted(by: { $0.timestamp > $1.timestamp }) {
                guard let file = vgMessageFile(message), !seen.contains(file.fileId.id) else {
                    continue
                }
                seen.insert(file.fileId.id)
                list.append(message)
                if list.count >= 40 {
                    break
                }
            }
            return list
        }
        |> deliverOnMainQueue).start(next: { [weak self] list in
            guard let self else {
                return
            }
            self.recent = list
            self.collectionView?.reloadSections(IndexSet(integer: Section.recent.rawValue))
        })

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

    private func layoutSection(_ index: Int, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        let side: CGFloat = 20.0
        guard let section = Section(rawValue: index) else {
            return nil
        }
        switch section {
        case .rows:
            let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(56.0)))
            let group = NSCollectionLayoutGroup.vertical(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(56.0)), subitems: [item])
            let result = NSCollectionLayoutSection(group: group)
            result.contentInsets = NSDirectionalEdgeInsets(top: 8.0, leading: side, bottom: 8.0, trailing: side)
            let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(self.isTab ? 108.0 : 64.0)), elementKind: "header", alignment: .top)
            result.boundarySupplementaryItems = [header]
            return result
        case .playlists:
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
            let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(0.5), heightDimension: .fractionalHeight(1.0)))
            item.contentInsets = NSDirectionalEdgeInsets(top: 0.0, leading: 7.0, bottom: 0.0, trailing: 7.0)
            let available = environment.container.effectiveContentSize.width - side * 2.0 + 14.0
            let cellWidth = available / 2.0 - 14.0
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(cellWidth + 56.0)), subitems: [item, item])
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
            view.searchButton.tintColor = theme.list.itemPrimaryTextColor
            view.addButton.tintColor = theme.list.itemPrimaryTextColor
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
            cell.label.text = row.title
            cell.label.textColor = theme.list.itemPrimaryTextColor
            cell.chevron.tintColor = theme.list.disclosureArrowColor
            cell.separator.backgroundColor = theme.list.itemPlainSeparatorColor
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
                    cell.cover.backgroundColor = UIColor(white: 0.94, alpha: 1.0)
                    cell.glyph.image = UIImage(systemName: "star.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 64.0, weight: .bold))
                    cell.glyph.tintColor = vgLibraryAccent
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
                cell.cover.backgroundColor = theme.list.itemPrimaryTextColor.withAlphaComponent(0.07)
                cell.glyph.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 44.0, weight: .semibold))
                cell.glyph.tintColor = vgLibraryAccent
            }
            return cell
        default:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cover", for: indexPath) as! VGLibraryCoverCell
            let message = self.recent[indexPath.item]
            let (title, artist) = vgMessageTitleArtist(message)
            cell.title.text = title
            cell.subtitle.text = artist
            cell.title.textColor = theme.list.itemPrimaryTextColor
            cell.subtitle.textColor = theme.list.itemSecondaryTextColor
            cell.cover.backgroundColor = theme.list.itemPrimaryTextColor.withAlphaComponent(0.07)
            cell.glyph.image = UIImage(systemName: "music.note", withConfiguration: UIImage.SymbolConfiguration(pointSize: 40.0, weight: .regular))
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
        switch Section(rawValue: indexPath.section) {
        case .rows:
            self.rows[indexPath.item].action()
        case .playlists:
            if indexPath.item < self.playlists.count {
                self.vgPush(vgMusicController(context: self.context, playlistIndex: indexPath.item))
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
        self.presentController(promptController(context: self.context, text: self.ru ? "Название плейлиста" : "Playlist name", value: nil, characterLimit: 60, apply: { value in
            guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return
            }
            var list = VGPlaylistStore.load(accountId)
            list.append(VGPlaylist(name: name, ids: []))
            VGPlaylistStore.save(list, accountId)
        }))
    }

    @objc private func searchPressed() {
        let ru = self.ru
        let context = self.context
        let sheet = ActionSheetController(presentationData: self.presentationData)
        sheet.setItemGroups([ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: ru ? "Найти в моих чатах" : "Find in my chats", action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                guard let self else {
                    return
                }
                self.presentController(promptController(context: context, text: ru ? "Название песни или исполнитель" : "Song or artist", value: nil, characterLimit: 100, apply: { [weak self] value in
                    guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                        return
                    }
                    self?.vgPush(vgMusicController(context: context, playlistIndex: nil, query: text))
                }))
            }),
            ActionSheetButtonItem(title: ru ? "Найти через бота музыки" : "Find with a music bot", action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                guard let self else {
                    return
                }
                vgBotMusicSearch(context: context, present: { [weak self] c in
                    self?.presentController(c)
                }, push: { [weak self] c in
                    self?.vgPush(c)
                }, play: { [weak self] message, queue in
                    vgPlayTrack(context: context, message: message, queue: queue, navigationController: self?.navigationController as? NavigationController, present: { [weak self] c in
                        self?.presentController(c)
                    })
                })
            })
        ]), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: self.presentationData.strings.Common_Cancel, action: { [weak sheet] in
            sheet?.dismissAnimated()
        })])])
        self.presentController(sheet)
    }

    @objc private func addPressed() {
        let ru = self.ru
        let sheet = ActionSheetController(presentationData: self.presentationData)
        sheet.setItemGroups([ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: ru ? "Новый плейлист" : "New playlist", action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                self?.newPlaylist()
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
        // Artists from all the songs in the chats, with how many songs each has
        let ru = self.ru
        let context = self.context
        let _ = (context.engine.messages.searchMessages(location: .general(scope: .everywhere, groupId: nil, tags: .music, minDate: nil, maxDate: nil, folderId: nil, communityId: nil), query: "", state: nil, limit: 300)
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak self] result, _ in
            guard let self else {
                return
            }
            var counts: [String: Int] = [:]
            for message in result.messages {
                let artist = vgMessageTitleArtist(message).1.trimmingCharacters(in: .whitespaces)
                if !artist.isEmpty {
                    counts[artist, default: 0] += 1
                }
            }
            let artists = counts.keys.sorted(by: { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
            let sheet = ActionSheetController(presentationData: self.presentationData)
            var items: [ActionSheetItem] = [ActionSheetTextItem(title: artists.isEmpty ? (ru ? "Артистов пока нет" : "No artists yet") : (ru ? "Артисты" : "Artists"))]
            for artist in artists.prefix(60) {
                items.append(ActionSheetButtonItem(title: "\(artist) · \(counts[artist] ?? 0)", action: { [weak self, weak sheet] in
                    sheet?.dismissAnimated()
                    self?.vgPush(vgMusicController(context: context, playlistIndex: nil, query: artist))
                }))
            }
            sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: self.presentationData.strings.Common_Cancel, action: { [weak sheet] in
                sheet?.dismissAnimated()
            })])])
            self.presentController(sheet)
        })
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
            self.miniPlayer.cover.image = nil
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
                    self?.miniPlayer.cover.image = image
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
