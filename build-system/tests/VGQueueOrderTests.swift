// swiftc submodules/TelegramUI/Components/MediaManager/PeerMessagesMediaPlaylist/Sources/VGQueueOrder.swift build-system/tests/VGQueueOrderTests.swift -o /tmp/vg-queue-tests
@main
struct VGQueueOrderTests {
    static func main() {
        for _ in 0..<50 {
            let mixed = VGQueueOrder.shuffle([1, 2, 3, 4, 2, 5], current: 3, priority: [4, 6], id: { $0 })
            precondition(Array(mixed.prefix(3)) == [3, 4, 6])
            precondition(mixed.sorted() == [1, 2, 3, 4, 5, 6])
        }
        precondition(VGQueueOrder.adjacent(0, count: 0, offset: 1, looping: true) == nil)
        precondition(VGQueueOrder.adjacent(0, count: 1, offset: 1, looping: true) == 0)
        precondition(VGQueueOrder.adjacent(2, count: 3, offset: 1, looping: false) == nil)
        precondition(VGQueueOrder.adjacent(2, count: 3, offset: 1, looping: true) == 0)
        precondition(VGQueueOrder.adjacent(0, count: 3, offset: -1, looping: true) == 2)
    }
}
