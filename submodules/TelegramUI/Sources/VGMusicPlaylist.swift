import Foundation
import CoreGraphics

struct VGPlaylist: Codable, Equatable {
    var name: String
    var ids: [String]
    // MARK: VGRAM — «Избранное» is always first and can't be deleted (item 192)
    var favorites: Bool? = nil
    // MARK: VGRAM — item 241: set while a playlist import is still filling this playlist
    var importId: String? = nil
    // MARK: VGRAM — item 318: a joint playlist is tied to a chat: it shows every song sent there by anyone, and a song
    // added to it here is sent there, so everybody in the chat shares one list.
    var chatPeerId: Int64? = nil

    var isFavorites: Bool {
        return self.favorites == true
    }

    func displayName(ru: Bool) -> String {
        return self.isFavorites ? (ru ? "Избранное" : "Favorites") : self.name
    }

    @discardableResult
    mutating func addSong(_ id: String) -> Bool {
        guard !id.isEmpty, !ids.contains(id) else { return false }
        ids.append(id)
        return true
    }

    // The same key and Codable fields as existing installations.
    static func storageKey(_ accountId: Int64) -> String {
        return "vadogram.music.playlists.\(accountId)"
    }
    static func load(_ accountId: Int64, defaults: UserDefaults = .standard) -> [VGPlaylist] {
        let data = defaults.data(forKey: storageKey(accountId))
        var list = data.flatMap { try? JSONDecoder().decode([VGPlaylist].self, from: $0) } ?? []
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
    static func store(_ list: [VGPlaylist], _ accountId: Int64, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: storageKey(accountId))
        }
    }
}

// All coordinates are in the scrolling header. No centred table background can cross the buttons.
enum VGPlaylistLayout {
    static let side: CGFloat = 230
    static let titleY = 12 + side + 14
    static let subtitleY = titleY + 30
    static let actionsY = subtitleY + 32
    static func artwork(width: CGFloat) -> CGRect {
        let size: CGFloat = min(side, max(0, width - 120))
        let left: CGFloat = ((width - size) * 0.5).rounded(.down)
        let top: CGFloat = 12 + (side - size)
        return CGRect(x: left, y: top, width: size, height: size)
    }
    static func more(width: CGFloat) -> CGRect {
        CGRect(x: width-56, y: 12, width: 44, height: 44)
    }
    static func action(width: CGFloat, add: Bool) -> CGRect {
        CGRect(x: 16, y: actionsY + (add ? 0 : 54), width: max(0, width-32), height: 46)
    }
    static func height(empty: Bool) -> CGFloat {
        actionsY + 108 + (empty ? 0 : 60)
    }
}
