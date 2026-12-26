import Foundation

@main
struct VGChannelNewsStateTests {
    static func main() {
        let first = VGChannelNewsState.observed(previous: nil, channel: 77, latest: 100)!
        precondition(first.latest == 100 && first.pending == nil)
        precondition(VGChannelNewsState.observed(previous: first, channel: 77, latest: 100) == first)
        precondition(VGChannelNewsState.observed(previous: first, channel: 77, latest: 99) == first)
        precondition(VGChannelNewsState.observed(previous: first, channel: 77, latest: 0) == first)

        let new = VGChannelNewsState.observed(previous: first, channel: 77, latest: 101)!
        precondition(new.pending == 101)
        var newest = VGChannelNewsState.observed(previous: new, channel: 77, latest: 105)!
        precondition(newest.pending == 105 && newest.latest == 105)
        newest.dismiss(channel: 77, message: 101)
        precondition(newest.pending == 105)
        newest.dismiss(channel: 44, message: 105)
        precondition(newest.pending == 105)
        newest.dismiss(channel: 77, message: 105)
        precondition(newest.pending == nil && newest.latest == 105)
        precondition(VGChannelNewsState.observed(previous: newest, channel: 77, latest: 105) == newest)

        let resolvedNewChannel = VGChannelNewsState.observed(previous: newest, channel: 88, latest: 200)!
        precondition(resolvedNewChannel.channel == 88 && resolvedNewChannel.pending == nil)
        let name = "VGChannelNewsStateTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        newest.save(account: 1, defaults: defaults)
        new.save(account: 2, defaults: defaults)
        precondition(VGChannelNewsState.load(account: 1, defaults: defaults) == newest)
        precondition(VGChannelNewsState.load(account: 2, defaults: defaults) == new)
        precondition(VGChannelNewsState.load(account: 3, defaults: defaults) == nil)
        print("VGRAM channel news: baseline, monotonic IDs, current-only dismiss and account isolation passed")
    }
}
