/// Custom music lists have a fixed order until the user reshuffles.
/// Keep the active item and explicit Play Next requests ahead of the mix.
enum VGQueueOrder {
    static func shuffle<Item, ID: Hashable>(_ queue: [Item], current: Item, priority: [Item], id: (Item) -> ID) -> [Item] {
        var seen = Set<ID>()
        let head = ([current] + priority).filter { seen.insert(id($0)).inserted }
        return head + queue.filter { seen.insert(id($0)).inserted }.shuffled()
    }

    static func adjacent(_ index: Int, count: Int, offset: Int, looping: Bool) -> Int? {
        guard count > 0, index >= 0, index < count else { return nil }
        let next = index + offset
        if (0..<count).contains(next) { return next }
        guard looping else { return nil }
        return next < 0 ? count - 1 : 0
    }
}
