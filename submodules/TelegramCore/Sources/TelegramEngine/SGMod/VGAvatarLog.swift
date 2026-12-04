// MARK: VGram — item 249: a log of profile photos that people removed, hid or changed (blocking hides them too).
// Only a photo this phone had already loaded is kept: the file is copied from the media cache when the change arrives.
// Nothing is fetched from the server, so nothing hidden is ever brought back from it.
import Foundation
import SGSimpleSettings
import Postbox
import SwiftSignalKit

public struct VGAvatarLogEntry: Equatable {
    public let peerId: Int64
    public let title: String
    public let date: Int32
    public let removed: Bool
    public let path: String
}

public let vgAvatarLogDidChange = Notification.Name("VGram.AvatarLog.didChange")

private let vgAvatarLogKey = "vadogram.avatarLog"
private let vgAvatarLogLimit = 500
private let vgAvatarLogQueue = Queue(name: "VGram.AvatarLog")

private final class VGWeakMediaBox {
    weak var value: MediaBox?
    init(_ value: MediaBox) {
        self.value = value
    }
}

private var vgAvatarMediaBoxes: [VGWeakMediaBox] = []
private let vgAvatarMediaBoxesLock = NSLock()

/// Each account's media cache, so a change can find the photo file whichever account received it.
func vgAvatarLogRegister(mediaBox: MediaBox) {
    vgAvatarMediaBoxesLock.lock()
    vgAvatarMediaBoxes.removeAll(where: { $0.value == nil || $0.value === mediaBox })
    vgAvatarMediaBoxes.append(VGWeakMediaBox(mediaBox))
    vgAvatarMediaBoxesLock.unlock()
}

private func vgAvatarLogDirectory() -> URL {
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    var directory = documents.appendingPathComponent("vgram-avatar-log", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    // Item 260: kept photos stay on this phone only, out of iCloud and computer backups
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? directory.setResourceValues(values)
    return directory
}

public func vgAvatarLogEntries() -> [VGAvatarLogEntry] {
    guard let raw = UserDefaults.standard.array(forKey: vgAvatarLogKey) as? [[String: Any]] else {
        return []
    }
    let directory = vgAvatarLogDirectory()
    return raw.compactMap { item -> VGAvatarLogEntry? in
        guard let peerId = (item["p"] as? NSNumber)?.int64Value, let date = (item["d"] as? NSNumber)?.int32Value, let file = item["f"] as? String else {
            return nil
        }
        let path = directory.appendingPathComponent(file).path
        guard FileManager.default.fileExists(atPath: path) else {
            return nil
        }
        return VGAvatarLogEntry(peerId: peerId, title: item["t"] as? String ?? "", date: date, removed: (item["r"] as? NSNumber)?.boolValue ?? false, path: path)
    }
}

public func vgClearAvatarLog() {
    UserDefaults.standard.removeObject(forKey: vgAvatarLogKey)
    try? FileManager.default.removeItem(at: vgAvatarLogDirectory())
    NotificationCenter.default.post(name: vgAvatarLogDidChange, object: nil)
}

private func vgPhotoRepresentations(_ peer: Peer) -> [TelegramMediaImageRepresentation] {
    if let user = peer as? TelegramUser {
        return user.photo
    } else if let channel = peer as? TelegramChannel {
        return channel.photo
    } else if let group = peer as? TelegramGroup {
        return group.photo
    }
    return []
}

/// From the peer update funnel (updatePeersCustom): notes a photo that went away or was replaced.
func vgNoteAvatarChange(previous: Peer?, updated: Peer) {
    guard let previous, UserDefaults.standard.bool(forKey: "vadogram.keepAvatars") else {
        return
    }
    let oldRepresentations = vgPhotoRepresentations(previous)
    guard !oldRepresentations.isEmpty else {
        return
    }
    let newRepresentations = vgPhotoRepresentations(updated)
    let oldIds = Set(oldRepresentations.map { $0.resource.id })
    if !newRepresentations.isEmpty && newRepresentations.contains(where: { oldIds.contains($0.resource.id) }) {
        return
    }
    let removed = newRepresentations.isEmpty
    let title = previous.debugDisplayTitle
    let peerId = previous.id.toInt64()
    // Largest first: the best copy this phone has
    let candidates = oldRepresentations.sorted(by: { $0.dimensions.width * $0.dimensions.height > $1.dimensions.width * $1.dimensions.height }).map { $0.resource }
    vgAvatarLogQueue.async {
        vgAvatarMediaBoxesLock.lock()
        let boxes = vgAvatarMediaBoxes.compactMap { $0.value }
        vgAvatarMediaBoxesLock.unlock()
        var sourcePath: String?
        outer: for resource in candidates {
            for box in boxes {
                if let path = box.completedResourcePath(resource) {
                    sourcePath = path
                    break outer
                }
            }
        }
        guard let sourcePath else {
            return
        }
        let date = Int32(Date().timeIntervalSince1970)
        let file = "\(peerId)_\(date)_\(Int.random(in: 0 ..< 100000)).jpg"
        let target = vgAvatarLogDirectory().appendingPathComponent(file)
        guard (try? FileManager.default.copyItem(atPath: sourcePath, toPath: target.path)) != nil else {
            return
        }
        Queue.mainQueue().async {
            var raw = (UserDefaults.standard.array(forKey: vgAvatarLogKey) as? [[String: Any]]) ?? []
            raw.insert(["p": NSNumber(value: peerId), "t": title, "d": NSNumber(value: date), "r": NSNumber(value: removed), "f": file], at: 0)
            if raw.count > vgAvatarLogLimit {
                for item in raw[vgAvatarLogLimit...] {
                    if let old = item["f"] as? String {
                        try? FileManager.default.removeItem(at: vgAvatarLogDirectory().appendingPathComponent(old))
                    }
                }
                raw = Array(raw.prefix(vgAvatarLogLimit))
            }
            UserDefaults.standard.set(raw, forKey: vgAvatarLogKey)
            NotificationCenter.default.post(name: vgAvatarLogDidChange, object: nil)
        }
    }
}
