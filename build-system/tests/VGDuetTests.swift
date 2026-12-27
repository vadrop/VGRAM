import Foundation
import CoreGraphics

@main
struct VGDuetTests {
    static func main() {
        for round in [false, true] {
            for repeatRound in [false, true] {
                for stop in [false, true] {
                    for legacy in [false, true] {
                        let expected: VGVoiceFinishAction = round && repeatRound ? .repeatRound : (stop || legacy ? .stop : .next)
                        precondition(VGVoiceFinishAction.resolve(isRound: round, repeatRound: repeatRound, stopAfterVoice: stop, legacyStop: legacy) == expected)
                    }
                }
            }
        }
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
        var changing = restored
        let original = changing
        precondition(!VGPlaylist.removeIfUnchanged(at: -1, expected: original[1], from: &changing))
        precondition(!VGPlaylist.removeIfUnchanged(at: 0, expected: original[0], from: &changing))
        changing.remove(at: 1) // Background import rearranged the list before the swipe ended.
        let afterShift = changing
        precondition(!VGPlaylist.removeIfUnchanged(at: 1, expected: original[1], from: &changing))
        precondition(changing == afterShift)
        precondition(VGPlaylist.removeIfUnchanged(at: 1, expected: afterShift[1], from: &changing))
        precondition(changing.count == afterShift.count - 1 && changing[0].isFavorites)
        print("Playlist persistence, stale selections, duplicates and account isolation passed")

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
        // Initial selection preserves the selected playlist's message order, not the song
        // browser's date ordering. Duplicate references are ignored, but separate recordings
        // with distinct IDs are kept. Both peers decode the full queue from one range.
        let selectedIds = [31, 5, 92, 5, 17, 31]
        let uniqueIds = VGDuetSelection.orderedUnique(selectedIds, key: { $0 })
        precondition(uniqueIds == [31, 5, 92, 17])
        precondition(!VGDuetSelection.canInvite(count: 0))
        precondition(VGDuetSelection.canInvite(count: 1))
        precondition(VGDuetSelection.canInvite(count: 5000))
        precondition(!VGDuetSelection.canInvite(count: 5001))
        var selected = VGDuetState(code: "123456")
        precondition(selected.order.insert(.init(first: 1, last: uniqueIds.count, name: "Playlist"), .end))
        selected.set(true, at: 0, host: true)
        var receivedNames: [Int: String] = [:]
        let remote = VGDuetState(text: selected.status([:]), code: selected.code, fromHost: true, names: &receivedNames)!
        precondition(remote.order.keys == selected.order.keys)
        precondition(remote.order.keys.map { uniqueIds[$0 - 1] } == uniqueIds)
        let wholePlaylist = Array((1...5000).reversed())
        var largeSelection = VGDuetState(code: "123456")
        precondition(largeSelection.order.insert(.init(first: 1, last: wholePlaylist.count, name: "Full playlist"), .end))
        largeSelection.set(true, at: 0, host: true)
        let largeRemote = VGDuetState(text: largeSelection.status([:]), code: largeSelection.code, fromHost: true, names: &receivedNames)!
        precondition(largeRemote.order.count == 5000)
        precondition(largeRemote.order.keys.map { wholePlaylist[$0 - 1] } == wholePlaylist)
        print("Mixed picker selection, ordered deduplication, complete playlist wire queue and limits passed")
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

        // Original clients require exactly three lines and the original footer.
        let warningInvite = VGDuetState.invitationText(code:"123456",title:String(repeating:"👨‍👩‍👧‍👦",count:56))
        precondition(warningInvite.components(separatedBy:"\n").count == 3)
        precondition(warningInvite.hasSuffix(VGDuetState.invitationFooter) && warningInvite.utf16.count <= 190)
        precondition(warningInvite.contains("Нужен VGRAM обоим"))
        precondition(VGDuetState.invitationCode(text:warningInvite) == "123456")
        let legacyInvite = VGDuetState.prefix + VGDuetState.invite + "123456\n«Старая сборка»\n" + VGDuetState.invitationFooter
        precondition(VGDuetState.invitationCode(text:legacyInvite) == "123456")
        precondition(VGDuetState.invitationCode(text:legacyInvite + "\nextra") == nil)
        precondition(VGDuetState.isTerminal(text:VGDuetState.prefix + VGDuetState.ended + "123456",code:"123456"))
        precondition(VGDuetState.isTerminal(text:VGDuetState.prefix + VGDuetState.declined + "123456",code:"123456"))
        precondition(!VGDuetState.isTerminal(text:VGDuetState.prefix + VGDuetState.ended + "123457",code:"123456"))
        precondition(!VGDuetState.isTerminal(text:warningInvite,code:"123456"))
        var lifecycle = VGDuetInviteGate()
        let firstOffer = lifecycle.reserve("account/peer/inviteA",manual:false,now:0)!
        precondition(lifecycle.reserve("account/peer/inviteA",manual:true,now:1) == nil)
        precondition(lifecycle.reserve("account/peer/inviteB",manual:false,now:1) == nil)
        lifecycle.markShown(firstOffer,now:1)
        lifecycle.release(firstOffer,resolved:false,now:2)
        precondition(lifecycle.reserve("account/peer/inviteA",manual:false,now:3) == nil)
        let reopened = lifecycle.reserve("account/peer/inviteA",manual:true,now:4)!
        lifecycle.release(firstOffer,resolved:true,now:5) // stale callback cannot release a newer prompt
        precondition(lifecycle.owns(reopened))
        lifecycle.release(reopened,resolved:true,now:6)
        precondition(lifecycle.reserve("account/peer/inviteA",manual:true,now:7) == nil)
        let expiring = lifecycle.reserve("account/peer/inviteB",manual:true,now:7)!
        let fresh = lifecycle.reserve("account/peer/inviteC",manual:true,now:608)!
        lifecycle.release(expiring,resolved:false,now:609)
        precondition(lifecycle.owns(fresh))
        lifecycle.release(fresh,resolved:true,now:610)
        print("Duet invitation compatibility, duplicate/stale callbacks and terminal controls passed")

        // The floating player remains in the safe region across portrait,
        // landscape, a visible keyboard and a tiny multitasking window.
        let anchor = CGPoint(x: 0.8, y: 0.7)
        let regions = [
            CGRect(x: 0, y: 59, width: 393, height: 759),
            CGRect(x: 59, y: 0, width: 726, height: 372),
            CGRect(x: 0, y: 59, width: 393, height: 220),
            CGRect(x: 0, y: 0, width: 30, height: 44)
        ]
        for safe in regions {
            for expanded in [false, true] {
                let frame = VGDuetPanelLayout.frame(in: safe, expanded: expanded, anchor: anchor)
                precondition(safe.contains(frame))
                if !expanded || !VGDuetPanelLayout.canExpand(in: safe) {
                    precondition(frame.width == frame.height)
                }
                let extreme = frame.offsetBy(dx: -20_000, dy: 20_000)
                let moved = VGDuetPanelLayout.anchor(for: extreme, in: safe, fallback: anchor)
                let clamped = VGDuetPanelLayout.frame(in: safe, expanded: expanded, anchor: moved)
                precondition(safe.contains(clamped))
                precondition(moved.x >= 0 && moved.x <= 1 && moved.y >= 0 && moved.y <= 1)
            }
        }
        let positionKey = "duet.test.position"
        precondition(VGDuetPanelLayout.loadAnchor(positionKey, defaults: defaults) == VGDuetPanelLayout.defaultAnchor)
        VGDuetPanelLayout.saveAnchor(CGPoint(x: 1.2, y: -0.5), key: positionKey, defaults: defaults)
        precondition(VGDuetPanelLayout.loadAnchor(positionKey, defaults: defaults) == CGPoint(x: 1, y: 0))
        precondition(VGDuetPanelLayout.clampedAnchor(CGPoint(x: CGFloat.nan, y: CGFloat.infinity)) == VGDuetPanelLayout.defaultAnchor)
        print("Duet panel safe bounds, compact square, drag clamping, rotation and position persistence passed")
    }
}
