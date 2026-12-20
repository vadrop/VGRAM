import Foundation

public enum AyuGramFuzzySearch {
    private static let latinLayout = Array("qwertyuiop[]asdfghjkl;'zxcvbnm,.`")
    private static let cyrillicLayout = Array("йцукенгшщзхъфывапролджэячсмитьбюё")

    private static let latinToCyrillic: [Character: Character] = {
        var result: [Character: Character] = [:]
        for (index, character) in latinLayout.enumerated() where index < cyrillicLayout.count {
            result[character] = cyrillicLayout[index]
        }
        return result
    }()

    private static let cyrillicToLatin: [Character: Character] = {
        var result: [Character: Character] = [:]
        for (index, character) in cyrillicLayout.enumerated() where index < latinLayout.count {
            result[character] = latinLayout[index]
        }
        return result
    }()

    private static var wordCache: [String: [[Character]]] = [:]
    private static let wordCacheLock = NSLock()

    public static func normalize(_ string: String) -> String {
        let folded = string.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        var result = ""
        result.reserveCapacity(folded.count)
        var lastWasSpace = true
        for character in folded {
            let mapped: Character
            switch character {
            case "ё":
                mapped = "е"
            case "й":
                mapped = "и"
            default:
                mapped = character
            }
            if mapped.isLetter || mapped.isNumber {
                result.append(mapped)
                lastWasSpace = false
            } else if !lastWasSpace {
                result.append(" ")
                lastWasSpace = true
            }
        }
        if result.hasSuffix(" ") {
            result.removeLast()
        }
        return result
    }

    private static func words(_ string: String) -> [[Character]] {
        wordCacheLock.lock()
        let cached = wordCache[string]
        wordCacheLock.unlock()
        if let cached {
            return cached
        }
        let result = normalize(string).split(separator: " ").map { Array($0) }
        wordCacheLock.lock()
        if wordCache.count > 50000 {
            wordCache.removeAll()
        }
        wordCache[string] = result
        wordCacheLock.unlock()
        return result
    }

    private static func withinOneEdit(_ a: ArraySlice<Character>, _ b: [Character]) -> Bool {
        let a = Array(a)
        if abs(a.count - b.count) > 1 {
            return false
        }
        var previousPrevious = [Int](repeating: 0, count: b.count + 1)
        var previous = Array(0 ... b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        if a.isEmpty {
            return b.count <= 1
        }
        for i in 1 ... a.count {
            current[0] = i
            var rowMinimum = current[0]
            if !b.isEmpty {
                for j in 1 ... b.count {
                    let cost = a[i - 1] == b[j - 1] ? 0 : 1
                    var value = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                    if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] {
                        value = min(value, previousPrevious[j - 2] + 1)
                    }
                    current[j] = value
                    rowMinimum = min(rowMinimum, value)
                }
            }
            if rowMinimum > 1 {
                return false
            }
            previousPrevious = previous
            previous = current
        }
        return previous[b.count] <= 1
    }

    private static func containsRun(_ word: [Character], _ query: [Character]) -> Bool {
        if query.count > word.count {
            return false
        }
        var start = 0
        while start + query.count <= word.count {
            if word[start] == query[0] && Array(word[start ..< start + query.count]) == query {
                return true
            }
            start += 1
        }
        return false
    }

    private static func wordScore(_ query: [Character], _ word: [Character], inside: Bool, typoMinimum: Int) -> Double {
        if query.isEmpty || word.isEmpty {
            return 0.0
        }
        if query == word {
            return 1.0
        }
        if word.starts(with: query) {
            return 0.8 + 0.15 * Double(query.count) / Double(word.count)
        }
        if inside && query.count >= 3 && containsRun(word, query) {
            return 0.6
        }
        if query.count >= typoMinimum && word.count >= query.count - 1 && word[0] == query[0] {
            let lower = max(1, query.count - 1)
            let upper = min(word.count, query.count + 1)
            if lower <= upper {
                for length in lower ... upper {
                    if withinOneEdit(word[0 ..< length], query) {
                        return 0.5
                    }
                }
            }
        }
        return 0.0
    }

    private static func strictScore(queryWords: [[Character]], title: String, keywords: [String]) -> Double {
        if queryWords.isEmpty {
            return 0.0
        }
        let titleWords = words(title)
        var total = 0.0
        var titleHits = 0
        for queryWord in queryWords {
            var best = 0.0
            for word in titleWords {
                best = max(best, wordScore(queryWord, word, inside: true, typoMinimum: 4))
                if best >= 1.0 {
                    break
                }
            }
            if best > 0.0 {
                titleHits += 1
            }
            if best < 0.8 {
                outer: for keyword in keywords {
                    for word in words(keyword) {
                        let value = wordScore(queryWord, word, inside: false, typoMinimum: 5) * 0.85
                        if value > best {
                            best = value
                            if best >= 0.8 {
                                break outer
                            }
                        }
                    }
                }
            }
            if best <= 0.0 {
                return 0.0
            }
            total += best
        }
        var result = total / Double(queryWords.count)
        if titleHits == queryWords.count {
            result += 0.1
            let compactTitle = normalize(title).replacingOccurrences(of: " ", with: "")
            let compactQuery = String(queryWords.joined())
            if compactTitle.hasPrefix(compactQuery) {
                result += 0.2
            }
        }
        return result
    }

    private static func layoutVariants(_ query: String) -> [String] {
        let lowered = query.lowercased()
        var toCyrillic = ""
        var toLatin = ""
        var hasLatin = false
        var hasCyrillic = false
        for character in lowered {
            if let mapped = latinToCyrillic[character] {
                toCyrillic.append(mapped)
                hasLatin = true
            } else {
                toCyrillic.append(character)
            }
            if let mapped = cyrillicToLatin[character] {
                toLatin.append(mapped)
                hasCyrillic = true
            } else {
                toLatin.append(character)
            }
        }
        var result: [String] = []
        if hasLatin {
            result.append(toCyrillic)
        }
        if hasCyrillic {
            result.append(toLatin)
        }
        return result
    }

    public static func score(query: String, title: String, keywords: [String] = [], breadcrumbs: [String] = []) -> Double {
        let queryWords = normalize(query).split(separator: " ").map { Array($0) }
        let direct = strictScore(queryWords: queryWords, title: title, keywords: keywords)
        if direct > 0.0 {
            return direct
        }
        var best = 0.0
        for variant in layoutVariants(query) {
            let variantWords = normalize(variant).split(separator: " ").map { Array($0) }
            best = max(best, strictScore(queryWords: variantWords, title: title, keywords: keywords) * 0.95)
        }
        return best
    }

    public static func rank<T>(_ items: [T], query: String, fields: (T) -> (title: String, keywords: [String], breadcrumbs: [String])) -> [T] {
        var scored: [(Int, Double)] = []
        for (index, item) in items.enumerated() {
            let value = fields(item)
            let itemScore = score(query: query, title: value.title, keywords: value.keywords, breadcrumbs: value.breadcrumbs)
            if itemScore > 0.0 {
                scored.append((index, itemScore))
            }
        }
        scored.sort { lhs, rhs in
            if lhs.1 != rhs.1 {
                return lhs.1 > rhs.1
            }
            return lhs.0 < rhs.0
        }
        return scored.map { items[$0.0] }
    }
}
