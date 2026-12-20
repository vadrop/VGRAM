import Foundation
import Postbox
import SwiftSignalKit
import TelegramCore

public final class AyuGramLocalFakeGifts {
    public static let shared = AyuGramLocalFakeGifts()
    public static let didChange = Notification.Name("AyuGramLocalFakeGiftsDidChange")
    public static let limit = 200

    private let defaults = UserDefaults.standard
    private let lock = NSLock()
    private var cache: [Int64: [StarGift.UniqueGift]] = [:]
    private var removedCache: [Int64: Set<Int64>] = [:]

    private init() {
    }

    private static let enabledKey = "ayu.fakeGifts.enabled"

    private func itemsKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "ayu.fakeGifts.items.\(ayuGramRawPeerId(accountPeerId))"
    }

    private func removedKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "ayu.fakeGifts.removed.\(ayuGramRawPeerId(accountPeerId))"
    }

    public var isEnabled: Bool {
        get {
            return self.defaults.object(forKey: AyuGramLocalFakeGifts.enabledKey) as? Bool ?? true
        }
        set {
            self.defaults.set(newValue, forKey: AyuGramLocalFakeGifts.enabledKey)
            self.notify()
        }
    }

    public func gifts(accountPeerId: EnginePeer.Id) -> [StarGift.UniqueGift] {
        let rawId = ayuGramRawPeerId(accountPeerId)
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        if let cached = self.cache[rawId] {
            return cached
        }
        var result: [StarGift.UniqueGift] = []
        if let list = self.defaults.array(forKey: self.itemsKey(accountPeerId)) as? [Data] {
            for data in list {
                if let gift = PostboxDecoder(buffer: MemoryBuffer(data: data)).decodeObjectForKey("_", decoder: { StarGift.UniqueGift(decoder: $0) }) as? StarGift.UniqueGift {
                    result.append(gift)
                }
            }
        }
        self.cache[rawId] = result
        return result
    }

    public func visibleGifts(accountPeerId: EnginePeer.Id) -> [StarGift.UniqueGift] {
        guard self.isEnabled else {
            return []
        }
        return self.gifts(accountPeerId: accountPeerId)
    }

    public func contains(slug: String, accountPeerId: EnginePeer.Id) -> Bool {
        let key = slug.lowercased()
        return self.gifts(accountPeerId: accountPeerId).contains(where: { $0.slug.lowercased() == key })
    }

    public func isFake(id: Int64, accountPeerId: EnginePeer.Id) -> Bool {
        return self.visibleGifts(accountPeerId: accountPeerId).contains(where: { $0.id == id })
    }

    public func wasRemoved(id: Int64, accountPeerId: EnginePeer.Id) -> Bool {
        return self.removedIds(accountPeerId: accountPeerId).contains(id)
    }

    @discardableResult
    public func add(_ gift: StarGift.UniqueGift, accountPeerId: EnginePeer.Id) -> Bool {
        var items = self.gifts(accountPeerId: accountPeerId)
        if items.contains(where: { $0.slug.lowercased() == gift.slug.lowercased() }) {
            return true
        }
        if items.count >= AyuGramLocalFakeGifts.limit {
            return false
        }
        items.append(ayuGramFakeDisplayGift(gift))
        var removed = self.removedIds(accountPeerId: accountPeerId)
        removed.remove(gift.id)
        self.store(items, removed: removed, accountPeerId: accountPeerId)
        return true
    }

    public func remove(slug: String, accountPeerId: EnginePeer.Id) {
        let key = slug.lowercased()
        var items = self.gifts(accountPeerId: accountPeerId)
        var removed = self.removedIds(accountPeerId: accountPeerId)
        for item in items where item.slug.lowercased() == key {
            removed.insert(item.id)
        }
        items.removeAll(where: { $0.slug.lowercased() == key })
        self.store(items, removed: removed, accountPeerId: accountPeerId)
    }

    public func toggle(_ gift: StarGift.UniqueGift, accountPeerId: EnginePeer.Id) -> Bool {
        if self.contains(slug: gift.slug, accountPeerId: accountPeerId) {
            self.remove(slug: gift.slug, accountPeerId: accountPeerId)
            return false
        }
        return self.add(gift, accountPeerId: accountPeerId)
    }

    public func removeAll(accountPeerId: EnginePeer.Id) {
        var removed = self.removedIds(accountPeerId: accountPeerId)
        for item in self.gifts(accountPeerId: accountPeerId) {
            removed.insert(item.id)
        }
        self.store([], removed: removed, accountPeerId: accountPeerId)
    }

    public func move(from: Int, to: Int, accountPeerId: EnginePeer.Id) {
        var items = self.gifts(accountPeerId: accountPeerId)
        guard from >= 0, from < items.count, to >= 0, to < items.count, from != to else {
            return
        }
        let item = items.remove(at: from)
        items.insert(item, at: to)
        self.store(items, removed: self.removedIds(accountPeerId: accountPeerId), accountPeerId: accountPeerId)
    }

    public func signal(accountPeerId: EnginePeer.Id) -> Signal<[StarGift.UniqueGift], NoError> {
        return Signal<[StarGift.UniqueGift], NoError> { subscriber in
            subscriber.putNext(self.visibleGifts(accountPeerId: accountPeerId))
            let observer = AyuGramLocalFakeGiftsObserver { [weak self] in
                guard let self else {
                    return
                }
                subscriber.putNext(self.visibleGifts(accountPeerId: accountPeerId))
            }
            return ActionDisposable {
                observer.invalidate()
            }
        }
        |> distinctUntilChanged
    }

    public func revisions() -> Signal<Int, NoError> {
        return Signal<Int, NoError> { subscriber in
            let counter = Atomic<Int>(value: 0)
            subscriber.putNext(0)
            let observer = AyuGramLocalFakeGiftsObserver {
                subscriber.putNext(counter.modify { $0 + 1 })
            }
            return ActionDisposable {
                observer.invalidate()
            }
        }
    }

    private func removedIds(accountPeerId: EnginePeer.Id) -> Set<Int64> {
        let rawId = ayuGramRawPeerId(accountPeerId)
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        if let cached = self.removedCache[rawId] {
            return cached
        }
        let values = (self.defaults.array(forKey: self.removedKey(accountPeerId)) as? [NSNumber]) ?? []
        let result = Set(values.map { $0.int64Value })
        self.removedCache[rawId] = result
        return result
    }

    private func store(_ items: [StarGift.UniqueGift], removed: Set<Int64>, accountPeerId: EnginePeer.Id) {
        let rawId = ayuGramRawPeerId(accountPeerId)
        var removed = removed
        if removed.count > 500 {
            removed = Set(removed.prefix(500))
        }
        self.lock.lock()
        self.cache[rawId] = items
        self.removedCache[rawId] = removed
        self.lock.unlock()
        let list: [Data] = items.map { item in
            let encoder = PostboxEncoder()
            encoder.encodeObject(item, forKey: "_")
            return encoder.makeData()
        }
        self.defaults.set(list, forKey: self.itemsKey(accountPeerId))
        self.defaults.set(removed.map { NSNumber(value: $0) }, forKey: self.removedKey(accountPeerId))
        self.notify()
    }

    private func notify() {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: AyuGramLocalFakeGifts.didChange, object: nil)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: AyuGramLocalFakeGifts.didChange, object: nil)
            }
        }
    }
}

private final class AyuGramLocalFakeGiftsObserver: NSObject {
    private var action: (() -> Void)?

    init(_ action: @escaping () -> Void) {
        self.action = action
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(self.changed), name: AyuGramLocalFakeGifts.didChange, object: nil)
    }

    func invalidate() {
        self.action = nil
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func changed() {
        self.action?()
    }
}
