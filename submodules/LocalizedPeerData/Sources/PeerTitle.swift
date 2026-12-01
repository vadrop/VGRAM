import Foundation
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
//import PhoneNumberFormat

// MARK: VGram — local names for people, groups and channels, seen only on this device (idea from BananaGram and mad).
public enum VGramLocalNames {
    private static let key = "vadogram.localNames"
    private static let lock = NSLock()
    private static var cache: [Int64: String]?

    private static func load() -> [Int64: String] {
        if let cache = self.cache {
            return cache
        }
        var result: [Int64: String] = [:]
        if let stored = UserDefaults.standard.dictionary(forKey: self.key) as? [String: String] {
            for (id, name) in stored {
                if let value = Int64(id), !name.isEmpty {
                    result[value] = name
                }
            }
        }
        self.cache = result
        return result
    }

    public static func name(for id: EnginePeer.Id) -> String? {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        let names = self.load()
        if names.isEmpty {
            return nil
        }
        return names[id.toInt64()]
    }

    public static func set(_ name: String?, for id: EnginePeer.Id) {
        self.lock.lock()
        var names = self.load()
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            names.removeValue(forKey: id.toInt64())
        } else {
            names[id.toInt64()] = trimmed
        }
        self.cache = names
        var stored: [String: String] = [:]
        for (key, value) in names {
            stored["\(key)"] = value
        }
        UserDefaults.standard.set(stored, forKey: self.key)
        self.lock.unlock()
    }
}

public extension EnginePeer {
    var compactDisplayTitle: String {
        if let localName = VGramLocalNames.name(for: self.id) { // MARK: VGram
            return localName
        }
        switch self {
        case let .user(user):
            if let firstName = user.firstName, !firstName.isEmpty {
                return firstName
            } else if let lastName = user.lastName, !lastName.isEmpty {
                return lastName
            } else if let _ = user.phone {
                return "" //formatPhoneNumber("+\(phone)")
            } else {
                return "Deleted Account"
            }
        case let .legacyGroup(group):
            return group.title
        case let .channel(channel):
            return channel.title
        case let .community(community):
            return community.title
        case .secretChat:
            return ""
        }
    }

    func displayTitle(strings: PresentationStrings, displayOrder: PresentationPersonNameOrder) -> String {
        if let localName = VGramLocalNames.name(for: self.id) { // MARK: VGram
            return localName
        }
        switch self {
        case let .user(user):
            if user.id.isReplies {
                return strings.DialogList_Replies
            }
            if let firstName = user.firstName, !firstName.isEmpty {
                if let lastName = user.lastName, !lastName.isEmpty {
                    switch displayOrder {
                    case .firstLast:
                        return "\(firstName) \(lastName)"
                    case .lastFirst:
                        return "\(lastName) \(firstName)"
                    }
                } else {
                    return firstName
                }
            } else if let lastName = user.lastName, !lastName.isEmpty {
                return lastName
            } else if let _ = user.phone {
                return "" //formatPhoneNumber("+\(phone)")
            } else {
                return strings.User_DeletedAccount
            }
        case let .legacyGroup(group):
            return group.title
        case let .channel(channel):
            return channel.title
        case let .community(community):
            return community.title
        case .secretChat:
            return ""
        }
    }
}

public extension EnginePeer.IndexName {
    func isLessThan(other: EnginePeer.IndexName, ordering: PresentationPersonNameOrder) -> ComparisonResult {
        switch self {
        case let .title(lhsTitle, _):
            let rhsString: String
            switch other {
            case let .title(title, _):
                rhsString = title
            case let .personName(first, last, _, _):
                switch ordering {
                case .firstLast:
                    if first.isEmpty {
                        rhsString = last
                    } else {
                        rhsString = first + last
                    }
                case .lastFirst:
                    if last.isEmpty {
                        rhsString = first
                    } else {
                        rhsString = last + first
                    }
                }
            }
            return lhsTitle.caseInsensitiveCompare(rhsString)
        case let .personName(lhsFirst, lhsLast, _, _):
            let lhsString: String
            switch ordering {
            case .firstLast:
                if lhsFirst.isEmpty {
                    lhsString = lhsLast
                } else {
                    lhsString = lhsFirst + lhsLast
                }
            case .lastFirst:
                if lhsLast.isEmpty {
                    lhsString = lhsFirst
                } else {
                    lhsString = lhsLast + lhsFirst
                }
            }
            let rhsString: String
            switch other {
            case let .title(title, _):
                rhsString = title
            case let .personName(first, last, _, _):
                switch ordering {
                case .firstLast:
                    if first.isEmpty {
                        rhsString = last
                    } else {
                        rhsString = first + last
                    }
                case .lastFirst:
                    if last.isEmpty {
                        rhsString = first
                    } else {
                        rhsString = last + first
                    }
                }
            }
            return lhsString.caseInsensitiveCompare(rhsString)
        }
    }
}
