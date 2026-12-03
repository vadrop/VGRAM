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
private func vgMusicController(context: AccountContext, playlistIndex: Int?, query: String = "", downloaded: Bool = false) -> ViewController {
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
        if playlistIndex == nil && query.isEmpty && !downloaded {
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
        entries.append(.header(1, (playlistIndex == nil && !downloaded) ? (ru ? "ВСЯ МУЗЫКА ИЗ ЧАТОВ" : "ALL MUSIC FROM CHATS") : (ru ? "ПЕСНИ" : "SONGS")))
        // MARK: VGRAM — on the main music screen the songs from all chats are folded by default (item 143)
        let foldable = playlistIndex == nil && query.isEmpty && !downloaded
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
        entries.append(.info(2, tracks.isEmpty ? (ru ? "Песен пока нет. Песни из любых чатов добавляются в плейлист через нажатие на песню." : "No songs yet. Tap a song to add it to a playlist.") : (ru ? "Нажми на песню, чтобы играть её (следующие пойдут по порядку), скачать, сменить обложку или добавить в плейлист. ✓ — песня скачана." : "Tap a song to play it (the next ones follow in order), download it, change its cover or add it to a playlist. ✓ — downloaded.")))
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
    return vgMusicController(context: context, playlistIndex: nil)
}

// MARK: VGRAM — the same screen as a tab of the bottom bar, the leftmost one (item 142, a switch in the menu)
func vgMakeMusicTabController(context: AccountContext) -> ViewController {
    let controller = vgMusicController(context: context, playlistIndex: nil)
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
