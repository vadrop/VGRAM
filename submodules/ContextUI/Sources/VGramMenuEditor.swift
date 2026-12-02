import Foundation

// MARK: VGRAM — the menu editor: every long-press menu remembers which items it has shown, and items the user turned
// off in VGRAM → Menus are left out. Keys: "message" (holding a message), "chat" (holding a chat in the list),
// "chatsTab" (holding the Chats tab). Order can be changed too: items move by the stored order list.
public let vgMenuKinds: [String] = ["message", "chat", "chatsTab"]

private func vgMenuSeenKey(_ menu: String) -> String {
    return "vadogram.menuSeen.\(menu)"
}

public func vgMenuHiddenKey(_ menu: String) -> String {
    return "vadogram.menuHidden.\(menu)"
}

public func vgMenuOrderKey(_ menu: String) -> String {
    return "vadogram.menuOrder.\(menu)"
}

public func vgMenuSeenItems(_ menu: String) -> [String] {
    return UserDefaults.standard.stringArray(forKey: vgMenuSeenKey(menu)) ?? []
}

public func vgMenuHiddenItems(_ menu: String) -> Set<String> {
    return Set(UserDefaults.standard.stringArray(forKey: vgMenuHiddenKey(menu)) ?? [])
}

public func vgSetMenuItem(_ menu: String, title: String, hidden: Bool) {
    var set = vgMenuHiddenItems(menu)
    if hidden {
        set.insert(title)
    } else {
        set.remove(title)
    }
    UserDefaults.standard.set(Array(set), forKey: vgMenuHiddenKey(menu))
}

public func vgMenuOrder(_ menu: String) -> [String] {
    return UserDefaults.standard.stringArray(forKey: vgMenuOrderKey(menu)) ?? []
}

public func vgSetMenuOrder(_ menu: String, _ order: [String]) {
    UserDefaults.standard.set(order, forKey: vgMenuOrderKey(menu))
}

public func vgFilterMenu(_ items: [ContextMenuItem], menu: String) -> [ContextMenuItem] {
    // Remember what this menu showed, so the editor can list it
    var seen = vgMenuSeenItems(menu)
    var changed = false
    for item in items {
        if case let .action(action) = item, !action.text.isEmpty, action.text.count <= 60, action.text.rangeOfCharacter(from: .decimalDigits) == nil, !seen.contains(action.text) {
            seen.append(action.text)
            changed = true
        }
    }
    if changed {
        if seen.count > 80 {
            seen.removeFirst(seen.count - 80)
        }
        UserDefaults.standard.set(seen, forKey: vgMenuSeenKey(menu))
    }
    let hidden = vgMenuHiddenItems(menu)
    let order = vgMenuOrder(menu)
    if hidden.isEmpty && order.isEmpty {
        return items
    }
    // Split into runs between separators; hide, then sort each run by the stored order
    var runs: [[ContextMenuItem]] = [[]]
    for item in items {
        switch item {
        case .separator:
            runs.append([])
        case let .action(action):
            if !hidden.contains(action.text) {
                runs[runs.count - 1].append(item)
            }
        default:
            runs[runs.count - 1].append(item)
        }
    }
    var result: [ContextMenuItem] = []
    for run in runs {
        var sorted = run
        if !order.isEmpty {
            func rank(_ item: ContextMenuItem) -> Int {
                if case let .action(action) = item, let index = order.firstIndex(of: action.text) {
                    return index
                }
                return Int.max
            }
            let indexed = run.enumerated().map { ($0.offset, $0.element) }
            sorted = indexed.sorted(by: { lhs, rhs in
                let l = rank(lhs.1)
                let r = rank(rhs.1)
                if l != r {
                    return l < r
                }
                return lhs.0 < rhs.0
            }).map { $0.1 }
        }
        if sorted.isEmpty {
            continue
        }
        if !result.isEmpty {
            result.append(.separator)
        }
        result.append(contentsOf: sorted)
    }
    return result
}
