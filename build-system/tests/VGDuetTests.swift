import Foundation
import CoreGraphics

@main
struct VGDuetTests {
    static func main() {
        let suite = "vgram.playlist.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        VGMusicSearchHistory.record("  Джаз  ", 11, defaults: defaults)
        VGMusicSearchHistory.record("Rock", 11, defaults: defaults)
        VGMusicSearchHistory.record("джаз", 11, defaults: defaults)
        VGMusicSearchHistory.record("  ", 11, defaults: defaults)
        precondition(VGMusicSearchHistory.load(11, defaults: defaults) == ["джаз", "Rock"])
        for i in 0..<30 { VGMusicSearchHistory.record("track \(i)", 12, defaults: defaults) }
        let recent = VGMusicSearchHistory.load(12, defaults: defaults)
        precondition(recent.count == 25 && recent.first == "track 29" && recent.last == "track 5")
        VGMusicSearchHistory.clear(11, defaults: defaults)
        precondition(VGMusicSearchHistory.load(11, defaults: defaults).isEmpty)
        precondition(VGMusicSearchHistory.load(12, defaults: defaults) == recent)
        // Open a legacy playlist, add local and cloud songs, and reopen from persisted data.
        let legacy = #"[{"name":"Лето","ids":[]},{"name":"Пара","ids":["5:0:1"],"chatPeerId":5}]"#
        defaults.set(Data(legacy.utf8), forKey: "vadogram.music.playlists.11")
        var lists = VGPlaylist.load(11, defaults: defaults)
        precondition(lists.count == 3 && lists.first?.isFavorites == true)
        precondition(lists[1].addSong("11:1:-12"))
        precondition(!lists[1].addSong("11:1:-12"))
        precondition(lists[1].addSong("4:0:222"))
        lists.append(VGPlaylist(name: "Из плеера", ids: ["11:1:-12"]))
        VGPlaylist.store(lists, 11, defaults: defaults)
        let restored = VGPlaylist.load(11, defaults: defaults)
        precondition(restored == lists && restored[0].ids.isEmpty)
        precondition(restored[1].ids == ["11:1:-12", "4:0:222"])
        precondition(restored[2].chatPeerId == 5 && restored[2].ids == ["5:0:1"])
        precondition(VGPlaylist.load(12, defaults: defaults).count == 1)
        print("Playlist persistence, legacy data, duplicates and account isolation passed")

        for width in [320, 354, 375, 393, 430, 768] as [CGFloat] {
            let art = VGPlaylistLayout.artwork(width: width)
            let add = VGPlaylistLayout.action(width: width, add: true)
            let together = VGPlaylistLayout.action(width: width, add: false)
            precondition(!art.intersects(VGPlaylistLayout.more(width: width)))
            precondition(art.maxY < VGPlaylistLayout.titleY)
            precondition(VGPlaylistLayout.subtitleY + 20 < add.minY)
            precondition(add.maxY < together.minY && together.maxY < VGPlaylistLayout.height(empty: true))
            precondition(VGPlaylistLayout.height(empty: false) >= VGPlaylistLayout.height(empty: true) + 48)
        }
        print("Playlist header layout checks passed")
        var queue = VGDuetOrder()
        precondition(queue.insert(.init(first:1,last:4,name:"Лето"),.end))
        precondition(queue.insert(.init(first:-1,last:-1,name:"Гость"),.next))
        precondition(queue.insert(.init(first:-4,last:-2,name:"Осень"),.afterPlaylist))
        precondition(queue.keys == [1,-1,2,3,4,-4,-3,-2])
        queue.remove(1)
        precondition(queue.current == -1)
        precondition(queue.insert(.init(first:5,last:6,name:"Зима"),.afterPlaylist))
        queue.remove(-1)
        precondition(queue.keys == [2,3,4,5,6,-4,-3,-2])
        queue.remove(3)
        precondition(queue.keys == [2,4,5,6,-4,-3,-2])
        var state = VGDuetState(code:"123456")
        state.order = queue
        state.set(false,at:67.125,host:false)
        var titles: [Int:String] = [:]
        let packet = state.status([-3:"Музыка · 2",2:"Чужая подпись"])
        let peer = VGDuetState(text:packet,code:state.code,fromHost:false,names:&titles)!
        precondition(peer.order == queue && peer.position == 67.125 && !peer.playing)
        precondition(titles[-3] == "Музыка · 2" && titles[2] == nil)
        precondition(VGDuetState(text:packet,code:"123457",fromHost:false,names:&titles) == nil)
        state.set(true,at:peer.position,host:true)
        precondition(state.stamp > peer.stamp && state.playing)
        precondition(VGDuetOrder(["A1–40 · Тест","A20 · Дубликат"]) == nil)
        precondition(VGDuetOrder(["B1–4 · Ошибка"]) == nil)
        precondition(VGDuetOrder(["A1–5001 · Много"]) == nil)
        precondition(VGDuetOrder(["A · Пропуск"]) == nil)
        print("Duet queue, attribution, pause, resume and wire format passed")
    }
}
