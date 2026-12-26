// MARK: VGRAM — "Загружено" (item 177): songs kept on this phone for listening without the network, like Downloaded
// in Apple Music. With each song its file, synced lyrics, cover and beats (for the vibration) are saved in the app's
// own folder, so Telegram's cache cleaning doesn't take them away; the song plays in the usual player.
import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext

enum VGDownloads {
    static let changed = Notification.Name("vadogram.musicDownloadsChanged")

    struct Entry: Codable, Equatable {
        var id: String
        var fileId: Int64
        var resourceId: String
        var title: String
        var artist: String
        var duration: Double
        var ext: String
        var date: Double
    }

    private static var inProgressIds = Set<String>()
    private static var vgPendingIdReplacements: [String: String] = [:]

    static func folder(_ accountId: Int64) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let url = base.appendingPathComponent("VGRAM Music", isDirectory: true).appendingPathComponent("\(accountId)", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableUrl = url
            try? mutableUrl.setResourceValues(values)
        }
        return url
    }

    static func load(_ accountId: Int64) -> [Entry] {
        guard let data = try? Data(contentsOf: folder(accountId).appendingPathComponent("index.json")), let list = try? JSONDecoder().decode([Entry].self, from: data) else {
            return []
        }
        return list
    }

    private static func save(_ list: [Entry], _ accountId: Int64) {
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: folder(accountId).appendingPathComponent("index.json"), options: .atomic)
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    /// A song kept under the temporary id of a message being sent gets the message's real id (item 255).
    static func replaceId(from oldId: String, to newId: String, _ accountId: Int64) {
        var list = load(accountId)
        guard let index = list.firstIndex(where: { $0.id == oldId }) else {
            if inProgressIds.remove(oldId) != nil {
                inProgressIds.insert(newId)
                vgPendingIdReplacements[oldId] = newId
            }
            return
        }
        if list.contains(where: { $0.id == newId }) {
            list.remove(at: index)
        } else {
            list[index].id = newId
        }
        save(list, accountId)
    }

    static func entry(fileId: Int64, _ accountId: Int64) -> Entry? {
        return load(accountId).first(where: { $0.fileId == fileId })
    }

    static func isDownloaded(_ id: String, _ accountId: Int64) -> Bool {
        return load(accountId).contains(where: { $0.id == id })
    }

    static func isInProgress(_ id: String) -> Bool {
        return inProgressIds.contains(id)
    }

    static func localURL(_ id: Int64, _ accountId: Int64) -> URL? {
        guard let saved = entry(fileId: id, accountId) else { return nil }
        let url = songUrl(saved, accountId)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func songUrl(_ entry: Entry, _ accountId: Int64) -> URL {
        return folder(accountId).appendingPathComponent("\(entry.fileId).\(entry.ext)")
    }

    // Lyrics, beats and cover are kept by the song's file id, so the player finds them for any copy of the song
    static func lyrics(fileId: Int64, _ accountId: Int64) -> [VGLyricsLine]? {
        guard let data = try? Data(contentsOf: folder(accountId).appendingPathComponent("\(fileId).lyrics2.json")) else {
            return nil
        }
        return try? JSONDecoder().decode([VGLyricsLine].self, from: data)
    }

    static func saveLyrics(_ lines: [VGLyricsLine], fileId: Int64, _ accountId: Int64) {
        guard !lines.isEmpty, let data = try? JSONEncoder().encode(lines) else {
            return
        }
        if (try? data.write(to: folder(accountId).appendingPathComponent("\(fileId).lyrics2.json"), options: .atomic)) != nil {
            NotificationCenter.default.post(name: vgLiveLyricsSourceChanged, object: VGRAMLiveLyricsSource(fileId: fileId, accountId: accountId))
        }
    }

    static func beats(fileId: Int64, _ accountId: Int64) -> [VGBeat]? {
        guard let data = try? Data(contentsOf: folder(accountId).appendingPathComponent("\(fileId).beats.json")) else {
            return nil
        }
        return try? JSONDecoder().decode([VGBeat].self, from: data)
    }

    static func cover(fileId: Int64, _ accountId: Int64) -> UIImage? {
        return UIImage(contentsOfFile: folder(accountId).appendingPathComponent("\(fileId).cover.jpg").path)
    }

    static func saveCover(_ image: UIImage, fileId: Int64, _ accountId: Int64) {
        let url = folder(accountId).appendingPathComponent("\(fileId).cover.jpg")
        guard entry(fileId: fileId, accountId) != nil, !FileManager.default.fileExists(atPath: url.path), let data = image.jpegData(compressionQuality: 0.85) else {
            return
        }
        if (try? data.write(to: url, options: .atomic)) != nil {
            vgInvalidateSongCover(accountId: accountId, fileId: fileId)
        }
    }

    private static var inProgressFileIds = Set<Int64>()

    /// Downloads one song with its lyrics and beats. `completion` gets true when it is kept on the phone.
    static func download(context: AccountContext, message: EngineRawMessage, completion: @escaping (Bool) -> Void) {
        let accountId = context.account.peerId.toInt64()
        let realId = vgRealSongId(message.id) // MARK: VGRAM — item 255
        let id = "\(realId.peerId.toInt64()):\(realId.namespace):\(realId.id)"
        guard let file = message.media.first(where: { $0 is TelegramMediaFile }) as? TelegramMediaFile, !isDownloaded(id, accountId), !inProgressIds.contains(id) else {
            completion(isDownloaded(id, accountId))
            return
        }
        var title = ""
        var artist = ""
        var duration = 0.0
        for attribute in file.attributes {
            if case let .Audio(_, durationValue, titleValue, performer, _) = attribute {
                title = titleValue ?? ""
                artist = performer ?? ""
                duration = Double(durationValue)
            }
        }
        if title.isEmpty {
            title = ((file.fileName ?? "") as NSString).deletingPathExtension
        }
        let fileId = file.fileId.id
        inProgressIds.insert(id)
        inProgressFileIds.insert(fileId)
        NotificationCenter.default.post(name: changed, object: nil)
        var disposable: Disposable?
        disposable = vgSongFilePath(context: context, fileReference: .message(message: MessageReference(message), media: file), completion: { path in
            disposable?.dispose()
            var ext = (path as NSString).pathExtension
            if ext.isEmpty {
                ext = "m4a"
            }
            let entry = Entry(id: id, fileId: fileId, resourceId: EngineMediaResource(file.resource).id.stringRepresentation, title: title, artist: artist, duration: duration, ext: ext, date: Date().timeIntervalSince1970)
            DispatchQueue.global(qos: .utility).async {
                let target = songUrl(entry, accountId)
                try? FileManager.default.removeItem(at: target)
                let copied = (try? FileManager.default.copyItem(atPath: path, toPath: target.path)) != nil
                if copied {
                    let beats = vgDetectBeats(path: target.path)
                    if let data = try? JSONEncoder().encode(beats) {
                        try? data.write(to: folder(accountId).appendingPathComponent("\(fileId).beats.json"), options: .atomic)
                    }
                }
                DispatchQueue.main.async {
                    guard copied else {
                        inProgressIds.remove(id)
                        inProgressFileIds.remove(fileId)
                        NotificationCenter.default.post(name: changed, object: nil)
                        completion(false)
                        return
                    }
                    var list = load(accountId)
                    var entry = entry
                    // The song was sent while it was downloading: it is kept under its real id (item 255)
                    if let pendingRealId = vgPendingIdReplacements.removeValue(forKey: id) {
                        entry.id = pendingRealId
                        inProgressIds.remove(pendingRealId)
                    }
                    list.removeAll(where: { $0.id == entry.id })
                    list.insert(entry, at: 0)
                    save(list, accountId)
                    let finish = {
                        inProgressIds.remove(id)
                        inProgressFileIds.remove(fileId)
                        NotificationCenter.default.post(name: changed, object: nil)
                        completion(true)
                    }
                    if lyrics(fileId: fileId, accountId) != nil || title.isEmpty {
                        finish()
                    } else {
                        vgFetchLyrics(title: title, artist: artist, duration: duration, completion: { lines in
                            saveLyrics(lines, fileId: fileId, accountId)
                            finish()
                        })
                    }
                }
            }
        })
    }

    static func remove(id: String, _ accountId: Int64) {
        var list = load(accountId)
        guard let entry = list.first(where: { $0.id == id }) else {
            return
        }
        list.removeAll(where: { $0.id == id })
        let base = folder(accountId)
        for name in ["\(entry.fileId).\(entry.ext)", "\(entry.fileId).lyrics.json", "\(entry.fileId).beats.json", "\(entry.fileId).cover.jpg"] {
            try? FileManager.default.removeItem(at: base.appendingPathComponent(name))
        }
        vgInvalidateSongCover(accountId: accountId, fileId: entry.fileId)
        save(list, accountId)
    }

    /// Before a downloaded song plays: if Telegram's cache lost it, it is put back from the saved copy.
    static func restoreIfNeeded(context: AccountContext, messageIds: [String]) {
        let accountId = context.account.peerId.toInt64()
        let wanted = Set(messageIds)
        for entry in load(accountId) where wanted.contains(entry.id) {
            let resourceId = EngineMediaResource.Id(entry.resourceId)
            if context.engine.resources.completedResourcePath(id: resourceId) == nil, let data = try? Data(contentsOf: songUrl(entry, accountId)) {
                context.engine.resources.storeResourceData(id: resourceId, data: data, synchronous: true)
            }
        }
    }

    static func totalSize(_ accountId: Int64) -> Int64 {
        let base = folder(accountId)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? []
        var total: Int64 = 0
        for name in names {
            if let size = (try? FileManager.default.attributesOfItem(atPath: base.appendingPathComponent(name).path))?[.size] as? NSNumber {
                total += size.int64Value
            }
        }
        return total
    }
}

func vgDownloadChanges() -> Signal<Int, NoError> {
    return Signal { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: VGDownloads.changed, object: nil, queue: .main, using: { _ in
            subscriber.putNext(0)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
